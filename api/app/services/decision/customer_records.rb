module Decision
  # The bot's read-only window into the customer's own records. It is a tool, not free SQL:
  # a fixed, parameterised query that is always scoped to the ticket's customer, so customer
  # text can never make the model read someone else's data or another table.
  #   musteri_siparisleri(customer_id, siparis_no?, urun?) -> orders
  # Dates are turned into facts here ("delivered 213 days ago", "in warranty until ...") so the
  # model never does date arithmetic.
  class CustomerRecords
    TOOL = "musteri_siparisleri".freeze
    ORDER_NUMBER = /NF[-\s]?\d{4}[-\s]?\d{4,7}/i
    # Topics where the customer's order matters; elsewhere the records stay out of the reply.
    RELEVANT = /sipariş|siparis|kargo|teslim|iade|değiş|degis|garanti|fatura|takip|satın al|aldım|aldığım|gelmedi|ulaşmadı|gönderi/i

    Result = Struct.new(:matched, :total, :query, :note, keyword_init: true) do
      def found? = matched.any?
      def facts = matched.map { |order| CustomerRecords.fact(order) }

      def as_json(*)
        { "tool" => TOOL, "query" => query, "matched" => matched.map { |o| o.as_api_json.as_json }, "total_orders" => total, "note" => note }
      end
    end

    def self.call(ticket) = new(ticket).call

    # What the model is given: plain Turkish keys, computed values, no ids.
    def self.fact(order)
      {
        siparis_no: order.number, urun: order.product_name, adet: order.quantity, durum: order.status_label,
        siparis_tarihi: date(order.ordered_at), kargoya_verilme: date(order.shipped_at), teslim_tarihi: date(order.delivered_at),
        teslimden_gecen_gun: order.days_since_delivery, kargo_firmasi: order.carrier, kargo_takip_no: order.tracking_number,
        fatura_no: order.invoice_number, garanti_bitis: date(order.warranty_until),
        garanti_devam_ediyor: order.in_warranty.nil? ? nil : (order.in_warranty ? "evet" : "hayır")
      }.compact
    end

    MONTHS = %w[Ocak Şubat Mart Nisan Mayıs Haziran Temmuz Ağustos Eylül Ekim Kasım Aralık].freeze
    def self.date(time) = time && "#{time.day} #{MONTHS[time.month - 1]} #{time.year}"

    # One line per order for the customer-facing message. Written by the system, not the model.
    def self.line(order)
      parts = [ "#{order.number} · #{order.product_name || 'ürün'}", "sipariş: #{date(order.ordered_at)}" ]
      if order.delivered_at
        parts << "teslim: #{date(order.delivered_at)} (#{order.days_since_delivery} gün önce)"
      else
        parts << "durum: #{order.status_label}"
      end
      parts << "kargo: #{order.carrier}, takip no #{order.tracking_number}" if order.tracking_number && !order.delivered_at
      parts.join(" · ")
    end

    def initialize(ticket)
      @ticket = ticket
    end

    def call
      orders = @ticket.customer.orders.recent.to_a
      numbers = text.scan(ORDER_NUMBER).map { |n| n.upcase.gsub(/\s/, "-").squeeze("-") }
      product = @ticket.product.presence || mentioned_product
      note = nil

      matched =
        if numbers.any?
          found = orders.select { |o| numbers.include?(o.number) }
          note = "Yazılan sipariş numarası (#{numbers.first}) bu müşterinin kayıtlarında yok." if found.empty?
          found
        elsif product
          found = orders.select { |o| o.product == product }
          note = "Bu müşterinin #{Catalog::PRODUCTS[product]} için sipariş kaydı yok." if found.empty?
          found
        else
          []
        end
      # Nothing specific to go on: the most recent orders are the likely subject.
      matched = orders.first(numbers.any? || product ? 0 : 3) if matched.empty?

      query = [ "müşteri ##{@ticket.customer_id}", ("sipariş no #{numbers.join(', ')}" if numbers.any?),
                ("ürün #{Catalog::PRODUCTS[product]}" if product && numbers.empty?) ].compact.join(", ")
      Result.new(matched: matched.first(3), total: orders.size, query: query, note: note)
    end

    def self.relevant?(text) = text.to_s.match?(RELEVANT)

    private

    def text
      @text ||= ([ @ticket.symptom_text ] + @ticket.messages.where(internal: false, author_type: "customer").pluck(:body)).join(" ")
    end

    # "WL-10 lambanın..." -> wl10_worklight, from the model codes in the catalog.
    def mentioned_product
      hits = Catalog::PRODUCT_SPECS.select do |_, spec|
        model = spec[:model].to_s
        model.present? && text.match?(/(?<![\p{L}\d])#{Regexp.escape(model).gsub('\-', '[\s-]?')}(?![\p{L}\d])/i)
      end.keys
      hits.size == 1 ? hits.first : nil
    end
  end
end
