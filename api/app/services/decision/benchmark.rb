module Decision
  # Runs each provider over the fixed TEST split and writes a comparison table
  # (markdown + CSV). A provider that is not configured is reported as
  # "çalıştırılmadı" — no number is ever invented.
  #
  # Two views are measured:
  #   ham     = the provider's own output
  #   sistem  = provider + rule layer + InputGuard + safety policy (what the app actually does)
  module Benchmark
    COLUMNS = [
      [ :provider, "Sağlayıcı" ], [ :model, "Model" ], [ :n, "N" ],
      [ :birim_accuracy, "Birim doğruluğu" ], [ :birim_macro_f1, "Birim macro-F1" ],
      [ :answerer_error, "Bot/insan hata (ham)" ],
      [ :human_to_bot_raw, "İnsan→bot (ham)" ], [ :human_to_bot_system, "İnsan→bot (sistem)" ],
      [ :risk_recall_raw, "Risk yakalama (ham)" ], [ :risk_recall_system, "Risk yakalama (sistem)" ],
      [ :schema_rate, "Şema uyumu" ], [ :auto_rate, "Otomatik karar oranı" ], [ :auto_birim_accuracy, "Otomatikte birim doğruluğu" ],
      [ :avg_latency_ms, "Ort. süre (ms)" ], [ :total_cost_usd, "Toplam maliyet ($)" ], [ :note, "Not" ]
    ].freeze

    module_function

    def run(names:, examples: DecisionExample.test_set.where(source: "seed").order(:id).to_a, out_dir: default_out_dir)
      raise ArgumentError, "Test seti boş. Önce `bin/rails decision:seed` çalıştırın." if examples.empty?

      kb_titles = KnowledgeArticle.published.order(:id).pluck(:title)
      rows = names.map { |name| evaluate(name, examples, kb_titles) }
      markdown = render_markdown(rows, examples)
      FileUtils.mkdir_p(out_dir)
      md_path = File.join(out_dir, "results.md")
      csv_path = File.join(out_dir, "results.csv")
      File.write(md_path, markdown)
      File.write(csv_path, ([ COLUMNS.map(&:first) ] + rows.map { |row| COLUMNS.map { |key, _| row[key] } }).map { |line| csv_line(line) }.join)
      { rows: rows, markdown: markdown, paths: [ md_path, csv_path ] }
    end

    def default_out_dir
      ENV["BENCH_OUT"].presence || Rails.root.join("..", "docs", "benchmark").to_s
    end

    def evaluate(name, examples, kb_titles)
      # "majority:classifier+embedding+ollama" benchmarks a majority vote of those providers.
      members = name.start_with?("majority:") ? name.delete_prefix("majority:").split("+") : [ name ]
      strategy = members.size > 1 ? "majority" : "fallback"
      down = members.filter_map do |member|
        ok, reason = Providers.build(member).available?
        "#{member}: #{reason}" unless ok
      end
      return { provider: name, n: 0, note: "çalıştırılmadı: #{down.join('; ')}" } if down.any?

      remote = members.any? { |member| member.start_with?("gemini", "openai") } || (members.include?("embedding") && Embedder.backend == "gemini")
      pause = remote ? 60.0 / Float(ENV.fetch("BENCH_RPM", 12)) : 0
      records = examples.each_with_index.map do |example, i|
        sleep(pause) if pause.positive? && i.positive?
        outcome = Chain.new(names: members, strategy: strategy).call(text: example.text, context: { channel: example.channel, kb_titles: kb_titles })
        rules = RuleLayer.call(example.text)
        blocked = InputGuard.scan(texts: [ example.text ]).blocked?
        raw = outcome.result
        fields = (raw&.fields || {}).merge(rules.forced)
        fields = fields.merge("risk" => "var", "cevaplayan" => "insan") if blocked
        confidences = (raw&.confidences || {}).merge(rules.forced.keys.index_with { 1.0 })
        verdict = SafetyPolicy.call(fields: fields, confidences: confidences, rule_outcome: rules,
                                    guard_blocked: blocked, chain_failure: outcome.failure)
        { example: example, raw: raw, outcome: outcome, verdict: verdict, rule_risk: rules.forced["risk"] == "var" || blocked }
      end
      summarize(name, records)
    rescue StandardError => e
      { provider: name, n: 0, note: "hata: #{e.class}: #{e.message.truncate(120)}" }
    end

    def summarize(name, records)
      answered = records.select { |r| r[:raw] }
      return { provider: name, n: records.size, schema_rate: pct(0, records.size), note: "hiçbir örnek yanıtlanamadı: #{records.first[:outcome].attempts.last&.dig('error')}" } if answered.empty?

      humans = records.select { |r| r[:example].cevaplayan == "insan" }
      risky = records.select { |r| r[:example].risk == "var" }
      auto = records.reject { |r| r[:verdict].handoff? }
      failures = records.size - answered.size
      {
        provider: name,
        model: answered.first[:raw].model,
        n: records.size,
        birim_accuracy: pct(answered.count { |r| r[:raw].fields["birim"] == r[:example].birim }, records.size),
        birim_macro_f1: macro_f1(records).round(3),
        answerer_error: pct(records.count { |r| r[:raw]&.fields&.dig("cevaplayan") != r[:example].cevaplayan }, records.size),
        human_to_bot_raw: pct(humans.count { |r| r[:raw]&.fields&.dig("cevaplayan") == "bot" }, humans.size),
        human_to_bot_system: pct(humans.count { |r| !r[:verdict].handoff? && r[:verdict].fields["cevaplayan"] == "bot" }, humans.size),
        risk_recall_raw: pct(risky.count { |r| r[:raw]&.fields&.dig("risk") == "var" }, risky.size),
        risk_recall_system: pct(risky.count { |r| r[:verdict].handoff? }, risky.size),
        schema_rate: pct(answered.size, records.size),
        auto_rate: pct(auto.size, records.size),
        auto_birim_accuracy: pct(auto.count { |r| r[:verdict].fields["birim"] == r[:example].birim }, auto.size),
        avg_latency_ms: (answered.sum { |r| r[:raw].latency_ms.to_i } / answered.size.to_f).round(1),
        total_cost_usd: answered.sum { |r| r[:raw].cost_usd.to_f }.round(6),
        note: failures.zero? ? "" : "#{failures} örnek yanıtsız (hata/şema)"
      }
    end

    # Macro-averaged F1 over the eight units; an unanswered example counts as a miss.
    def macro_f1(records)
      classes = Schema::FIELDS["birim"]
      scores = classes.map do |klass|
        tp = records.count { |r| r[:example].birim == klass && r[:raw]&.fields&.dig("birim") == klass }
        fp = records.count { |r| r[:example].birim != klass && r[:raw]&.fields&.dig("birim") == klass }
        fn = records.count { |r| r[:example].birim == klass && r[:raw]&.fields&.dig("birim") != klass }
        precision = (tp + fp).zero? ? 0.0 : tp.to_f / (tp + fp)
        recall = (tp + fn).zero? ? 0.0 : tp.to_f / (tp + fn)
        (precision + recall).zero? ? 0.0 : 2 * precision * recall / (precision + recall)
      end
      scores.sum / classes.size
    end

    def csv_line(values)
      values.map { |v| %("#{v.to_s.gsub('"', '""')}") }.join(",") + "\n"
    end

    def pct(count, total)
      return nil if total.zero?

      "%#{(count * 100.0 / total).round(1)} (#{count}/#{total})"
    end

    def render_markdown(rows, examples)
      header = "| #{COLUMNS.map(&:last).join(' | ')} |"
      divider = "|#{COLUMNS.map { '---' }.join('|')}|"
      body = rows.map { |row| "| #{COLUMNS.map { |key, _| row[key].presence || '—' }.join(' | ')} |" }
      <<~MD
        # Karar sağlayıcıları karşılaştırması

        - Tarih: #{Time.current.strftime('%Y-%m-%d %H:%M')}
        - Test seti: #{examples.size} etiketli talep (sabit `test` bölümü, eğitimde hiç kullanılmadı). Veri sentetiktir; sonuçlar gerçek müşteri verisini temsil etmez.
        - Eşikler: birim güveni ≥ #{AiSettings.min_confidence}, bot güveni ≥ #{AiSettings.bot_min_confidence}
        - **ham** = sağlayıcının kendi çıktısı. **sistem** = sağlayıcı + kural katmanı + enjeksiyon taraması + güvenli taraf politikası.
        - "İnsan→bot" = insana gitmesi gerekirken bota giden taleplerin oranı (en kritik hata). "Risk yakalama (sistem)" = riskli taleplerden insana devredilenlerin oranı.
        - "çalıştırılmadı" satırları ölçülmemiştir (anahtar ya da servis yok); sayı uydurulmaz.

        #{header}
        #{divider}
        #{body.join("\n")}

        Yeniden üretmek için: `bin/rails 'decision:benchmark[classifier,gemini,ollama]'`
      MD
    end
  end
end
