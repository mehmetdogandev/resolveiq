# The bot's side of a ticket conversation after its first answer:
#   - a customer message reopens the ticket and the bot looks at it again (it answers if the
#     documents cover it, otherwise the unit gets the ticket and the customer is told so);
#   - a customer who asks for a person, or says the answer did not help, goes straight to a person;
#   - a bot answer the customer does not react to is closed as resolved after a few minutes.
# There is no background worker on the free tier, so the timer is applied lazily: every
# ticket list / detail / dashboard request sweeps the tickets whose time is up.
module BotConversation
  WANTS_HUMAN = /temsilci|yetkili|insan|müşteri hizmet|işe yaramadı|olmadı|çözülmedi|memnun değil/i

  module_function

  def auto_resolve_minutes = Integer(ENV.fetch("AUTO_RESOLVE_MINUTES", 5))

  # When this ticket will close by itself, or nil when no timer is running.
  def auto_resolve_at(ticket)
    return nil unless ticket.pending?

    last = ticket.messages.select { |m| !m.internal }.max_by { |m| [ m.created_at, m.id ] }
    return nil unless last&.origin == "ai_auto"

    last.created_at + auto_resolve_minutes.minutes
  end

  def sweep!
    Ticket.where(status: "pending").includes(:messages).find_each do |ticket|
      due = auto_resolve_at(ticket)
      next unless due && due <= Time.current

      ticket.update!(status: "resolved")
      AuditLog.record!(actor: nil, action: "ticket.auto_resolved", target: ticket,
                       metadata: { minutes: auto_resolve_minutes, reason: "Müşteri bot yanıtından sonra #{auto_resolve_minutes} dakika içinde yazmadı" })
    end
  rescue StandardError => e
    Rails.logger.warn("[bot_conversation] sweep: #{e.class}: #{e.message}")
  end

  # The customer wrote on an existing ticket (reopens it, even when it was resolved).
  def customer_message!(ticket, body:, actor:)
    TicketOperations.new(ticket, actor: actor).customer_reply!(body: body)
    return unless Decision::AutoRunner.enabled? || Rails.env.test?
    return unless AiSettings.decision_flow == "new" && Decision::DocumentAnswerer.ready?

    user = actor || User.where(role: "manager").order(:id).first
    if body.match?(WANTS_HUMAN)
      decision = ticket.decisions.recent.first
      Decision::HandoffNotice.call(ticket: ticket, user: user, code: "customer_followup", unit: decision&.birim)
    else
      Decision::Pipeline.call(ticket: ticket.reload, user: user)
    end
  rescue Llm::Error, Llm::Unavailable, Decision::ProviderError => e
    Rails.logger.warn("[bot_conversation] ticket ##{ticket.id}: #{e.class}: #{e.message}")
  end

  # The customer confirmed the bot's answer solved it.
  def customer_resolved!(ticket, actor:)
    ticket.update!(status: "resolved")
    AuditLog.record!(actor: actor, action: "ticket.customer_confirmed", target: ticket, metadata: { by: "customer" })
  end
end
