# Fictional product line ("Northforge Tools") and support taxonomy used by the
# synthetic demo. No real manufacturer product names are used.
module Catalog
  PRODUCTS = {
    "vc20_drill" => "VC-20 VoltCore 20V Akülü Matkap",
    "pc5_battery" => "PC-5 PowerCell 5Ah Batarya",
    "qc2_charger" => "QC-2 Hızlı Şarj Cihazı",
    "ig115_grinder" => "IG-115 Avuç Taşlama",
    "cs18_saw" => "CS-18 Akülü Daire Testere",
    "lm40_mower" => "LM-40 Akülü Çim Biçme",
    "tb22_toolbox" => "TB-22 Modüler Takım Çantası",
    "sd12_screwdriver" => "SD-12 Akülü Vidalama",
    "id18_impact" => "ID-18 Darbeli Somun Sıkma",
    "rh26_hammer" => "RH-26 Kırıcı Delici",
    "pc2_battery" => "PC-2 PowerCell 2Ah Batarya",
    "pc8_battery" => "PC-8 PowerCell 8Ah Batarya",
    "qc4_charger" => "QC-4 Çiftli Şarj İstasyonu",
    "js65_jigsaw" => "JS-65 Dekupaj Testere",
    "os125_sander" => "OS-125 Eksantrik Zımpara",
    "ag230_grinder" => "AG-230 Büyük Taşlama",
    "hg20_heatgun" => "HG-20 Sıcak Hava Tabancası",
    "wl10_worklight" => "WL-10 Akülü Çalışma Lambası",
    "bs50_bitset" => "BS-50 Matkap Ucu Seti"
  }.freeze

  # Model code, warranty (months) and battery platform per product.
  PRODUCT_SPECS = {
    "vc20_drill" => { model: "VC-20", warranty_months: 24, battery: "20V Li-ion" },
    "pc5_battery" => { model: "PC-5", warranty_months: 24, battery: "20V 5Ah Li-ion" },
    "qc2_charger" => { model: "QC-2", warranty_months: 24, battery: nil },
    "ig115_grinder" => { model: "IG-115", warranty_months: 24, battery: nil },
    "cs18_saw" => { model: "CS-18", warranty_months: 24, battery: "20V Li-ion" },
    "lm40_mower" => { model: "LM-40", warranty_months: 24, battery: "40V (2x20V) Li-ion" },
    "tb22_toolbox" => { model: "TB-22", warranty_months: 24, battery: nil },
    "sd12_screwdriver" => { model: "SD-12", warranty_months: 24, battery: "12V Li-ion" },
    "id18_impact" => { model: "ID-18", warranty_months: 24, battery: "20V Li-ion" },
    "rh26_hammer" => { model: "RH-26", warranty_months: 24, battery: nil },
    "pc2_battery" => { model: "PC-2", warranty_months: 24, battery: "20V 2Ah Li-ion" },
    "pc8_battery" => { model: "PC-8", warranty_months: 24, battery: "20V 8Ah Li-ion" },
    "qc4_charger" => { model: "QC-4", warranty_months: 24, battery: nil },
    "js65_jigsaw" => { model: "JS-65", warranty_months: 24, battery: nil },
    "os125_sander" => { model: "OS-125", warranty_months: 24, battery: nil },
    "ag230_grinder" => { model: "AG-230", warranty_months: 24, battery: nil },
    "hg20_heatgun" => { model: "HG-20", warranty_months: 24, battery: nil },
    "wl10_worklight" => { model: "WL-10", warranty_months: 24, battery: "20V Li-ion" },
    "bs50_bitset" => { model: "BS-50", warranty_months: 24, battery: nil }
  }.freeze

  CATEGORIES = {
    "battery_charging" => "Batarya ve şarj",
    "product_defect" => "Ürün arızası",
    "warranty" => "Garanti ve iade",
    "order_shipping" => "Sipariş ve kargo",
    "spare_parts" => "Yedek parça",
    "usage_howto" => "Kullanım / nasıl yapılır",
    "safety" => "Güvenlik"
  }.freeze

  TEAMS = {
    "battery" => "Batarya ve Şarj Ekibi",
    "warranty" => "Garanti ve İade Ekibi",
    "technical" => "Teknik Destek Ekibi",
    "operations" => "Destek Operasyonları"
  }.freeze

  # Default routing used by triage fallback and shown to the model as context.
  CATEGORY_TEAM = {
    "battery_charging" => "battery",
    "product_defect" => "technical",
    "warranty" => "warranty",
    "order_shipping" => "warranty",
    "spare_parts" => "technical",
    "usage_howto" => "technical",
    "safety" => "technical"
  }.freeze

  module_function

  def as_json
    {
      products: PRODUCTS.map { |code, name| { code: code, name: name }.merge(PRODUCT_SPECS[code] || {}) },
      categories: CATEGORIES.map { |code, name| { code: code, name: name } },
      teams: TEAMS.map { |code, name| { code: code, name: name } }
    }
  end
end
