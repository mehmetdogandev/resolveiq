# Three-tier hybrid decision engine:
#   repeatable       → template/cache, 0 tokens
#   light_generative → free provider: Gemini, or Ollama when LOCAL_LLM_ENABLED=1 (OpenAI if user chose paid)
#   deep_generative  → heavier analysis; same provider preference
class HybridExecutionRouter
  Decision = Struct.new(:tier, :reason, :provider, keyword_init: true)

  def self.route(agent_type:, task:, user:, subject: nil, force_tier: nil)
    new(agent_type: agent_type, task: task, user: user, subject: subject, force_tier: force_tier).route
  end

  def initialize(agent_type:, task:, user:, subject:, force_tier:)
    @agent_type = agent_type
    @task = task
    @user = user
    @subject = subject
    @force_tier = force_tier
  end

  def route
    return Decision.new(tier: @force_tier, reason: "force_tier=#{@force_tier}", provider: provider_for(@force_tier)) if @force_tier.present?

    tier, reason =
      case @agent_type
      when "pattern_scan"
        [ "deep_generative", "Çoklu ticket örüntü analizi yoğun üretim gerektirir." ]
      when "resolution"
        if @subject.is_a?(Incident) && @subject.tickets.size >= 2
          [ "deep_generative", "Çoklu bağımlılıklı olay çözüm paketi." ]
        elsif revision_request?
          [ "deep_generative", "Reddedilmiş/revize çözüm isteği." ]
        else
          [ "light_generative", "Tek ticket için kısa çözüm taslağı." ]
        end
      when "triage"
        if !Rails.env.test? && RepeatableEngine.eligible_triage?(@subject)
          [ "repeatable", "Benzer onaylı triage önbelleği; müşteri yanıtı yeniden kullanıldı (0 token)." ]
        else
          [ "light_generative", "Ticket'a özel triage + müşteri yanıtı (yerel/ücretli LLM)." ]
        end

      else
        [ "light_generative", "Varsayılan hafif üretim." ]
      end

    Decision.new(tier: tier, reason: reason, provider: provider_for(tier))
  end

  private

  def revision_request?
    return false unless @subject

    AgentRun.where(subject: @subject, agent_type: "resolution", status: "succeeded")
            .where("created_at >= ?", 14.days.ago).exists?
  end

  def provider_for(tier)
    return "repeatable" if tier == "repeatable"

    Llm.provider_for_user(@user)
  end
end
