# An uploaded product document (PDF). The bot may only answer from published documents.
class ProductDocument < ApplicationRecord
  DOC_TYPES = { "manual" => "Kullanım kılavuzu", "policy" => "Politika", "catalog" => "Katalog", "other" => "Diğer" }.freeze
  STATUSES = %w[published draft].freeze
  MAX_BYTES = 15.megabytes
  PDF_MAGIC = "%PDF-".b.freeze

  belongs_to :uploaded_by, class_name: "User", optional: true
  has_many :chunks, -> { order(:position) }, class_name: "DocumentChunk", dependent: :delete_all

  validates :title, presence: true, length: { maximum: 200 }
  validates :short_title, presence: true, length: { maximum: 80 }
  validates :filename, presence: true
  validates :doc_type, inclusion: { in: DOC_TYPES.keys }
  validates :status, inclusion: { in: STATUSES }
  validates :product, inclusion: { in: ->(_record) { Catalog::PRODUCTS.keys } }, allow_nil: true
  validates :sha256, presence: true, uniqueness: true
  validates :byte_size, numericality: { greater_than: 0, less_than_or_equal_to: MAX_BYTES }

  scope :published, -> { where(status: "published") }
  # Everything but the file bytes: lists must never load megabytes of PDF.
  scope :light, -> { select(column_names - [ "data" ]) }

  def self.pdf?(bytes)
    bytes.to_s.b.start_with?(PDF_MAGIC)
  end

  def as_api_json
    {
      id: id, title: title, short_title: short_title, product: product, product_name: Catalog::PRODUCTS[product],
      doc_type: doc_type, doc_type_label: DOC_TYPES[doc_type], filename: filename, byte_size: byte_size,
      page_count: page_count, status: status, sha256: sha256, uploaded_by: uploaded_by&.name,
      chunk_count: chunks.size, created_at: created_at
    }
  end
end
