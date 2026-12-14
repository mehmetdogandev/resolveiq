# After a successful triage, posts draft_reply as a public customer message
# only when DraftQualityGate says the draft is KB-grounded (not ack-only).
class TriageAutoSender
  Result = Struct.new(:sent, :message, :skipped_reason, keyword_init: true)

  def self.call(ticket:, run:, actor:)
    new(ticket: ticket, run: run, actor: actor).call
  end

  def initialize(ticket:, run:, actor:)
    @ticket = ticket
    @run = run
    @actor = actor
  end

  def call
    return skip("run_not_succeeded") unless @run.status == "succeeded"

    out = @run.output.is_a?(Hash) ? @run.output : {}
    draft = out["draft_reply"].to_s.strip
    return skip("empty_draft") if draft.blank?
    return skip("not_grounded") if out["grounded"] == false
    return skip("already_sent_for_run") if already_sent_for_run?
    return skip("identical_draft_recent") if identical_draft_recent?(draft)

    articles = KnowledgeArticle.published.where(id: Array(out["articles"]).map { |a| a["id"] })
    gate = DraftQualityGate.evaluate(draft, articles: articles)
    return skip("quality_gate:#{gate.reason}") unless gate.grounded

    message = TicketOperations.new(@ticket, actor: @actor).reply!(
      body: draft,
      internal: false,
      origin: "ai_draft"
    )

    AuditLog.record!(
      actor: @actor,
      action: "ticket.triage_auto_replied",
      target: @ticket,
      metadata: {
        agent_run_id: @run.id,
        message_id: message.id,
        source: @run.source,
        auto_sent: true,
        grounded: true
      }
    )

    Result.new(sent: true, message: message, skipped_reason: nil)
  end

  private

  def skip(reason)
    Result.new(sent: false, message: nil, skipped_reason: reason)
  end

  def already_sent_for_run?
    AuditLog.where(
      action: "ticket.triage_auto_replied",
      target_type: "Ticket",
      target_id: @ticket.id
    ).where("metadata->>'agent_run_id' = ?", @run.id.to_s).exists?
  end

  def identical_draft_recent?(draft)
    @ticket.messages.where(origin: "ai_draft", internal: false, body: draft)
           .where("created_at >= ?", 1.hour.ago)
           .exists?
  end
end
