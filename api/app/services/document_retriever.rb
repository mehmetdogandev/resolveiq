# Finds the passages of published product documents most relevant to a question.
# Scope: the ticket's product documents + general documents (policies, catalog).
# Score: TF-IDF cosine over folded/stemmed Turkish terms (same approach as
# SimilarityIndex); with GEMINI_EMBEDDINGS=1 it is blended with dense cosine.
class DocumentRetriever
  DEFAULT_LIMIT = 6
  MIN_SCORE = 0.08
  PRODUCT_BONUS = 0.05
  HYBRID_WEIGHT = 0.5

  Hit = Struct.new(:chunk, :score, keyword_init: true)

  def self.for_ticket(ticket, limit: DEFAULT_LIMIT)
    search(ticket.symptom_text, product: ticket.product, limit: limit)
  end

  def self.search(query, product: nil, limit: DEFAULT_LIMIT)
    new(query, product, limit).call
  end

  def initialize(query, product, limit)
    @query = query.to_s
    @product = product.presence
    @limit = limit
  end

  def call
    chunks = candidates
    query_terms = SimilarityIndex.tokens(@query)
    return [] if chunks.empty? || query_terms.empty?

    idf = idf_for(chunks)
    query_vec = weigh(query_terms, idf)
    dense_query = DocumentEmbedder.enabled? && chunks.any?(&:embedding) ? DocumentEmbedder.embed_query(@query) : nil

    hits = chunks.map do |chunk|
      lexical = cosine(query_vec, weigh(chunk.terms, idf))
      score = lexical
      if dense_query && chunk.embedding
        dense = chunk.embedding.each_with_index.sum { |v, i| v * dense_query[i].to_f }
        score = ((1 - HYBRID_WEIGHT) * lexical) + (HYBRID_WEIGHT * [ dense, 0 ].max)
      end
      score += PRODUCT_BONUS if lexical.positive? && @product && chunk.product_document.product == @product
      Hit.new(chunk: chunk, score: score.round(4))
    end
    hits.select { |hit| hit.score >= MIN_SCORE }.sort_by { |hit| -hit.score }.first(@limit)
  end

  private

  def candidates
    docs = ProductDocument.published
    docs = docs.where(product: [ @product, nil ]) if @product
    DocumentChunk.where(product_document_id: docs.select(:id)).includes(:product_document).references(:product_document)
                 .preload(:product_document).to_a
  end

  def idf_for(chunks)
    df = Hash.new(0)
    chunks.each { |chunk| chunk.terms.uniq.each { |term| df[term] += 1 } }
    n = chunks.size.to_f
    df.transform_values { |count| Math.log((n + 1) / (count + 1)) + 1 }
  end

  def weigh(terms, idf)
    vec = terms.tally.to_h { |term, count| [ term, (1 + Math.log(count)) * (idf[term] || 0) ] }
    norm = Math.sqrt(vec.values.sum { |v| v * v })
    norm.zero? ? {} : vec.transform_values { |v| v / norm }
  end

  def cosine(a, b)
    small, large = a.size < b.size ? [ a, b ] : [ b, a ]
    small.sum { |term, weight| weight * (large[term] || 0) }
  end
end
