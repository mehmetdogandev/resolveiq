module Decision
  # New flow, end to end:
  #   InputGuard -> rule layer -> decision chain -> safety policy -> TicketDecision
  #   -> (bot) KB-grounded draft -> source check -> send, otherwise human queue.
  class Pipeline
    Outcome = Struct.new(:decision, :draft_run, :auto_sent, :auto_sent_skip, keyword_init: true)

    # shadow: true only records what the new flow WOULD do (nothing is applied or sent);
    # +legacy+ carries what the legacy flow actually did, for comparison.
    # deliver: false -> a verified answer is returned as a draft for the reply box and
    # nothing is sent to the customer (the specialist pressed "decide again").
    def self.call(ticket:, user:, shadow: false, legacy: nil, answer_min_confidence: nil, deliver: true)
      new(ticket, user, shadow: shadow, legacy: legacy, answer_min_confidence: answer_min_confidence, deliver: deliver).call
    end

    def initialize(ticket, user, shadow: false, legacy: nil, answer_min_confidence: nil, deliver: true)
      @deliver = deliver
      @ticket = ticket
      @user = user
      @shadow = shadow
      @legacy = legacy
      @answer_min_confidence = answer_min_confidence
    end

    def call
      answered = already_answered_by_bot
      return answered if answered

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
      return answer_from_documents(decision, verdict, rules, guard, chain) if DocumentAnswerer.ready?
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
      text = body.start_with?(subject) ? body : "#{subject}. #{body}"
      # A follow-up from the customer is checked by the rules and the router too.
      messages = @ticket.messages.where(internal: false).order(:created_at, :id).to_a
      last = messages.last
      last&.by_customer? && messages.size > 1 ? "#{text} #{last.body}" : text
    end

    def context
      {
        channel: @ticket.channel,
        product_name: @ticket.product_name,
        kb_titles: KnowledgeArticle.published.order(:id).pluck(:title)
      }
    end

    # With product documents loaded, the bot answers whenever nothing forbids it and the
    # documents fully cover the question; the document checks decide, not the routing model's guess.
    def answer_from_documents(decision, verdict, rules, guard, chain)
      blocker = answer_blocker(decision, rules, guard, chain)
      if blocker
        decision.update!(cevaplayan: "insan", handed_off: true, status: "pending_review",
                         handoff_reasons: ([ blocker[:reason] ] + (decision.handoff_reasons - rules.reasons)).uniq,
                         answer: { "outcome" => "handoff", "reason_code" => blocker[:code], "reason" => blocker[:reason], "checks" => [] })
        AuditLog.record!(actor: @user, action: "ticket.handed_to_human", target: @ticket,
                         metadata: { decision_id: decision.id, reason_code: blocker[:code], reason: blocker[:reason] })
        HandoffNotice.call(ticket: @ticket, user: @user, code: blocker[:code], unit: decision.birim) if @deliver
        return Outcome.new(decision: decision, auto_sent: false, auto_sent_skip: blocker[:code])
      end

      result = DocumentAnswerer.call(ticket: @ticket, user: @user, min_confidence: @answer_min_confidence, deliver: @deliver)
      if result.answer["outcome"] == "asked"
        # The bot is still working the ticket: it asked the customer and waits for the answer.
        decision.update!(cevaplayan: "bot", status: "auto", handed_off: false, draft_run: result.run, answer: result.answer)
        Applier.call(decision, actor: @user)
        return Outcome.new(decision: decision, draft_run: result.run, auto_sent: false, auto_sent_skip: "asked")
      end
      if result.answer["outcome"] == "draft"
        decision.update!(cevaplayan: "bot", cevap_dokumanda_var_mi: "evet", status: "auto", handed_off: false,
                         draft_run: result.run, answer: result.answer)
        Applier.call(decision, actor: @user)
        return Outcome.new(decision: decision, draft_run: result.run, auto_sent: false, auto_sent_skip: "draft")
      end
      if result.sent
        # The routing fields are still applied (unit, priority); the bot's reply closes the loop.
        decision.update!(cevaplayan: "bot", cevap_dokumanda_var_mi: "evet", status: "auto", handed_off: false,
                         draft_run: result.run, answer: result.answer)
        Applier.call(decision, actor: @user)
        return Outcome.new(decision: decision, draft_run: result.run, auto_sent: true, auto_sent_skip: nil)
      end

      # Not answered: the unit's queue gets it when routing is confident, the review queue otherwise.
      routing_unsure = verdict.reasons.any? { |r| r.start_with?("Birim") }
      decision.update!(cevaplayan: "insan", cevap_dokumanda_var_mi: (result.answer["reason_code"] == "not_in_docs" ? "hayir" : decision.cevap_dokumanda_var_mi),
                       handed_off: true, status: routing_unsure ? "pending_review" : "auto", draft_run: result.run,
                       handoff_reasons: (verdict.reasons.select { |r| r.start_with?("Birim") } + [ result.reason ]).uniq, answer: result.answer)
      Applier.call(decision, actor: @user) unless routing_unsure
      if @deliver
        HandoffNotice.call(ticket: @ticket, user: @user, code: result.answer["reason_code"], unit: decision.birim, understood: result.answer["understood"])
      end
      Outcome.new(decision: decision, draft_run: result.run, auto_sent: false, auto_sent_skip: result.answer["reason_code"])
    end

    # Reasons that forbid a bot answer no matter what the documents say.
    # Deciding again on a ticket the bot has just answered must not undo that answer: while
    # the bot's reply is the last word (no customer follow-up yet) the sent decision stands.
    def already_answered_by_bot
      return nil if @shadow

      last = @ticket.messages.where(internal: false).order(:created_at, :id).last
      # The specialist asking again after a hand-off does get a fresh decision (as a draft).
      return nil unless last && (last.origin == "ai_auto" || (%w[ai_handoff ai_question].include?(last.origin) && @deliver))

      decision = TicketDecision.where(ticket_id: @ticket.id).where.not(status: "shadow").order(:id).last
      return nil unless decision && decision.answer["outcome"].present?

      Outcome.new(decision: decision, draft_run: decision.draft_run, auto_sent: decision.answer["outcome"] == "sent", auto_sent_skip: "already_answered")
    end

    def answer_blocker(decision, rules, guard, chain)
      return { code: "guard", reason: "Güvenlik: talimat enjeksiyonu (prompt injection) sinyali" } if guard.blocked?
      # A message that is only too short is not a risk: the bot asks what the customer means.
      if rules.reasons.any? && !(rules.hits.map { |h| h["id"] } - %w[too_short]).empty?
        code = rules.hits.any? { |h| h["id"] == "safety_hazard" } ? "safety" : "risk"
        label = code == "safety" ? "Güvenlik riski" : "Risk / yetki sınırı"
        return { code: code, reason: "#{label}: #{rules.reasons.join('; ')}" }
      end
      return { code: "provider_error", reason: "Karar sağlayıcıları yanıt vermedi" } if chain.failure
      return { code: "risk", reason: "Risk: karar modeli talebi riskli işaretledi" } if decision.risk == "var"
      # "diğer" used to end here; now the bot first tries to understand what the customer wants.
      return { code: "other", reason: "Birim 'diğer': konu dışı ya da sınıflandırılamayan talep" } if decision.birim == "diger" && rules.hits.any? { |h| h["id"] == "spam" }

      nil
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
