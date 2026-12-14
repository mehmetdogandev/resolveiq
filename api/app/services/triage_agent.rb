# Agent A: triage + KB-grounded customer reply. Suggested IDs validated server-side.
# Auto-send only when DraftQualityGate marks the draft grounded.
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
    ResolveIQ triage ajanı (Northforge Tools). Çıktı YALNIZCA JSON.
    Zorunlu: category, priority, team, assignee_id, reasoning, evidence, article_ids, confidence, draft_reply.
    category SADECE: #{Catalog::CATEGORIES.keys.join(', ')}.
    priority SADECE: low, normal, high, urgent.
    team SADECE: #{Catalog::TEAMS.keys.join(', ')}.
    assignee_id listedeki agent id veya null; article_ids verilen makale id'leri.
    Güvenlik (duman/kıvılcım/patlama) → category=safety, priority=urgent.
    #{KbDocumentTemplate.prompt_policy}
    reasoning'de dayandığın article id'lerini belirt. evidence kısa alıntılar.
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

  def kb
    @kb ||= KbRetriever.for_ticket(@ticket)
  end

  def agents
    @agents ||= User.agent.order(:id).to_a
  end

  def open_load
    @open_load ||= Ticket.unresolved.where(assignee_id: agents.map(&:id)).group(:assignee_id).count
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
      knowledge_articles: kb.prompt_payload,
      resolved_examples: history_examples.map { |t| { subject: PiiScrubber.call(t.subject, limit: 100), category: t.category, priority: t.priority } }
    }.to_json
  end

  def sanitize(data)
    data = data.deep_stringify_keys
    fb = classification_fallback.deep_stringify_keys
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
    dropped << "assignee_id:#{data['assignee_id']}" if data["assignee_id"].present? && assignee.nil?
    if assignee.nil?
      assignee = agents.find { |a| a.id == fb["assignee_id"].to_i } if fb["assignee_id"].present?
      assignee ||= agents.select { |a| a.team == team }.min_by { |a| open_load[a.id].to_i }
      assignee ||= agents.min_by { |a| open_load[a.id].to_i }
    end

    requested_ids = Array(data["article_ids"]).map(&:to_i)
    valid_articles = KnowledgeArticle.published.where(id: requested_ids).to_a
    dropped.concat((requested_ids - valid_articles.map(&:id)).map { |id| "article_id:#{id}" })
    valid_articles = kb.articles if valid_articles.empty?

    reasoning = data["reasoning"].to_s.strip
    reasoning = fb["reasoning"] if reasoning.blank?

    evidence = Array(data["evidence"]).map { |e| e.to_s.truncate(200) }.reject(&:blank?).first(5)
    evidence = Array(fb["evidence"]).map(&:to_s) if evidence.empty?

    confidence = data["confidence"].to_f
    confidence = fb["confidence"].to_f if confidence <= 0

    draft = data["draft_reply"].to_s.strip
    gate = DraftQualityGate.evaluate(draft, articles: valid_articles)
    unless gate.grounded
      dropped << "draft_ungrounded:#{gate.reason}"
      draft = grounded_draft_from_kb(valid_articles)
      gate = DraftQualityGate.evaluate(draft, articles: valid_articles)
    end

    kb_gap = valid_articles.empty? || valid_articles.none? { |a| a.steps.any? }
    unless gate.grounded
      dropped << "draft_not_grounded"
      draft = ""
      confidence = [ confidence, 0.25 ].min
      reasoning = "#{reasoning} Bilgi bankasında uygulanabilir adımlı prosedür bulunamadı veya model generic yanıt üretti.".squish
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
      "dropped_suggestions" => dropped,
      "grounded" => gate.grounded,
      "kb_gap" => kb_gap,
      "quality_flags" => gate.flags
    }
  end

  def grounded_draft_from_kb(articles)
    steps = Array(articles).flat_map(&:steps).map(&:strip).reject(&:blank?).uniq.first(5)
    return "" if steps.size < 2

    name = @ticket.customer.first_name.presence || "Merhaba"
    product = @ticket.product_name.presence || "ürününüz"
    intro = "Merhaba #{name}, #{product} için bildiriminize göre şu kontrolleri sırayla uygulamanızı öneririz:"
    body = steps.each_with_index.map { |s, i| "#{i + 1}. #{s}" }.join("\n")
    "#{intro}\n#{body}\nBu adımlardan sonra sorun sürerse yanıtınıza LED/seri no ve yaptığınız kontrolleri ekleyin."
  end

  FALLBACK_CATEGORY_RULES = [
    [ "battery_charging", /sarj|batarya|aku|led/ ],
    [ "warranty", /garanti|iade|degisim|fatura/ ],
    [ "order_shipping", /kargo|siparis|teslim/ ],
    [ "spare_parts", /parca|yedek|komur|disk/ ],
    [ "usage_howto", /nasil|kullan|ayar/ ],
    [ "product_defect", /kilit|govde|canta|patla|kirik|bozuk/ ]
  ].freeze

  def classification_fallback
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
      reasoning: "Deterministik sınıflandırma (LLM alanları eksik/geçersizdi).",
      evidence: evidence,
      article_ids: kb.ids.first(2),
      confidence: 0.4,
      draft_reply: grounded_draft_from_kb(kb.articles)
    }
  end

  def fallback_output
    classification_fallback.merge(draft_reply: grounded_draft_from_kb(kb.articles))
  end
end
