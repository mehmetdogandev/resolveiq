module Decision
  # Runs the decision + document-answer line without anyone pressing a button:
  # right after a ticket is created, and in batches over open tickets that were
  # never decided. A failure here never blocks creating the ticket.
  module AutoRunner
    module_function

    def enabled?
      ENV.fetch("AUTO_DECIDE_ON_CREATE", Rails.env.test? ? "0" : "1") == "1" && AiSettings.decision_flow == "new"
    end

    # actor nil (public help form) -> the bot acts under the first manager account.
    def call(ticket, actor: nil)
      return nil unless enabled?

      user = actor || User.where(role: "manager").order(:id).first
      return nil unless user

      Pipeline.call(ticket: ticket, user: user)
    rescue StandardError => e
      Rails.logger.warn("[auto_runner] ticket ##{ticket.id}: #{e.class}: #{e.message}")
      nil
    end

    # Open tickets the decision layer has not looked at yet, oldest first.
    def pending
      Ticket.where(status: %w[open in_progress])
            .where.not(id: TicketDecision.where.not(status: "shadow").select(:ticket_id))
            .order(:created_at, :id)
    end

    def run_pending(actor:, limit: 5)
      results = pending.limit(limit).map do |ticket|
        outcome = Pipeline.call(ticket: ticket, user: actor)
        { ticket_id: ticket.id, number: ticket.number, subject: ticket.subject, auto_sent: outcome.auto_sent,
          reason: outcome.decision.answer["reason"] || outcome.decision.handoff_reasons.last }
      rescue StandardError => e
        { ticket_id: ticket.id, number: ticket.number, subject: ticket.subject, auto_sent: false, reason: "Hata: #{e.message.truncate(120)}" }
      end
      { processed: results.size, answered: results.count { |r| r[:auto_sent] }, remaining: pending.count, results: results }
    end
  end
end
