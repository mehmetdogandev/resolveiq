require "test_helper"
require Rails.root.join("lib/tasks/seed_docs_builder")

# Document-grounded auto reply. No network: decisions and drafts come from Llm.test_responder.
class DocumentAnswerTest < ActionDispatch::IntegrationTest
  class Provider
    attr_reader :name

    def initialize(fields) = (@name, @fields = "classifier", fields)
    def kind = "test"
    def model_name = "scripted"
    def available? = [ true, nil ]

    def decide(text:, context: {})
      Decision::Result.new(fields: @fields, confidences: @fields.keys.index_with { 0.95 }, provider: "classifier",
                           model: model_name, latency_ms: 1, tokens_in: 0, tokens_out: 0, cost_usd: 0, explanation: {})
    end
  end

  SAFE = { "birim" => "teknik_destek", "cevaplayan" => "insan", "oncelik" => "orta", "risk" => "yok", "cevap_dokumanda_var_mi" => "hayir" }.freeze

  MANUAL = {
    "slug" => "test-pc5", "title" => "PC-5 Test Kılavuzu", "short_title" => "PC-5 Kılavuzu", "version" => "1", "doc_type" => "manual",
    "sections" => [
      { "title" => "1. Ürün Tanıtımı", "blocks" => [ { "p" => "PC-5 PowerCell 20V platformunda kullanılan 5 Ah lityum-iyon bataryadır. " * 6 } ] },
      { "title" => "2. Sorun Giderme", "blocks" => [ { "troubleshoot" => {
        "symptom" => "Soğuk ortamda bekleyen batarya şarj olmuyor, kırmızı LED hızlı yanıp sönüyor",
        "causes" => [ "Batarya sıcaklığı 5 °C'nin altında." ],
        "steps" => [ "Bataryayı şarj cihazından çıkarın.", "Bataryayı oda sıcaklığında en az 1 saat bekletin.", "Kontakları kuru bir bezle silin." ]
      } } ] },
      { "title" => "3. Güvenlik Uyarıları", "blocks" => [ { "p" => "Şişmiş ya da duman çıkaran bataryayı şarj etmeyin, hemen şarj cihazından çıkarın ve destek ekibine ulaşın." } ] }
    ]
  }.freeze

  setup do
    seed!
    @pdf = SeedDocsBuilder.new(MANUAL).render
    @document, = DocumentIngestor.call(bytes: @pdf, filename: "test-pc5.pdf", title: MANUAL["title"], short_title: "PC-5 Kılavuzu", product: "pc5_battery")
    AiSettings.update!({ "decision_flow" => "new", "decision_chain" => %w[classifier] })
    login_as agent_email
  end

  def new_ticket(subject, description, product: "pc5_battery")
    TicketOperations.create!({ subject: subject, description: description, customer_id: Customer.first.id, channel: "web", product: product }, actor: nil)
  end

  def triage(ticket, fields: SAFE)
    with_stub(Decision::Providers, :build, ->(_name) { Provider.new(fields) }) { api_post "/tickets/#{ticket.id}/triage" }
    assert_response :created, response.body
    json
  end

  # coverage/verify/answer scripted per task; ids are read from the prompt so steps point at real passages.
  def respond(coverage: "tam", confidence: 0.95, verify: "evet", unsupported: [], steps: [ "Bataryayı şarj cihazından çıkarın.", "Bataryayı oda sıcaklığında en az 1 saat bekletin." ], questions: [])
    @tasks = []
    Llm.test_responder = lambda do |task, prompt|
      @tasks << task
      ids = JSON.parse(prompt)["parcalar"].to_a.map { |p| p["id"] }
      case task
      when "doc_understand"
        { anlasilan: "Bataryanızın şarj olmadığını anlıyorum.", bilgi_gerekli: questions.any? ? "evet" : "hayir", sorular: questions }
      when "doc_coverage" then { kapsam: coverage, guven: confidence, parca_idleri: ids.first(1), eksik: coverage == "tam" ? "" : "başka marka batarya uyumu" }
      when "doc_answer" then { giris: "Batarya soğukta koruma gereği şarj olmaz.", adimlar: steps.map { |s| { metin: s, parca_id: ids.first } } }
      when "doc_verify" then { destek: verify, guven: 0.9, desteklenmeyen: unsupported }
      end
    end
  end

  COLD = [ "Soğukta batarya şarj olmuyor", "PC-5 batarya gece arabada kaldı, şarj cihazında kırmızı LED hızlı yanıp sönüyor, şarj olmuyor." ].freeze

  test "pdf text is extracted page by page and every passage keeps its page number" do
    assert_equal 4, @document.page_count
    chunk = @document.chunks.find { |c| c.content.include?("oda sıcaklığında") }
    assert_equal 3, chunk.page_number, "cover is page 1, section 2 starts on page 3"
    assert_equal "2. Sorun Giderme", chunk.section_title
    assert_equal "[PC-5 Kılavuzu, s.3]", chunk.citation
    assert chunk.content.include?("°C"), "Turkish and special characters survive"
    assert @document.chunks.none? { |c| c.content.include?("Sentetik demo belge") }, "running footer is stripped"
    assert_equal Digest::SHA256.hexdigest(@pdf), @document.sha256
  end

  test "document seed is idempotent: the same bytes are never stored twice" do
    dir = Dir.mktmpdir
    File.binwrite(File.join(dir, "test-pc5.pdf"), @pdf)
    File.binwrite(File.join(dir, "other.pdf"), SeedDocsBuilder.new(MANUAL.merge("title" => "Başka Belge")).render)
    first = DocumentSeed.run!(dir: dir)
    assert_equal 1, first[:created], "one is already stored, one is new"
    again = DocumentSeed.run!(dir: dir)
    assert_equal 0, again[:created]
    assert_equal 2, ProductDocument.count
  ensure
    FileUtils.remove_entry(dir) if dir
  end

  test "a fully covered, verified answer is sent with page citations and the ticket waits for the customer" do
    respond
    ticket = new_ticket(*COLD)
    body = triage(ticket)
    assert_equal true, body["auto_sent"]
    assert_equal %w[doc_coverage doc_answer doc_verify], @tasks
    message = ticket.messages.where(origin: "ai_auto").last
    assert_includes message.body, "1. Bataryayı şarj cihazından çıkarın. [PC-5 Kılavuzu, s.3]"
    assert_includes message.body, "AI asistanı tarafından ürün belgelerine dayanarak"
    assert_includes message.body, "temsilci"
    assert_equal "pending", ticket.reload.status
    decision = body["decision"]
    assert_equal "bot", decision.dig("fields", "cevaplayan")
    assert_equal "sent", decision.dig("answer", "outcome")
    assert_equal 3, decision.dig("answer", "chunks", 0, "page_number")
    assert_equal %w[records retrieval coverage confidence draft quality_gate verification sent], decision.dig("answer", "checks").map { |c| c["name"] }
    log = AuditLog.where(action: "ticket.auto_replied").last
    assert_equal "tam", log.metadata.dig("coverage", "kapsam")
    assert_equal "succeeded", AgentRun.where(agent_type: "reply_draft").last.status
  end

  test "a question that is not in the documents goes to a human and nothing is sent" do
    respond(coverage: "hayir")
    ticket = new_ticket("Başka marka batarya", "PC-5 yerine başka marka batarya ve şarj cihazı kullanabilir miyim, uyumlu mu?")
    body = triage(ticket)
    assert_equal false, body["auto_sent"]
    assert_equal %w[doc_coverage doc_understand], @tasks, "no draft is written when the documents do not cover the question"
    assert ticket.messages.where(origin: "ai_auto").none?
    assert_equal "insan", body.dig("decision", "fields", "cevaplayan")
    assert_equal "not_in_docs", body.dig("decision", "answer", "reason_code")
    assert_match(/\ABelgelerde bulunamadı: /, body.dig("decision", "handoff_reasons").last)
    assert_equal "needs_human", AgentRun.where(agent_type: "reply_draft").last.status
    assert AuditLog.where(action: "ticket.handed_to_human").exists?
  end

  test "a safety ticket goes to a human even when the documents contain an answer" do
    respond
    ticket = new_ticket("Batarya şişti", "PC-5 batarya şarj cihazında şişti ve duman çıktı, şarj olmuyor kırmızı LED yanıp sönüyor.")
    body = triage(ticket)
    assert_equal false, body["auto_sent"]
    assert_empty @tasks & %w[doc_coverage doc_answer doc_verify], "the answer line is never asked for a risky ticket"
    assert ticket.messages.where(origin: "ai_auto").none?
    assert_equal "safety", body.dig("decision", "answer", "reason_code")
    assert_match(/\AGüvenlik riski: /, body.dig("decision", "handoff_reasons").first)
    assert_equal "pending_review", body.dig("decision", "status")
  end

  test "a draft with an unsupported claim is not sent; the specialist keeps it as a suggestion" do
    respond(verify: "hayir", unsupported: [ "Bataryanız ücretsiz değiştirilecektir" ])
    ticket = new_ticket(*COLD)
    body = triage(ticket)
    assert_equal false, body["auto_sent"]
    assert ticket.messages.where(origin: "ai_auto").none?
    assert_equal "verification_failed", body.dig("decision", "answer", "reason_code")
    assert_match(/Doğrulama başarısız/, body.dig("decision", "handoff_reasons").last)
    assert body.dig("decision", "draft_run", "output", "draft_reply").present?, "draft stays as a suggestion"
    assert_equal "open", ticket.reload.status
  end

  test "partial coverage and low confidence both hand off; steps pointing outside the passages are dropped" do
    respond(coverage: "kismen", confidence: 0.5)
    body = triage(new_ticket(*COLD))
    assert_equal "partial", body.dig("decision", "answer", "reason_code")
    assert_equal false, body["auto_sent"]

    respond(confidence: 0.6)
    body = triage(new_ticket(*COLD))
    assert_equal "low_confidence", body.dig("decision", "answer", "reason_code")
    assert_match(/Bot emin değil/, body.dig("decision", "handoff_reasons").last)

    Llm.test_responder = lambda do |task, prompt|
      case task
      when "doc_coverage" then { kapsam: "tam", guven: 0.95, parca_idleri: [], eksik: "" }
      when "doc_answer" then { giris: "x", adimlar: [ { metin: "Uydurma adım.", parca_id: 999_999 } ] }
      end
    end
    body = triage(new_ticket(*COLD))
    assert_equal "no_draft", body.dig("decision", "answer", "reason_code")
  end

  test "a customer who asks for a person goes to a person and is told so" do
    respond
    ticket = new_ticket(*COLD)
    assert_equal true, triage(ticket)["auto_sent"]

    api_post "/tickets/#{ticket.id}/customer_reply", params: { body: "Denedim olmadı, bir temsilciyle görüşmek istiyorum." }
    assert_response :created
    assert_equal "open", ticket.reload.status
    decision = ticket.decisions.recent.first
    assert_equal "pending_review", decision.status
    assert_match(/temsilci istedi/, decision.handoff_reasons.last)
    notice = ticket.messages.order(:id).last
    assert_equal "ai_handoff", notice.origin
    assert_match(/aktar/, notice.body)
    assert_equal 1, ticket.messages.where(origin: "ai_auto").count
  end

  test "the bot keeps the conversation: a follow-up question is answered from the documents again" do
    respond
    ticket = new_ticket(*COLD)
    assert_equal true, triage(ticket)["auto_sent"]

    with_stub(Decision::Providers, :build, ->(_name) { Provider.new(SAFE) }) do
      api_post "/tickets/#{ticket.id}/customer_reply", params: { body: "Peki bataryayı kaç derecede şarj etmeliyim?" }
    end
    assert_response :created
    assert_equal 2, ticket.messages.where(origin: "ai_auto").count
    assert_equal "pending", ticket.reload.status
    assert_equal "sent", ticket.decisions.recent.first.answer["outcome"]
  end

  test "the bot stops after its reply limit; the ticket goes to a person" do
    AiSettings.update!({ "auto_reply_max_per_ticket" => "1" })
    respond
    ticket = new_ticket(*COLD)
    assert_equal true, triage(ticket)["auto_sent"]

    with_stub(Decision::Providers, :build, ->(_name) { Provider.new(SAFE) }) do
      api_post "/tickets/#{ticket.id}/customer_reply", params: { body: "Bir sorum daha var, şarj süresi ne kadar?" }
    end
    assert_response :created
    assert_equal 1, ticket.messages.where(origin: "ai_auto").count
    assert_equal "limit", ticket.decisions.recent.first.answer["reason_code"]
    assert_equal "ai_handoff", ticket.messages.order(:id).last.origin
  end

  test "an unanswered bot reply closes the ticket after the timer; the customer can confirm earlier or reopen" do
    respond
    ticket = new_ticket(*COLD)
    triage(ticket)
    get "/api/v1/tickets/#{ticket.id}", headers: { "Origin" => ORIGIN }
    assert json.dig("ticket", "auto_resolve_at").present?
    assert_equal "pending", ticket.reload.status

    travel_to(6.minutes.from_now) { get "/api/v1/tickets/#{ticket.id}", headers: { "Origin" => ORIGIN } }
    assert_equal "resolved", ticket.reload.status
    assert AuditLog.where(action: "ticket.auto_resolved", target_id: ticket.id).exists?

    with_stub(Decision::Providers, :build, ->(_name) { Provider.new(SAFE) }) do
      api_post "/tickets/#{ticket.id}/customer_reply", params: { body: "Sorun tekrar başladı, kaç derecede şarj etmeliyim?" }
    end
    assert_not_equal "resolved", ticket.reload.status

    api_post "/tickets/#{ticket.id}/customer_resolve"
    assert_response :success
    assert_equal "resolved", ticket.reload.status
  end

  test "decide again in draft mode puts the verified answer in the reply box instead of sending it" do
    respond
    ticket = new_ticket(*COLD)
    with_stub(Decision::Providers, :build, ->(_name) { Provider.new(SAFE) }) { api_post "/tickets/#{ticket.id}/triage?mode=draft" }
    assert_response :created, response.body
    assert_equal false, json["auto_sent"]
    assert_equal "draft", json.dig("decision", "answer", "outcome")
    assert_match(/Kılavuzu, s\./, json.dig("decision", "answer", "reply_body"))
    assert ticket.messages.where(origin: "ai_auto").none?
  end

  test "a ticket the bot cannot answer is routed and the customer is told which unit has it" do
    respond(coverage: "hayir")
    ticket = new_ticket(*COLD)
    body = triage(ticket)
    assert_equal false, body["auto_sent"]
    notice = ticket.messages.order(:id).last
    assert_equal "ai_handoff", notice.origin
    assert_match(/ekibimize aktardım/, notice.body)
  end

  test "before giving up the bot asks the customer for what it needs, then solves the ticket with the answer" do
    respond(coverage: "hayir", questions: [ "Hangi şarj cihazını kullanıyorsunuz?", "LED hangi renkte yanıyor?" ])
    ticket = new_ticket("Şarj olmuyor", "Bataryam şarj olmuyor.")
    body = triage(ticket)
    assert_equal false, body["auto_sent"]
    assert_equal "asked", body.dig("decision", "answer", "outcome")
    assert_equal false, body.dig("decision", "handed_off")
    question = ticket.messages.order(:id).last
    assert_equal "ai_question", question.origin
    assert_match(/Bataryanızın şarj olmadığını anlıyorum/, question.body)
    assert_match(/1\. Hangi şarj cihazını/, question.body)
    assert_equal "pending", ticket.reload.status
    get "/api/v1/tickets/#{ticket.id}", headers: { "Origin" => ORIGIN }
    assert_nil json.dig("ticket", "auto_resolve_at"), "a question does not start the close timer"

    respond # now the documents cover it
    with_stub(Decision::Providers, :build, ->(_name) { Provider.new(SAFE) }) do
      api_post "/tickets/#{ticket.id}/customer_reply", params: { body: "QC-2 kullanıyorum, kırmızı LED hızlı yanıp sönüyor, soğukta kaldı ve şarj olmadı." }
    end
    assert_response :created
    assert_equal 1, ticket.messages.where(origin: "ai_auto").count, "'olmadı' in an answer to a question is not a request for a person"
    assert_equal "sent", ticket.decisions.recent.first.answer["outcome"]
  end

  test "the bot asks at most twice; then the unit gets the ticket with the bot's summary" do
    ENV["AUTO_CLARIFY_MAX"] = "1"
    respond(coverage: "hayir", questions: [ "Hangi ürün?" ])
    ticket = new_ticket("Çalışmıyor", "Ürün çalışmıyor.")
    assert_equal "asked", triage(ticket).dig("decision", "answer", "outcome")

    with_stub(Decision::Providers, :build, ->(_name) { Provider.new(SAFE) }) do
      api_post "/tickets/#{ticket.id}/customer_reply", params: { body: "Bilmiyorum, hediye geldi." }
    end
    assert_equal 1, ticket.messages.where(origin: "ai_question").count
    notice = ticket.messages.order(:id).last
    assert_equal "ai_handoff", notice.origin
    assert_match(/Bataryanızın şarj olmadığını anlıyorum/, notice.body, "the hand-off message carries the bot's summary, not a canned line only")
  ensure
    ENV.delete("AUTO_CLARIFY_MAX")
  end

  test "the bot looks the customer's order up itself; records are scoped to that customer" do
    customer = Customer.first
    other = Customer.second
    mine = Order.create!(customer: customer, product: "pc5_battery", number: "NF-2026-000777", status: "delivered",
                         ordered_at: 40.days.ago, shipped_at: 39.days.ago, delivered_at: 37.days.ago, carrier: "Northforge Kargo",
                         tracking_number: "NFK0000000777", invoice_number: "NFT20260000777")
    Order.create!(customer: other, product: "pc5_battery", number: "NF-2026-000888", status: "delivered",
                  ordered_at: 9.days.ago, delivered_at: 6.days.ago)

    prompts = {}
    respond
    scripted = Llm.test_responder
    Llm.test_responder = ->(task, prompt) { prompts[task] = JSON.parse(prompt); scripted.call(task, prompt) }
    ticket = new_ticket("İade", "Aldığım PC-5 bataryayı iade edebilir miyim? Sipariş numaramı bulamıyorum.")
    body = triage(ticket)

    records = body.dig("decision", "answer", "records")
    assert_equal "musteri_siparisleri", records["tool"]
    assert_equal [ mine.number ], records["matched"].map { |o| o["number"] }, "only this customer's order"
    facts = prompts.dig("doc_coverage", "musteri_kayitlari")
    assert_equal "NF-2026-000777", facts.first["siparis_no"]
    assert_equal 37, facts.first["teslimden_gecen_gun"], "the system does the date arithmetic"
    assert_no_match(/000888/, prompts.to_json)

    reply = ticket.messages.where(origin: "ai_auto").last.body
    assert_match(/Kayıtlarınızda bulduğum sipariş:\n- NF-2026-000777/, reply)
    assert_match(/37 gün önce/, reply)

    # A number that belongs to someone else is not looked up.
    other_ticket = new_ticket("Sipariş", "NF-2026-000888 numaralı siparişim nerede?", product: nil)
    found = Decision::CustomerRecords.call(other_ticket)
    assert_empty found.matched
    assert_match(/kayıtlarında yok/, found.note)
  end

  test "a partly covered question gets the covered part and stays open for the unit" do
    respond(coverage: "kismen")
    ticket = new_ticket(*COLD)
    body = triage(ticket)
    assert_equal true, body["auto_sent"]
    assert_equal true, body.dig("decision", "answer", "partial")
    assert_match(/belgelerimizde yer almıyor/, ticket.messages.where(origin: "ai_auto").last.body)
    assert_equal "open", ticket.reload.status
  end

  test "deciding again on a ticket the bot just answered keeps the sent answer" do
    respond
    ticket = new_ticket(*COLD)
    first = triage(ticket)
    assert_equal true, first["auto_sent"]

    again = triage(ticket)
    assert_equal true, again["auto_sent"]
    assert_equal first.dig("decision", "id"), again.dig("decision", "id")
    assert_equal "sent", again.dig("decision", "answer", "outcome")
    assert_equal 1, ticket.messages.where(origin: "ai_auto").count
    assert_equal "pending", ticket.reload.status
  end

  test "a new ticket is answered by the bot on creation, without anyone opening it" do
    ENV["AUTO_DECIDE_ON_CREATE"] = "1"
    respond
    with_stub(Decision::Providers, :build, ->(_name) { Provider.new(SAFE) }) do
      api_post "/tickets", params: { ticket: { subject: COLD[0], description: COLD[1], customer_id: Customer.first.id, channel: "web", product: "pc5_battery" } }
    end
    assert_response :created, response.body
    ticket = Ticket.find(json.dig("ticket", "id"))
    assert_equal 1, ticket.messages.where(origin: "ai_auto").count
    assert_equal "pending", ticket.reload.status
    assert_equal "sent", ticket.decisions.last.answer["outcome"]
  ensure
    ENV.delete("AUTO_DECIDE_ON_CREATE")
  end

  test "open tickets nobody decided on are worked through in batches" do
    respond
    2.times { new_ticket(*COLD) }
    before = Decision::AutoRunner.pending.count
    with_stub(Decision::Providers, :build, ->(_name) { Provider.new(SAFE) }) { api_post "/ai/answer_pending", params: { limit: 2 } }
    assert_response :success
    assert_equal 2, response.parsed_body["processed"]
    # Oldest first, so these are seed tickets: each one is either answered or handed off with a reason.
    assert(response.parsed_body["results"].all? { |r| r["auto_sent"] || r["reason"].present? })
    assert_equal before - 2, response.parsed_body["remaining"]
  end

  test "the manager can switch automatic replies off; a person cannot label a message as bot-sent" do
    AiSettings.update!({ "auto_reply_enabled" => "0" })
    respond
    ticket = new_ticket(*COLD)
    body = triage(ticket)
    assert_equal false, body["auto_sent"]
    assert ticket.messages.where(origin: "ai_auto").none?

    api_post "/tickets/#{ticket.id}/messages", params: { message: { body: "elle yazıldı", origin: "ai_auto" } }
    assert_response :created
    assert_equal "manual", ticket.messages.last.origin
  end

  test "only managers upload; type, magic bytes and duplicates are checked; an upload is searchable at once" do
    file = Tempfile.new([ "kilavuz", ".pdf" ], binmode: true)
    file.write(SeedDocsBuilder.new(MANUAL.merge("title" => "Yeni Kılavuz", "sections" => MANUAL["sections"] + [
      { "title" => "4. Zincir Yağlama", "blocks" => [ { "steps" => [ "Zincir yağı haznesini açın.", "Hazneyi işaret çizgisine kadar doldurun." ] } ] }
    ])).render)
    file.flush
    upload = ->(path, type, extra = {}) { post "/api/v1/documents", params: { file: Rack::Test::UploadedFile.new(path, type), product: "cs18_saw", doc_type: "manual" }.merge(extra), headers: default_headers }

    upload.call(file.path, "application/pdf")
    assert_response :forbidden, "agents cannot upload"

    api_delete "/auth/logout"
    login_as manager_email
    fake = Tempfile.new([ "sahte", ".pdf" ])
    fake.write("bu bir pdf degil")
    fake.flush
    upload.call(fake.path, "application/pdf")
    assert_response :unprocessable_content
    assert_equal "invalid_document", json["code"]
    upload.call(file.path, "text/plain")
    assert_response :bad_request

    upload.call(file.path, "application/pdf", title: "CS-18 Zincir Kılavuzu", short_title: "CS-18 Zincir")
    assert_response :created, response.body
    assert_equal "cs18_saw", json.dig("document", "product")
    assert_operator json.dig("document", "chunk_count"), :>, 0
    assert_equal manager_name, json.dig("document", "uploaded_by")
    hit = DocumentRetriever.search("zincir yağı haznesi nasıl doldurulur", product: "cs18_saw").first
    assert_equal "[CS-18 Zincir, s.5]", hit.chunk.citation

    upload.call(file.path, "application/pdf")
    assert_response :conflict

    api_get "/documents"
    assert_response :ok
    assert_equal 2, json["documents"].size
    assert json["documents"].none? { |d| d.key?("data") }
    get "/api/v1/documents/#{@document.id}/file", headers: default_headers
    assert_response :ok
    assert_equal "application/pdf", response.media_type
    assert response.body.b.start_with?("%PDF-")
  ensure
    file&.close!
    fake&.close!
  end

  def manager_name = User.find_by!(email: manager_email).name
end
