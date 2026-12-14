# Provider-agnostic entry point for every LLM call. Keys never leave the server.
#
# Per-user routing (strict):
#   preference "local" → Ollama only (never silently falls back to OpenAI)
#   preference "paid"  → OpenAI only
module Llm
  class Error < StandardError; end

  # Deliberately not a subclass of Error so controllers can map it to 503.
  class Unavailable < StandardError; end

  Result = Struct.new(:data, :model, :tokens_in, :tokens_out, :source, :request_id, keyword_init: true)

  UNAVAILABLE_MESSAGE = "AI katmanı yapılandırılmamış. Yerel Ollama'yı başlatın (docker compose up -d) " \
                        "veya profilde 'Ücretli model' + OPENAI_API_KEY kullanın. " \
                        "Demoda AI_DEMO_MODE=1.".freeze

  LOCAL_DOWN_MESSAGE = "Yerel LLM (Ollama) çalışmıyor. `docker compose up -d ollama ollama-init` çalıştırın " \
                       "ve http://127.0.0.1:11434 adresinin açıldığını kontrol edin. " \
                       "Ücretli modele geçmek için Profil → AI ayarları.".freeze

  OLLAMA_CACHE_TTL = 5 # seconds — avoid sticky false after Ollama boots

  class << self
    attr_accessor :test_responder

    def mode
      return "fake" if Rails.env.test?
      return "ollama" if ollama_available?
      return "openai" if api_key.present?
      return "fallback" if ENV["AI_DEMO_MODE"] == "1"

      "unavailable"
    end

    def configured?
      mode != "unavailable"
    end

    def model
      ENV.fetch("OPENAI_MODEL", "gpt-4o-mini")
    end

    def ollama_model
      ENV.fetch("LOCAL_LLM_MODEL", "qwen2.5:3b-instruct")
    end

    def ollama_base_url
      ENV.fetch("LOCAL_LLM_BASE_URL", "http://127.0.0.1:11434")
    end

    def ollama_available?
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      if defined?(@ollama_checked_at) && @ollama_checked_at && (now - @ollama_checked_at) < OLLAMA_CACHE_TTL
        return @ollama_available
      end

      @ollama_available = OllamaClient.reachable?(ollama_base_url)
      @ollama_checked_at = now
      @ollama_available
    end

    def reset_ollama_cache!
      remove_instance_variable(:@ollama_available) if defined?(@ollama_available)
      remove_instance_variable(:@ollama_checked_at) if defined?(@ollama_checked_at)
    end

    # Strict preference: local never uses OpenAI; paid never uses Ollama.
    def provider_for_user(user)
      m = mode
      return "fake" if m == "fake"
      raise Unavailable, UNAVAILABLE_MESSAGE if m == "unavailable"
      return "fallback" if m == "fallback"

      pref = user&.ai_provider_preference.presence || "local"

      if pref == "paid"
        raise Unavailable, "Ücretli model seçildi ancak OPENAI_API_KEY tanımlı değil." if api_key.blank?

        return "openai"
      end

      return "ollama" if ollama_available?
      return "fallback" if ENV["AI_DEMO_MODE"] == "1"

      raise Unavailable, LOCAL_DOWN_MESSAGE
    end


    # fallback: a lambda returning a Hash that matches the schema. Used only in
    # fallback/fake modes; never silently substituted for a failed real call.
    def complete(task:, system:, prompt:, schema:, fallback:, user: nil, provider: nil)
      resolved = resolve_provider(user: user, provider: provider)
      hardened_system = PromptIsolation.harden_system(system)
      isolated_user = PromptIsolation.wrap_user_payload(prompt)

      case resolved
      when "openai"
        OpenaiClient.new(api_key: api_key, model: model).complete(system: hardened_system, user: isolated_user, schema: schema, schema_name: task)
      when "ollama"
        OllamaClient.new(base_url: ollama_base_url, model: ollama_model).complete(system: hardened_system, user: isolated_user, schema: schema, schema_name: task)
      when "fallback"
        Result.new(data: fallback.call.deep_stringify_keys, model: "heuristic-fallback", tokens_in: 0, tokens_out: 0, source: "fallback")
      when "fake"
        data = test_responder ? test_responder.call(task, prompt) : fallback.call
        raise Error, data.message if data.is_a?(Exception)

        Result.new(data: data.deep_stringify_keys, model: "test-double", tokens_in: 120, tokens_out: 80, source: "fake")
      else
        raise Unavailable, UNAVAILABLE_MESSAGE
      end
    end

    private

    def resolve_provider(user:, provider:)
      # User preference always wins — never let a stale router provider force OpenAI on local users.
      return provider_for_user(user) if user

      return provider if provider.present? && provider != "repeatable"

      m = mode
      raise Unavailable, UNAVAILABLE_MESSAGE if m == "unavailable"
      return "fake" if m == "fake"
      return "fallback" if m == "fallback"

      case m
      when "ollama" then "ollama"
      when "openai" then "openai"
      else raise Unavailable, UNAVAILABLE_MESSAGE
      end
    end

    def api_key
      ENV["OPENAI_API_KEY"].to_s.strip.presence
    end
  end
end
