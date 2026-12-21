# Product documents (PDF) live in the database: Render's free plan has no persistent disk.
class CreateProductDocuments < ActiveRecord::Migration[8.1]
  def change
    create_table :product_documents do |t|
      t.string :title, null: false
      t.string :short_title, null: false
      t.string :product
      t.string :doc_type, null: false, default: "manual"
      t.string :filename, null: false
      t.string :content_type, null: false, default: "application/pdf"
      t.binary :data, null: false
      t.integer :byte_size, null: false
      t.integer :page_count, null: false, default: 0
      t.string :sha256, null: false
      t.string :status, null: false, default: "published"
      t.references :uploaded_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end
    add_index :product_documents, :sha256, unique: true
    add_index :product_documents, %i[status product]
    add_check_constraint :product_documents, "doc_type IN ('manual','policy','catalog','other')", name: "product_documents_doc_type_check"
    add_check_constraint :product_documents, "status IN ('published','draft')", name: "product_documents_status_check"

    create_table :document_chunks do |t|
      t.references :product_document, null: false, foreign_key: { on_delete: :cascade }
      t.integer :position, null: false
      t.integer :page_number, null: false
      t.integer :page_end, null: false
      t.string :section_title
      t.text :content, null: false
      # Folded + stemmed terms (SimilarityIndex.tokens) for TF-IDF retrieval.
      t.string :terms, array: true, null: false, default: []
      # Optional dense vector (GEMINI_EMBEDDINGS=1), stored as a float array; cosine is computed in Ruby.
      t.jsonb :embedding
      t.string :embedding_model
      t.timestamps
    end
    add_index :document_chunks, %i[product_document_id position], unique: true
  end
end
