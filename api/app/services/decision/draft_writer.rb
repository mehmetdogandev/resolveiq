module Decision
  # The only place a generative model is used in the new flow: after a "bot"
  # decision, write a reply DRAFT grounded in retrieved KB passages. If the
  # draft is not supported by those passages nothing is sent.
  class DraftWriter
    Outcome = Struct.new(:run, :grounded, :reason, keyword_init: true)

    MIN_OVERLAP = 3

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[draft_reply article_ids],
      properties: {
        draft_reply: { type: "string" },
        article_ids: { type: "array", items: { type: "integer" } }
      }
    }.freeze

    SYSTEM = <<~PROMPT.freeze
      Bir el aletleri firmasının destek asistanısın. Çıktı YALNIZCA JSON: draft_reply, article_ids.
      Müşteriye Türkçe, kibar ve kısa bir yanıt TASLAĞI yaz.
      Yalnızca verilen bilgi bankası makalelerindeki bilgileri kullan; makalede olmayan hiçbir bilgi, süre, ücret ya da söz ekleme.
      Uygulanacak adımları numaralı liste olarak ver. Dayandığın makalelerin id'lerini article_ids'e yaz.
      Makaleler soruyu karşılamıyorsa draft_reply'ı boş bırak.
      Garanti onayı, iade onayı, ücret ya da tazminat sözü verme.
    PROMPT

    def self.call(ticket:, user:)
      new(ticket, user).call
    end

    def initialize(ticket, user)
      @ticket = ticket
      @user = user
      @started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def call
      articles = relevant_articles
      return Outcome.new(run: nil, grounded: false, reason: "Bilgi bankasında ilgili adımlı makale bulunamadı") if articles.empty?

      result = generate(articles)
      draft, used, dropped, origin = ground(result.data.deep_stringify_keys, articles)
      origin = "kb_extractive" if result.source == "repeatable"
      grounded = draft.present?
      draft = "#{draft}\n\nKaynak: #{used.map(&:title).join('; ')}" if grounded

      run = AgentRun.create!(
        agent_type: "reply_draft", status: "succeeded", source: result.source, model: result.model,
        subject: @ticket, user: @user, tokens_in: result.tokens_in, tokens_out: result.tokens_out,
        latency_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started) * 1000).round,
        cost_usd: AiPricing.cost(tokens_in: result.tokens_in, tokens_out: result.tokens_out, source: result.source),
        provider_request_id: result.request_id,
        execution_tier: result.source == "repeatable" ? "repeatable" : "light_generative",
        decision_reason: reason_text(result, origin, grounded),
        output: {
          "draft_reply" => draft.to_s.truncate(2400),
          "articles" => used.map { |a| { "id" => a.id, "title" => a.title, "slug" => a.slug } },
          "grounded" => grounded,
          "kb_gap" => !grounded,
          # Who wrote the text that is shown/sent: the model, or KB steps quoted verbatim.
          "draft_origin" => grounded ? origin : "none",
          "dropped_suggestions" => dropped
        }
      )
      Outcome.new(run: run, grounded: grounded, reason: grounded ? nil : "Cevap kaynak pasajlarla desteklenmedi")
    end

    private

    # KbRetriever ranks generously; here an article must really share vocabulary with the request.
    def relevant_articles
      query = SimilarityIndex.tokens(@ticket.symptom_text).to_set
      KbRetriever.for_ticket(@ticket).articles.select do |article|
        next false if article.steps.empty?

        corpus = SimilarityIndex.tokens("#{article.title} #{article.tags.join(' ')} #{article.body}").to_set
        (corpus & query).size >= MIN_OVERLAP
      end
    end

    def generate(articles)
      prompt = {
        talep: PiiScrubber.call(@ticket.symptom_text, limit: 900),
        urun: @ticket.product_name,
        bilgi_bankasi: articles.map { |a| { id: a.id, title: a.title, steps: a.steps.first(8), body: a.body.to_s.truncate(1200) } }
      }.to_json
      Llm.complete_with_chain(
        chain: AiSettings.draft_chain, task: "reply_draft", system: SYSTEM, prompt: prompt, schema: SCHEMA,
        fallback: -> { { draft_reply: extractive(articles.first(2)), article_ids: articles.first(2).map(&:id) } },
        models: { "gemini" => AiSettings.get("gemini_draft_model") }
      )
    rescue Llm::Error, Llm::Unavailable => e
      # No generative provider answered: fall back to a purely extractive draft (KB steps verbatim).
      Rails.logger.warn("[DraftWriter] üretken sağlayıcı yok, KB'den alıntı taslak kullanıldı: #{e.message.truncate(120)}")
      Llm::Result.new(data: { "draft_reply" => extractive(articles.first(2)), "article_ids" => articles.first(2).map(&:id) },
                      model: "kb-extractive", tokens_in: 0, tokens_out: 0, source: "repeatable", request_id: "kb-extractive")
    end

    def reason_text(result, origin, grounded)
      base = "Karar 'bot' çıktıktan sonra KB pasajlarına dayalı taslak."
      return "#{base} Kaynakla desteklenen bir taslak oluşmadı; hiçbir şey gönderilmedi." unless grounded
      return "#{base} Metni yazan: #{result.source} (#{result.model})." if origin == "model"
      return "#{base} Üretken sağlayıcı yanıt vermedi; KB adımları birebir alıntılandı." if result.source == "repeatable"

      "#{base} #{result.source} (#{result.model}) çağrıldı ancak taslağı kaynak kontrolünü geçemedi; gönderilen metin KB adımlarının birebir alıntısıdır."
    end

    # => [draft or "", articles used, dropped notes, origin ("model" | "kb_extractive")]
    def ground(data, articles)
      dropped = []
      ids = Array(data["article_ids"]).map(&:to_i)
      used = articles.select { |a| ids.include?(a.id) }
      dropped.concat((ids - articles.map(&:id)).map { |id| "article_id:#{id}" })
      used = articles.first(2) if used.empty?

      draft = data["draft_reply"].to_s.strip
      origin = "model"
      gate = DraftQualityGate.evaluate(draft, articles: used)
      unless gate.grounded && gate.flags.exclude?("weak_kb_overlap")
        origin = "kb_extractive"
        dropped << "draft_ungrounded:#{gate.grounded ? 'weak_kb_overlap' : gate.reason}"
        draft = extractive(used)
        gate = DraftQualityGate.evaluate(draft, articles: used)
      end
      draft = "" unless gate.grounded && gate.flags.exclude?("weak_kb_overlap")
      [ draft, used, dropped, origin ]
    end

    def extractive(articles)
      TriageAgent.new(@ticket, @user).send(:grounded_draft_from_kb, articles)
    end
  end
end
