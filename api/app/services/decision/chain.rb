module Decision
  # Runs providers in order. Provider error / quota / timeout => next provider.
  # Output that breaks the schema is retried once on the same provider; if it is
  # still invalid the request goes to a human instead of guessing.
  class Chain
    Outcome = Struct.new(:result, :attempts, :failure, keyword_init: true)

    def initialize(names: AiSettings.decision_chain, escalate_below: nil, strategy: "fallback")
      @names = names
      @escalate_below = escalate_below
      @strategy = strategy
    end

    def call(text:, context: {})
      @strategy == "majority" ? majority(text, context) : fallback(text, context)
    end

    private

    # Every available provider votes; a provider that fails or breaks the schema simply casts no vote.
    def majority(text, context)
      attempts = []
      results = []
      schema_failed = false
      @names.each do |name|
        provider = Providers.build(name)
        ok, reason = provider.available?
        unless ok
          attempts << attempt(name, "unavailable", error: reason)
          next
        end
        result, failed = run_provider(provider, text, context, attempts)
        schema_failed ||= failed
        results << result if result
      end

      return Outcome.new(result: nil, attempts: attempts, failure: schema_failed ? "schema_invalid" : "all_providers_failed") if results.empty?

      Outcome.new(result: results.size == 1 ? results.first : Vote.combine(results), attempts: attempts, failure: nil)
    end

    def fallback(text, context)
      attempts = []
      weak = nil

      @names.each do |name|
        provider = Providers.build(name)
        ok, reason = provider.available?
        unless ok
          attempts << attempt(name, "unavailable", error: reason)
          next
        end

        result, schema_failed = run_provider(provider, text, context, attempts)
        return Outcome.new(result: nil, attempts: attempts, failure: "schema_invalid") if schema_failed
        next unless result

        # Optional: a low-confidence answer is kept as a fallback while the next provider is asked.
        if @escalate_below && result.confidences["birim"].to_f < @escalate_below && name != @names.last
          attempts.last["status"] = "low_confidence"
          weak ||= result
          next
        end
        return Outcome.new(result: result, attempts: attempts, failure: nil)
      end

      return Outcome.new(result: weak, attempts: attempts, failure: nil) if weak

      Outcome.new(result: nil, attempts: attempts, failure: "all_providers_failed")
    end

    # => [result or nil, schema_failed?]
    def run_provider(provider, text, context, attempts)
      2.times do |try|
        result = provider.decide(text: text, context: context)
        problems = result.schema_errors
        if problems.empty?
          attempts << attempt(provider.name, "ok", result: result)
          return [ result, false ]
        end
        attempts << attempt(provider.name, "schema_invalid", result: result, error: problems.first(3).join("; "), retry_no: try)
      end
      [ nil, true ]
    rescue ProviderError, Llm::Error, Llm::Unavailable, Timeout::Error => e
      status = e.is_a?(Llm::RateLimited) ? "quota" : "error"
      attempts << attempt(provider.name, status, error: e.message.truncate(200))
      [ nil, false ]
    end

    def attempt(name, status, result: nil, error: nil, retry_no: nil)
      {
        "provider" => name, "status" => status, "model" => result&.model,
        "latency_ms" => result&.latency_ms, "cost_usd" => result&.cost_usd.to_f,
        "error" => error, "retry" => retry_no
      }.compact
    end
  end
end
