module Decision
  # Applies an accepted decision to the ticket (priority, unit tag, assignee)
  # through TicketOperations so audit logging and SLA stay consistent.
  class Applier
    def self.call(decision, actor:)
      ticket = decision.ticket
      attrs = {}
      priority = Schema::PRIORITY_TO_TICKET[decision.oncelik]
      attrs[:priority] = priority if priority
      if decision.birim.present?
        attrs[:tags] = (Array(ticket.tags).reject { |t| t.start_with?("birim-") } + [ "birim-#{decision.birim.tr('_', '-')}" ]).uniq
        if ticket.assignee_id.blank? && (agent = agent_for(decision.birim))
          attrs[:assignee_id] = agent.id
        end
      end
      return ticket if attrs.empty?

      TicketOperations.new(ticket, actor: actor).update!(
        attrs, action: "ticket.decision_applied",
        extra: { decision_id: decision.id, provider: decision.provider, model: decision.model, birim: decision.birim }
      )
    end

    def self.agent_for(birim)
      pool = User.agent.where(department: birim).to_a
      if pool.empty?
        team = Department.find_by(code: birim)&.legacy_team
        pool = User.agent.where(team: team).to_a if team
      end
      pool.min_by { |user| user.assigned_tickets.unresolved.count }
    end
  end
end
