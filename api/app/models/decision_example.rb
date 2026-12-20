# One labeled request. Seed rows carry a fixed split; rows added from human
# review (correction/approval) always go to the training split so the test set
# never changes.
class DecisionExample < ApplicationRecord
  SPLITS = %w[train validation test].freeze
  SOURCES = %w[seed correction approval].freeze

  validates :text, presence: true
  validates :split, inclusion: { in: SPLITS }
  validates :source, inclusion: { in: SOURCES }
  validate :labels_in_schema

  scope :train, -> { where(split: "train") }
  scope :validation, -> { where(split: "validation") }
  scope :test_set, -> { where(split: "test") }

  def labels
    Decision::Schema::FIELD_NAMES.index_with { |f| self[f] }
  end

  private

  def labels_in_schema
    Decision::Schema::FIELDS.each do |field, values|
      errors.add(field, "geçersiz") unless values.include?(self[field])
    end
  end
end
