# Loads the synthetic manuals and policies from db/seed_docs/pdf. Idempotent:
# a document whose SHA-256 is already stored is skipped.
class DocumentSeed
  ROOT = Rails.root.join("db", "seed_docs")

  def self.run!(dir: ROOT.join("pdf"))
    meta = Dir[ROOT.join("source", "*.yml")].to_h do |path|
      doc = YAML.load_file(path)
      [ doc["slug"], doc ]
    end
    created = 0
    Dir[File.join(dir, "*.pdf")].sort.each do |path|
      info = meta[File.basename(path, ".pdf")] || {}
      _, fresh = DocumentIngestor.call(
        bytes: File.binread(path), filename: File.basename(path), title: info["title"], short_title: info["short_title"],
        product: info["product"], doc_type: info["doc_type"] || "other"
      )
      created += 1 if fresh
    end
    { documents: ProductDocument.count, chunks: DocumentChunk.count, created: created }
  end

  def self.reset!
    ProductDocument.delete_all
    run!
  end
end
