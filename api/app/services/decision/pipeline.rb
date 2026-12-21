module Decision
  # New flow, end to end:
  #   InputGuard -> rule layer -> decision chain -> safety policy -> TicketDecision
  #   -> (bot) KB-grounded draft -> source check -> send, otherwise human queue.
  class Pipeline
    Outcome = Struct.new(:decision, :draft_run, :auto_sent, :auto_sent_skip, keyword_init: true)

    # shadow: true only records what the new flow WOULD do (nothing is applied or sent);
    # +legacy+ carries what the legacy flow actually did, for comparison.
    def self.call(ticket:, user:, shadow: false, legacy: nil)
      new(ticket, user, shadow: shadow, legacy: legacy).call
    end

    def initialize(ticket, user, shadow: false, legacy: nil)
      @ticket = ticket
      @user = user
      @shadow = shadow
      @legacy = legacy
    end

    def call
      text = request_text
      guard = InputGuard.scan(texts: InputGuard.collect_untrusted_texts(@ticket))
      rules = RuleLayer.call(text)

      # Injected text never reaches a generative provider; the classifier follows no instructions.
      names = AiSettings.decision_chain
      names &= %w[classifier embedding] if guard.blocked?
      chain =
        if names.empty?
          Chain::Outcome.new(result: nil, attempts: [], failure: nil)
        else
          Chain.new(names: names, strategy: AiSettings.decision_strategy,
                    escalate_below: (AiSettings.min_confidence if AiSettings.escalate_low_confidence?))
               .call(text: text, context: context)
        end

      result = chain.result
      fields = (result&.fields || {}).merge(rules.forced)
      confidences = (result&.confidences || {}).merge(rules.forced.keys.index_with { 1.0 })
      forced_injection = guard.blocked? ? { "risk" => "var", "cevaplayan" => "insan" } : {}
      fields = fields.merge(forced_injection)
      confidences = confidences.merge(forced_injection.keys.index_with { 1.0 })

      verdict = SafetyPolicy.call(fields: fields, confidences: confidences, rule_outcome: rules,
                                  guard_blocked: guard.blocked?, chain_failure: chain.failure)
      rule_hits = rules.hits
      rule_hits += [ { "id" => "prompt_injection", "name" => "Talimat enjeksiyonu", "match" => guard.matches.map { |m| m["label"] }.uniq.join(", ") } ] if guard.blocked?

      explanation = (result&.explanation || {}).merge("forced_by_rules" => rules.forced.keys + forced_injection.keys)
      explanation["shadow"] = shadow_comparison(verdict) if @shadow

      decision = TicketDecision.create!(
        ticket: @ticket, flow: @shadow ? "shadow" : "new", requested_by: @user,
        status: if @shadow then "shadow" elsif verdict.handoff? then "pending_review" else "auto" end,
        **verdict.fields.slice(*Schema::FIELD_NAMES).symbolize_keys,
        confidences: confidences,
        explanation: explanation,
        provider: result&.provider, model: result&.model, latency_ms: result&.latency_ms,
        tokens_in: result&.tokens_in.to_i, tokens_out: result&.tokens_out.to_i, cost_usd: result&.cost_usd || 0,
        attempts: chain.attempts, rule_hits: rule_hits,
        handed_off: verdict.handoff?, handoff_reasons: verdict.reasons
      )
      return Outcome.new(decision: decision, auto_sent: false, auto_sent_skip: "shadow") if @shadow

      audit!(decision)
      return Outcome.new(decision: decision, auto_sent: false, auto_sent_skip: "handed_off") if verdict.handoff?

      Applier.call(decision, actor: @user)
      return Outcome.new(decision: decision, auto_sent: false, auto_sent_skip: "human_answers") unless decision.cevaplayan == "bot"

      draft_and_send(decision)
    end

    private

    def shadow_comparison(verdict)
      would = if verdict.handoff? then "insan_onayi" elsif verdict.fields["cevaplayan"] == "bot" then "bot_yaniti" else "birime_atama" end
      legacy = (@legacy || {}).stringify_keys
      new_priority = Schema::PRIORITY_TO_TICKET[verdict.fields["oncelik"]]
      {
        "would" => would,
        "legacy" => legacy,
        "priority_match" => (legacy["priority"].present? && new_priority.present? ? legacy["priority"] == new_priority : nil),
        # The case shadow mode exists to find: legacy sent a reply on its own, the new flow would have asked a human.
        "legacy_sent_but_new_would_handoff" => legacy["auto_sent"] == true && verdict.handoff?
      }
    end

    def request_text
      subject = @ticket.subject.to_s.strip.delete_suffix("…").delete_suffix("...")
      body = @ticket.description.to_s.strip
      body.start_with?(subject) ? body : "#{subject}. #{body}"
    end

    def context
      {
        channel: @ticket.channel,
        product_name: @ticket.product_name,
        kb_titles: KnowledgeArticle.published.order(:id).pluck(:title)
      }
    end

    def draft_and_send(decision)
      draft = DraftWriter.call(ticket: @ticket, user: @user)
      decision.update!(draft_run: draft.run) if draft.run

      unless draft.grounded
        decision.update!(status: "pending_review", handed_off: true, cevaplayan: "insan",
                         handoff_reasons: decision.handoff_reasons + [ draft.reason ])
        return Outcome.new(decision: decision, draft_run: draft.run, auto_sent: false, auto_sent_skip: "not_grounded")
      end

      sent = TriageAutoSender.call(ticket: @ticket, run: draft.run, actor: @user)
      Outcome.new(decision: decision, draft_run: draft.run, auto_sent: sent.sent, auto_sent_skip: sent.skipped_reason)
    end

    def audit!(decision)
      AuditLog.record!(actor: @user, action: "ticket.decision_made", target: @ticket, metadata: {
        decision_id: decision.id, status: decision.status, provider: decision.provider, model: decision.model,
        birim: decision.birim, cevaplayan: decision.cevaplayan, handed_off: decision.handed_off,
        handoff_reasons: decision.handoff_reasons
      })
    end
  end
end
