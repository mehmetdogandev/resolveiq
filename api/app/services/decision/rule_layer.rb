module Decision
  # Deterministic first layer. Rules can force fields (e.g. risk=var) and send
  # the request to the human queue before any model is trusted.
  class RuleLayer
    Outcome = Struct.new(:hits, :forced, :reasons, keyword_init: true) do
      def handoff? = reasons.any?
    end

    def self.rules
      @rules ||= YAML.safe_load_file(Rails.root.join("config/decision_rules.yml")).fetch("rules")
    end

    def self.reload!
      @rules = nil
    end

    def self.call(text)
      new(text).call
    end

    def initialize(text)
      @raw = text.to_s
      @folded = Classifier::Features.fold(@raw)
    end

    def call
      hits = []
      forced = {}
      reasons = []
      self.class.rules.each do |rule|
        matched = match(rule)
        next unless matched

        hits << { "id" => rule["id"], "name" => rule["name"], "match" => matched.to_s.truncate(60) }
        (rule["set"] || {}).each { |field, value| forced[field.to_s] ||= value.to_s }
        reasons << rule["reason"] if rule["handoff"]
      end
      Outcome.new(hits: hits, forced: forced, reasons: reasons.uniq)
    end

    private

    def match(rule)
      if rule["max_length"]
        return "#{@raw.strip.length} karakter" if @raw.strip.length < rule["max_length"]
      end
      if rule["use"] == "authority_patterns"
        found = ExecutionPolicy::AUTHORITY_PATTERNS.filter_map { |re| @raw[re] }.first
        return found if found
      end
      Array(rule["patterns"]).each do |pattern|
        found = @folded[Regexp.new(pattern)]
        return found if found
      end
      nil
    end
  end
end
