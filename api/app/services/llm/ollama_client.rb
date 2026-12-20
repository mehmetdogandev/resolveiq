require "net/http"

module Llm
  # OpenAI-compatible Chat Completions against a local Ollama server.
  # Uses JSON-mode prompting because Ollama's schema support varies by model.
  class OllamaClient
    MAX_RETRIES = 1
    RETRYABLE = [ Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNRESET, Errno::ECONNREFUSED, SocketError ].freeze

    attr_reader :model

    def initialize(base_url:, model:)
      @base_url = base_url.to_s.sub(%r{/\z}, "")
      @model = model
    end

    def complete(system:, user:, schema:, schema_name:, strict_schema: false, temperature: 0.2)
      # Compact hint with enums (needed for small local models) without full JSON Schema dump.
      props = schema.is_a?(Hash) ? (schema[:properties] || schema["properties"] || {}) : {}
      required = schema.is_a?(Hash) ? (schema[:required] || schema["required"] || props.keys) : []
      enums = {}
      props.each do |key, spec|
        next unless spec.is_a?(Hash)

        en = spec[:enum] || spec["enum"]
        enums[key] = en if en.present?
      end
      schema_hint = { name: schema_name, required: required, enums: enums }.to_json
      hardened_system = <<~SYS
        #{system}

        YALNIZCA geçerli JSON. Şema: #{schema_hint}
      SYS

      num_predict = Integer(ENV.fetch("LOCAL_LLM_NUM_PREDICT", 650))
      payload = {
        model: model,
        stream: false,
        # strict_schema hands Ollama the JSON Schema itself (enums included) instead of plain JSON mode.
        format: strict_schema ? schema : "json",
        keep_alive: ENV.fetch("LOCAL_LLM_KEEP_ALIVE", "10m"),
        options: { temperature: temperature, num_predict: num_predict },
        messages: [
          { role: "system", content: hardened_system },
          { role: "user", content: user }
        ]
      }

      response = with_retries { post(payload) }
      body = parse(response.body)
      unless response.is_a?(Net::HTTPSuccess)
        raise Error, "Ollama #{response.code}: #{body['error'].to_s.truncate(200)}"
      end

      content = body.dig("message", "content").to_s
      data = parse(content)
      raise Error, "Ollama boş JSON döndü" if data.blank?

      prompt_eval = body["prompt_eval_count"].to_i
      eval_count = body["eval_count"].to_i

      Result.new(
        data: data,
        model: body["model"] || model,
        tokens_in: prompt_eval,
        tokens_out: eval_count,
        source: "ollama",
        request_id: body["created_at"] || "ollama-#{SecureRandom.hex(6)}"
      )
    end

    def self.reachable?(base_url = Llm.ollama_base_url, model: Llm.ollama_model)
      uri = URI("#{base_url.to_s.sub(%r{/\z}, '')}/api/tags")
      http = Net::HTTP.new(uri.host, uri.port)
      http.open_timeout = 2
      http.read_timeout = 2
      http.use_ssl = uri.scheme == "https"
      res = http.request(Net::HTTP::Get.new(uri))
      return false unless res.is_a?(Net::HTTPSuccess)

      tags = JSON.parse(res.body)
      names = Array(tags["models"]).map { |m| m["name"].to_s }
      return true if model.blank?

      # Accept exact tag or untagged base name (qwen2.5:3b-instruct / qwen2.5:3b-instruct:latest)
      names.any? { |n| n == model || n.start_with?("#{model}:") || model.start_with?("#{n}:") }
    rescue StandardError
      false
    end

    private

    def endpoint
      URI("#{@base_url}/api/chat")
    end

    def with_retries
      attempts = 0
      begin
        attempts += 1
        yield
      rescue *RETRYABLE => e
        raise Error, "Yerel LLM'e ulaşılamadı (#{e.class.name.demodulize})" if attempts > MAX_RETRIES

        sleep(Rails.env.test? ? 0 : 0.4 * attempts)
        retry
      end
    end

    def parse(raw)
      JSON.parse(raw)
    rescue JSON::ParserError
      raise Error, "Yerel LLM'den geçersiz JSON yanıtı alındı"
    end

    def post(payload)
      http = Net::HTTP.new(endpoint.host, endpoint.port)
      http.use_ssl = endpoint.scheme == "https"
      http.open_timeout = 10
      http.read_timeout = Integer(ENV.fetch("LOCAL_LLM_TIMEOUT_SECONDS", 120))
      request = Net::HTTP::Post.new(endpoint)
      request["Content-Type"] = "application/json"
      request.body = payload.to_json
      http.request(request)
    end
  end
end
