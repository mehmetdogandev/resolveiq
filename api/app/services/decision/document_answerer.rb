module Decision
  # Document-grounded answer line. Runs only after the decision layer found no risk:
  #   1. retrieve the 4-6 most relevant passages (product manuals + general policies)
  #   2. closed-option coverage question (decision chain): tam | kismen | hayir | other
  #   3. "tam" and confident -> the generation chain writes numbered steps, each tied to a passage
  #   4. closed-option verification (decision chain) + DraftQualityGate
  #   5. all checks pass -> the reply is sent to the customer with its sources
  # Anything else: nothing is sent; the ticket goes to a human with a plain reason
  # (and, when passages were found, a draft suggestion for the specialist).
  class DocumentAnswerer
    Outcome = Struct.new(:sent, :message, :run, :answer, :reason, keyword_init: true)

    COVERAGE_SCHEMA = {
      type: "object", additionalProperties: false, required: %w[kapsam guven parca_idleri eksik],
      properties: {
        kapsam: { type: "string", enum: %w[tam kismen hayir other] },
        guven: { type: "number" },
        parca_idleri: { type: "array", items: { type: "integer" } },
        eksik: { type: "string" }
      }
    }.freeze

    COVERAGE_SYSTEM = <<~PROMPT.freeze
      Bir el aletleri firmasının destek sisteminde karar bileşenisin. Metin üretme; yalnızca şemayı doldur.
      Soru: Verilen belge parçaları müşterinin sorusunu TAM olarak cevaplıyor mu?
      kapsam:
      - tam: müşterinin sorduğu her şeyin cevabı parçalarda açıkça yazıyor
      - kismen: sorunun yalnızca bir kısmı parçalarda var ya da cevap dolaylı / tahmin gerektiriyor
      - hayir: parçalar bu soruyu cevaplamıyor (konu belgelerde yok)
      - other: soru anlaşılmıyor ya da bir soru/talep değil
      Parçalarda yazmayan bir bilgiyi kendi bilginle tamamlama; emin değilsen "kismen" ya da "hayir" seç.
      Fiyat, stok, teslim tarihi, başka marka uyumluluğu, toplu alım indirimi, yurt dışı gönderim gibi konular
      parçalarda açıkça yazmıyorsa cevap "hayir"dır.
      "musteri_kayitlari" sistemin bu müşteri için bulduğu doğrulanmış sipariş kayıtlarıdır (tarih, sipariş no, kargo,
      teslimden geçen gün, garanti bitişi). Parçalarla BİRLİKTE cevabın dayanağıdır: örn. iade süresi parçada, teslim tarihi
      kayıtta ise soru "tam" karşılanır. Müşteriye bir onay / istisna vermek gerekiyorsa bu bir karar değildir, "kismen" seç.
      guven: 0 ile 1 arasında kararından ne kadar emin olduğun.
      parca_idleri: cevabı içeren parçaların id'leri (en fazla 4). eksik: belgede olmayan şeyi 12 kelimeyi geçmeden yaz, yoksa boş bırak.
    PROMPT

    ANSWER_SCHEMA = {
      type: "object", additionalProperties: false, required: %w[giris adimlar],
      properties: {
        giris: { type: "string" },
        adimlar: {
          type: "array",
          items: {
            type: "object", additionalProperties: false, required: %w[metin parca_id],
            properties: { metin: { type: "string" }, parca_id: { type: "integer" } }
          }
        }
      }
    }.freeze

    ANSWER_SYSTEM = <<~PROMPT.freeze
      Bir el aletleri firmasının destek asistanısın. Müşteriye Türkçe, kibar ve kısa bir yanıt yaz.
      YALNIZCA verilen belge parçalarındaki bilgileri kullan. Parçalarda olmayan hiçbir bilgi, söz, tarih,
      süre, fiyat ya da garanti / iade / değişim taahhüdü ekleme.
      giris: sorunu bir cümleyle karşılayan giriş (selamlama yazma, isim kullanma).
      adimlar: müşterinin sırayla uygulayacağı adımlar. Her adımın metni tek bir parçaya dayansın ve
      parca_id o parçanın id'si olsun. Kaynak adı ya da sayfa numarası yazma; sistem ekler.
      "musteri_kayitlari" varsa oradaki bilgileri (sipariş no, tarih, teslimden geçen gün, kargo takip no, garanti bitişi)
      aynen kullanabilirsin; kayıtta olmayan bir tarih ya da numara yazma, gün hesabı yapma (hazır verilmiş).
      İade / değişim / onarım için ONAY verme ya da reddetme; yalnızca belgede yazan koşulu ve kayıttaki durumu söyle.
      En az 1, en fazla 7 adım. Parçalar soruyu karşılamıyorsa adimlar'ı boş bırak.
    PROMPT

    VERIFY_SCHEMA = {
      type: "object", additionalProperties: false, required: %w[destek guven desteklenmeyen],
      properties: {
        destek: { type: "string", enum: %w[evet hayir other] },
        guven: { type: "number" },
        desteklenmeyen: { type: "array", items: { type: "string" } }
      }
    }.freeze

    VERIFY_SYSTEM = <<~PROMPT.freeze
      Bir destek yanıtını denetleyen karar bileşenisin. Metin üretme; yalnızca şemayı doldur.
      Soru: Yanıt taslağındaki HER iddia (adım, süre, sayı, koşul, söz) verilen belge parçalarıyla ya da
      "musteri_kayitlari"ndaki sipariş bilgileriyle destekleniyor mu? Kayıttaki tarih / numara / gün sayısı desteklenmiş sayılır.
      destek: evet = hepsi parçalarda ya da kayıtlarda yazıyor; hayir = en az bir iddia parçalarda yok ya da parçayla çelişiyor; other = değerlendirilemiyor.
      desteklenmeyen: parçalarda karşılığı olmayan iddiaları kısa alıntılarla listele (yoksa boş).
      guven: 0 ile 1 arasında.
    PROMPT

    FOOTER = "Bu yanıt, ResolveIQ AI asistanı tarafından ürün belgelerine dayanarak hazırlanmıştır.".freeze
    HUMAN_OPTION = "Bir temsilciyle görüşmek isterseniz bu mesajı \"temsilci\" yazarak yanıtlamanız yeterli; talebiniz hemen bir uzmana aktarılır.".freeze

    # min_confidence: only the evaluation overrides it (to measure other thresholds in one run).
    # deliver: false writes the same verified reply but hands it back as a draft for the
    # specialist's reply box instead of sending it.
    def self.call(ticket:, user:, min_confidence: nil, deliver: true)
      new(ticket, user, min_confidence: min_confidence, deliver: deliver).call
    end

    # true when the bot may try at all (switch on, documents loaded).
    def self.ready?
      AiSettings.auto_reply_enabled? && ProductDocument.published.exists?
    end

    def initialize(ticket, user, min_confidence: nil, deliver: true)
      @deliver = deliver
      @ticket = ticket
      @user = user
      @min_confidence = min_confidence || AiSettings.auto_reply_min_confidence
      @started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @calls = []
      @checks = []
    end

    def call
      return handoff("limit", "Bu talepte otomatik yanıt sınırına ulaşıldı (#{AiSettings.auto_reply_max_per_ticket})") if limit_reached?

      adopt_product_from_conversation
      @records = CustomerRecords.call(@ticket)
      check("records", @records.found?, "#{CustomerRecords::TOOL}(#{@records.query}) → #{@records.matched.size} kayıt#{" · #{@records.note}" if @records.note}")
      hits = DocumentRetriever.search(retrieval_query, product: @ticket.product, limit: 6)
      @hits = hits
      check("retrieval", hits.any?, "#{hits.size} parça")
      return ask_or_handoff("not_in_docs", "Belgelerde bulunamadı: soruyla ilgili bir belge parçası yok") if hits.empty?

      coverage = decide("doc_coverage", COVERAGE_SYSTEM, COVERAGE_SCHEMA,
                        { soru: question, urun: @ticket.product_name, parcalar: passages(hits), musteri_kayitlari: record_facts },
                        fallback: -> { { kapsam: "hayir", guven: 0.0, parca_idleri: [], eksik: "" } })
      @coverage = { "kapsam" => coverage["kapsam"].to_s, "guven" => coverage["guven"].to_f.clamp(0, 1).round(3),
                    "parca_idleri" => Array(coverage["parca_idleri"]).map(&:to_i) & hits.map { |h| h.chunk.id },
                    "eksik" => coverage["eksik"].to_s.truncate(160) }
      minimum = @min_confidence
      # Partly covered and confident about that part: the bot answers what the documents say,
      # tells the customer which part is missing, and that part still goes to a person.
      partial_ok = @coverage["kapsam"] == "kismen" && @coverage["guven"] >= minimum && @coverage["parca_idleri"].any?
      check("coverage", @coverage["kapsam"] == "tam" || partial_ok, "kapsam=#{@coverage['kapsam']} güven=#{@coverage['guven']}")

      case @coverage["kapsam"]
      when "tam" then nil
      when "kismen"
        # A partial answer is the last resort: first ask, if a detail could make it a full one.
        if partial_ok && Understanding.may_ask?(@ticket) && @deliver
          asked = ask_or_handoff("partial", "Belgelerde kısmen var: #{@coverage['eksik']}", ask_only: true)
          return asked if asked
        end
        unless partial_ok
          return ask_or_handoff("partial", "Belgelerde kısmen var: #{@coverage['eksik'].presence || 'sorunun bir kısmı belgelerde yok'}", suggest: true)
        end
        @partial = @coverage["eksik"].presence || "sorunuzun bir kısmı"
      when "hayir" then return ask_or_handoff("not_in_docs", "Belgelerde bulunamadı: #{@coverage['eksik'].presence || question.truncate(90)}")
      else return ask_or_handoff("unclear", "Soru belgelerle eşleştirilemedi (karar: other)")
      end
      check("confidence", @coverage["guven"] >= minimum, "#{@coverage['guven']} / eşik #{minimum}")
      if @coverage["guven"] < minimum
        return ask_or_handoff("low_confidence", "Bot emin değil: belge kapsamı güveni %#{(@coverage['guven'] * 100).round} < %#{(minimum * 100).round}", suggest: true)
      end

      used = hits.select { |hit| @coverage["parca_idleri"].include?(hit.chunk.id) }
      used = hits.first(3) if used.empty?
      # No product on the ticket and the passages come from different products' manuals:
      # answering now would mix them up, so the bot asks which product it is.
      if @ticket.product.blank? && @deliver && Understanding.may_ask?(@ticket) &&
         used.map { |hit| hit.chunk.product_document.product }.compact.uniq.size > 1
        asked = ask_or_handoff("unclear_product", "Ürün belirsiz: parçalar farklı ürünlerin kılavuzlarından geliyor", ask_only: true,
                               default_questions: [ "Hangi ürünü kullanıyorsunuz (ürünün üzerindeki model adı, ör. VC-20, PC-5, QC-2)?" ])
        return asked if asked
      end
      draft = write_draft(used)
      check("draft", draft[:steps].any?, "#{draft[:steps].size} adım")
      return handoff("no_draft", "Belgelerde bulunamadı: parçalardan adım adım bir yanıt çıkarılamadı") if draft[:steps].empty?

      @draft = draft
      gate = DraftQualityGate.evaluate(draft[:body])
      check("quality_gate", gate.grounded, gate.reason)
      return handoff("verification_failed", "Doğrulama başarısız: taslak kalite kontrolünü geçemedi (#{gate.reason})") unless gate.grounded

      verify = decide("doc_verify", VERIFY_SYSTEM, VERIFY_SCHEMA,
                      { taslak: draft[:plain], parcalar: passages(used), musteri_kayitlari: record_facts },
                      fallback: -> { { destek: "hayir", guven: 0.0, desteklenmeyen: [ "doğrulama yapılamadı" ] } })
      @verification = { "destek" => verify["destek"].to_s, "guven" => verify["guven"].to_f.clamp(0, 1).round(3),
                        "desteklenmeyen" => Array(verify["desteklenmeyen"]).map { |c| c.to_s.truncate(140) }.first(5) }
      supported = @verification["destek"] == "evet" && @verification["desteklenmeyen"].empty?
      check("verification", supported, "destek=#{@verification['destek']}")
      unless supported
        claims = @verification["desteklenmeyen"].first(2).join("; ").presence || "karar: #{@verification['destek']}"
        return handoff("verification_failed", "Doğrulama başarısız: belgelerle desteklenmeyen iddia (#{claims})")
      end

      send_reply(draft, used)
    rescue Llm::Error, Llm::Unavailable, ProviderError => e
      check("provider", false, e.message.truncate(120))
      handoff("provider_error", "Karar modeli yanıt vermedi: #{e.message.truncate(140)}")
    end

    private

    # The bot could not answer yet. First it makes sure it understood: if a detail from the
    # customer would make the ticket solvable it asks for it (tailored to this ticket) and
    # waits; otherwise the ticket goes to a person, with the bot's summary of the case.
    # ask_only: return nil instead of handing off when there is nothing to ask (the caller goes on).
    # default_questions: asked when the model sees nothing missing but the caller knows something is.
    def ask_or_handoff(code, reason, suggest: false, ask_only: false, default_questions: [])
      return (ask_only ? nil : handoff(code, reason, suggest: suggest)) unless @deliver

      understanding = Understanding.call(@ticket, missing: @coverage&.dig("eksik"), records: record_facts)
      @calls << understanding.call if understanding.call
      @understood = understanding.understood
      if !understanding.needs_info && default_questions.any? && Understanding.may_ask?(@ticket)
        understanding.questions = default_questions
        understanding.needs_info = true
      end
      check("understanding", understanding.understood.present?, understanding.needs_info ? "#{understanding.questions.size} soru soruldu" : "ek bilgi gerekmiyor")
      return (ask_only ? nil : handoff(code, reason, suggest: suggest)) unless understanding.needs_info

      numbered = understanding.questions.each_with_index.map { |q, i| "#{i + 1}. #{q}" }.join("\n")
      body = [
        "Merhaba #{@ticket.customer.name.to_s.split.first},",
        records_block,
        [ understanding.understood.presence, "Size doğru çözümü verebilmem için şunları öğrenmem gerekiyor:" ].compact.join(" "),
        numbered,
        "Yanıtınızı bu mesaja yazmanız yeterli; bilgileri alır almaz devam edeceğim.",
        "— ResolveIQ AI asistanı"
      ].compact.join("\n\n")
      message = TicketOperations.new(@ticket, actor: @user).reply!(body: body, internal: false, origin: "ai_question", status: "pending")
      answer = payload("asked", "clarify", nil, Array(@hits).first(3).map(&:chunk))
               .merge("questions" => understanding.questions, "understood" => understanding.understood, "blocked_by" => code, "message_id" => message.id)
      run = record_run("succeeded", answer, body, "Bot çözüm üretmeden önce müşteriden eksik bilgiyi istedi (#{code}).")
      AuditLog.record!(actor: @user, action: "ticket.bot_asked", target: @ticket,
                       metadata: { agent_run_id: run.id, message_id: message.id, questions: understanding.questions, blocked_by: code })
      Outcome.new(sent: false, message: message, run: run, answer: answer, reason: nil)
    end

    # The customer named the product in the text ("QC-2 şarj cihazı") but the ticket has none:
    # take it from the conversation so retrieval looks in the right manual.
    def adopt_product_from_conversation
      return if @ticket.product.present?

      said = ([ @ticket.symptom_text ] + @ticket.messages.where(internal: false, author_type: "customer").pluck(:body)).join(" ")
      codes = ProductDocument.published.where.not(product: nil).distinct.pluck(:short_title, :product)
                             .to_h { |title, product| [ title.to_s.split.first, product ] }
      found = codes.select { |code, _| code.present? && said.match?(/(?<![\p{L}\d])#{Regexp.escape(code).gsub('\\-', '[\\s-]?')}(?![\p{L}\d])/i) }.values.uniq
      @ticket.update!(product: found.first) if found.size == 1
    end

    # The customer's latest message when the conversation has moved on, else the ticket itself.
    def followup
      return @followup if defined?(@followup)

      messages = @ticket.messages.where(internal: false).order(:created_at, :id).to_a
      last = messages.last
      @followup = last if last&.by_customer? && messages.size > 1
    end

    def question
      @question ||= PiiScrubber.call(
        followup ? "#{Understanding.transcript(@ticket)}\nCevaplanacak olan: müşterinin son mesajı (önceki mesajlardaki bilgilerle birlikte)." : @ticket.symptom_text,
        limit: 2600
      )
    end

    # Customers say "değiştirebilir miyim", the policy says "Değişim Süreci": name the policy
    # section the question is about so retrieval finds it.
    TOPIC_TERMS = {
      /değiş|degis|iade|geri (gönder|ver)|cayma|param/i => "iade değişim süreci cayma hakkı teslimattan sonraki gün içinde talep",
      /garanti/i => "garanti süresi kapsamı başvuru",
      /kargo|takip|nerede|gelmedi|ulaşmadı|teslim/i => "kargoya teslim takip numarası teslimat süresi"
    }.freeze

    def retrieval_query
      base = if followup
        # Everything the customer wrote: an answer to the bot's question only makes sense with the first message.
        said = @ticket.messages.where(internal: false, author_type: "customer").order(:created_at, :id).pluck(:body)
        "#{@ticket.subject} #{said.last(4).join(' ')}".truncate(1500)
      else
        @ticket.symptom_text
      end
      [ base, *TOPIC_TERMS.select { |pattern, _| base.match?(pattern) }.values ].join(" ")
    end

    def record_facts = @records&.found? ? @records.facts : []

    # What the bot found in the customer's records, stated by the system (never written by the
    # model), shown only when the conversation is about an order, delivery, return or warranty.
    def records_block
      return nil unless @records&.found? && CustomerRecords.relevant?(question)

      lines = @records.matched.map { |order| "- #{CustomerRecords.line(order)}" }
      "Kayıtlarınızda bulduğum #{lines.size > 1 ? 'siparişler' : 'sipariş'}:\n#{lines.join("\n")}"
    end

    def passages(hits)
      hits.map { |hit| { id: hit.chunk.id, belge: hit.chunk.product_document.short_title, sayfa: hit.chunk.page_number,
                         bolum: hit.chunk.section_title, metin: hit.chunk.content } }
    end

    def limit_reached?
      @ticket.messages.where(origin: "ai_auto", internal: false).count >= AiSettings.auto_reply_max_per_ticket
    end

    def decide(task, system, schema, payload, fallback:)
      result = Llm.decide(task: task, system: system, prompt: payload.to_json, schema: schema, fallback: fallback)
      @calls << result
      result.data.deep_stringify_keys
    end

    def write_draft(used)
      result = Llm.complete_with_chain(
        chain: AiSettings.draft_chain, task: "doc_answer", system: ANSWER_SYSTEM, schema: ANSWER_SCHEMA,
        prompt: { soru: question, urun: @ticket.product_name, parcalar: passages(used), musteri_kayitlari: record_facts }.to_json,
        fallback: -> { { giris: "", adimlar: [] } }, models: { "gemini" => AiSettings.get("gemini_draft_model") }
      )
      @calls << result
      data = result.data.deep_stringify_keys
      by_id = used.to_h { |hit| [ hit.chunk.id, hit.chunk ] }
      # A step that does not point at one of the given passages is dropped, never sent.
      steps = Array(data["adimlar"]).filter_map do |step|
        chunk = by_id[step["parca_id"].to_i]
        text = step["metin"].to_s.squish
        { text: text, chunk: chunk } if chunk && text.present?
      end.first(7)
      intro = data["giris"].to_s.squish
      numbered = steps.each_with_index.map { |step, i| "#{i + 1}. #{step[:text]} #{step[:chunk].citation}" }
      plain = ([ intro ] + steps.each_with_index.map { |step, i| "#{i + 1}. #{step[:text]}" }).reject(&:blank?).join("\n")
      { intro: intro, steps: steps, body: ([ intro, numbered.join("\n") ].reject(&:blank?).join("\n\n")), plain: plain }
    end

    def send_reply(draft, used)
      chunks = draft[:steps].map { |step| step[:chunk] }.uniq
      sources = chunks.map { |chunk| "- #{chunk.product_document.title}, #{chunk.pages_label}" }.uniq
      greeting = "Merhaba #{@ticket.customer.name.to_s.split.first},"
      missing = if @partial
        "Not: Sorunuzun şu kısmı ürün belgelerimizde yer almıyor: #{@partial.to_s.sub(/[.\s]+\z/, '')}. Bu kısım için talebinizi bir uzmanımıza da ilettim; ayrıca dönüş yapılacak."
      end
      body = [ greeting, records_block, draft[:body], missing, "—\n#{FOOTER}\nKaynaklar:\n#{sources.join("\n")}\n\n#{HUMAN_OPTION}" ].compact.join("\n\n")

      unless @deliver
        check("sent", false, "taslak uzmanın yanıt kutusuna bırakıldı")
        answer = payload("draft", "draft_ready", nil, chunks).merge("reply_body" => body, "partial" => @partial.present?)
        run = record_run("succeeded", answer, body, "Belgelere dayalı yanıt tüm kontrollerden geçti; uzman onayıyla gönderilecek.")
        return Outcome.new(sent: false, message: nil, run: run, answer: answer, reason: nil)
      end

      # A fully covered answer waits for the customer; a partial one stays open for the unit.
      message = TicketOperations.new(@ticket, actor: @user).reply!(body: body, internal: false, origin: "ai_auto", status: @partial ? "open" : "pending")
      check("sent", true, "mesaj ##{message.id}")
      answer = payload("sent", "sent", nil, chunks).merge("partial" => @partial.present?)
      run = record_run("succeeded", answer, body, "Belgelere dayalı yanıt tüm kontrollerden geçti ve müşteriye gönderildi.")
      AuditLog.record!(actor: @user, action: "ticket.auto_replied", target: @ticket,
                       metadata: answer.merge("agent_run_id" => run.id, "message_id" => message.id))
      Outcome.new(sent: true, message: message, run: run, answer: answer.merge("message_id" => message.id), reason: nil)
    end

    # Nothing goes to the customer. suggest: also keep a draft for the specialist when passages exist.
    def handoff(code, reason, suggest: false)
      draft = @draft
      if draft.nil? && suggest && @hits.present?
        draft = begin
          write_draft(@hits.first(4))
        rescue Llm::Error, Llm::Unavailable
          nil
        end
      end
      chunks = draft ? draft[:steps].map { |step| step[:chunk] }.uniq : Array(@hits).first(4).map(&:chunk)
      answer = payload("handoff", code, reason, chunks).merge("understood" => @understood)
      suggestion = draft && draft[:steps].any? ? draft[:body] : nil
      run = record_run("needs_human", answer, suggestion, reason)
      AuditLog.record!(actor: @user, action: "ticket.handed_to_human", target: @ticket,
                       metadata: answer.merge("agent_run_id" => run.id))
      Outcome.new(sent: false, message: nil, run: run, answer: answer, reason: reason)
    end

    def payload(outcome, code, reason, chunks)
      {
        "outcome" => outcome, "reason_code" => code, "reason" => reason,
        "question" => question.truncate(240),
        "coverage" => @coverage, "verification" => @verification,
        "min_confidence" => @min_confidence,
        "checks" => @checks,
        "chunks" => chunks.map { |chunk| chunk.as_api_json.merge(content: chunk.content.truncate(600)).stringify_keys },
        "records" => @records&.as_json,
        "retrieved" => Array(@hits).map { |hit| { "id" => hit.chunk.id, "citation" => hit.chunk.citation, "score" => hit.score } }
      }
    end

    def check(name, passed, detail)
      @checks << { "name" => name, "passed" => passed ? true : false, "detail" => detail.to_s }
    end

    def record_run(status, answer, draft, reason)
      last = @calls.last
      tokens_in = @calls.sum { |c| c.tokens_in.to_i }
      tokens_out = @calls.sum { |c| c.tokens_out.to_i }
      AgentRun.create!(
        agent_type: "reply_draft", status: status, source: last&.source || "none", model: @calls.map(&:model).compact.uniq.join(" + ").presence,
        subject: @ticket, user: @user, tokens_in: tokens_in, tokens_out: tokens_out,
        latency_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started) * 1000).round,
        cost_usd: @calls.sum { |c| AiPricing.cost(tokens_in: c.tokens_in, tokens_out: c.tokens_out, source: c.source) },
        execution_tier: status == "succeeded" ? "light_generative" : "needs_human",
        decision_reason: reason, needs_human_reasons: status == "needs_human" ? [ reason ] : [],
        can_execute: status == "succeeded",
        output: {
          "draft_reply" => draft.to_s.truncate(3000), "grounded" => status == "succeeded", "kb_gap" => answer["reason_code"] == "not_in_docs",
          "draft_origin" => draft.present? ? "model" : "none", "articles" => [], "document_answer" => answer
        }
      )
    end
  end
end
