# Provider-agnostic entry point for every LLM call. Keys never leave the server.
#
# Global modes (health/meta):
#   openai      - OPENAI_API_KEY is set and local LLM is not the active default signal
#   ollama      - local Ollama reachable (default free path)
#   fallback    - AI_DEMO_MODE=1 without providers; deterministic heuristics
#   fake        - test environment
#   unavailable - nothing configured
#
# Per-user routing uses provider_for_user(user): preference "local" → ollama, "paid" → openai.
module Llm
  class Error < StandardError; end

  # Deliberately not a subclass of Error so controllers can map it to 503.
  class Unavailable < StandardError; end

  Result = Struct.new(:data, :model, :tokens_in, :tokens_out, :source, :request_id, keyword_init: true)

  UNAVAILABLE_MESSAGE = "AI katmanı yapılandırılmamış. Yerel Ollama'yı başlatın (docker compose up ollama) " \
                        "veya OPENAI_API_KEY tanımlayın; profilde 'Ücretli model' seçebilirsiniz. " \
                        "Demoda AI_DEMO_MODE=1 kullanın.".freeze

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
      return @ollama_available if defined?(@ollama_available) && !Rails.env.test?

      @ollama_available = OllamaClient.reachable?(ollama_base_url)
    end

    def reset_ollama_cache!
      remove_instance_variable(:@ollama_available) if defined?(@ollama_available)
    end

    # Resolve provider for a specific user preference.
    def provider_for_user(user)
      m = mode
      return "fake" if m == "fake"
      raise Unavailable, UNAVAILABLE_MESSAGE if m == "unavailable"
      return "fallback" if m == "fallback"

      pref = user&.ai_provider_preference.presence || "local"
      if pref == "paid"
        return "openai" if api_key.present?

        raise Unavailable, "Ücretli model seçildi ancak OPENAI_API_KEY tanımlı değil."
      end

      return "ollama" if ollama_available?
      return "openai" if api_key.present?
      return "fallback" if ENV["AI_DEMO_MODE"] == "1"

      raise Unavailable, UNAVAILABLE_MESSAGE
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
        # Tests see the raw prompt; isolation wrappers apply only to real providers.
        data = test_responder ? test_responder.call(task, prompt) : fallback.call
        raise Error, data.message if data.is_a?(Exception)

        Result.new(data: data.deep_stringify_keys, model: "test-double", tokens_in: 120, tokens_out: 80, source: "fake")
      else
        raise Unavailable, UNAVAILABLE_MESSAGE
      end
    end


    private

    def resolve_provider(user:, provider:)
      return provider if provider.present? && provider != "repeatable"

      m = mode
      raise Unavailable, UNAVAILABLE_MESSAGE if m == "unavailable"
      return "fake" if m == "fake"
      return "fallback" if m == "fallback"
      return provider_for_user(user) if user

      case m
      when "ollama" then "ollama"
      when "openai" then "openai"
      else "unavailable"
      end
    end

    def api_key
      ENV["OPENAI_API_KEY"]
    end
  end
end
