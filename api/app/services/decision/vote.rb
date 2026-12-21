module Decision
  # Majority vote over several providers' answers. Per field the most voted option
  # wins (tie -> the provider earlier in the chain). Confidence is the vote share,
  # so a split vote falls below the thresholds and goes to a human.
  module Vote
    module_function

    def combine(results)
      fields = {}
      confidences = {}
      Schema::FIELD_NAMES.each do |field|
        values = results.map { |r| r.fields[field] }
        tally = values.tally
        winner = values.max_by { |value| [ tally[value], -values.index(value) ] }
        fields[field] = winner
        confidences[field] = (tally[winner].to_f / results.size).round(4)
      end

      Result.new(
        fields: fields, confidences: confidences,
        provider: "majority",
        model: results.map { |r| "#{r.provider}: #{r.model}" }.join(" + "),
        latency_ms: results.sum { |r| r.latency_ms.to_i },
        tokens_in: results.sum { |r| r.tokens_in.to_i }, tokens_out: results.sum { |r| r.tokens_out.to_i },
        cost_usd: results.sum { |r| r.cost_usd.to_f },
        explanation: {
          "kind" => "majority_vote",
          "votes" => results.map { |r| { "provider" => r.provider, "model" => r.model, "fields" => r.fields, "confidences" => r.confidences } },
          "top_terms" => results.filter_map { |r| r.explanation&.dig("top_terms") }.first,
          "similar_examples" => results.filter_map { |r| r.explanation&.dig("similar_examples") }.first,
          "confidence_source" => "Oy oranı (aynı seçeneği veren sağlayıcı / oy veren sağlayıcı)"
        }.compact
      )
    end
  end
end
