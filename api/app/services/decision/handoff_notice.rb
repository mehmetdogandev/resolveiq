module Decision
  # When the bot cannot solve a ticket it still talks to the customer: one short message
  # saying which unit has the ticket now. It promises nothing and states no product facts.
  module HandoffNotice
    SILENT = %w[guard other].freeze # injection attempts and off-topic / spam get no reply
    LINES = {
      "safety" => "Güvenliğiniz için lütfen ürünü kullanmayı bırakın, şarjdan ya da prizden çıkarın ve uzmanımız dönene kadar tekrar çalıştırmayın.",
      "not_in_docs" => "Bu konuda elimdeki ürün belgelerinde kesin bir bilgi bulamadım; size yanlış bilgi vermek istemem.",
      "partial" => "Bu konuda elimdeki ürün belgeleri sorunuzu tam karşılamıyor; size eksik bilgi vermek istemem.",
      "no_draft" => "Bu konuda elimdeki ürün belgelerinde kesin bir bilgi bulamadım; size yanlış bilgi vermek istemem.",
      "risk" => "Bu konu bir uzmanımızın değerlendirmesini gerektiriyor.",
      "customer_followup" => "İsteğiniz üzerine talebinizi bir temsilcimize aktarıyorum.",
      "limit" => "Bu talepte size daha fazla yardımcı olabilmesi için konuyu bir uzmanımıza aktarıyorum."
    }.freeze
    DEFAULT_LINE = "Size en doğru yanıtı verebilmek için konuyu bir uzmanımıza iletiyorum.".freeze

    module_function

    # The specialist should not have to ask for the order either: the hand-off names it.
    def records_line(ticket)
      text = ([ ticket.symptom_text ] + ticket.messages.where(internal: false, author_type: "customer").pluck(:body)).join(" ")
      records = CustomerRecords.call(ticket)
      return nil unless records.found? && CustomerRecords.relevant?(text)

      "Kayıtlarınızda bulduğum sipariş: #{CustomerRecords.line(records.matched.first)}. Bu bilgiyi uzmanımıza da ilettim."
    end

    # understood: the bot's one-sentence summary of this ticket; nil -> it is worked out here.
    def call(ticket:, user:, code:, unit: nil, understood: nil)
      return nil if SILENT.include?(code.to_s)

      last = ticket.messages.where(internal: false).order(:created_at, :id).last
      return nil if last&.origin == "ai_handoff" # already told; do not repeat on a re-run

      understood = Understanding.call(ticket).understood if understood.nil?

      unit_name = Schema::LABELS["birim"][unit.to_s]
      target = unit_name && unit.to_s != "diger" ? "#{unit_name} ekibimize" : "ilgili ekibimize"
      body = [
        "Merhaba #{ticket.customer.name.to_s.split.first},",
        records_line(ticket),
        [ understood.presence || "Talebinizi inceledim.", LINES.fetch(code.to_s, DEFAULT_LINE) ].join(" "),
        "Talebinizi #{target} aktardım; bir uzmanımız en kısa sürede size dönüş yapacak.",
        "— ResolveIQ AI asistanı"
      ].compact.join("\n\n")
      TicketOperations.new(ticket, actor: user).reply!(body: body, internal: false, origin: "ai_handoff", status: ticket.resolved? ? "open" : ticket.status)
    end
  end
end
