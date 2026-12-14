# Agent A: reads a new ticket and prepares category, priority, routing, relevant
# knowledge articles and a reply draft. Suggested field IDs are validated server-side.
# Successful draft_reply is auto-posted to the customer by TriageAutoSender.
class TriageAgent
  URGENT_WORDS = %w[duman yanik kivilcim alev patla eridi isindi yaniyor yangin elektrik carpti].freeze
  HIGH_WORDS = %w[calismiyor calismaz bozuk acil sarj olmuyor durdu kirildi musteri bekliyor].freeze

  SCHEMA = {
    type: "object",
    additionalProperties: false,
    required: %w[category priority team assignee_id reasoning evidence article_ids confidence draft_reply],
    properties: {
      category: { type: "string", enum: Catalog::CATEGORIES.keys },
      priority: { type: "string", enum: %w[low normal high urgent] },
      team: { type: "string", enum: Catalog::TEAMS.keys },
      assignee_id: { type: %w[integer null] },
      reasoning: { type: "string" },
      evidence: { type: "array", items: { type: "string" } },
      article_ids: { type: "array", items: { type: "integer" } },
      confidence: { type: "number" },
      draft_reply: { type: "string" }
    }
  }.freeze

  SYSTEM = <<~PROMPT.freeze
    ResolveIQ triage ajanı (Northforge Tools destek). Çıktı YALNIZCA JSON.
    Zorunlu alanlar: category, priority, team, assignee_id, reasoning, evidence, article_ids, confidence, draft_reply.
    category SADECE şunlardan biri: #{Catalog::CATEGORIES.keys.join(', ')}.
    priority SADECE: low, normal, high, urgent.
    team SADECE: #{Catalog::TEAMS.keys.join(', ')}.
    assignee_id listedeki bir agent id veya null; article_ids listedeki id'ler veya [].
    Güvenlik (duman/kıvılcım/patlama) → category=safety, priority=urgent.
    reasoning ≤2 cümle; evidence kısa alıntılar; confidence 0–1.
    draft_reply: müşteriye nazik Türkçe yanıt, 2–5 cümle, boş bırakma; garanti/iade sözü yok.
  PROMPT

  def self.call(ticket, user:)
    new(ticket, user).call
  end

  def initialize(ticket, user)
    @ticket = ticket
    @user = user
  end

  def call
    AgentRunner.call(agent_type: "triage", subject: @ticket, user: @user,
                     task: "ticket_triage", system: SYSTEM, prompt: prompt, schema: SCHEMA,
                     fallback: -> { fallback_output }) do |data|
      sanitize(data)
    end
  end

  private

  def agents
    @agents ||= User.agent.order(:id).to_a
  end

  def open_load
    @open_load ||= Ticket.unresolved.where(assignee_id: agents.map(&:id)).group(:assignee_id).count
  end

  def candidate_articles
    @candidate_articles ||= begin
      published = KnowledgeArticle.published.to_a
      query_tokens = SimilarityIndex.tokens(@ticket.symptom_text).to_set
      published.map do |a|
        overlap = SimilarityIndex.tokens("#{a.title} #{a.tags.join(' ')} #{a.excerpt(400)}").to_set & query_tokens
        score = overlap.size + (a.product.present? && a.product == @ticket.product ? 2 : 0)
        [ a, score ]
      end.select { |(_, s)| s.positive? }.sort_by { |(_, s)| -s }.first(5).map(&:first)
    end
  end

  def history_examples
    Ticket.resolved.where(product: @ticket.product).where.not(id: @ticket.id).order(resolved_at: :desc).limit(3)
  end

  def prompt
    {
      ticket: {
        subject: PiiScrubber.call(@ticket.subject, limit: 160),
        description: PiiScrubber.call(@ticket.description, limit: 800),
        channel: @ticket.channel,
        product: @ticket.product_name,
        current_category: @ticket.category,
        current_priority: @ticket.priority
      },
      categories: Catalog::CATEGORIES.keys,
      teams: Catalog::TEAMS.keys,
      agents: agents.map { |a| { id: a.id, team: a.team, open_tickets: open_load[a.id].to_i } },
      knowledge_articles: candidate_articles.map { |a| { id: a.id, title: a.title } },
      resolved_examples: history_examples.map { |t| { subject: PiiScrubber.call(t.subject, limit: 100), category: t.category, priority: t.priority } }
    }.to_json
  end

  # Validate IDs/enums; fill gaps from deterministic fallback so UI/auto-send never get empty shells.
  def sanitize(data)
    data = data.deep_stringify_keys
    fb = fallback_output.deep_stringify_keys
    dropped = []

    category = Catalog::CATEGORIES.key?(data["category"]) ? data["category"] : nil
    if category.nil?
      dropped << "category"
      category = fb["category"]
    end

    priority = Ticket.priorities.key?(data["priority"]) ? data["priority"] : nil
    if priority.nil?
      dropped << "priority"
      priority = fb["priority"]
    end

    team = Catalog::TEAMS.key?(data["team"]) ? data["team"] : nil
    team = fb["team"] if team.nil?

    assignee = agents.find { |a| a.id == data["assignee_id"].to_i } if data["assignee_id"].present?
    if data["assignee_id"].present? && assignee.nil?
      dropped << "assignee_id:#{data['assignee_id']}"
    end
    if assignee.nil?
      assignee = agents.find { |a| a.id == fb["assignee_id"].to_i } if fb["assignee_id"].present?
      assignee ||= agents.select { |a| a.team == team }.min_by { |a| open_load[a.id].to_i }
      assignee ||= agents.min_by { |a| open_load[a.id].to_i }
    end

    valid_articles = KnowledgeArticle.published.where(id: Array(data["article_ids"]).map(&:to_i)).to_a
    invalid_ids = Array(data["article_ids"]).map(&:to_i) - valid_articles.map(&:id)
    dropped.concat(invalid_ids.map { |id| "article_id:#{id}" })
    if valid_articles.empty?
      valid_articles = KnowledgeArticle.published.where(id: Array(fb["article_ids"]).map(&:to_i)).to_a
    end

    reasoning = data["reasoning"].to_s.strip
    reasoning = fb["reasoning"] if reasoning.blank?

    evidence = Array(data["evidence"]).map { |e| e.to_s.truncate(200) }.reject(&:blank?).first(5)
    evidence = Array(fb["evidence"]).map(&:to_s) if evidence.empty?

    confidence = data["confidence"].to_f
    confidence = fb["confidence"].to_f if confidence <= 0

    draft = data["draft_reply"].to_s.strip
    if draft.blank?
      dropped << "draft_reply_empty"
      draft = contextual_draft_reply
    end

    {
      "category" => category,
      "category_name" => Catalog::CATEGORIES[category],
      "priority" => priority,
      "team" => team,
      "team_name" => Catalog::TEAMS[team],
      "assignee_id" => assignee&.id,
      "assignee_name" => assignee&.name,
      "reasoning" => reasoning.truncate(800),
      "evidence" => evidence.first(5),
      "articles" => valid_articles.map { |a| { "id" => a.id, "title" => a.title, "slug" => a.slug } },
      "confidence" => confidence.clamp(0.0, 1.0).round(2),
      "draft_reply" => draft.truncate(2000),
      "dropped_suggestions" => dropped
    }
  end

  def contextual_draft_reply
    name = @ticket.customer.first_name.presence || "Merhaba"
    product = @ticket.product_name.presence || "ürününüz"
    "Merhaba #{name}, #{product} ile ilgili bildiriminizi aldık. Ekibimiz kaydı inceliyor; " \
      "gerekli kontrolleri yapıp en kısa sürede size dönüş yapacağız. Anlayışınız için teşekkür ederiz."
  end

  FALLBACK_CATEGORY_RULES = [
    [ "battery_charging", /sarj|batarya|aku|led/ ],
    [ "warranty", /garanti|iade|degisim|fatura/ ],
    [ "order_shipping", /kargo|siparis|teslim/ ],
    [ "spare_parts", /parca|yedek|komur|disk/ ],
    [ "usage_howto", /nasil|kullan|ayar/ ]
  ].freeze

  def fallback_output
    folded = @ticket.symptom_text.downcase(:turkic).gsub(/[çğıöşü]/, SimilarityIndex::FOLD)
    evidence = []
    urgent_hits = URGENT_WORDS.select { |w| folded.include?(w) }
    high_hits = HIGH_WORDS.select { |w| folded.include?(w) }

    category =
      if urgent_hits.any?
        evidence << "Güvenlik anahtar kelimesi: #{urgent_hits.join(', ')}"
        "safety"
      elsif (rule = FALLBACK_CATEGORY_RULES.find { |_, re| folded.match?(re) })
        evidence << "Kategori anahtar kelimesi: #{folded.scan(rule.last).uniq.join(', ')}"
        rule.first
      else
        evidence << "Anahtar kelime eşleşmedi; mevcut kategori korundu"
        @ticket.category || "product_defect"
      end
    priority =
      if urgent_hits.any? then "urgent"
      elsif high_hits.any?
        evidence << "Öncelik anahtar kelimesi: #{high_hits.join(', ')}"
        "high"
      else "normal"
      end
    team = Catalog::CATEGORY_TEAM[category]
    assignee = agents.select { |a| a.team == team }.min_by { |a| open_load[a.id].to_i } || agents.min_by { |a| open_load[a.id].to_i }
    evidence << "Sorumlu: #{Catalog::TEAMS[team]} içinde en az açık ticket'ı olan uzman" if assignee
    {
      category: category, priority: priority, team: team, assignee_id: assignee&.id,
      reasoning: "Deterministik kural tabanlı fallback: anahtar kelimelere göre sınıflandırıldı (LLM çağrısı yapılmadı).",
      evidence: evidence,
      article_ids: candidate_articles.first(2).map(&:id),
      confidence: 0.4,
      draft_reply: contextual_draft_reply
    }
  end
end
