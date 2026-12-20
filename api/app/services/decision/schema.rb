# The closed-option decision format shared by every provider. A provider never
# returns free text for a decision: it picks one value per field and reports a
# confidence in [0, 1].
module Decision
  module Schema
    FIELDS = {
      "birim" => %w[teknik_destek garanti_servis siparis_kargo muhasebe_fatura iade_degisim satis_oncesi sikayet diger],
      "cevaplayan" => %w[bot insan],
      "oncelik" => %w[dusuk orta yuksek acil],
      "risk" => %w[var yok],
      "cevap_dokumanda_var_mi" => %w[evet hayir]
    }.freeze
    FIELD_NAMES = FIELDS.keys.freeze

    LABELS = {
      "birim" => {
        "teknik_destek" => "Teknik Destek", "garanti_servis" => "Garanti ve Servis",
        "siparis_kargo" => "Sipariş ve Kargo", "muhasebe_fatura" => "Muhasebe/Fatura",
        "iade_degisim" => "İade ve Değişim", "satis_oncesi" => "Satış Öncesi",
        "sikayet" => "Şikâyet", "diger" => "Diğer"
      },
      "cevaplayan" => { "bot" => "Bot", "insan" => "İnsan" },
      "oncelik" => { "dusuk" => "Düşük", "orta" => "Orta", "yuksek" => "Yüksek", "acil" => "Acil" },
      "risk" => { "var" => "Var", "yok" => "Yok" },
      "cevap_dokumanda_var_mi" => { "evet" => "Evet", "hayir" => "Hayır" }
    }.freeze

    FIELD_TITLES = {
      "birim" => "Birim", "cevaplayan" => "Cevaplayan", "oncelik" => "Öncelik",
      "risk" => "Risk", "cevap_dokumanda_var_mi" => "Cevap dokümanda var mı"
    }.freeze

    PRIORITY_TO_TICKET = { "dusuk" => "low", "orta" => "normal", "yuksek" => "high", "acil" => "urgent" }.freeze

    # JSON Schema handed to generative providers (enum-constrained output).
    LLM_SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: FIELD_NAMES + [ "guven" ],
      properties: FIELDS.to_h { |name, values| [ name, { type: "string", enum: values } ] }.merge(
        "guven" => {
          type: "object",
          additionalProperties: false,
          required: FIELD_NAMES,
          properties: FIELD_NAMES.index_with { { type: "number" } }
        }
      )
    }.freeze

    module_function

    def label(field, value)
      LABELS.dig(field, value) || value
    end

    # Returns a list of human-readable problems; empty means the result conforms.
    def errors(fields, confidences)
      problems = []
      FIELDS.each do |name, values|
        problems << "#{name}: '#{fields[name]}' izinli seçeneklerde yok" unless values.include?(fields[name])
        conf = confidences[name]
        problems << "#{name}: güven skoru yok ya da 0-1 aralığı dışında" unless conf.is_a?(Numeric) && conf >= 0 && conf <= 1
      end
      problems
    end

    def as_json
      FIELDS.map do |name, values|
        { field: name, title: FIELD_TITLES[name], options: values.map { |v| { value: v, label: label(name, v) } } }
      end
    end
  end
end
