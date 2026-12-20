# Key/value runtime settings edited from the manager panel. Never holds secrets:
# API keys live only in ENV.
class AppSetting < ApplicationRecord
  validates :key, presence: true, uniqueness: true

  def self.read(key)
    find_by(key: key)&.value&.fetch("v", nil)
  end

  def self.write!(key, value, actor: nil)
    record = find_or_initialize_by(key: key)
    record.update!(value: { "v" => value }, updated_by_id: actor&.id)
    record
  end
end
