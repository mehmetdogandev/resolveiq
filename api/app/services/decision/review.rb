module Decision
  # Human review of a queued decision. Both outcomes add a labeled example so
  # the classic classifier can be retrained on real corrections.
  class Review
    def self.approve!(decision, actor:)
      new(decision, actor).finish!({}, "approved")
    end

    def self.correct!(decision, actor:, fields:)
      fields = fields.to_h.stringify_keys.slice(*Schema::FIELD_NAMES)
      Schema::FIELDS.each do |name, values|
        next unless fields.key?(name)
        raise ArgumentError, "#{name}: geçersiz seçenek" unless values.include?(fields[name])
      end
      raise ArgumentError, "Düzeltilecek alan gönderilmedi" if fields.empty?

      new(decision, actor).finish!(fields, "corrected")
    end

    def initialize(decision, actor)
      @decision = decision
      @actor = actor
    end

    def finish!(fields, status)
      raise ArgumentError, "Bu karar zaten incelendi" unless @decision.pending_review?

      final = @decision.fields.merge(fields)
      missing = Schema::FIELD_NAMES.select { |name| final[name].blank? }
      raise ArgumentError, "Onay için eksik alanlar: #{missing.join(', ')}. Lütfen düzelterek gönderin." if missing.any?

      TicketDecision.transaction do
        @decision.update!(
          **final.symbolize_keys,
          original_fields: status == "corrected" ? @decision.fields : {},
          status: status, reviewed_by: @actor, reviewed_at: Time.current
        )
        DecisionExample.create!(
          text: PiiScrubber.call(@decision.ticket.symptom_text, limit: 2000),
          channel: @decision.ticket.channel, product: @decision.ticket.product,
          split: "train", source: status == "corrected" ? "correction" : "approval",
          ticket_id: @decision.ticket_id, **final.symbolize_keys
        )
        Applier.call(@decision, actor: @actor)
        AuditLog.record!(actor: @actor, action: "ticket.decision_#{status}", target: @decision.ticket,
                         metadata: { decision_id: @decision.id, changed: fields.keys })
      end
      @decision
    end
  end
end
