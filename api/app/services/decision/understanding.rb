module Decision
  # Before the bot gives up on a ticket it has to understand it. One closed-schema call:
  #   anlasilan      - what the customer is asking, in one sentence addressed to them
  #   bilgi_gerekli  - would more detail from the customer make this solvable from the documents?
  #   sorular        - the 1-3 concrete things to ask (product model, symptom, LED state, order no...)
  # The bot asks at most AUTO_CLARIFY_MAX times per ticket; after that the ticket goes to a unit
  # with the summary, so the specialist does not start from zero.
  module Understanding
    Result = Struct.new(:understood, :needs_info, :questions, :call, keyword_init: true)

    SCHEMA = {
      type: "object", additionalProperties: false, required: %w[anlasilan bilgi_gerekli sorular],
      properties: {
        anlasilan: { type: "string" },
        bilgi_gerekli: { type: "string", enum: %w[evet hayir] },
        sorular: { type: "array", items: { type: "string" } }
      }
    }.freeze

    SYSTEM = <<~PROMPT.freeze
      Bir el aletleri firmasının (Northforge Tools) destek asistanısın. Görevin müşterinin talebini ANLAMAK.
      Çözüm önerme, adım yazma, söz verme, süre / ücret / garanti sonucu bildirme. Yalnızca şemayı doldur.
      anlasilan: Müşterinin ne yaşadığını ya da ne istediğini, onun yazdıklarına dayanarak, müşteriye hitap eden
        TEK bir cümleyle özetle (ör. "PC-5 bataryanızın şarj cihazına takıldığında hiç ışık yakmadığını anlıyorum.").
        Yazmadığı bir ayrıntıyı ekleme. Selamlama ve isim yazma.
      bilgi_gerekli:
        - evet: talebi çözmek için müşteriden öğrenilmesi gereken somut bir bilgi eksik (hangi ürün / model,
          belirtinin tam hali, LED ya da hata durumu, ne zaman başladı, ne denendi, sipariş numarası, satın alma tarihi...)
        - hayir: talep yeterince açık; daha fazla soru sormak müşteriyi oyalamaktan başka işe yaramaz
          (ör. konu belgelerde hiç yok, ya da müşteri bir karar / onay / istisna istiyor).
      sorular: bilgi_gerekli "evet" ise müşteriye sorulacak 1-3 kısa ve somut soru. Müşterinin zaten yazdığı
        bir bilgiyi tekrar sorma. Daha önce sorulmuş bir soruyu tekrar sorma. "hayir" ise boş bırak.
      "musteri_kayitlari" sistemin bu müşteri için kendi bulduğu sipariş kayıtlarıdır. Orada yazan hiçbir şeyi
      (sipariş numarası, sipariş / teslim tarihi, ürün, kargo takip no) müşteriye SORMA; bunları zaten biliyorsun.
      Kayıt boşsa ve konu bir siparişle ilgiliyse sipariş numarasını sorabilirsin.
      "belgede_eksik" alanı belgelerin neyi karşılamadığını, "urun_belgeleri" hangi ürünlerin belgesi olduğunu gösterir;
      müşteri ürün belirtmediyse hangi ürün olduğunu sor.
    PROMPT

    module_function

    def max_questions = Integer(ENV.fetch("AUTO_CLARIFY_MAX", 2))
    def asked(ticket) = ticket.messages.where(origin: "ai_question").count
    def may_ask?(ticket) = asked(ticket) < max_questions

    # Customer and bot turns, oldest first, as plain text for a prompt.
    def transcript(ticket, limit: 2400)
      lines = ticket.messages.where(internal: false).order(:created_at, :id).map do |m|
        "#{m.by_customer? ? 'Müşteri' : 'Destek'}: #{m.body.to_s.squish.truncate(600)}"
      end
      lines = [ "Müşteri: #{ticket.symptom_text}" ] if lines.empty?
      PiiScrubber.call("Konu: #{ticket.subject}\n#{lines.join("\n")}", limit: limit)
    end

    def call(ticket, missing: nil, records: nil)
      records = (found = CustomerRecords.call(ticket)).found? ? found.facts : [] if records.nil?
      payload = {
        konusma: transcript(ticket), urun: ticket.product_name, belgede_eksik: missing.to_s, musteri_kayitlari: records,
        urun_belgeleri: ProductDocument.published.where.not(product: nil).distinct.pluck(:short_title).first(12),
        soru_hakki: may_ask?(ticket) ? "var" : "yok"
      }
      result = Llm.decide(task: "doc_understand", system: SYSTEM, prompt: payload.to_json, schema: SCHEMA,
                          fallback: -> { { anlasilan: "", bilgi_gerekli: "hayir", sorular: [] } })
      data = result.data.deep_stringify_keys
      questions = Array(data["sorular"]).map { |q| q.to_s.squish.truncate(220) }.reject(&:blank?).first(3)
      Result.new(understood: data["anlasilan"].to_s.squish.truncate(320),
                 needs_info: data["bilgi_gerekli"] == "evet" && questions.any? && may_ask?(ticket),
                 questions: questions, call: result)
    rescue Llm::Error, Llm::Unavailable, ProviderError
      Result.new(understood: "", needs_info: false, questions: [], call: nil)
    end
  end
end
