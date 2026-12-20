module Decision
  # "Stay on the safe side": never guess. Low confidence, the "diger" unit, any
  # risk, or a failed provider chain sends the request to a human.
  class SafetyPolicy
    Verdict = Struct.new(:fields, :reasons, keyword_init: true) do
      def handoff? = reasons.any?
    end

    def self.call(fields:, confidences:, rule_outcome:, guard_blocked: false, chain_failure: nil,
                  min_confidence: AiSettings.min_confidence, bot_min_confidence: AiSettings.bot_min_confidence)
      fields = fields.dup
      reasons = rule_outcome.reasons.dup
      reasons << "Talimat enjeksiyonu (prompt injection) sinyali" if guard_blocked

      case chain_failure
      when "schema_invalid" then reasons << "Model çıktısı iki denemede de şemaya uymadı"
      when "all_providers_failed" then reasons << "Hiçbir karar sağlayıcısı yanıt vermedi"
      end

      if chain_failure.nil?
        reasons << "Risk tespit edildi" if fields["risk"] == "var" && reasons.empty?
        reasons << "Birim 'diğer' çıktı" if fields["birim"] == "diger" && !rule_outcome.forced.key?("birim")
        conf = confidences["birim"].to_f
        if conf < min_confidence && !rule_outcome.forced.key?("birim")
          reasons << "Birim güveni düşük (%#{(conf * 100).round} < %#{(min_confidence * 100).round})"
        end
      end

      # A bot answer needs a confident "bot", an answer in the documents, and no hand-off reason at all.
      if fields["cevaplayan"] == "bot"
        bot_conf = confidences["cevaplayan"].to_f
        if reasons.any?
          fields["cevaplayan"] = "insan"
        elsif fields["cevap_dokumanda_var_mi"] != "evet"
          fields["cevaplayan"] = "insan"
          reasons << "Cevap dokümanlarda yok"
        elsif bot_conf < bot_min_confidence
          fields["cevaplayan"] = "insan"
          reasons << "Bot kararı güveni düşük (%#{(bot_conf * 100).round} < %#{(bot_min_confidence * 100).round})"
        end
      end

      Verdict.new(fields: fields, reasons: reasons.uniq)
    end
  end
end
