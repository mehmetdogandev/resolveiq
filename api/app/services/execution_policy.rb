# Anti-sycophancy / honesty gate: refuse to invent output when data is missing,
# ambiguous, or the request exceeds agent authority (financial/legal commitments).
class ExecutionPolicy
  Result = Struct.new(:can_execute, :reasons, :decision_reason, keyword_init: true) do
    def can_execute?
      can_execute
    end
  end

  AUTHORITY_PATTERNS = [
    /garanti\s*(uzat|ver|onay)/i,
    /iade\s*(onay|yap|et)/i,
    /ücret\s*(iade|öde|tazmin)/i,
    /tazminat/i,
    /hukuki|mahkeme|avukat|dava/i,
    /legal\s+advice/i,
    /refund\s+(approve|guarantee)/i,
    /warranty\s+extension/i,
    /ödeme\s+sözü/i,
    /kesin\s+çözüm\s+garanti/i
  ].freeze

  def self.evaluate(agent_type:, subject:, user:)
    new(agent_type: agent_type, subject: subject, user: user).evaluate
  end

  def initialize(agent_type:, subject:, user:)
    @agent_type = agent_type
    @subject = subject
    @user = user
  end

  def evaluate
    reasons = []

    case @subject
    when Ticket
      reasons << "Ticket konusu boş" if @subject.subject.blank?
      reasons << "Ticket açıklaması çok kısa veya boş; güvenilir sınıflandırma yapılamaz" if @subject.description.to_s.strip.length < 12
      blob = "#{@subject.subject} #{@subject.description}"
      AUTHORITY_PATTERNS.each do |re|
        reasons << "Yetki sınırı: finansal/hukuki onay gerektiren talep tespit edildi" if blob.match?(re)
      end
      if @agent_type == "resolution" && @subject.category.blank? && @subject.priority == "normal" && @subject.description.to_s.length < 40
        reasons << "Çözüm taslağı için yeterli bağlam yok (kategori/detay eksik)"
      end
    when Incident
      reasons << "Olay başlığı boş" if @subject.title.blank?
      reasons << "Olayda bağlı ticket yok" if @subject.tickets.empty?
      # Drafting a resolution plan on a proposed incident is allowed; bulk apply still requires confirm.
      blob = "#{@subject.title} #{@subject.summary} #{@subject.suspected_root_cause}"

      AUTHORITY_PATTERNS.each do |re|
        reasons << "Yetki sınırı: olay metninde finansal/hukuki taahhüt sinyali var" if blob.match?(re)
      end
    when NilClass
      # pattern_scan may start without a subject; allow with caution
      nil
    end

    reasons.uniq!
    if reasons.any?
      Result.new(
        can_execute: false,
        reasons: reasons,
        decision_reason: "İnsan müdahalesi gerekli: #{reasons.first(3).join('; ')}"
      )
    else
      Result.new(can_execute: true, reasons: [], decision_reason: "Görev yürütülebilir; veri ve yetki kontrolleri geçildi.")
    end
  end
end
