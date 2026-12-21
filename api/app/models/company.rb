# A customer organisation (dealer, workshop, contractor). Groups customers for
# context only; it is not a tenant boundary.
class Company < ApplicationRecord
  has_many :customers, dependent: :nullify

  validates :code, presence: true, uniqueness: true
  validates :name, presence: true

  def summary_json
    { id: id, code: code, name: name, sector: sector, city: city, tier: tier, customers: customers.size }
  end
end
