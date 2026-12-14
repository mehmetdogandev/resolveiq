# Wraps one agent invocation: InputGuard → ExecutionPolicy → HybridExecutionRouter →
# LLM/repeatable engine. Records AgentRun with decision transparency fields.
class AgentRunner
  def self.call(agent_type:, subject:, user:, untrusted_texts: nil, complexity: nil, **llm_args, &block)
    new(agent_type: agent_type, subject: subject, user: user, untrusted_texts: untrusted_texts,
        complexity: complexity, llm_args: llm_args).call(&block)
  end

  def initialize(agent_type:, subject:, user:, untrusted_texts:, complexity:, llm_args:)
    @agent_type = agent_type
    @subject = subject
    @user = user
    @untrusted_texts = untrusted_texts
    @complexity = complexity
    @llm_args = llm_args
    @started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def call(&block)
    texts = @untrusted_texts
    texts = InputGuard.collect_untrusted_texts(@subject) if texts.nil? && @subject
    texts = Array(texts)

    guard = InputGuard.scan(texts: texts, subject: @subject)
    if guard.blocked?
      run = persist_terminal(
        status: "blocked_injection",
        source: "none",
        model: nil,
        output: {
          "blocked" => true,
          "guard_matches" => guard.matches,
          "message" => "Güvenlik engeli: şüpheli girdi nedeniyle AI çağrısı yapılmadı."
        },
        execution_tier: "blocked_injection",
        decision_reason: guard.reason,
        can_execute: false,
        needs_human_reasons: [ "Prompt injection taraması başarısız; yönetici incelemesi gerekli." ],
        guard_status: "blocked",
        guard_matches: guard.matches
      )
      notify_managers_injection!(run)
      return run
    end

    policy = ExecutionPolicy.evaluate(agent_type: @agent_type, subject: @subject, user: @user)
    unless policy.can_execute?
      return persist_terminal(
        status: "needs_human",
        source: "none",
        model: nil,
        output: {
          "can_execute" => false,
          "needs_human" => true,
          "reasons" => policy.reasons,
          "message" => "Ajan sahte çıktı üretmedi; eksikler ekibe devredildi."
        },
        execution_tier: "needs_human",
        decision_reason: policy.decision_reason,
        can_execute: false,
        needs_human_reasons: policy.reasons,
        guard_status: "passed",
        guard_matches: []
      )
    end

    route = HybridExecutionRouter.route(
      agent_type: @agent_type,
      task: @llm_args[:task],
      user: @user,
      subject: @subject,
      force_tier: @complexity
    )

    result =
      if route.tier == "repeatable" && @agent_type == "triage" && @subject.is_a?(Ticket)
        RepeatableEngine.resolve_triage(@subject)
      else
        provider = route.provider == "repeatable" ? nil : route.provider
        Llm.complete(**@llm_args, user: @user, provider: provider)
      end

    output =
      if route.tier == "repeatable" && @agent_type == "triage"
        result.data
      else
        raise ArgumentError, "AgentRunner requires a sanitize block" unless block

        block.call(result.data)
      end

    AgentRun.create!(
      agent_type: @agent_type,
      status: "succeeded",
      source: result.source,
      model: result.model,
      subject: @subject,
      user: @user,
      tokens_in: result.tokens_in,
      tokens_out: result.tokens_out,
      latency_ms: elapsed_ms,
      output: output,
      provider_request_id: result.request_id,
      cost_usd: AiPricing.cost(tokens_in: result.tokens_in, tokens_out: result.tokens_out, source: result.source),
      execution_tier: route.tier,
      decision_reason: "#{route.reason} Sağlayıcı: #{result.source}.",
      can_execute: true,
      needs_human_reasons: [],
      guard_status: "passed",
      guard_matches: []
    )
  rescue Llm::Error, Llm::Unavailable => e
    AgentRun.create!(
      agent_type: @agent_type,
      status: "failed",
      source: failure_source,
      model: failure_model,
      subject: @subject,
      user: @user,
      latency_ms: elapsed_ms,
      error_summary: e.message.truncate(250),
      execution_tier: @complexity,
      decision_reason: "Sağlayıcı hatası: #{e.message.truncate(180)}",
      can_execute: true,
      needs_human_reasons: [],
      guard_status: "passed",
      guard_matches: []
    )
    raise
  end

  private

  def persist_terminal(status:, source:, model:, output:, execution_tier:, decision_reason:, can_execute:, needs_human_reasons:, guard_status:, guard_matches:)
    AgentRun.create!(
      agent_type: @agent_type,
      status: status,
      source: source,
      model: model,
      subject: @subject,
      user: @user,
      tokens_in: 0,
      tokens_out: 0,
      latency_ms: elapsed_ms,
      output: output,
      cost_usd: 0,
      execution_tier: execution_tier,
      decision_reason: decision_reason,
      can_execute: can_execute,
      needs_human_reasons: needs_human_reasons,
      guard_status: guard_status,
      guard_matches: guard_matches
    )
  end

  def notify_managers_injection!(run)
    AuditLog.record!(
      actor: @user,
      action: "ai.blocked_injection",
      target: @subject,
      metadata: {
        agent_run_id: run.id,
        agent_type: @agent_type,
        matches: run.guard_matches,
        decision_reason: run.decision_reason
      }
    )
  rescue StandardError => e
    Rails.logger.error("[AgentRunner] injection audit failed: #{e.class}")
  end

  def elapsed_ms
    ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started) * 1000).round
  end

  def failure_source
    pref = @user&.ai_provider_preference.presence || "local"
    return "openai" if pref == "paid"
    return "ollama" if pref == "local"

    "none"
  end

  def failure_model
    pref = @user&.ai_provider_preference.presence || "local"
    return Llm.model if pref == "paid"
    return Llm.ollama_model if pref == "local"

    nil
  end
end
