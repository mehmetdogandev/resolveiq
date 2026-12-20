class AgentRun < ApplicationRecord
  AGENT_TYPES = %w[triage pattern_scan resolution reply_draft].freeze
  SOURCES = %w[openai ollama gemini classifier repeatable fallback fake none].freeze
  STATUSES = %w[succeeded failed blocked_injection needs_human].freeze
  TIERS = %w[repeatable light_generative deep_generative needs_human blocked_injection].freeze

  belongs_to :subject, polymorphic: true, optional: true
  belongs_to :user, optional: true
  belongs_to :applied_by, class_name: "User", optional: true

  validates :agent_type, inclusion: { in: AGENT_TYPES }
  validates :status, inclusion: { in: STATUSES }
  validates :source, inclusion: { in: SOURCES }

  scope :succeeded, -> { where(status: "succeeded") }
  scope :blocked, -> { where(status: "blocked_injection") }
  scope :needs_human, -> { where(status: "needs_human") }
  scope :recent, -> { order(created_at: :desc) }

  def succeeded?
    status == "succeeded"
  end

  def blocked_injection?
    status == "blocked_injection"
  end

  def needs_human?
    status == "needs_human"
  end

  def as_api_json
    {
      id: id,
      agent_type: agent_type,
      status: status,
      source: source,
      model: model,
      tokens_in: tokens_in,
      tokens_out: tokens_out,
      latency_ms: latency_ms,
      cost_usd: cost_usd.to_f,
      cost_is_estimate: true,
      output: output,
      error_summary: error_summary,
      provider_request_id: provider_request_id,
      subject_type: subject_type,
      subject_id: subject_id,
      user_name: user&.name,
      applied_at: applied_at,
      created_at: created_at,
      execution_tier: execution_tier,
      decision_reason: decision_reason,
      can_execute: can_execute,
      needs_human_reasons: needs_human_reasons,
      guard_status: guard_status,
      guard_matches: guard_matches
    }
  end
end
