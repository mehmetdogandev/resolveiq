# A routing unit ("birim"). Codes mirror Decision::Schema::FIELDS["birim"].
class Department < ApplicationRecord
  validates :code, presence: true, uniqueness: true
  validates :name, presence: true

  scope :ordered, -> { order(:position, :id) }

  def as_api_json
    { code: code, name: name, description: description, sla_minutes: sla_minutes, legacy_team: legacy_team }
  end
end
