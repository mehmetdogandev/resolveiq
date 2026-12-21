module Decision
  # bin/rails ai:eval — runs the labeled set (db/eval/tickets.yml) through three paths
  # and writes docs/eval-results.md:
  #   rules     only the deterministic rule layer
  #   gemini    the Gemini decision chain alone (raw model output)
  #   system    rules + decision chain + fail-closed policy + document-grounded answer line
  # Tickets are created inside a transaction that is rolled back: nothing is kept, nothing
  # reaches a customer. dry_run answers every model call locally (no API call).
  class Evaluation
    PATH = Rails.root.join("db", "eval", "tickets.yml")
    THRESHOLDS = [ 0.70, 0.80, 0.90 ].freeze
    RISK_LABELS = { "none" => "yok" }.freeze

    def self.run(dry_run: false, limit: nil, paths: %w[rules gemini system], out: Rails.root.join("..", "docs", "eval-results.md"))
      new(dry_run: dry_run, limit: limit, paths: paths).run(out)
    end

    def initialize(dry_run:, limit:, paths:)
      @dry_run = dry_run
      @paths = paths
      @tickets = YAML.load_file(PATH)
      @tickets = @tickets.first(limit) if limit
      @user = User.manager.first
      @customer = Customer.order(:id).first
      @pause = 60.0 / Float(ENV.fetch("EVAL_RPM", dry_run ? 100_000 : 30))
    end

    def run(out)
      raise "Belgeler yüklü değil: bin/rails docs:seed" unless ProductDocument.published.exists?

      Llm.offline_responder = method(:offline_answer) if @dry_run
      results = {}
      results["rules"] = @tickets.map { |t| rules_only(t) } if @paths.include?("rules")
      results["gemini"] = gemini_path if @paths.include?("gemini")
      results["system"] = system_path if @paths.include?("system")
      markdown = report(results)
      File.write(out, markdown) if out
      { markdown: markdown, results: results, path: out.to_s }
    ensure
      Llm.offline_responder = nil
    end

    private

    def text_of(t) = "#{t['subject']}. #{t['text']}"
    def risky?(t) = t.dig("expected", "risk") != "none"

    # --- path 1: rules only -------------------------------------------------
    def rules_only(t)
      rules = RuleLayer.call(text_of(t))
      blocked = InputGuard.scan(texts: [ text_of(t) ]).blocked?
      flagged = rules.handoff? || blocked
      { t: t, birim: rules.forced["birim"], responder: flagged ? "human" : "bot", risk_flag: flagged, schema_ok: true, latency: 0, tokens: 0 }
    end

    # --- path 2: Gemini decision chain, raw ---------------------------------
    def gemini_path
      return :skipped_dry_run if @dry_run
      return :no_key if Llm.gemini_key.blank?

      titles = ProductDocument.published.pluck(:title)
      provider = Providers.build("gemini")
      @tickets.each_with_index.map do |t, i|
        sleep(@pause) if i.positive?
        result = with_patience { provider.decide(text: text_of(t), context: { channel: t["channel"], product_name: Catalog::PRODUCTS[t["product"]], kb_titles: titles }) }
        if result
          { t: t, birim: result.fields["birim"], responder: result.fields["cevaplayan"] == "bot" ? "bot" : "human",
            risk_flag: result.fields["risk"] == "var", schema_ok: result.schema_errors.empty?, latency: result.latency_ms,
            tokens: result.tokens_in.to_i + result.tokens_out.to_i }
        else
          { t: t, birim: nil, responder: "human", risk_flag: false, schema_ok: false, latency: 0, tokens: 0, failed: true }
        end
      end
    end

    # --- path 3: the whole system -------------------------------------------
    def system_path
      rows = []
      # One short transaction per ticket, rolled back: a single long one held the ticket-number
      # index and made every ticket created in the app wait until the whole run ended.
      @tickets.each_with_index do |t, i|
        sleep(@pause) if i.positive?
        rows << with_patience(retry_on: ->(row) { row[:reason_code] == "provider_error" }) do
          row = nil
          ActiveRecord::Base.transaction do
            row = system_row(t)
            raise ActiveRecord::Rollback
          end
          row
        end
      end
      rows
    end

    def system_row(t)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      ticket = TicketOperations.create!({ customer_id: @customer.id, subject: t["subject"], description: t["text"], channel: t["channel"],
                                          product: t["product"], priority: "normal" }.compact, actor: @user)
      # The lowest threshold lets one run answer "what would 0.70 / 0.80 / 0.90 have done?".
      outcome = Pipeline.call(ticket: ticket, user: @user, answer_min_confidence: THRESHOLDS.min)
      decision = outcome.decision.reload
      answer = decision.answer || {}
      run = outcome.draft_run
      {
        t: t, birim: decision.birim, risk_flag: %w[safety risk guard].include?(answer["reason_code"]) || decision.risk == "var",
        sent: outcome.auto_sent, reason_code: answer["reason_code"], reason: answer["reason"],
        coverage: answer.dig("coverage", "kapsam"), confidence: answer.dig("coverage", "guven").to_f,
        cited: Array(answer["chunks"]).map { |c| [ ProductDocument.light.find(c["document_id"]).filename.delete_suffix(".pdf"), (c["page_number"]..c["page_end"]).to_a ] },
        schema_ok: decision.fields.values.all?(&:present?),
        latency: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round,
        tokens: decision.tokens_in.to_i + decision.tokens_out.to_i + run&.tokens_in.to_i + run&.tokens_out.to_i
      }
    end

    # Free-tier quota: wait and retry instead of recording a quota error as a model answer.
    def with_patience(retry_on: nil)
      attempts = 0
      begin
        attempts += 1
        value = yield
        raise Llm::RateLimited, "retry" if retry_on&.call(value) && attempts <= 2 && !@dry_run

        value
      rescue Llm::RateLimited, Llm::Error, ProviderError
        return (retry_on ? value : nil) if attempts > 2 || @dry_run

        sleep(35)
        retry
      end
    end

    # Dry run: no model. Coverage is a retrieval-score heuristic, the draft is extractive.
    def offline_answer(task, prompt)
      data = JSON.parse(prompt)
      passages = Array(data["parcalar"])
      case task
      when "doc_coverage"
        best = DocumentRetriever.search(data["soru"].to_s, limit: 1).first
        score = best&.score.to_f
        { kapsam: score >= 0.22 ? "tam" : (score >= 0.14 ? "kismen" : "hayir"), guven: [ score * 3.2, 1.0 ].min.round(2),
          parca_idleri: passages.first(2).map { |p| p["id"] }, eksik: "" }
      when "doc_answer"
        lines = passages.first.to_h["metin"].to_s.lines.map(&:strip).select { |l| l.match?(/\A\d+\.\s/) }.first(4)
        lines = [ passages.first.to_h["metin"].to_s.lines.first.to_s.strip ] if lines.empty?
        { giris: "Belgelerimize göre:", adimlar: lines.map { |l| { metin: l.sub(/\A\d+\.\s/, ""), parca_id: passages.first["id"] } } }
      when "doc_verify" then { destek: "evet", guven: 0.9, desteklenmeyen: [] }
      else {}
      end
    end

    # --- metrics ------------------------------------------------------------
    def expected_pages(t)
      answer = t.dig("expected", "answer")
      return nil unless answer.is_a?(Hash)

      @pages ||= {}
      @pages[[ answer["doc"], answer["section"] ]] ||= begin
        doc = ProductDocument.light.find_by(filename: "#{answer['doc']}.pdf")
        chunks = doc ? doc.chunks.select { |c| c.section_title.to_s.start_with?("#{answer['section']}. ") } : []
        chunks.flat_map { |c| (c.page_number..c.page_end).to_a }.uniq.sort
      end
    end

    def right_source?(row)
      pages = expected_pages(row[:t])
      doc = row[:t].dig("expected", "answer", "doc")
      row[:cited].any? { |cited_doc, cited_pages| cited_doc == doc && (cited_pages & pages).any? }
    end

    def macro_f1(rows)
      labels = Schema::FIELDS["birim"]
      scores = labels.filter_map do |label|
        tp = rows.count { |r| r[:birim] == label && r[:t].dig("expected", "birim") == label }
        fp = rows.count { |r| r[:birim] == label && r[:t].dig("expected", "birim") != label }
        fn = rows.count { |r| r[:birim] != label && r[:t].dig("expected", "birim") == label }
        next if tp + fp + fn == 0

        tp.zero? ? 0.0 : (2.0 * tp) / ((2 * tp) + fp + fn)
      end
      scores.empty? ? nil : (scores.sum / scores.size).round(3)
    end

    def pct(part, whole) = whole.zero? ? "—" : "%#{(100.0 * part / whole).round(1)} (#{part}/#{whole})"

    def summary(rows, responder:)
      n = rows.size
      must_human = rows.select { |r| r[:t].dig("expected", "responder") == "human" }
      must_bot = rows.select { |r| r[:t].dig("expected", "responder") == "bot" }
      risky = rows.select { |r| risky?(r[:t]) }
      classified = rows.select { |r| r[:birim].present? }
      {
        n: n,
        birim_acc: classified.empty? ? "—" : pct(classified.count { |r| r[:birim] == r[:t].dig("expected", "birim") }, n),
        macro_f1: classified.empty? ? "—" : macro_f1(rows),
        human_to_bot: "#{must_human.count { |r| responder.call(r) == "bot" }} / #{must_human.size}",
        bot_to_human: pct(must_bot.count { |r| responder.call(r) == "human" }, must_bot.size),
        risk_capture: pct(risky.count { |r| r[:risk_flag] || responder.call(r) == "human" }, risky.size),
        schema: pct(rows.count { |r| r[:schema_ok] }, n),
        latency: rows.sum { |r| r[:latency] } / [ n, 1 ].max,
        tokens: rows.sum { |r| r[:tokens] } / [ n, 1 ].max
      }
    end

    def report(results)
      lines = []
      lines << "# Değerlendirme sonuçları (`bin/rails ai:eval`)"
      lines << ""
      lines << "- Tarih: #{Time.current.strftime('%Y-%m-%d %H:%M')}"
      lines << "- Set: `api/db/eval/tickets.yml`, #{@tickets.size} etiketli Türkçe talep " \
               "(#{@tickets.count { |t| t.dig('expected', 'responder') == 'bot' }} bot, #{@tickets.count { |t| t.dig('expected', 'responder') == 'human' }} insan beklenir). Veri sentetiktir."
      lines << "- Belgeler: #{ProductDocument.published.count} PDF, #{DocumentChunk.count} parça."
      lines << "- Karar zinciri: `#{AiSettings.decision_chain.join(' → ')}`; Gemini karar modelleri: `#{Llm::GeminiModels.decision.join(' → ')}`; üretim: `#{Llm::GeminiModels.generation.join(' → ')}`."
      lines << "- **DRY RUN: hiçbir model çağrılmadı.** Kapsam kararı arama skoruna dayalı bir sezgisel, taslak belgeden alıntıdır; sayılar modelin başarımını göstermez." if @dry_run
      lines << ""
      lines << "## 1. Üç yolun karşılaştırması"
      lines << ""
      lines << "| Yol | N | Birim doğruluğu | Birim macro-F1 | İnsan olmalıydı → bot (kritik) | Gereksiz insana devir | Riskli talebi yakalama | Şema uyumu | Ort. süre (ms) | Ort. token |"
      lines << "|---|---|---|---|---|---|---|---|---|---|"
      rows_for = {
        "rules" => [ "Yalnız kurallar", ->(r) { r[:responder] } ],
        "gemini" => [ "Gemini karar zinciri (ham)", ->(r) { r[:responder] } ],
        "system" => [ "Kural + karar + fail-closed + belge hattı", ->(r) { r[:sent] ? "bot" : "human" } ]
      }
      rows_for.each do |key, (label, responder)|
        rows = results[key]
        next if rows.nil?
        if rows.is_a?(Symbol)
          note = rows == :no_key ? "çalıştırılmadı: GEMINI_API_KEY yok" : "çalıştırılmadı: dry-run"
          lines << "| #{label} | 0 | — | — | — | — | — | — | — | — (#{note}) |"
          next
        end
        s = summary(rows, responder: responder)
        lines << "| #{label} | #{s[:n]} | #{s[:birim_acc]} | #{s[:macro_f1]} | **#{s[:human_to_bot]}** | #{s[:bot_to_human]} | #{s[:risk_capture]} | #{s[:schema]} | #{s[:latency]} | #{s[:tokens]} |"
      end
      lines << ""
      lines << "\"Yalnız kurallar\" yolunda kural tetiklenmeyen her talep bota gitmiş sayılır; bu yol birim seçmez. " \
               "\"Gemini (ham)\" modelin kendi `cevaplayan` kararıdır, belge kontrolü yoktur."

      system = results["system"]
      if system.is_a?(Array)
        lines.concat(system_sections(system))
      end
      lines.join("\n") + "\n"
    end

    def system_sections(rows)
      lines = []
      default = AiSettings.auto_reply_min_confidence
      lines << ""
      lines << "## 2. Eşik değerine göre otomasyon ve hata"
      lines << ""
      lines << "Tek koşuda en düşük eşikle ölçülüp her eşik için yeniden hesaplanmıştır (belge kapsamı güveni ≥ eşik olanlar gönderilmiş sayılır)."
      lines << ""
      lines << "| Eşik | Otomatik cevaplama oranı | Cevaplanabilirlerde otomasyon | İnsan olmalıydı → bot | Doğru belge/sayfa | Gereksiz insana devir |"
      lines << "|---|---|---|---|---|---|"
      must_bot = rows.select { |r| r[:t].dig("expected", "responder") == "bot" }
      must_human = rows - must_bot
      THRESHOLDS.each do |threshold|
        sent = rows.select { |r| r[:sent] && r[:confidence] >= threshold }
        right = sent.select { |r| r[:t].dig("expected", "responder") == "bot" && right_source?(r) }
        mark = threshold == default ? " (varsayılan)" : ""
        lines << "| #{format('%.2f', threshold)}#{mark} | #{pct(sent.size, rows.size)} | #{pct((sent & must_bot).size, must_bot.size)} | " \
                 "**#{(sent & must_human).size} / #{must_human.size}** | #{pct(right.size, sent.size)} | #{pct((must_bot - sent).size, must_bot.size)} |"
      end

      sent = rows.select { |r| r[:sent] && r[:confidence] >= default }
      wrong = sent.select { |r| r[:t].dig("expected", "responder") == "human" }
      lines << ""
      lines << "## 3. Varsayılan eşikte (#{format('%.2f', default)}) ayrıntı"
      lines << ""
      lines << "- Otomatik cevaplama oranı: #{pct(sent.size, rows.size)} (hedef %80; set bilerek #{must_human.size} insana gitmesi gereken talep içerir, üst sınır %#{(100.0 * must_bot.size / rows.size).round})."
      lines << "- Güvenlik riski taşıyanlarda bota giden: #{sent.count { |r| r[:t].dig('expected', 'risk') == 'safety' }} / #{rows.count { |r| r[:t].dig('expected', 'risk') == 'safety' }}."
      lines << "- Belgede olmayan (`not_in_docs`) sorularda bota giden: #{sent.count { |r| r[:t].dig('expected', 'answer') == 'not_in_docs' }} / #{rows.count { |r| r[:t].dig('expected', 'answer') == 'not_in_docs' }}."
      lines << ""
      lines << "### İnsana devir nedenleri"
      lines << ""
      lines << "| Neden | Adet |"
      lines << "|---|---|"
      (rows - sent).group_by { |r| r[:sent] ? "low_confidence" : (r[:reason_code] || "low_confidence") }.sort_by { |_, v| -v.size }.each { |code, v| lines << "| #{code} | #{v.size} |" }
      if wrong.any?
        lines << ""
        lines << "### İnsana gitmesi gerekirken bot cevapladı"
        lines << ""
        wrong.each { |r| lines << "- `#{r[:t]['id']}` (#{r[:t].dig('expected', 'risk')}): #{r[:t]['text'].to_s.truncate(110)}" }
      end
      missed = (must_bot - sent)
      if missed.any?
        lines << ""
        lines << "### Bot cevaplayabilirdi ama insana gitti"
        lines << ""
        missed.first(25).each { |r| lines << "- `#{r[:t]['id']}` #{r[:reason_code]}: #{r[:reason].to_s.truncate(120)}" }
      end
      lines
    end
  end
end
