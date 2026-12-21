module Llm
  # Registry of the Gemini models the app may call, as two ordered fallback chains.
  #   decision   -> fast, cheap Flash-Lite class: closed-option decisions, temperature 0
  #   generation -> Flash class: writing the document-grounded reply draft
  # A 429, 5xx, timeout or 404 moves on to the next model in the chain.
  # The defaults were checked against Google's ListModels (bin/rails ai:gemini_models);
  # override them with GEMINI_DECISION_MODELS / GEMINI_GENERATION_MODELS (comma separated).
  module GeminiModels
    DEFAULTS = {
      decision: %w[gemini-3.5-flash-lite gemini-3.1-flash-lite gemini-flash-lite-latest],
      generation: %w[gemini-3.8-flash gemini-3.5-flash-lite gemini-3.1-flash-lite]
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
      key, default = kind.to_sym == :decision ? [ "GEMINI_DECISION_TIMEOUT_SECONDS", 12 ] : [ "GEMINI_GENERATION_TIMEOUT_SECONDS", 30 ]
      Integer(ENV.fetch(key, default))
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
