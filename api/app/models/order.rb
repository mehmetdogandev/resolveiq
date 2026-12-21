# A customer's purchase (synthetic). The bot reads these through Decision::CustomerRecords
# so it does not have to ask the customer for an order number or a date.
class Order < ApplicationRecord
  STATUSES = { "preparing" => "Hazırlanıyor", "shipped" => "Kargoda", "delivered" => "Teslim edildi",
               "returned" => "İade edildi", "cancelled" => "İptal edildi" }.freeze
  DEFAULT_WARRANTY_MONTHS = 24

  belongs_to :customer

  validates :number, presence: true, uniqueness: true
  validates :status, inclusion: { in: STATUSES.keys }
  validates :quantity, numericality: { greater_than: 0 }

  scope :recent, -> { order(ordered_at: :desc, id: :desc) }

  def product_name = Catalog::PRODUCTS[product]
  def status_label = STATUSES[status]
  def days_since_delivery = delivered_at && ((Time.current - delivered_at) / 1.day).floor

  # Warranty runs from delivery; the length comes from the product's spec sheet.
  def warranty_until
    return nil unless delivered_at

    delivered_at + (Catalog::PRODUCT_SPECS.dig(product, :warranty_months) || DEFAULT_WARRANTY_MONTHS).months
  end

  def in_warranty = warranty_until && warranty_until >= Time.current

  def as_api_json
    {
      id: id, number: number, product: product, product_name: product_name, quantity: quantity, total: total.to_f,
      status: status, status_label: status_label, ordered_at: ordered_at, shipped_at: shipped_at, delivered_at: delivered_at,
      carrier: carrier, tracking_number: tracking_number, invoice_number: invoice_number,
      days_since_delivery: days_since_delivery, warranty_until: warranty_until, in_warranty: in_warranty
    }
  end
end
