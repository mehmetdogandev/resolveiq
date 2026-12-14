# Rejects ack-only / name+product filler replies. Grounded drafts must include
# concrete procedure steps (ideally aligned with KB article steps).
class DraftQualityGate
  ACK_ONLY = /
    \A\s*
    (merhaba|sayın)[^.]{0,40}[.,!]?\s*
    .{0,80}?
    (
      bildiriminizi\s+ald[ıi]k |
      talebinizi\s+ald[ıi]k |
      kayd[ıi]\s+inceliyoruz |
      ekibimiz\s+kayd[ıi]\s+inceliyor |
      en\s+k[ıi]sa\s+s[üu]rede\s+(size\s+)?d[öo]n[üu][şs]
    )
    .{0,120}?
    (te[şs]ekk[üu]r|anlay[ıi][şs][ıi]n[ıi]z)?
    .{0,40}\z
  /ix

  STEP_LINE = /(^\s*(\d+[.)]|[-*•])\s+\S)|(\b(adım|kontrol|çıkarın|takın|bekletin|temizleyin|deneyin)\b)/i

  Result = Struct.new(:grounded, :reason, :flags, keyword_init: true)

  def self.evaluate(draft, articles: [])
    new(draft, articles).evaluate
  end

  def self.grounded?(draft, articles: [])
    evaluate(draft, articles: articles).grounded == true
  end

  def initialize(draft, articles)
    @draft = draft.to_s.strip
    @articles = Array(articles)
  end

  def evaluate
    flags = []
    return fail!("empty_draft", flags) if @draft.blank?
    return fail!("ack_only", flags << "ack_only") if ack_only?
    return fail!("no_procedure_steps", flags << "no_steps") unless has_procedure_steps?

    if @articles.present? && !overlaps_kb_steps?
      flags << "weak_kb_overlap"
      # Still accept if there are numbered steps — model may paraphrase.
    end

    Result.new(grounded: true, reason: "ok", flags: flags)
  end

  private

  def fail!(reason, flags)
    Result.new(grounded: false, reason: reason, flags: Array(flags).uniq)
  end

  def ack_only?
    compact = @draft.gsub(/\s+/, " ").strip
    return true if compact.length < 80 && compact.match?(/(ald[ıi]k|d[öo]n[üu][şs]\s+yap)/i) && !has_procedure_steps?

    compact.match?(ACK_ONLY) && !has_procedure_steps?
  end

  def has_procedure_steps?
    lines = @draft.lines.map(&:strip).reject(&:blank?)
    numbered = lines.count { |l| l.match?(/\A\d+[.)]\s+\S/) }
    return true if numbered >= 2
    return true if numbered >= 1 && @draft.match?(STEP_LINE)

    # Two imperative-ish sentences with action verbs
    @draft.scan(STEP_LINE).size >= 2
  end

  def overlaps_kb_steps?
    kb_tokens = @articles.flat_map(&:steps).flat_map { |s| SimilarityIndex.tokens(s) }.uniq
    return true if kb_tokens.empty?

    draft_tokens = SimilarityIndex.tokens(@draft)
    (draft_tokens & kb_tokens).size >= 2
  end
end
