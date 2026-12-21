# Runtime AI configuration: ENV supplies the defaults, the manager panel can
# override them (stored in app_settings). API keys are never stored here.
module AiSettings
  FLOWS = %w[legacy shadow new].freeze
  STRATEGIES = %w[fallback majority].freeze
  DECISION_PROVIDERS = %w[classifier embedding gemini ollama openai].freeze
  DRAFT_PROVIDERS = %w[gemini ollama openai].freeze

  DEFINITIONS = {
    "decision_flow" => { env: "DECISION_FLOW", default: "legacy", type: :flow },
    "decision_chain" => { env: "DECISION_CHAIN", default: "classifier,gemini", type: :decision_chain },
    "decision_strategy" => { env: "DECISION_STRATEGY", default: "fallback", type: :strategy },
    "draft_chain" => { env: "DRAFT_CHAIN", default: "gemini", type: :draft_chain },
    "min_confidence" => { env: "DECISION_MIN_CONFIDENCE", default: "0.60", type: :ratio },
    "bot_min_confidence" => { env: "DECISION_BOT_MIN_CONFIDENCE", default: "0.75", type: :ratio },
    "escalate_low_confidence" => { env: "DECISION_ESCALATE_LOW_CONFIDENCE", default: "0", type: :bool },
    "gemini_decision_model" => { env: "GEMINI_DECISION_MODEL", default: "", type: :string },
    "gemini_draft_model" => { env: "GEMINI_DRAFT_MODEL", default: "", type: :string },
    "ollama_decision_model" => { env: "LOCAL_LLM_DECISION_MODEL", default: "", type: :string },
    "auto_reply_enabled" => { env: "AUTO_REPLY_ENABLED", default: "1", type: :bool },
    "auto_reply_min_confidence" => { env: "AUTO_REPLY_MIN_CONFIDENCE", default: "0.80", type: :ratio },
    "auto_reply_max_per_ticket" => { env: "AUTO_REPLY_MAX_PER_TICKET", default: "1", type: :count },
    "product_label" => { env: "AI_PRODUCT_LABEL", default: "ResolveIQ Karar Motoru", type: :string }
  }.freeze

  module_function

  def get(key)
    stored = AppSetting.read(key)
    stored.nil? ? env_value(key) : cast(DEFINITIONS.fetch(key)[:type], stored)
  rescue ArgumentError
    env_value(key)
  end

  # ENV value, or the built-in default when ENV is missing or invalid.
  def env_value(key)
    definition = DEFINITIONS.fetch(key)
    cast(definition[:type], ENV.fetch(definition[:env], definition[:default]))
  rescue ArgumentError
    cast(definition[:type], definition[:default])
  end

  def all
    DEFINITIONS.keys.index_with { |key| get(key) }
  end

  # Raises ArgumentError on invalid input so controllers answer 400.
  def update!(attrs, actor: nil)
    attrs = attrs.to_h.stringify_keys.slice(*DEFINITIONS.keys)
    cleaned = attrs.to_h { |key, value| [ key, cast(DEFINITIONS[key][:type], value) ] }
    AppSetting.transaction do
      cleaned.each do |key, value|
        # A value equal to the ENV/default one is not stored, so later .env changes still take effect.
        if value == env_value(key) && !(key == "decision_flow" && Rails.env.test?)
          AppSetting.where(key: key).delete_all
        else
          AppSetting.write!(key, value, actor: actor)
        end
      end
    end
    all
  end

  def decision_flow
    return "legacy" if Rails.env.test? && AppSetting.read("decision_flow").nil?

    get("decision_flow")
  end

  def decision_chain = get("decision_chain")
  def decision_strategy = get("decision_strategy")
  def draft_chain = get("draft_chain")
  def min_confidence = get("min_confidence")
  def bot_min_confidence = get("bot_min_confidence")
  def escalate_low_confidence? = get("escalate_low_confidence")
  def product_label = get("product_label")
  def auto_reply_enabled? = get("auto_reply_enabled")
  def auto_reply_min_confidence = get("auto_reply_min_confidence")
  def auto_reply_max_per_ticket = get("auto_reply_max_per_ticket")

  def cast(type, raw)
    case type
    when :flow
      value = raw.to_s.strip
      raise ArgumentError, "decision_flow legacy, shadow veya new olmalı" unless FLOWS.include?(value)

      value
    when :strategy
      value = raw.to_s.strip
      raise ArgumentError, "decision_strategy fallback veya majority olmalı" unless STRATEGIES.include?(value)

      value
    when :decision_chain then chain(raw, DECISION_PROVIDERS, "decision_chain")
    when :draft_chain then chain(raw, DRAFT_PROVIDERS, "draft_chain")
    when :ratio
      value = Float(raw.to_s)
      raise ArgumentError, "Eşik 0 ile 1 arasında olmalı" unless value.between?(0, 1)

      value
    when :count
      value = Integer(raw.to_s)
      raise ArgumentError, "Sayı 0 ile 5 arasında olmalı" unless value.between?(0, 5)

      value
    when :bool then [ true, "1", "true", "on" ].include?(raw.is_a?(String) ? raw.strip.downcase : raw)
    else raw.to_s.strip.first(120)
    end
  end

  def chain(raw, allowed, name)
    list = (raw.is_a?(Array) ? raw : raw.to_s.split(",")).map { |v| v.to_s.strip.downcase }.reject(&:blank?).uniq
    raise ArgumentError, "#{name} boş olamaz" if list.empty?

    unknown = list - allowed
    raise ArgumentError, "#{name}: bilinmeyen sağlayıcı #{unknown.join(', ')}" if unknown.any?

    list
  end
end
