require "pdf-reader"
require "digest"

# Stores a PDF in the database and makes it searchable: text is extracted page
# by page, split into ~800-1200 character passages that keep their page numbers.
class DocumentIngestor
  class Invalid < StandardError; end

  TARGET = 900
  MAX = 1200
  OVERLAP = 150
  HEADING = /\A(BÖLÜM\s+\d+|\d{1,2}(\.\d+)*\.)\s+\p{Lu}/
  # A new topic starts here: keep it together with what follows.
  TOPIC_START = /\A(Belirti|Soru)\s*:/

  Line = Struct.new(:text, :page)

  # Idempotent on content: the same bytes (SHA-256) are never stored twice.
  def self.call(bytes:, filename:, title: nil, short_title: nil, product: nil, doc_type: "manual", uploaded_by: nil, status: "published")
    bytes = bytes.to_s.b
    raise Invalid, "Dosya boş" if bytes.empty?
    raise Invalid, "Dosya 15 MB sınırını aşıyor" if bytes.bytesize > ProductDocument::MAX_BYTES
    raise Invalid, "Dosya PDF değil (imza %PDF- ile başlamıyor)" unless ProductDocument.pdf?(bytes)

    sha = Digest::SHA256.hexdigest(bytes)
    existing = ProductDocument.light.find_by(sha256: sha)
    return [ existing, false ] if existing

    pages = extract_pages(bytes)
    raise Invalid, "PDF'ten metin çıkarılamadı (taranmış görüntü olabilir)" if pages.all? { |text| text.strip.empty? }

    title = title.presence || File.basename(filename.to_s, ".*").tr("-_", " ").squish
    document = ProductDocument.transaction do
      doc = ProductDocument.create!(
        title: title, short_title: short_title.presence || title.truncate(60), product: product.presence,
        doc_type: doc_type, filename: File.basename(filename.to_s), content_type: "application/pdf", data: bytes,
        byte_size: bytes.bytesize, page_count: pages.size, sha256: sha, status: status, uploaded_by: uploaded_by
      )
      rows = chunk(pages).each_with_index.map do |attrs, position|
        attrs.merge(product_document_id: doc.id, position: position,
                    terms: SimilarityIndex.tokens("#{attrs[:section_title]} #{attrs[:content]}"),
                    created_at: Time.current, updated_at: Time.current)
      end
      DocumentChunk.insert_all!(rows) if rows.any?
      doc
    end
    DocumentEmbedder.embed_document(document) if DocumentEmbedder.enabled?
    [ document, true ]
  rescue PDF::Reader::MalformedPDFError, PDF::Reader::UnsupportedFeatureError, PDF::Reader::EncryptedPDFError => e
    raise Invalid, "PDF okunamadı: #{e.class.name.demodulize}"
  end

  # => one string per page, in order.
  def self.extract_pages(bytes)
    PDF::Reader.new(StringIO.new(bytes)).pages.map { |page| page.text.to_s }
  end

  # pages: array of page texts. => [{ page_number:, page_end:, section_title:, content: }]
  def self.chunk(pages)
    lines = clean_lines(pages)
    chunks = []
    section = nil
    current = []
    flush = lambda do |overlap|
      text = current.map(&:text).join("\n").strip
      if text.length >= 40
        chunks << { page_number: current.first.page, page_end: current.last.page, section_title: section, content: text }
      end
      current = overlap ? tail(current) : []
    end

    lines.each do |line|
      size = current.sum { |l| l.text.length + 1 }
      if heading?(line)
        flush.call(false) if current.any?
        section = line.text
      elsif line.text.match?(TOPIC_START) && size > 250
        flush.call(false)
      elsif size + line.text.length > MAX || (size >= TARGET && current.last.text.match?(/[.!?]\z/))
        # Size-forced break: prefer the end of a sentence, repeat a little context.
        flush.call(true)
      end
      current << line
    end
    flush.call(false) if current.any?
    chunks
  end

  def self.heading?(line)
    line.text.length <= 60 && line.text.match?(HEADING) && !line.text.match?(/[.;,:]\z/)
  end

  # Last lines of a size-forced chunk, repeated at the start of the next one.
  def self.tail(lines)
    kept = []
    lines.reverse_each do |line|
      break if kept.sum { |l| l.text.length } + line.text.length > OVERLAP

      kept.unshift(line)
    end
    kept
  end

  # Strips layout noise: blank lines, runs of spaces, and running headers/footers
  # (lines that repeat on most pages once digits are ignored).
  def self.clean_lines(pages)
    per_page = pages.map { |text| text.lines.map { |l| l.gsub(/[ \t]+/, " ").strip }.reject(&:empty?) }
    shape = ->(text) { text.gsub(/\d+/, "#") }
    counts = per_page.flat_map { |lines| lines.map(&shape).uniq }.tally
    repeated = counts.select { |_, n| pages.size >= 4 && n >= (pages.size * 0.6) }.keys.to_set
    per_page.each_with_index.flat_map do |lines, index|
      # A short first page is a cover: title and legal notice, nothing to answer from.
      next [] if index.zero? && pages.size > 2 && lines.sum(&:length) < 600

      lines.reject { |text| repeated.include?(shape.call(text)) }.map { |text| Line.new(text, index + 1) }
    end
  end
end
