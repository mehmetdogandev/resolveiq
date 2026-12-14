# Retrieves published knowledge articles for AI prompts (body + steps, not title-only).
class KbRetriever
  DEFAULT_LIMIT = 4
  BODY_TRUNCATE = 1200

  Result = Struct.new(:articles, keyword_init: true) do
    def empty?
      articles.empty?
    end

    def ids
      articles.map(&:id)
    end

    def prompt_payload(body_limit: BODY_TRUNCATE)
      articles.map do |a|
        {
          id: a.id,
          title: a.title,
          product: a.product,
          steps: a.steps.first(8),
          body: a.body.to_s.truncate(body_limit)
        }
      end
    end

    def flat_steps(limit = 6)
      articles.flat_map(&:steps).map(&:strip).reject(&:blank?).uniq.first(limit)
    end
  end

  def self.for_ticket(ticket, limit: DEFAULT_LIMIT)
    new(product: ticket.product, query_text: ticket.symptom_text, limit: limit).call
  end

  def self.for_product(product, query_text:, limit: DEFAULT_LIMIT)
    new(product: product, query_text: query_text, limit: limit).call
  end

  def initialize(product:, query_text:, limit: DEFAULT_LIMIT)
    @product = product
    @query_text = query_text.to_s
    @limit = limit
  end

  def call
    scope = KnowledgeArticle.published
    # Prefer product-specific, then global (nil product) articles.
    scoped =
      if @product.present?
        scope.where(product: [ @product, nil, "" ])
      else
        scope
      end

    query_tokens = SimilarityIndex.tokens(@query_text).to_set
    ranked = scoped.to_a.map do |article|
      corpus = "#{article.title} #{article.tags.join(' ')} #{article.body}"
      overlap = (SimilarityIndex.tokens(corpus).to_set & query_tokens).size
      product_bonus = article.product.present? && article.product == @product ? 3 : 0
      steps_bonus = article.steps.any? ? 1 : 0
      [ article, overlap + product_bonus + steps_bonus ]
    end

    # Keep articles with any signal; if all zero, still return product-matched ones with steps.
    picked =
      ranked.select { |(_, score)| score.positive? }
            .sort_by { |(_, score)| -score }
            .first(@limit)
            .map(&:first)

    if picked.empty? && @product.present?
      picked = scoped.where(product: @product).select { |a| a.steps.any? }.first(@limit)
    end

    Result.new(articles: Array(picked))
  end
end
