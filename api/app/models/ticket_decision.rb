# One routing decision for a ticket: the five closed-option fields, per-field
# confidence, who produced it (provider + model actually used) and whether it
# was handed to a human.
class TicketDecision < ApplicationRecord
  STATUSES = %w[auto pending_review approved corrected shadow].freeze

  belongs_to :ticket
  belongs_to :requested_by, class_name: "User", optional: true
  belongs_to :reviewed_by, class_name: "User", optional: true
  belongs_to :draft_run, class_name: "AgentRun", optional: true

  validates :status, inclusion: { in: STATUSES }

  scope :pending_review, -> { where(status: "pending_review") }
  scope :recent, -> { order(created_at: :desc, id: :desc) }

  def fields
    Decision::Schema::FIELD_NAMES.index_with { |f| self[f] }
  end

  def pending_review?
    status == "pending_review"
  end

  def as_api_json(include_ticket: false)
    json = {
      id: id,
      ticket_id: ticket_id,
      flow: flow,
      status: status,
      fields: fields,
      field_labels: fields.to_h { |f, v| [ f, Decision::Schema.label(f, v) ] },
      confidences: confidences,
      explanation: explanation,
      provider: provider,
      model: model,
      latency_ms: latency_ms,
      tokens_in: tokens_in,
      tokens_out: tokens_out,
      cost_usd: cost_usd.to_f,
      attempts: attempts,
      rule_hits: rule_hits,
      handed_off: handed_off,
      handoff_reasons: handoff_reasons,
      original_fields: original_fields,
      reviewed_by_name: reviewed_by&.name,
      reviewed_at: reviewed_at,
      draft_run: draft_run&.as_api_json,
      answer: answer,
      created_at: created_at
    }
    if include_ticket
      json[:ticket] = { id: ticket.id, number: ticket.number, subject: ticket.subject, channel: ticket.channel,
                        description: ticket.description.to_s.truncate(400), customer_name: ticket.customer.name,
                        priority: ticket.priority, created_at: ticket.created_at }
    end
    json
  end
end
