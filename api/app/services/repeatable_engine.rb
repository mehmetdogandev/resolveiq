# Deterministic / cached path for routine triage — 0 token cost.
module RepeatableEngine
  module_function

  # Only a previously applied similar triage is "repeatable".
  # Keyword rules must NOT short-circuit the LLM — they produce the same canned
  # draft_reply for every ticket ("talebinizi aldık..."), which defeats local models.
  def eligible_triage?(ticket)
    return false unless ticket.is_a?(Ticket)

    similar_applied_triage(ticket).present?
  end

  def resolve_triage(ticket)
    if (cached = similar_applied_triage(ticket))
      data = cached.output.deep_dup
      data["reasoning"] = "Önbellek: benzer onaylı triage ##{cached.id} yeniden kullanıldı (0 token)."
      data["confidence"] = [ data["confidence"].to_f, 0.75 ].min
      data["dropped_suggestions"] ||= []
      return Llm::Result.new(
        data: stringify_keys_deep(data),
        model: "repeatable-cache",
        tokens_in: 0,
        tokens_out: 0,
        source: "repeatable",
        request_id: "repeatable-cache-#{cached.id}"
      )
    end

    agent = TriageAgent.new(ticket, nil)
    raw = agent.send(:fallback_output)
    raw[:reasoning] = "Tekrarlanabilir kural motoru: anahtar kelime şablonu (0 token)."
    raw[:confidence] = 0.55
    sanitized = agent.send(:sanitize, raw.deep_stringify_keys)
    Llm::Result.new(
      data: sanitized,
      model: "repeatable-rules",
      tokens_in: 0,
      tokens_out: 0,
      source: "repeatable",
      request_id: "repeatable-rules"
    )
  end

  def similar_applied_triage(ticket)
    query_tokens = SimilarityIndex.tokens(ticket.symptom_text).to_set
    return nil if query_tokens.size < 3

    AgentRun.succeeded.where(agent_type: "triage", subject_type: "Ticket")
            .where.not(applied_at: nil)
            .where("agent_runs.created_at >= ?", 90.days.ago)
            .order(applied_at: :desc).limit(40).find do |run|
      # Only replay KB-grounded runs — never recycle ack-only templates.
      out = run.output.is_a?(Hash) ? run.output : {}
      next if out["grounded"] == false
      next if out["draft_reply"].to_s.strip.blank?
      next unless DraftQualityGate.grounded?(out["draft_reply"], articles: [])

      other = run.subject
      next unless other.is_a?(Ticket)
      next if other.id == ticket.id
      next if ticket.product.present? && other.product.present? && other.product != ticket.product

      other_tokens = SimilarityIndex.tokens(other.symptom_text).to_set
      overlap = (query_tokens & other_tokens).size
      union = (query_tokens | other_tokens).size
      next if union.zero?

      (overlap.to_f / union) >= 0.55
    end
  end

  def fold(text)
    text.to_s.downcase(:turkic).gsub(/[çğıöşü]/, SimilarityIndex::FOLD)
  end

  def stringify_keys_deep(obj)
    case obj
    when Hash then obj.transform_keys(&:to_s).transform_values { |v| stringify_keys_deep(v) }
    when Array then obj.map { |v| stringify_keys_deep(v) }
    else obj
    end
  end
end
