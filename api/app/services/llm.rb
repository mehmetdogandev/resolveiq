# Provider-agnostic entry point for every LLM call. Keys never leave the server.
#
# Per-user routing (strict):
#   preference "gemini" → the free provider: Ollama when LOCAL_LLM_ENABLED=1 and it
#                        is reachable, otherwise Gemini (never falls back to OpenAI)
#   preference "paid"  → OpenAI only
module Llm
  class Error < StandardError; end

  # Deliberately not a subclass of Error so controllers can map it to 503.
  class Unavailable < StandardError; end

  # Quota / rate limit hit: callers with a provider chain move on to the next one.
  class RateLimited < Error; end

  # 404 / 5xx / timeout for one model: the model chain moves on to the next one.
  class ModelUnavailable < Error; end

  Result = Struct.new(:data, :model, :tokens_in, :tokens_out, :source, :request_id, keyword_init: true)

  UNAVAILABLE_MESSAGE = "AI katmanı yapılandırılmamış. api/.env içine GEMINI_API_KEY girin " \
                        "veya profilde 'Ücretli model' + OPENAI_API_KEY kullanın. " \
                        "Demoda AI_DEMO_MODE=1.".freeze

  FREE_DOWN_MESSAGE = "Ücretsiz model kullanılamıyor: GEMINI_API_KEY tanımlı değil. " \
                      "api/.env içine anahtarı girip API'yi yeniden başlatın. " \
                      "Ücretli modele geçmek için Profil → AI ayarları.".freeze

  OLLAMA_CACHE_TTL = 5 # seconds — avoid sticky false after Ollama boots

  class << self
    attr_accessor :test_responder

    # Set by `ai:eval --dry-run`: answers every call locally, so nothing leaves the machine.
    attr_accessor :offline_responder

    def offline? = Rails.env.test? || offline_responder.present?
    def scripted_responder = offline_responder || test_responder

    def mode
      return "fake" if Rails.env.test?
      return "ollama" if ollama_available?
      return "gemini" if gemini_key.present?
      return "openai" if api_key.present?
      return "fallback" if ENV["AI_DEMO_MODE"] == "1"

      "unavailable"
    end

    # The local LLM is opt-in. When it is off Ollama is never probed or called.
    def local_llm_enabled?
      ENV["LOCAL_LLM_ENABLED"].to_s.strip == "1"
    end

    # Provider behind the free ("gemini") preference right now, or nil.
    def free_provider
      return "ollama" if ollama_available?

      "gemini" if gemini_key.present?
    end

    def free_model
      case free_provider
      when "ollama" then ollama_model
      when "gemini" then gemini_model(AiSettings.get("gemini_draft_model"), kind: :generation)
      end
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
      return false unless local_llm_enabled?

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

    # Strict preference: free never uses OpenAI; paid never uses a free provider.
    def provider_for_user(user)
      m = mode
      return "fake" if m == "fake"
      raise Unavailable, UNAVAILABLE_MESSAGE if m == "unavailable"
      return "fallback" if m == "fallback"

      pref = user&.ai_provider_preference.presence || "gemini"

      if pref == "paid"
        raise Unavailable, "Ücretli model seçildi ancak OPENAI_API_KEY tanımlı değil." if api_key.blank?

        return "openai"
      end

      free = free_provider
      return free if free
      return "fallback" if ENV["AI_DEMO_MODE"] == "1"

      raise Unavailable, FREE_DOWN_MESSAGE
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
      when "gemini"
        gemini_complete(kind: :generation, system: hardened_system, user: isolated_user, schema: schema, schema_name: task,
                        temperature: 0.2, preferred: AiSettings.get("gemini_draft_model"))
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

    # A closed-option decision (enum-only schema, temperature 0) through the Gemini
    # decision chain. Used for "do these passages answer the question?" and for
    # checking a draft against its sources. Adding another decision provider
    # (e.g. a dedicated Decisions API) means one more client and one more branch here.
    def decide(task:, system:, prompt:, schema:, fallback:)
      if offline?
        data = scripted_responder ? scripted_responder.call(task, prompt) : fallback.call
        data = fallback.call if data.nil? # a task the script does not know behaves like "no provider"
        raise Error, data.message if data.is_a?(Exception)

        return Result.new(data: data.deep_stringify_keys, model: "test-double", tokens_in: 60, tokens_out: 20, source: "fake")
      end

      gemini_complete(kind: :decision, system: PromptIsolation.harden_system(system), user: PromptIsolation.wrap_user_payload(prompt),
                      schema: schema, schema_name: task, temperature: 0, preferred: AiSettings.get("gemini_decision_model"))
    end

    def gemini_key
      ENV["GEMINI_API_KEY"].to_s.strip.presence
    end

    def openai_key
      api_key
    end

    # First model of the chain a Gemini call of this kind starts with.
    def gemini_model(preferred = nil, kind: :decision)
      GeminiModels.chain(kind, preferred: preferred).first
    end

    # One Gemini call through the model chain of its kind (:decision | :generation).
    # 429 / 5xx / timeout / 404 moves to the next model; when the chain is exhausted
    # a single readable error is raised (callers record the run as failed).
    def gemini_complete(kind:, system:, user:, schema:, schema_name: nil, temperature: 0, preferred: nil)
      raise Unavailable, "GEMINI_API_KEY tanımlı değil" if gemini_key.blank?

      errors = []
      GeminiModels.healthy_chain(kind, preferred: preferred).each do |model_id|
        return GeminiClient.new(api_key: gemini_key, model: model_id, timeout: GeminiModels.timeout(kind), retries: 0)
                           .complete(system: system, user: user, schema: schema, schema_name: schema_name, temperature: temperature)
      rescue RateLimited, ModelUnavailable => e
        GeminiModels.cool_down!(model_id)
        errors << "#{model_id}: #{e.message.truncate(90)}"
      end
      error_class = errors.all? { |line| line.include?("429") } ? RateLimited : Error
      raise error_class, "Gemini #{kind == :decision ? 'karar' : 'üretim'} zincirindeki hiçbir model yanıt vermedi (#{errors.join(' | ')})"
    end

    # Tries providers in order (gemini | ollama | openai) and returns the first
    # result. Used by the new decision flow for KB-grounded drafts; the legacy
    # per-user routing in #complete is untouched.
    def complete_with_chain(chain:, task:, system:, prompt:, schema:, fallback:, models: {})
      hardened_system = PromptIsolation.harden_system(system)
      isolated_user = PromptIsolation.wrap_user_payload(prompt)

      if offline?
        data = scripted_responder ? scripted_responder.call(task, prompt) : fallback.call
        raise Error, data.message if data.is_a?(Exception)

        return Result.new(data: data.deep_stringify_keys, model: "test-double", tokens_in: 120, tokens_out: 80, source: "fake")
      end

      errors = []
      Array(chain).each do |name|
        case name
        when "gemini"
          next errors << "gemini: GEMINI_API_KEY tanımlı değil" if gemini_key.blank?

          return gemini_complete(kind: :generation, system: hardened_system, user: isolated_user, schema: schema,
                                 schema_name: task, temperature: 0.2, preferred: models["gemini"])
        when "ollama"
          next errors << "ollama: erişilemiyor" unless ollama_available?

          # strict_schema: small local models otherwise echo the schema hint instead of answering.
          return OllamaClient.new(base_url: ollama_base_url, model: ollama_model)
                             .complete(system: hardened_system, user: isolated_user, schema: schema.deep_stringify_keys,
                                       schema_name: task, strict_schema: true)
        when "openai"
          next errors << "openai: OPENAI_API_KEY tanımlı değil" if api_key.blank?

          return OpenaiClient.new(api_key: api_key, model: model)
                             .complete(system: hardened_system, user: isolated_user, schema: schema, schema_name: task)
        end
      rescue Error, Unavailable => e
        errors << "#{name}: #{e.message.truncate(120)}"
      end

      if ENV["AI_DEMO_MODE"] == "1"
        return Result.new(data: fallback.call.deep_stringify_keys, model: "heuristic-fallback", tokens_in: 0, tokens_out: 0, source: "fallback")
      end

      raise Unavailable, "Taslak için hiçbir üretken sağlayıcı yanıt vermedi (#{errors.join('; ')})."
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
      when "ollama", "gemini", "openai" then m
      else raise Unavailable, UNAVAILABLE_MESSAGE
      end
    end

    def api_key
      ENV["OPENAI_API_KEY"].to_s.strip.presence
    end
  end
end
