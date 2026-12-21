# Trained weights of the classic classifier. Stored in the database because the
# production host has no persistent disk.
class DecisionModel < ApplicationRecord
  scope :active, -> { where(active: true) }

  def self.current(feature_type = "tfidf")
    active.where(feature_type: feature_type).order(created_at: :desc).first
  end

  def summary_json
    { id: id, name: name, feature_type: feature_type, trained_on: trained_on, metrics: metrics, trained_at: created_at }
  end
end
