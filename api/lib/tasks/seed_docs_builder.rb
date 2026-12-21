require "prawn"
require "prawn/table"
require "yaml"

# Renders db/seed_docs/source/*.yml into PDFs (db/seed_docs/pdf). Pure Ruby (Prawn),
# embeds DejaVu Sans so Turkish characters render. Dev-only: the PDFs are committed.
class SeedDocsBuilder
  ROOT = File.expand_path("../../db/seed_docs", __dir__)
  FONT_DIR = File.join(ROOT, "fonts")
  BRAND = "Northforge Tools".freeze
  DISCLAIMER = "SENTETİK / DEMO BELGE. Bu belge hayali bir marka olan Northforge Tools için " \
               "ResolveIQ demo ortamında kullanılmak üzere üretilmiştir; gerçek bir ürünü ya da firmayı tanımlamaz.".freeze
  # Fixed metadata date keeps rebuilt files byte-stable, so the seed's SHA-256 check stays idempotent.
  BUILD_TIME = Time.utc(2026, 12, 1).freeze
  ACCENT = "0F766E".freeze

  def self.build_all(out_dir: File.join(ROOT, "pdf"))
    FileUtils.mkdir_p(out_dir)
    Dir[File.join(ROOT, "source", "*.yml")].sort.map do |path|
      doc = YAML.load_file(path)
      target = File.join(out_dir, "#{doc.fetch('slug')}.pdf")
      File.binwrite(target, new(doc).render)
      target
    end
  end

  def initialize(doc)
    @doc = doc
  end

  def render
    pdf = Prawn::Document.new(page_size: "A4", margin: [ 56, 56, 64, 56 ],
                              info: { Title: @doc["title"], Author: BRAND, Creator: "ResolveIQ docs:build_pdfs",
                                      CreationDate: BUILD_TIME, ModDate: BUILD_TIME })
    pdf.font_families.update("DejaVu" => { normal: File.join(FONT_DIR, "DejaVuSans.ttf"), bold: File.join(FONT_DIR, "DejaVuSans-Bold.ttf") })
    pdf.font "DejaVu", size: 10.5
    pdf.default_leading 3
    cover(pdf)
    Array(@doc["sections"]).each { |section| section(pdf, section) }
    footer(pdf)
    pdf.render
  end

  private

  def cover(pdf)
    pdf.move_down 120
    pdf.text BRAND.upcase, size: 13, style: :bold, color: ACCENT, character_spacing: 2
    pdf.move_down 18
    pdf.text @doc["title"], size: 26, style: :bold, leading: 6
    pdf.move_down 16
    kind = { "manual" => "Kullanım ve Servis Kılavuzu", "policy" => "Politika Belgesi", "catalog" => "Katalog" }[@doc["doc_type"]]
    pdf.text [ kind, "Sürüm #{@doc['version']}" ].compact.join("  ·  "), size: 12, color: "475569"
    pdf.move_down 150
    pdf.bounding_box([ 0, pdf.cursor ], width: pdf.bounds.width) do
      pdf.pad(12) { pdf.indent(12, 12) { pdf.text DISCLAIMER, size: 10, color: "7C2D12", leading: 4 } }
      pdf.stroke_color "FDBA74"
      pdf.stroke_bounds
    end
  end

  def section(pdf, section)
    pdf.start_new_page
    pdf.text section["title"], size: 17, style: :bold, color: ACCENT
    pdf.move_down 12
    Array(section["blocks"]).each { |block| block(pdf, block) }
  end

  def block(pdf, block)
    type, value = block.first
    case type
    when "p" then pdf.text(value.to_s)
    when "bullets" then value.each { |item| pdf.indent(10) { pdf.text "•  #{item}" } }
    when "steps" then steps(pdf, value)
    when "table" then table(pdf, value)
    when "warning"
      pdf.bounding_box([ 0, pdf.cursor ], width: pdf.bounds.width) do
        pdf.pad(8) { pdf.indent(10, 10) { pdf.text "UYARI: #{value}", style: :bold, color: "991B1B" } }
        pdf.stroke_color "FCA5A5"
        pdf.stroke_bounds
      end
    when "troubleshoot"
      pdf.text "Belirti: #{value['symptom']}", style: :bold
      pdf.move_down 4
      pdf.text "Olası nedenler:", color: "475569"
      Array(value["causes"]).each { |cause| pdf.indent(10) { pdf.text "•  #{cause}" } }
      pdf.move_down 4
      pdf.text "Çözüm adımları:", color: "475569"
      steps(pdf, value["steps"])
    when "qa"
      pdf.text "Soru: #{value['q']}", style: :bold
      pdf.text "Cevap: #{value['a']}"
    else raise ArgumentError, "Bilinmeyen blok tipi: #{type}"
    end
    pdf.move_down 12
  end

  def steps(pdf, items)
    Array(items).each_with_index { |item, i| pdf.indent(10) { pdf.text "#{i + 1}. #{item}" } }
  end

  def table(pdf, value)
    rows = [ value["headers"] ] + value["rows"].map { |row| row.map(&:to_s) }
    pdf.table(rows, header: true, width: pdf.bounds.width,
                    cell_style: { size: 9.5, padding: [ 5, 6, 6, 6 ], border_color: "CBD5E1", border_width: 0.5 }) do
      row(0).font_style = :bold
      row(0).background_color = "E2E8F0"
    end
  end

  def footer(pdf)
    total = pdf.page_count
    (2..total).each do |number|
      pdf.go_to_page(number)
      pdf.bounding_box([ 0, -18 ], width: pdf.bounds.width, height: 14) do
        pdf.text "#{BRAND} · #{@doc['short_title']} · Sayfa #{number} / #{total} · Sentetik demo belge", size: 8, color: "64748B", align: :center
      end
    end
  end
end
