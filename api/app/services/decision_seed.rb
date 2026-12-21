# Seed for the decision layer: units, extra agents/customers, policy & how-to
# knowledge articles, 300+ labeled requests with a fixed train/validation/test
# split, and a trained classifier. Everything is synthetic.
# run! is idempotent; reset! wipes only decision-layer data and rebuilds it.
module DecisionSeed
  DATA_DIR = Rails.root.join("db/seeds/decision")

  DEPARTMENTS = [
    [ "teknik_destek", "Teknik Destek", "Arıza belirtileri, kullanım ve ayar soruları.", 240, "technical" ],
    [ "garanti_servis", "Garanti ve Servis", "Garanti kapsamı, servis başvurusu ve onarım takibi.", 480, "warranty" ],
    [ "siparis_kargo", "Sipariş ve Kargo", "Sipariş durumu, teslimat, adres ve kargo sorunları.", 240, "operations" ],
    [ "muhasebe_fatura", "Muhasebe/Fatura", "Fatura, ödeme, tahsilat ve para iadesi.", 480, "operations" ],
    [ "iade_degisim", "İade ve Değişim", "Cayma, iade ve ürün değişimi süreçleri.", 480, "warranty" ],
    [ "satis_oncesi", "Satış Öncesi", "Ürün seçimi, uyumluluk, fiyat ve teklif soruları.", 240, "operations" ],
    [ "sikayet", "Şikâyet", "Memnuniyetsizlik, hukuki ve itibar riski taşıyan talepler.", 60, "operations" ],
    [ "diger", "Diğer", "Spam, konu dışı ya da sınıflandırılamayan talepler; her zaman insan inceler.", 1440, "operations" ]
  ].freeze

  # Existing demo users get a unit; six more agents are added (10 agents + 1 manager in total).
  EXISTING_AGENTS = {
    "selin@resolveiq.demo" => [ "sikayet", %w[eskalasyon kurumsal], %w[tr en] ],
    "burak@resolveiq.demo" => [ "teknik_destek", %w[batarya şarj], %w[tr] ],
    "ayse@resolveiq.demo" => [ "garanti_servis", %w[garanti servis], %w[tr en] ],
    "emre@resolveiq.demo" => [ "teknik_destek", %w[matkap taşlama güvenlik], %w[tr] ]
  }.freeze

  NEW_AGENTS = [
    [ "Derya Tunç", "derya@resolveiq.demo", "operations", "Sipariş ve Kargo Uzmanı", "siparis_kargo", %w[kargo teslimat], %w[tr] ],
    [ "Kaan Özer", "kaan@resolveiq.demo", "operations", "Muhasebe Uzmanı", "muhasebe_fatura", %w[fatura tahsilat], %w[tr] ],
    [ "Melis Akın", "melis@resolveiq.demo", "warranty", "İade ve Değişim Uzmanı", "iade_degisim", %w[iade değişim], %w[tr en] ],
    [ "Okan Sezer", "okan@resolveiq.demo", "operations", "Satış Danışmanı", "satis_oncesi", %w[ürün teklif kurumsal], %w[tr en de] ],
    [ "Pınar Güler", "pinar@resolveiq.demo", "operations", "Müşteri İlişkileri Uzmanı", "sikayet", %w[şikâyet eskalasyon], %w[tr] ],
    [ "Tuna Eren", "tuna@resolveiq.demo", "warranty", "Servis Koordinatörü", "garanti_servis", %w[servis onarım], %w[tr] ],
    [ "Nazlı Çakır", "nazli@resolveiq.demo", "operations", "Destek Uzmanı", "diger", %w[genel], %w[tr en] ]
  ].freeze

  CUSTOMERS = [
    [ "Arda Kılıç", "arda.kilic@example.com", "Kılıç Doğrama", "pro", "Denizli", "whatsapp", false ],
    [ "Beril Soylu", "beril.soylu@example.net", nil, "standard", "İstanbul", "email", false ],
    [ "Can Ateş", "can.ates@example.com", "Ateş İnşaat A.Ş.", "enterprise", "Ankara", "email", true ],
    [ "Dilek Yaman", "dilek.yaman@example.net", nil, "standard", "Mersin", "sms", false ],
    [ "Erdem Korkmaz", "erdem.korkmaz@example.com", "Korkmaz Tesisat", "pro", "Gaziantep", "whatsapp", false ],
    [ "Fatma Özkan", "fatma.ozkan@example.net", nil, "standard", "Manisa", "web", false ],
    [ "Gökhan Tekin", "gokhan.tekin@example.com", "Tekin Yapı Market", "enterprise", "İzmir", "email", true ],
    [ "Hande Uysal", "hande.uysal@example.net", nil, "standard", "Sakarya", "chat", false ],
    [ "İlker Baysal", "ilker.baysal@example.com", "Baysal Peyzaj", "pro", "Antalya", "whatsapp", false ],
    [ "Jale Erkan", "jale.erkan@example.net", nil, "standard", "Balıkesir", "email", false ],
    [ "Koray Demirci", "koray.demirci@example.com", "Demirci Metal", "pro", "Kocaeli", "web", false ],
    [ "Lale Şimşek", "lale.simsek@example.net", nil, "standard", "Aydın", "sms", false ],
    [ "Murat Akbulut", "murat.akbulut@example.com", "Akbulut Çelik Kapı", "enterprise", "Kayseri", "email", true ],
    [ "Nil Sönmez", "nil.sonmez@example.net", nil, "standard", "Çanakkale", "chat", false ],
    [ "Orhan Güven", "orhan.guven@example.com", "Güven Tadilat", "pro", "Hatay", "whatsapp", false ],
    [ "Pelin Aras", "pelin.aras@example.net", nil, "standard", "Tekirdağ", "web", false ],
    [ "Rıza Keskin", "riza.keskin@example.com", "Keskin Marangoz", "pro", "Ordu", "sms", false ],
    [ "Sibel Yurt", "sibel.yurt@example.net", nil, "standard", "Malatya", "email", false ],
    [ "Tarık Bozkurt", "tarik.bozkurt@example.com", "Bozkurt Altyapı", "enterprise", "Diyarbakır", "email", true ],
    [ "Ufuk Çetin", "ufuk.cetin@example.net", nil, "standard", "Zonguldak", "whatsapp", false ],
    [ "Vildan Er", "vildan.er@example.net", nil, "standard", "Isparta", "chat", false ],
    [ "Yavuz Tan", "yavuz.tan@example.com", "Tan Elektrik", "pro", "Van", "web", false ],
    [ "Zerrin Oral", "zerrin.oral@example.net", nil, "standard", "Sivas", "email", false ],
    [ "Alper Duman", "alper.duman@example.com", "Duman Çatı", "pro", "Rize", "whatsapp", false ],
    [ "Bahar Işık", "bahar.isik@example.net", nil, "standard", "Uşak", "sms", false ]
  ].freeze

  # Policy / how-to documents. Written as numbered steps so a reply can be grounded in them.
  # Deliberately NOT covered anywhere: corporate quotes and dealer terms, shipping abroad,
  # instalments, invoice corrections, spare-part prices, service-centre addresses, technical
  # comparisons between products. Requests about these must reach a human.
  ARTICLES = [
    { slug: "garanti-kosullari-kapsam-disi-durumlar-ve-servis-suresi", product: nil, category: "warranty",
      title: "Garanti koşulları, kapsam dışı durumlar ve servis süresi", tags: %w[garanti servis süre kapsam belge fatura],
      body: <<~MD },
        Tüm Northforge ürünleri fatura tarihinden itibaren 2 yıl garantilidir; bataryalar ve şarj cihazları dahildir.

        1. Garanti başvurusu için fatura (ya da e-arşiv PDF) ve ürünün seri numarası yeterlidir; ayrıca ürün kaydı zorunlu değildir.
        2. Düşürme, darbe, sıvı teması ve yetkisiz kişilerce açılma garanti kapsamı dışındadır.
        3. Servise gönderilen ürünün onarımı en geç 20 iş günü içinde tamamlanır.
        4. Garanti kapsamındaki gönderimlerde kargo ücreti firmamıza aittir; destek ekibi kargo kodu iletir.
        5. Fatura kaybolduysa hesabınızdaki Siparişlerim sayfasından e-arşiv faturayı yeniden indirin.
      MD
    { slug: "urun-seri-numarasi-nerede-yazar", product: nil, category: "warranty",
      title: "Ürün seri numarası nerede yazar?", tags: %w[seri numara etiket garanti kayıt],
      body: <<~MD },
        Seri numarası garanti ve servis işlemlerinde istenir.

        1. Aletlerde seri numarası gövdenin altındaki gri etikette "S/N" ile başlar.
        2. Bataryalarda seri numarası temas yüzeyinin yanındaki etikette yazar.
        3. Şarj cihazlarında etiket cihazın alt yüzündedir.
        4. Etiket okunmuyorsa ürün kutusunun yan yüzündeki barkod etiketine bakın.
      MD
    { slug: "teslimat-sureleri-ve-kargo-ucreti", product: nil, category: "order_shipping",
      title: "Teslimat süreleri, kargo ücreti ve kargo takibi", tags: %w[kargo teslimat ücret takip süre hasar],
      body: <<~MD },
        Siparişler anlaşmalı kargo firması ile gönderilir.

        1. Stoktaki ürünler 1 iş günü içinde kargoya verilir ve 2-4 iş günü içinde teslim edilir.
        2. 1.500 TL ve üzeri siparişlerde kargo ücretsizdir; altındaki siparişlerde sabit kargo ücreti sepette gösterilir.
        3. Kargo takip numarası sipariş kargoya verildiğinde e-posta ve SMS ile gönderilir; Siparişlerim sayfasından da görülebilir.
        4. Cumartesi günleri teslimat yapılır, pazar günleri yapılmaz.
        5. Paket hasarlı geldiyse teslim almadan önce kargo görevlisine tutanak tutturun ve fotoğraf çekin.
        6. Takipte 3 iş gününden uzun süre hareket yoksa sipariş numaranızla destek talebi açın.
      MD
    { slug: "siparis-iptali-ve-adres-degisikligi", product: nil, category: "order_shipping",
      title: "Sipariş iptali ve teslimat adresi değişikliği", tags: %w[sipariş iptal adres değişiklik],
      body: <<~MD },
        Kargoya verilmemiş siparişlerde iptal ve adres değişikliği hesabınızdan yapılabilir.

        1. Hesabınıza giriş yapıp Siparişlerim sayfasını açın.
        2. Durumu "Hazırlanıyor" olan siparişte "İptal et" ya da "Adresi değiştir" seçeneğini kullanın.
        3. Sipariş "Kargoya verildi" durumundaysa bu seçenekler kapanır; destek talebi açmanız gerekir.
        4. İptal edilen siparişin tutarı aynı ödeme yöntemine iade edilir.
      MD
    { slug: "fatura-nereden-indirilir", product: nil, category: "order_shipping",
      title: "Faturamı nereden indirebilirim?", tags: %w[fatura e-arşiv indir pdf vergi],
      body: <<~MD },
        Faturalar e-arşiv olarak düzenlenir ve kâğıt fatura pakete konmaz.

        1. Fatura, sipariş kargoya verildiği gün kesilir ve kayıtlı e-posta adresinize PDF olarak gönderilir.
        2. E-posta ulaşmadıysa hesabınızda Siparişlerim > Sipariş detayı > "Faturayı indir" adımlarını izleyin.
        3. Kurumsal fatura için sipariş sırasında "Kurumsal fatura" kutusunu işaretleyip vergi numarası ve vergi dairesini girin.
        4. Kesilmiş bir faturada düzeltme gerekiyorsa destek talebi açın; düzeltmeleri muhasebe ekibi yapar.
      MD
    { slug: "iade-kosullari-ve-iade-adimlari", product: nil, category: "warranty",
      title: "İade koşulları ve iade adımları", tags: %w[iade cayma değişim kargo kod süre para],
      body: <<~MD },
        Teslimattan itibaren 14 gün içinde cayma hakkınızı kullanabilirsiniz.

        1. Hesabınızda Siparişlerim sayfasından ürünü seçip "İade talebi oluştur" adımını tamamlayın; hediye ürünlerde sipariş numarası yeterlidir.
        2. Talep onaylandığında e-posta ile gelen iade kargo kodunu kullanın; bu kodla gönderim ücretsizdir.
        3. Ürünü tüm aksesuarları ve kutusuyla birlikte, darbeye karşı korumalı şekilde paketleyin.
        4. Kutusu açılmış ama kullanılmamış ürünler iade edilebilir; kullanılmış ürünler değerlendirmeye alınır.
        5. Ürün depoya ulaştıktan sonra tutar 3 iş günü içinde aynı ödeme yöntemine iade edilir.
        6. Değişim için aynı adımları izleyip talep türünde "Değişim" seçin.
      MD
    { slug: "sik-sorulan-sorular", product: nil, category: "usage_howto",
      title: "Sık sorulan sorular", tags: %w[sss garanti iade kargo fatura],
      body: <<~MD },
        En çok sorulan konuların kısa yanıtları.

        1. Garanti süresi tüm ürünlerde 2 yıldır.
        2. İade süresi teslimattan itibaren 14 gündür.
        3. Teslimat 2-4 iş günü sürer; 1.500 TL üzeri siparişlerde kargo ücretsizdir.
        4. Faturalar e-arşiv olarak e-posta ile gönderilir ve hesabınızdan indirilebilir.
        5. IG-115 avuç taşlama 115 mm çapında disk kullanır.
      MD
    { slug: "batarya-bakim-ve-saklama-rehberi", product: nil, category: "battery_charging",
      title: "Batarya bakım ve saklama rehberi", tags: %w[batarya bakım saklama ömür şarj kış],
      body: <<~MD },
        Li-ion bataryaların ömrü doğru saklama ile belirgin biçimde uzar.

        1. Uzun süre kullanılmayacak bataryayı yaklaşık yarı dolu (%40-60) seviyede saklayın.
        2. Bataryayı 5-25°C arasında, kuru ve güneş almayan bir yerde tutun; araçta ya da donma riski olan yerde bırakmayın.
        3. Bataryayı aletten ve şarj cihazından çıkarılmış olarak saklayın.
        4. Üç ayda bir seviyeyi kontrol edip gerekiyorsa kısa bir şarj yapın.
        5. Tamamen boşalmış hâlde bekletmeyin; derin deşarj kapasiteyi kalıcı olarak düşürür.
      MD
    { slug: "vc-20-darbe-modu-ve-devir-ayari", product: "vc20_drill", category: "usage_howto",
      title: "VC-20 darbe modu ve devir ayarı", tags: %w[vc-20 matkap darbe mod devir],
      body: <<~MD },
        VC-20 üç çalışma moduna sahiptir: vidalama, delme ve darbeli delme.

        1. Mandrenin hemen arkasındaki mod bileziğini çekiç simgesine çevirin; darbe modu açılır.
        2. Beton ve tuğla için gövdenin üstündeki devir sürgüsünü 2 konumuna alın.
        3. Ahşap ve metal için bileziği matkap ucu simgesine getirerek darbeyi kapatın.
        4. Mod değiştirirken tetiği bırakın ve mandrenin durmasını bekleyin.
      MD
    { slug: "sd-12-tork-ayari-ve-uc-degisimi", product: "sd12_screwdriver", category: "usage_howto",
      title: "SD-12 tork ayarı ve uç değişimi", tags: %w[sd-12 vidalama tork uç],
      body: <<~MD },
        SD-12 vidalamada tork bileziği vida başının sıyrılmasını önler.

        1. Bataryayı çıkarın ya da yön tuşunu orta (kilit) konuma alın.
        2. Tork bileziğini düşük bir kademeye (3-5) getirip vidayı deneyin; vida tam oturmuyorsa kademeyi birer birer artırın.
        3. Uç değiştirmek için mandren bileziğini öne doğru çekin, ucu çıkarın ve yeni ucu yuvaya itip bileziği bırakın.
        4. Ucu hafifçe çekerek kilitlendiğini kontrol edin.
      MD
    { slug: "rh-26-sds-plus-uc-takma", product: "rh26_hammer", category: "usage_howto",
      title: "RH-26 kırıcı deliciye SDS-plus uç takma", tags: %w[rh-26 kırıcı sds uç],
      body: <<~MD },
        RH-26 SDS-plus şaftlı uçlarla çalışır.

        1. Fişi prizden çekin.
        2. Ucun şaftını temizleyip ince bir tabaka gres sürün.
        3. Ucu çevirerek yuvaya itin; "klik" sesiyle kilitlenir.
        4. Ucu çekerek kilitlendiğini kontrol edin; birkaç milimetre boşluk normaldir.
        5. Çıkarmak için kilit bileziğini geriye çekip ucu dışarı alın.
      MD
    { slug: "os-125-zimpara-kagidi-degisimi", product: "os125_sander", category: "usage_howto",
      title: "OS-125 zımpara kâğıdı değişimi", tags: %w[os-125 zımpara kağıt cırt],
      body: <<~MD }
        OS-125 cırt cırtlı (velcro) 125 mm zımpara kâğıdı kullanır.

        1. Fişi prizden çekin.
        2. Eski kâğıdı kenarından tutup tabandan soyun.
        3. Tabandaki tozu fırçayla temizleyin.
        4. Yeni kâğıdın deliklerini tabandaki toz emiş delikleriyle hizalayıp bastırın.
      MD
  ].freeze

  module_function

  def run!
    ActiveRecord::Base.transaction do
      seed_departments
      seed_agents
      seed_customers
      seed_companies
      seed_articles
      seed_examples
      seed_demo_tickets
    end
    Decision::Classifier::Trainer.train! unless DecisionModel.current
    counts
  end

  def reset!
    ActiveRecord::Base.connection.execute(
      "TRUNCATE #{[ TicketDecision, DecisionExample, DecisionModel, Department ].map(&:table_name).join(', ')} RESTART IDENTITY CASCADE"
    )
    Ticket.where("external_ref LIKE 'dec-%'").destroy_all
    Decision::Classifier::Store.reset!
    Decision::Classifier::EmbeddingStore.reset!
    run!
  end

  def counts
    {
      departments: Department.count, companies: Company.count, agents: User.agent.count, customers: Customer.count,
      products: Catalog::PRODUCTS.size, articles: KnowledgeArticle.count,
      examples: DecisionExample.group(:split).count, demo_tickets: Ticket.where("external_ref LIKE 'dec-%'").count,
      classifier: DecisionModel.current&.summary_json
    }
  end

  def examples_from_file
    File.readlines(DATA_DIR.join("tickets.jsonl"), chomp: true).reject(&:blank?).map { |line| JSON.parse(line) }
  end

  def seed_departments
    DEPARTMENTS.each_with_index do |(code, name, description, sla, team), i|
      Department.find_or_initialize_by(code: code).update!(name: name, description: description, sla_minutes: sla, legacy_team: team, position: i)
    end
  end

  def seed_agents
    EXISTING_AGENTS.each do |email, (department, skills, languages)|
      User.find_by(email: email)&.update!(department: department, skills: skills, languages: languages)
    end
    NEW_AGENTS.each do |name, email, team, title, department, skills, languages|
      user = User.find_or_initialize_by(email: email)
      user.assign_attributes(name: name, role: "agent", team: team, title: title, department: department, skills: skills, languages: languages)
      user.password = DemoSeed::PASSWORD if user.new_record?
      user.save!
    end
  end

  def seed_customers
    CUSTOMERS.each do |name, email, company, tier, city, channel, vip|
      customer = Customer.find_or_initialize_by(email: email)
      customer.update!(name: name, company: company, tier: tier, city: city, preferred_channel: channel, vip: vip)
    end
    Customer.where(preferred_channel: nil).find_each { |c| c.update_columns(preferred_channel: "email", vip: c.enterprise?) }
  end

  # Customers that share a company name are linked to one company record.
  def seed_companies
    Customer.where.not(company: [ nil, "" ]).group_by { |c| c.company.strip }.each do |name, members|
      company = Company.find_or_initialize_by(code: name.parameterize.presence || "firma-#{members.first.id}")
      company.update!(name: name, city: members.first.city, tier: members.map(&:tier).max_by { |t| %w[standard pro enterprise].index(t).to_i },
                      sector: company.sector.presence || "El aletleri kullanıcısı / bayi")
      Customer.where(id: members.map(&:id)).update_all(company_id: company.id)
    end
  end

  def seed_articles
    author = User.manager.first
    ARTICLES.each do |attrs|
      article = KnowledgeArticle.find_or_initialize_by(slug: attrs[:slug])
      article.assign_attributes(attrs.merge(status: "published", author: author))
      article.save!
    end
  end

  def seed_examples
    examples_from_file.each do |row|
      example = DecisionExample.find_or_initialize_by(external_ref: row["ref"])
      example.update!(row.slice("text", "channel", "product", "split", *Decision::Schema::FIELD_NAMES).merge("source" => "seed"))
    end
  end

  # A handful of TEST-split examples also exist as open tickets so the demo can
  # run the decision flow on requests the classifier has never trained on.
  def seed_demo_tickets
    customers = Customer.order(:id).to_a
    return if customers.empty?

    DecisionExample.test_set.where(source: "seed").order(:id).each_with_index do |example, i|
      ref = "dec-#{example.external_ref}"
      next if Ticket.exists?(external_ref: ref)

      created = Time.current - (i * 2 + 3).minutes
      ticket = Ticket.create!(
        external_ref: ref, customer: customers[i % customers.size], channel: example.channel, status: "open", priority: "normal",
        product: example.product, subject: example.text.truncate(70, omission: "…"), description: example.text,
        created_at: created, updated_at: created
      )
      ticket.messages.create!(author_type: "customer", body: example.text, created_at: created, updated_at: created)
      SlaAssigner.assign!(ticket)
    end
  end
end
