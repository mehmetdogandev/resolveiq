# The bot's side of a ticket conversation after its first answer:
#   - a customer message reopens the ticket and the bot looks at it again (it answers if the
#     documents cover it, otherwise the unit gets the ticket and the customer is told so);
#   - a customer who asks for a person, or says the answer did not help, goes straight to a person;
#   - a bot answer the customer does not react to is closed as resolved after a few minutes.
# There is no background worker on the free tier, so the timer is applied lazily: every
# ticket list / detail / dashboard request sweeps the tickets whose time is up.
module BotConversation
  ASKS_FOR_PERSON = /temsilci|yetkili|müşteri hizmet|insanla|gerçek (bir )?(kişi|insan)|canlı destek/i
  # Deliberately narrow: "şarj olmadı" is the customer describing the fault, not rejecting the answer.
  NOT_SOLVED = /işe yaramadı|çözülmedi|memnun değil|düzelmedi|denedim[^.!?]{0,30}olmadı|yine olmadı|hala olmuyor|hâlâ olmuyor|fayda etmedi/i

  # "olmadı" after an answer means the answer failed; after a question it is just the customer describing the fault.
  def self.wants_human?(ticket, body)
    return true if body.to_s.match?(ASKS_FOR_PERSON)

    last_bot = ticket.messages.where(origin: TicketMessage::BOT_ORIGINS).order(:created_at, :id).last
    last_bot&.origin == "ai_auto" && body.to_s.match?(NOT_SOLVED)
  end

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
    wanted_human = wants_human?(ticket, body) # judged against the bot's last message, before this one is stored
    TicketOperations.new(ticket, actor: actor).customer_reply!(body: body, wants_human: wanted_human)
    return unless Decision::AutoRunner.enabled? || Rails.env.test?
    return unless AiSettings.decision_flow == "new" && Decision::DocumentAnswerer.ready?

    user = actor || User.where(role: "manager").order(:id).first
    if wanted_human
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
