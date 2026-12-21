class User < ApplicationRecord
  AI_PROVIDER_PREFERENCES = %w[gemini paid].freeze

  # "local" is the pre-Gemini name of the free option; old clients may still send it.
  def self.normalize_ai_preference(value)
    value.to_s == "local" ? "gemini" : value.to_s
  end

  has_secure_password

  has_many :sessions, dependent: :delete_all
  has_many :assigned_tickets, class_name: "Ticket", foreign_key: :assignee_id, inverse_of: :assignee, dependent: :nullify

  enum :role, { manager: "manager", agent: "agent" }, validate: true

  normalizes :email, with: ->(email) { email.strip.downcase }

  validates :name, presence: true, length: { maximum: 80 }
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, uniqueness: { case_sensitive: false }
  validates :team, inclusion: { in: Catalog::TEAMS.keys }
  validates :password, length: { minimum: 8 }, allow_nil: true
  validates :ai_provider_preference, inclusion: { in: AI_PROVIDER_PREFERENCES }

  def initials
    name.split.map { |part| part[0] }.first(2).join.upcase
  end

  def summary_json
    { id: id, name: name, role: role, team: team, team_name: Catalog::TEAMS[team], title: title, initials: initials,
      department: department, skills: skills, languages: languages }
  end

  def me_json
    summary_json.merge(
      email: email,
      ai_provider_preference: ai_provider_preference,
      ai_provider_label: ai_provider_preference == "paid" ? "Ücretli API (OpenAI)" : (Llm.local_llm_enabled? ? "Yerel ücretsiz (Ollama)" : "Ücretsiz (Google Gemini)")
    )
  end

  def paid_ai?
    ai_provider_preference == "paid"
  end
end
