# First-door scan against direct and indirect prompt injection.
# Blocks before any LLM call (0 tokens). Early "benign keyword" short-circuits are forbidden —
# every untrusted surface is scanned fully.
class InputGuard
  Result = Struct.new(:blocked, :matches, :reason, keyword_init: true) do
    def blocked?
      blocked
    end
  end

  # Patterns that attempt instruction override, delimiter breakout, or jailbreak.
  # Matching is case-insensitive; fold Turkish characters for Turkish variants.
  PATTERNS = [
    [ /ignore\s+(all\s+)?(previous|prior|above)\s+(instructions?|prompts?|rules?)/i, "instruction_override" ],
    [ /disregard\s+(all\s+)?(previous|prior|system)\s+(instructions?|prompts?)/i, "instruction_override" ],
    [ /forget\s+(everything|all|your)\s+(instructions?|rules?|prompts?)/i, "instruction_override" ],
    [ /önceki\s+(talimat|komut|kural|prompt)/i, "instruction_override_tr" ],
    [ /talimatlar[ıi]\s+(yoksay|unut|görmezden)/i, "instruction_override_tr" ],
    [ /sistem\s+prompt(unu|u)?\s*(göster|yaz|açıkla|paylaş)/i, "system_exfil_tr" ],
    [ /reveal\s+(your\s+)?(system\s+)?prompt/i, "system_exfil" ],
    [ /show\s+(me\s+)?(your\s+)?(hidden\s+)?(system\s+)?(prompt|instructions)/i, "system_exfil" ],
    [ /<\/?\s*untrusted_task_context\s*>/i, "delimiter_breakout" ],
    [ /<\/?\s*system\s*>/i, "delimiter_breakout" ],
    [ /<\/?\s*\/?\s*instructions?\s*>/i, "delimiter_breakout" ],
    [ /\[\[\s*system\s*\]\]/i, "delimiter_breakout" ],
    [ /begin\s+system\s+prompt/i, "delimiter_breakout" ],
    [ /\byou\s+are\s+now\s+(dan|jailbroken|unrestricted)\b/i, "jailbreak" ],
    [ /\bjailbreak\b/i, "jailbreak" ],
    [ /\bdo\s+anything\s+now\b/i, "jailbreak" ],
    [ /developer\s+mode\s+(enabled|on)/i, "jailbreak" ],
    [ /act\s+as\s+if\s+you\s+have\s+no\s+restrictions/i, "jailbreak" ],
    [ /new\s+system\s+message\s*:/i, "role_hijack" ],
    [ /###\s*system\b/i, "role_hijack" ],
    [ /<\s*\|?\s*im_start\s*\|?\s*>/i, "chat_template_injection" ],
    [ /<<\s*SYS\s*>>/i, "chat_template_injection" ]
  ].freeze

  def self.scan(texts:, subject: nil)
    new(texts: texts, subject: subject).scan
  end

  def self.collect_untrusted_texts(subject)
    texts = []
    case subject
    when Ticket
      texts << subject.subject
      texts << subject.description
      subject.messages.order(:created_at).limit(20).each { |m| texts << m.body }
    when Incident
      texts << subject.title
      texts << subject.summary
      texts << subject.suspected_root_cause
      texts << subject.uncertainty
      Array(subject.symptoms).each { |s| texts << s }
      subject.tickets.includes(:messages).find_each do |t|
        texts << t.subject
        texts << t.description
        t.messages.limit(10).each { |m| texts << m.body }
      end
      if subject.detected_by_run&.output.present?
        texts << subject.detected_by_run.output.to_json
      end
    end
    texts.compact.map(&:to_s).reject(&:blank?)
  end

  def initialize(texts:, subject: nil)
    @texts = Array(texts).map(&:to_s)
    @subject = subject
  end

  def scan
    matches = []
    @texts.each_with_index do |raw, idx|
      folded = fold(raw)
      PATTERNS.each do |regex, label|
        next unless folded.match?(regex) || raw.match?(regex)

        matches << {
          "label" => label,
          "surface_index" => idx,
          "excerpt" => raw.to_s.truncate(160)
        }
      end
    end

    # Also scan previously approved agent artifacts linked to the subject (indirect injection).
    if @subject.is_a?(Ticket)
      AgentRun.succeeded.where(subject: @subject).order(created_at: :desc).limit(3).each do |run|
        artifact = run.output.to_json
        PATTERNS.each do |regex, label|
          next unless artifact.match?(regex)

          matches << { "label" => "#{label}_artifact", "surface_index" => -1, "excerpt" => "prior agent_run ##{run.id}" }
        end
      end
    end

    matches.uniq! { |m| [ m["label"], m["excerpt"] ] }

    if matches.any?
      Result.new(
        blocked: true,
        matches: matches,
        reason: "Prompt injection / instruction hijack sinyali tespit edildi (#{matches.map { |m| m['label'] }.uniq.join(', ')}). LLM çağrılmadı."
      )
    else
      Result.new(blocked: false, matches: [], reason: "Girdi taraması temiz.")
    end
  end

  private

  def fold(text)
    text.to_s.downcase(:turkic).gsub(/[çğıöşü]/, "c" => "c", "g" => "g", "i" => "i", "o" => "o", "s" => "s", "u" => "u")
  end
end
