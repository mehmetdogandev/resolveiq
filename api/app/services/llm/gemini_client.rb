require "net/http"

module Llm
  # Google Gemini API (AI Studio key) over REST. JSON output is constrained with
  # a response schema (enums included) and temperature 0. The key is read from
  # ENV by the caller and only ever sent in the x-goog-api-key header.
  class GeminiClient
    BASE = "https://generativelanguage.googleapis.com/v1beta".freeze
    RETRYABLE = [ Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNRESET, Errno::ECONNREFUSED, SocketError, OpenSSL::SSL::SSLError ].freeze
    MODELS_CACHE_TTL = 600

    attr_reader :model

    # retries: network retries inside the client. Callers that walk a model chain pass 0,
    # because the next model in the chain is the retry.
    def initialize(api_key:, model:, timeout: nil, retries: 1)
      @api_key = api_key
      @model = model.to_s.sub(%r{\Amodels/}, "")
      @timeout = timeout || Integer(ENV.fetch("GEMINI_TIMEOUT_SECONDS", 20))
      @retries = retries
    end

    def complete(system:, user:, schema:, schema_name: nil, temperature: 0)
      url = "#{BASE}/models/#{model}:generateContent"
      response = request(Net::HTTP::Post, url, payload(system, user, temperature, responseJsonSchema: schema))
      body = parse(response.body)
      if schema_rejected?(response, body)
        # Older models / strict validators refuse plain JSON Schema: retry once with
        # the OpenAPI-style subset (no additionalProperties, no type unions).
        response = request(Net::HTTP::Post, url, payload(system, user, temperature, responseSchema: self.class.response_schema(schema)))
        body = parse(response.body)
      end
      raise_for(response, body)

      text = Array(body.dig("candidates", 0, "content", "parts")).map { |part| part["text"].to_s }.join
      raise Error, "Gemini boş yanıt döndü (#{body.dig('candidates', 0, 'finishReason') || 'neden yok'})" if text.blank?

      usage = body["usageMetadata"] || {}
      Result.new(
        data: parse(text),
        model: body["modelVersion"].presence || model,
        tokens_in: usage["promptTokenCount"].to_i,
        tokens_out: usage["candidatesTokenCount"].to_i,
        source: "gemini",
        request_id: body["responseId"]
      )
    end

    # Live list of models this key can call. Nothing is hard-coded: the panel
    # shows exactly what Google returns.
    def self.list_models(api_key:, force: false)
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return @models if !force && @models && @models_at && (now - @models_at) < MODELS_CACHE_TTL

      client = new(api_key: api_key, model: "")
      models = []
      page_token = nil
      5.times do
        url = "#{BASE}/models?pageSize=200#{"&pageToken=#{page_token}" if page_token}"
        response = client.send(:request, Net::HTTP::Get, url, nil)
        body = client.send(:parse, response.body)
        client.send(:raise_for, response, body)
        Array(body["models"]).each do |m|
          methods = Array(m["supportedGenerationMethods"])
          models << {
            id: m["name"].to_s.sub(%r{\Amodels/}, ""),
            display_name: m["displayName"],
            description: m["description"].to_s.truncate(160),
            generate: methods.include?("generateContent"),
            embed: methods.include?("embedContent"),
            input_token_limit: m["inputTokenLimit"]
          }
        end
        page_token = body["nextPageToken"]
        break if page_token.blank?
      end
      @models_at = now
      @models = models
    end

    def self.reset_models_cache!
      @models = nil
      @models_at = nil
    end

    # Chooses a default when the operator has not picked a model: the newest
    # "flash-lite", then any "flash", then the first text model the key exposes.
    def self.default_model(api_key:)
      candidates = list_models(api_key: api_key).select { |m| m[:generate] }.map { |m| m[:id] }
      text = candidates.reject { |id| id.match?(/tts|live|image|audio|transcribe|embedding|robotics|veo|imagen/) }
      text.select { |id| id.include?("flash-lite") }.max ||
        text.select { |id| id.include?("flash") }.max ||
        text.first ||
        raise(Unavailable, "Gemini anahtarı ile kullanılabilir metin modeli bulunamadı.")
    end

    # Gemini's responseSchema is an OpenAPI subset: no additionalProperties and
    # no type arrays (nullable is a separate flag).
    def self.response_schema(schema)
      case schema
      when Hash
        out = {}
        schema.each do |key, value|
          key = key.to_s
          next if key == "additionalProperties"

          if key == "type" && value.is_a?(Array)
            types = value.map(&:to_s)
            out["nullable"] = true if types.include?("null")
            out["type"] = (types - [ "null" ]).first
          else
            out[key] = response_schema(value)
          end
        end
        out
      when Array then schema.map { |item| response_schema(item) }
      else schema
      end
    end

    private

    def payload(system, user, temperature, schema_field)
      {
        systemInstruction: { parts: [ { text: system } ] },
        contents: [ { role: "user", parts: [ { text: user } ] } ],
        generationConfig: { temperature: temperature, responseMimeType: "application/json" }.merge(schema_field)
      }
    end

    def schema_rejected?(response, body)
      response.code == "400" && body.is_a?(Hash) && body.dig("error", "status").to_s == "INVALID_ARGUMENT"
    end

    def request(klass, url, payload)
      uri = URI(url)
      attempts = 0
      begin
        attempts += 1
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = true
        http.open_timeout = 8
        http.read_timeout = @timeout
        req = klass.new(uri)
        req["x-goog-api-key"] = @api_key
        req["Content-Type"] = "application/json"
        req.body = payload.to_json if payload
        http.request(req)
      rescue *RETRYABLE => e
        raise ModelUnavailable, "Gemini'ye ulaşılamadı (#{e.class.name.demodulize})" if attempts > @retries

        sleep(Rails.env.test? ? 0 : 0.5)
        retry
      end
    end

    def raise_for(response, body)
      return if response.is_a?(Net::HTTPSuccess)

      message = body.is_a?(Hash) ? body.dig("error", "message").to_s.truncate(200) : ""
      status = body.is_a?(Hash) ? body.dig("error", "status").to_s : ""
      if response.code == "429" || status == "RESOURCE_EXHAUSTED"
        raise RateLimited, "Gemini kotası aşıldı (429): #{message}"
      end

      # Missing model or server-side failure: the caller's chain tries the next model.
      raise ModelUnavailable, "Gemini #{response.code} #{status}: #{message}" if response.code == "404" || response.code.start_with?("5")

      raise Error, "Gemini #{response.code} #{status}: #{message}"
    end

    def parse(raw)
      JSON.parse(raw)
    rescue JSON::ParserError
      raise Error, "Gemini'den geçersiz JSON yanıtı alındı"
    end
  end
end
