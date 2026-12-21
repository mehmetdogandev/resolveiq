# A product a manager added on top of the built-in catalog, so documents can be uploaded
# for it and tickets opened on it without a deploy.
class CustomProduct < ApplicationRecord
  belongs_to :created_by, class_name: "User", optional: true

  validates :name, presence: true, length: { maximum: 80 }
  validates :code, presence: true, uniqueness: true, length: { maximum: 40 }, format: { with: /\A[a-z0-9_]+\z/ }
  validate :code_not_builtin

  after_save { Catalog::PRODUCTS.reset! }
  after_destroy { Catalog::PRODUCTS.reset! }

  # "XR-9 Akülü Zımpara" -> "xr9_akulu_zimpara"
  def self.code_for(name, model_code = nil)
    base = [ model_code.presence, name ].compact.first.to_s
    slug = I18n.transliterate(base.tr("ıİğĞüÜşŞöÖçÇ", "iIgGuUsSoOcC")).downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_+|_+\z/, "")
    slug.first(40)
  end

  private

  def code_not_builtin
    errors.add(:code, "yerleşik bir ürünün kodu") if Catalog::BUILTIN_PRODUCTS.key?(code)
  end
end
