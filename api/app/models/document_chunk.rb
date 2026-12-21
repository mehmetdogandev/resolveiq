# A passage of a product document with the page(s) it came from.
class DocumentChunk < ApplicationRecord
  belongs_to :product_document

  validates :content, presence: true
  validates :page_number, numericality: { greater_than: 0 }

  def pages_label
    page_end > page_number ? "s.#{page_number}-#{page_end}" : "s.#{page_number}"
  end

  # How the bot cites this passage: [PC-5 Kılavuzu, s.4]
  def citation
    "[#{product_document.short_title}, #{pages_label}]"
  end

  def as_api_json
    {
      id: id, document_id: product_document_id, document_title: product_document.title,
      short_title: product_document.short_title, product: product_document.product,
      page_number: page_number, page_end: page_end, section_title: section_title,
      citation: citation, content: content
    }
  end
end
