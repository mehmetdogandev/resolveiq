module Llm
  # Registry of the Gemini models the app may call, as two ordered fallback chains.
  #   decision   -> fast, cheap Flash-Lite class: closed-option decisions, temperature 0
  #   generation -> writing the document-grounded reply draft. Flash-Lite goes first: on the
  #                 free tier it answers in ~1 s, while the bigger Flash model is often
  #                 overloaded (503 / 30 s+), so it is only the last resort.
  # A 429, 5xx, timeout or 404 moves on to the next model in the chain.
  # The defaults were checked against Google's ListModels (bin/rails ai:gemini_models);
  # override them with GEMINI_DECISION_MODELS / GEMINI_GENERATION_MODELS (comma separated).
  module GeminiModels
    DEFAULTS = {
      decision: %w[gemini-3.5-flash-lite gemini-3.1-flash-lite gemini-flash-lite-latest],
      generation: %w[gemini-3.5-flash-lite gemini-3.1-flash-lite gemini-3.8-flash]
    }.freeze
    ENV_KEYS = { decision: "GEMINI_DECISION_MODELS", generation: "GEMINI_GENERATION_MODELS" }.freeze

    module_function

    # preferred: a model picked in the manager panel; it is tried first.
    def chain(kind, preferred: nil)
      kind = kind.to_sym
      configured = ENV[ENV_KEYS.fetch(kind)].to_s.split(",").map { |id| clean(id) }.reject(&:blank?)
      ([ clean(preferred) ].reject(&:blank?) + (configured.presence || DEFAULTS.fetch(kind))).uniq
    end

    # A slow model must not hold a ticket: after this many seconds the chain moves on.
    def timeout(kind)
      key, default = kind.to_sym == :decision ? [ "GEMINI_DECISION_TIMEOUT_SECONDS", 12 ] : [ "GEMINI_GENERATION_TIMEOUT_SECONDS", 15 ]
      Integer(ENV.fetch(key, default))
    end

    # Circuit breaker: a model that just timed out or returned 429/5xx is skipped for a
    # few minutes, so one overloaded model does not add its timeout to every ticket.
    COOLDOWN_SECONDS = 300
    @cooldowns = {}
    @mutex = Mutex.new

    def cool_down!(model_id)
      @mutex.synchronize { @cooldowns[model_id] = Process.clock_gettime(Process::CLOCK_MONOTONIC) + cooldown_seconds }
    end

    def cooling?(model_id)
      @mutex.synchronize do
        deadline = @cooldowns[model_id]
        next false unless deadline
        next true if Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline

        @cooldowns.delete(model_id)
        false
      end
    end

    def reset_cooldowns! = @mutex.synchronize { @cooldowns.clear }
    def cooldown_seconds = Integer(ENV.fetch("GEMINI_MODEL_COOLDOWN_SECONDS", COOLDOWN_SECONDS))

    # Healthy models first; if every model is cooling down, try them all anyway.
    def healthy_chain(kind, preferred: nil)
      all = chain(kind, preferred: preferred)
      all.reject { |id| cooling?(id) }.presence || all
    end

    def decision(preferred: nil) = chain(:decision, preferred: preferred)
    def generation(preferred: nil) = chain(:generation, preferred: preferred)

    def as_json(*)
      {
        provider: "gemini",
        configured: Llm.gemini_key.present?,
        decision: decision(preferred: panel_choice("gemini_decision_model")),
        generation: generation(preferred: panel_choice("gemini_draft_model")),
        decision_source: ENV[ENV_KEYS[:decision]].present? ? "env" : "default",
        generation_source: ENV[ENV_KEYS[:generation]].present? ? "env" : "default"
      }
    end

    # Health must answer even when the database is down.
    def panel_choice(key)
      AiSettings.get(key)
    rescue ActiveRecord::ActiveRecordError
      nil
    end

    def clean(id) = id.to_s.strip.sub(%r{\Amodels/}, "")
  end
end
