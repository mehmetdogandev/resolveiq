require "net/http"

module Decision
  # Turns texts into dense vectors for the embedding classifier.
  # Backends: local Ollama (/api/embed) or Gemini (batchEmbedContents, taskType CLASSIFICATION).
  # Texts are PII-scrubbed first, at training and at inference alike.
  module Embedder
    BATCH = 4

    class << self
      # Tests inject a lambda (texts -> vectors) so no network call is made.
      attr_accessor :test_embedder
    end

    module_function

    def backend
      ENV.fetch("DECISION_EMBEDDING_PROVIDER", Llm.local_llm_enabled? ? "ollama" : "gemini").strip.downcase
    end

    def model
      ENV["DECISION_EMBEDDING_MODEL"].presence || (backend == "gemini" ? "gemini-embedding-001" : "embeddinggemma")
    end

    # Stored with every vector and model so vectors from different models are never mixed.
    def identity = "#{backend}:#{model}"

    def available?
      return (Embedder.test_embedder ? [ true, nil ] : [ false, "Test ortamında embedding kapalı" ]) if Rails.env.test?

      case backend
      when "ollama"
        return [ false, "Yerel LLM kapalı (LOCAL_LLM_ENABLED=1 ile açılır)" ] unless Llm.local_llm_enabled?

        Llm::OllamaClient.reachable?(Llm.ollama_base_url, model: model) ? [ true, nil ] : [ false, "Ollama'da #{model} yok (ollama pull #{model})" ]
      when "gemini"
        Llm.gemini_key.present? ? [ true, nil ] : [ false, "GEMINI_API_KEY tanımlı değil" ]
      else [ false, "Bilinmeyen embedding sağlayıcısı: #{backend}" ]
      end
    end

    # => array of L2-normalized float arrays, same order as +texts+.
    # patient: true (training / benchmark batches) waits out a free-tier 429 and
    # resumes; live decisions keep patient: false so a ticket never blocks on quota.
    def embed(texts, patient: false)
      clean = texts.map { |text| PiiScrubber.call(text, limit: 2000) }
      vectors =
        if Rails.env.test?
          raise ProviderError, "Test ortamında embedding kapalı" unless Embedder.test_embedder

          Embedder.test_embedder.call(clean)
        else
          clean.each_slice(BATCH).flat_map { |slice| with_quota_wait(patient) { backend == "gemini" ? gemini(slice) : ollama(slice) } }
        end
      raise ProviderError, "Embedding sayısı metin sayısıyla uyuşmuyor" unless vectors.size == texts.size

      vectors.map { |vec| normalize(vec) }
    end

    QUOTA_WAITS = [ 20, 40, 65, 65 ].freeze

    def with_quota_wait(patient)
      attempt = 0
      begin
        yield
      rescue Llm::RateLimited
        raise unless patient && attempt < QUOTA_WAITS.size

        sleep(QUOTA_WAITS[attempt])
        attempt += 1
        retry
      end
    end

    def normalize(vec)
      norm = Math.sqrt(vec.sum { |v| v * v })
      norm.zero? ? vec : vec.map { |v| (v / norm).round(6) }
    end

    def ollama(texts)
      uri = URI("#{Llm.ollama_base_url.to_s.sub(%r{/\z}, '')}/api/embed")
      body = post(uri, { model: model, input: texts }, {})
      Array(body["embeddings"])
    end

    def gemini(texts)
      uri = URI("#{Llm::GeminiClient::BASE}/models/#{model}:batchEmbedContents")
      requests = texts.map { |text| { model: "models/#{model}", content: { parts: [ { text: text } ] }, taskType: "CLASSIFICATION" } }
      body = post(uri, { requests: requests }, { "x-goog-api-key" => Llm.gemini_key })
      Array(body["embeddings"]).map { |e| e["values"] }
    end

    def post(uri, payload, headers)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = 5
      http.read_timeout = Integer(ENV.fetch("DECISION_EMBEDDING_TIMEOUT_SECONDS", 120))
      request = Net::HTTP::Post.new(uri)
      request["Content-Type"] = "application/json"
      headers.each { |key, value| request[key] = value }
      request.body = payload.to_json
      response = http.request(request)
      body = JSON.parse(response.body)
      raise Llm::RateLimited, "Embedding kotası doldu (429)" if response.code == "429"
      raise ProviderError, "Embedding #{response.code}: #{(body['error'].is_a?(Hash) ? body.dig('error', 'message') : body['error']).to_s.truncate(160)}" unless response.is_a?(Net::HTTPSuccess)

      body
    rescue JSON::ParserError, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, Errno::ECONNRESET, SocketError, OpenSSL::SSL::SSLError => e
      raise ProviderError, "Embedding servisine ulaşılamadı (#{e.class.name.demodulize})"
    end
  end
end
