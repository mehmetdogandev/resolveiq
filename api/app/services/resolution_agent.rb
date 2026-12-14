# Agent C: prepares a resolution package for an incident (shared customer reply,
# troubleshooting steps, escalation, KB gap proposal, per-ticket actions) or for
# a single ticket. It only drafts; people review, edit and apply.
class ResolutionAgent
  SCHEMA = {
    type: "object",
    additionalProperties: false,
    required: %w[troubleshooting_steps customer_reply internal_escalation kb_gap kb_article ticket_actions article_ids],
    properties: {
      troubleshooting_steps: { type: "array", items: { type: "string" } },
      customer_reply: { type: "string" },
      internal_escalation: {
        type: "object", additionalProperties: false, required: %w[needed team summary],
        properties: { needed: { type: "boolean" }, team: { type: "string" }, summary: { type: "string" } }
      },
      kb_gap: { type: "boolean" },
      kb_article: {
        type: "object", additionalProperties: false, required: %w[title body tags],
        properties: { title: { type: "string" }, body: { type: "string" }, tags: { type: "array", items: { type: "string" } } }
      },
      ticket_actions: {
        type: "array",
        items: {
          type: "object", additionalProperties: false, required: %w[ticket_number action reason],
          properties: {
            ticket_number: { type: "string" },
            action: { type: "string", enum: %w[reply_and_pending reply_and_resolve link_only] },
            reason: { type: "string" }
          }
        }
      },
      article_ids: { type: "array", items: { type: "integer" } }
    }
  }.freeze

  SYSTEM = <<~PROMPT.freeze
    Sen ResolveIQ'nun çözüm ve önleme ajanısın (hayali marka: Northforge Tools).
    Sana olay/ticket, kanıtlar ve knowledge_articles (gövde + adımlar) verilecek.
    Üret:
    - troubleshooting_steps: YALNIZCA makale adımlarından 3-6 güvenli adım (cihazı sökme yok).
    - customer_reply: {{musteri_adi}} yer tutuculu Türkçe yanıt; makaledeki adımları numaralı yaz.
      #{KbDocumentTemplate.prompt_policy}
    - internal_escalation: gerekirse ekip + özet.
    - kb_gap: makaleler yetersizse true + kb_article taslağı (numaralı markdown).
    - ticket_actions: incident için her ticket; tek ticket isteğinde [].
    - article_ids: yalnızca verilen makale ID'leri.
  PROMPT

  def self.for_incident(incident, user:)
    new(user).run_for(incident)
  end

  def self.for_ticket(ticket, user:)
    new(user).run_for(ticket)
  end

  def initialize(user)
    @user = user
  end

  def run_for(subject)
    @subject = subject
    @tickets = subject.is_a?(Incident) ? subject.tickets.includes(:customer).to_a : [ subject ]
    run = AgentRunner.call(agent_type: "resolution", subject: subject, user: @user,
                           task: "resolution_plan", system: SYSTEM, prompt: prompt, schema: SCHEMA,
                           fallback: -> { fallback_output }) do |data|
      sanitize(data)
    end
    if run.succeeded?
      subject.update!(resolution_plan: run.output.merge("agent_run_id" => run.id)) if subject.is_a?(Incident)
      AuditLog.record!(actor: @user, action: "#{subject.class.name.underscore}.resolution_prepared", target: subject,
                       metadata: { agent_run_id: run.id, source: run.source, execution_tier: run.execution_tier })
    end
    run
  end


  private

  def product
    @subject.product
  end

  def kb
    @kb ||= KbRetriever.for_product(product, query_text: @tickets.map(&:symptom_text).join(" "), limit: 4)
  end

  def articles
    kb.articles
  end

  def previous_resolutions
    TicketMessage.joins(:ticket).where(internal: false, author_type: "agent", tickets: { status: "resolved", product: product })
                 .where.not(ticket_id: @tickets.map(&:id)).order(created_at: :desc).limit(3).pluck(:body)
                 .map { |b| PiiScrubber.call(b, limit: 400) }
  end

  def prompt
    context =
      if @subject.is_a?(Incident)
        { incident: { title: @subject.title, summary: @subject.summary, suspected_root_cause: @subject.suspected_root_cause,
                      symptoms: @subject.symptoms, status: @subject.status, uncertainty: @subject.uncertainty } }
      else
        { ticket: { number: @subject.number, category: @subject.category, priority: @subject.priority } }
      end
    context.merge(
      product: Catalog::PRODUCTS[product],
      tickets: @tickets.map { |t| { ticket_number: t.number, status: t.status, text: PiiScrubber.call(t.symptom_text, limit: 450) } },
      knowledge_articles: kb.prompt_payload,
      previous_resolutions: previous_resolutions
    ).to_json
  end

  def sanitize(data)
    numbers = @tickets.map(&:number)
    valid_articles = KnowledgeArticle.published.where(id: Array(data["article_ids"]).map(&:to_i)).to_a
    valid_articles = articles if valid_articles.empty?
    esc = data["internal_escalation"] || {}
    kb_draft = data["kb_article"] || {}
    actions = Array(data["ticket_actions"]).select { |a| numbers.include?(a["ticket_number"]) }
    if @subject.is_a?(Incident)
      covered = actions.map { |a| a["ticket_number"] }
      actions += (numbers - covered).map { |n| { "ticket_number" => n, "action" => "reply_and_pending", "reason" => "Ortak yanıt ile bilgilendirme" } }
    else
      actions = []
    end

    steps = Array(data["troubleshooting_steps"]).map { |s| s.to_s.truncate(300) }.first(8)
    steps = kb.flat_steps(6) if steps.size < 2

    reply = data["customer_reply"].to_s.strip
    gate = DraftQualityGate.evaluate(reply.gsub("{{musteri_adi}}", "Musteri"), articles: valid_articles)
    unless gate.grounded
      reply = grounded_customer_reply(steps)
      gate = DraftQualityGate.evaluate(reply.gsub("{{musteri_adi}}", "Musteri"), articles: valid_articles)
    end
    kb_gap = !!data["kb_gap"] || valid_articles.empty? || !gate.grounded
    reply = "" unless gate.grounded

    {
      "troubleshooting_steps" => steps,
      "customer_reply" => reply.truncate(3000),
      "internal_escalation" => { "needed" => !!esc["needed"], "team" => esc["team"].to_s.truncate(80), "summary" => esc["summary"].to_s.truncate(600) },
      "kb_gap" => kb_gap,
      "kb_article" => { "title" => kb_draft["title"].to_s.truncate(200), "body" => kb_draft["body"].to_s.truncate(6000),
                        "tags" => Array(kb_draft["tags"]).map { |t| t.to_s.truncate(30) }.first(8) },
      "ticket_actions" => actions.map { |a| a.slice("ticket_number", "action", "reason") },
      "articles" => valid_articles.map { |a| { "id" => a.id, "title" => a.title, "slug" => a.slug } },
      "product" => product,
      "grounded" => gate.grounded,
      "quality_flags" => gate.flags
    }
  end

  def grounded_customer_reply(steps)
    return "" if steps.size < 2

    "Merhaba {{musteri_adi}},\n\n" \
      "Bildirdiğiniz belirti için bilgi bankası prosedürümüze göre şu adımları uygulayın:\n" \
      "#{steps.each_with_index.map { |s, i| "#{i + 1}. #{s}" }.join("\n")}\n\n" \
      "Adımlardan sonra durum devam ederse LED/seri numara ve denediğiniz kontrolleri yazın.\n\nNorthforge Destek"
  end

  def fallback_output
    steps = kb.flat_steps(6)
    {
      troubleshooting_steps: steps,
      customer_reply: grounded_customer_reply(steps),
      internal_escalation: { needed: @subject.is_a?(Incident) && steps.empty?, team: "Kalite ekibi", summary: "KB adımı yok veya yetersiz; insan incelemesi." },
      kb_gap: steps.size < 2,
      kb_article: { title: "Taslak: #{@subject.try(:title) || @subject.subject}", body: steps.each_with_index.map { |s, i| "#{i + 1}. #{s}" }.join("\n"), tags: [ "taslak" ] },
      ticket_actions: [],
      article_ids: kb.ids.first(2)
    }
  end
end
