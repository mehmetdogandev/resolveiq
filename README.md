# ResolveIQ

**Destek ekibiniz yazmasın, karar versin.** ResolveIQ, AI-native bir müşteri destek platformudur. Gelen talepleri sınıflandırır, benzer şikayetlerden olası ortak sorunu çıkarır, etkilenen tüm müşteriler için ortak yanıtı ve aksiyonları hazırlar. Destek uzmanı yalnızca inceler ve onaylar.

| | |
|---|---|
| Canlı uygulama | https://resolveiq.mehmetdogandev.com (canlı doğrulandı, sonuçlar: [docs/deployment.md](docs/deployment.md#8-canlı-doğrulama-sonuçları)) |
| Canlı API | https://api-resolveiq.mehmetdogandev.com/api/v1/health |
| Repo | https://github.com/mehmetdogandev/resolveiq |
| Demo girişi | Giriş ekranındaki demo kullanıcı düğmeleri. Parola: `resolveiq2026` |
| Pitch deck | [docs/pitch-deck.html](docs/pitch-deck.html) (tarayıcıdan PDF olarak yazdırılır) |

Demo kullanıcıları (tamamı sentetik):

| Kullanıcı | Rol | E-posta |
|-----------|-----|---------|
| Selin Aydın | Yönetici (manager): olay onayı, toplu uygulama, makale yayını, denetim kaydı | `selin@resolveiq.demo` |
| Burak Demir | Uzman (agent), Batarya ve Şarj Ekibi | `burak@resolveiq.demo` |
| Ayşe Kara | Uzman (agent), Garanti ve İade Ekibi | `ayse@resolveiq.demo` |
| Emre Yılmaz | Uzman (agent), Teknik Destek Ekibi | `emre@resolveiq.demo` |

Tüm müşteri, ürün ve ticket verisi sentetiktir. Ürünler hayali bir el aleti markası olan **Northforge Tools** için uydurulmuştur (VC-20 matkap, PC-5 batarya, QC-2 şarj cihazı vb.). Müşteri e-postaları `example.com` / `example.net` alan adlarını kullanır.

## Seçilen firma, SaaS ve kanıt

| | |
|---|---|
| Fortune 500 firması | **Stanley Black & Decker** |
| Kullandığı SaaS | **Zendesk** (müşteri destek platformu: Support, Guide, Chat, Talk) |
| Kanıt 1 | [Zendesk müşteri hikayeleri, üretim sektörü: "Stanley Black & Decker and Zendesk"](https://www.zendesk.co.uk/customer/manufacturing/) |
| Kanıt 2 | [Zendesk Customer Story e-kitabı, Bölüm 1 (PDF)](http://d26a57ydsghvgx.cloudfront.net/content/resources/Zendesk_CustomerStoryEbook.pdf) |

Kaynaklara göre Stanley Black & Decker ayda yaklaşık **10.000 ticket** işliyor. Türkiye, Peru, Arjantin ve Brezilya'daki çağrı merkezlerini Zendesk Support, Guide, Chat ve Talk ile tek platformda birleştirmiş.

**Klonlanan ana değer akışı:** çok kanallı destek taleplerini tek bir yerde toplamak, doğru kişiye yönlendirmek, bilgi bankasıyla çözmek ve müşteriye yanıt vermek. ResolveIQ bu akışı kendi markası, kendi arayüzü ve kendi koduyla yeniden kurar. Zendesk'in adı, logosu, renkleri ve giriş ekranı kullanılmaz. Kapalı kaynak kod, tersine mühendislik veya scrape edilmiş veri yoktur.

## Klonlanan iş akışları

| # | İş akışı | Kapsam |
|---|----------|--------|
| A | Ticket yönetimi | Oluşturma (doğrulamalı form), listeleme, sunucu taraflı filtre ve sıralama, atama, durum ve öncelik, müşteriye yanıt ve iç not, çözme ve yeniden açma, denetim kaydı |
| B | Birleşik gelen kutusu ve müşteri geçmişi | E-posta, web formu ve canlı sohbet tek listede; kanal sekmeleri ve sayıları; durum/öncelik/sorumlu/kategori filtreleri; seçili talebin önizlemesi; müşterinin tüm kanallardaki geçmişi |
| C | Bilgi bankası ve çözüm | Makale oluşturma/düzenleme, taslak ve yayın (yalnızca yönetici yayınlar), arama ve filtre, ticket'a makale bağlama, makale adımlarını tek tıkla yanıt taslağına ekleme, çözüp kapatma |
| D | SLA, makro, otomasyon | Önceliğe göre ilk yanıt/çözüm hedefleri, hazır yanıt makroları, etiketler, toplu güncelleme, ticket birleştirme, anahtar kelime tetikleyicileri |
| E | Help center, CSAT, rapor | Public yardım merkezi ve web formu, çözülen ticket CSAT, FRT/çözüm/SLA/kanal/temsilci raporları |

Kanallar sentetiktir. Gerçek e-posta veya sohbet entegrasyonu yoktur; ticket'ın `channel` alanı kaynağı temsil eder.

## AI-native katman: "kullanılabilir pas"

Klasik destek aracında uzman her ticket'ı okur, sınıflandırır, kime gideceğine karar verir, makale arar ve yanıtı sıfırdan yazar. Aynı sorundan gelen 6 şikayeti fark etmek de tamamen insanın hafızasına kalmıştır. ResolveIQ'da üç ajan bu işi hazırlar, insan yalnızca kararı verir. **Ajan yalnızca sistemdeki belgelere dayanan, doğrulamadan geçmiş ve risk taşımayan cevapları otomatik gönderir; geri kalan her şey insana gider.**

| Ajan | Ne hazırlar? | İnsan ne yapar? |
|------|--------------|-----------------|
| **A. Akıllı triage** | Kategori, öncelik, ekip ve uzman önerisi (açık iş yüküne göre), ilgili yayındaki makaleler, gerekçe ve kanıt, güven skoru, yanıt taslağı | Öneri farklarını (mevcut → önerilen) görür, istediği alanları işaretleyip "Önerileri uygula"ya basar; taslağı yanıt kutusuna alıp düzenler |
| **B. Örüntü tespiti** | Son 30 günün ticket'larını TF-IDF benzerliğiyle gruplar (LLM'den önce şeffaf bir filtre), sonra LLM grubu inceler: ortak belirtiler, kanıt, olası kök neden, belirsizlik, etki, güven. Sonuç **"Önerildi (hipotez)"** durumunda bir olay (incident) olarak kaydedilir | Kanıtı inceler; onaylar veya reddeder. Onaylanmamış olay doğrulanmış sayılmaz. Benzerlik nedensellik olarak sunulmaz |
| **C. Çözüm ve önleme** | Olay için sorun giderme adımları, ortak müşteri yanıtı (`{{musteri_adi}}` yer tutucusuyla), iç eskalasyon önerisi, ticket bazında aksiyon önerisi, bilgi bankası boşluğu varsa makale taslağı | Ortak yanıtı düzenler, ticket'ları seçer, sonraki durumu seçer ve iki adımlı onayla uygular. Makale taslağını kaydeder; yayın yönetici onayı ister |

Kullanıcı önünde her zaman bir sonraki adım hazırdır: ticket'ta triage önerisi ve çözüm taslağı, gelen kutusunda benzer talep uyarısı, dashboard'da "Onay bekleyen AI işleri" listesi ve üst bardaki sayaç.

### Hangi manuel adımlar kalkıyor?

| Adım | Klasik destek aracında | ResolveIQ'da |
|------|-----------------------|--------------|
| Sınıflandırma ve yönlendirme | Uzman metni okur, kategori ve öncelik seçer, kime atayacağını düşünür | Öneri hazır gelir; uzman farkı görüp tek tıkla uygular |
| Makale bulma | Bilgi bankasında elle arama | İlgili yayındaki makaleler önerilir ve bağlanır; adımlar tek tıkla yanıta eklenir |
| İlk yanıtı yazma | Sıfırdan yazılır | Taslak hazır; uzman düzenleyip gönderir |
| Ortak sorunu fark etme | Farklı kanallardan gelen benzer şikayetleri bir kişinin fark etmesi gerekir | Örüntü taraması grubu, kanıtı ve etkilenen müşterileri çıkarır |
| Etkilenen her müşteriye yanıt | 6 ticket'a tek tek yanıt, durum güncelleme | Tek ortak yanıt, kişiselleştirilmiş olarak seçili ticket'lara tek onayla eklenir |
| Bilgi bankası boşluğunu kapatma | Genellikle hiç yapılmaz | Ajan boşluğu işaretler ve makale taslağını hazırlar |

### AI güvenliği, hibrit yönlendirme ve model tercihi

- **InputGuard:** Ticket metni, yorumlar ve önceki ajan çıktıları prompt injection için taranır. Tespitte LLM **hiç çağrılmaz** (0 token), durum `blocked_injection`, yöneticiye audit uyarısı düşer.
- **XML izolasyon:** Güvenilmeyen içerik `<untrusted_task_context>` sınırlarıyla sistem talimatlarından ayrılır.
- **HybridExecutionRouter:** `repeatable` (şablon/önbellek, 0 token) → `light_generative` → `deep_generative`.
- **ExecutionPolicy (anti-sycophancy):** Eksik/muğlak veya yetki aşan taleplerde `can_execute: false` / `needs_human`; uydurma çıktı üretilmez.
- **Ücretsiz model (varsayılan):** Gemini ücretsiz katmanı; yerel model çalıştırılmaz. `LOCAL_LLM_ENABLED=1` ile Ollama (`qwen2.5:3b-instruct`) isteğe bağlı açılır. Profil → AI ayarlarından **Ücretli API (OpenAI gpt-4o-mini)** seçilebilir.
- LLM çağrıları ve API anahtarı yalnızca Rails tarafındadır; tarayıcıya anahtar gitmez.
- Prompt'lara müşteri adı gönderilmez; PII maskelenir (`PiiScrubber`). Çıktı sunucuda doğrulanır.
- Her ajan çağrısı `agent_runs` kaydında kaynak, kademe (`execution_tier`), `decision_reason`, token, süre ve maliyeti tutar. UI'da **Ajan karar & şeffaflık** kartı gösterir.
- Maliyet yalnızca `source=openai` çağrılarında hesaplanır; Ollama / repeatable $0.

## Mimari

```mermaid
flowchart LR
  B["Tarayıcı<br/>Next.js 16 / Vercel"] -- "JSON + HttpOnly cookie" --> A["Rails 8.1 API<br/>Puma / Render"]
  A --> P[("PostgreSQL 17<br/>Render")]
  A -- "Structured Outputs" --> O["OpenAI API<br/>gpt-4o-mini"]
```

- **Frontend (`web/`):** Next.js 16 App Router, React 19, TypeScript, Tailwind CSS 4, SWR, lucide-react. Tüm veri istemci tarafında JSON API'den çekilir.
- **Backend (`api/`):** Rails 8.1 API-only, PostgreSQL, bcrypt, rack-cors. İş mantığı servis nesnelerindedir (`TicketOperations`, `IncidentOperations`, `TriageAgent`, `PatternDetector`, `ResolutionAgent`, `DashboardMetrics` vb.).
- Ayrıntılar: [docs/architecture.md](docs/architecture.md).

## Güvenlik

- Parolalar bcrypt ile hash'lenir. Oturum belirteci `HttpOnly; SameSite=Lax` (production'da `Secure`) cookie'de durur; veritabanında yalnızca SHA-256 özeti tutulur, oturum 7 gün geçerlidir.
- Yetki sunucuda kontrol edilir: makale yayını, yayındaki makaleyi düzenleme, olay onayı/reddi/kapatma, toplu yanıt uygulama ve denetim kaydı yalnızca yöneticiye açıktır (403).
- Hata yanıtları tutarlıdır: 400, 401, 403, 404, 422 (alan bazlı `details`), 429, 500, 502 (AI sağlayıcı), 503 (AI yapılandırılmamış).
- GET dışındaki isteklerde `Origin` başlığı izin listesiyle karşılaştırılır (CSRF). CORS yalnızca `FRONTEND_ORIGIN` listesine açıktır; production'da bu değişken yoksa uygulama açılmaz.
- Girişte (10/dk) ve AI uçlarında (30/dk) hız sınırı vardır. Demo reset ucu `X-Admin-Token` ile korunur.

## Yerel kurulum

Gereksinimler: Docker ve Node 20.9+. Ruby 3.3 makinede kurulu değilse API konteynerde çalışır. **Yerel LLM gerekmez**: ücretsiz üretken sağlayıcı Gemini'dir (`GEMINI_API_KEY`), Ollama isteğe bağlıdır.

```bash
cp api/.env.example api/.env         # GEMINI_API_KEY'i doldurun
docker compose --profile api up -d   # PostgreSQL (:5434) + Rails API (:3001); ilk açılışta şema + seed

# Ruby 3.3 makinede kuruluysa konteyner yerine:
#   docker compose up -d && cd api && bundle install && bin/rails db:prepare && bin/rails server -p 3001
# Ücretli model: OPENAI_API_KEY=... ve Profil → Ücretli API
# Anahtar yoksa: AI_DEMO_MODE=1 (etiketli deterministik fallback)
# Yerel LLM isteyen: LOCAL_LLM_ENABLED=1 + docker compose --profile local-llm up -d

cd web
cp .env.example .env.local           # NEXT_PUBLIC_API_URL=http://localhost:3001
npm install
npm run dev                          # http://localhost:3000
```


Geliştirmede `FRONTEND_ORIGIN` verilmezse `http://localhost:3000` kabul edilir. Farklı port kullanıyorsanız API'yi `FRONTEND_ORIGIN=http://localhost:<port>` ile başlatın. Demo verisini sıfırlamak için: `bin/rails demo:reset`.

## Testler

```bash
cd api && bin/rails test
cd web && npx eslint . && npx next typegen && npx tsc --noEmit && npm run build
```

Son yerel çalıştırma (2026-12-21, `ruby:3.3.12` konteyneri): **91 test, 695 doğrulama, 0 hata, 0 atlanan**. ESLint, TypeScript ve production build temiz. Gemini testleri ağa çıkmaz; HTTP katmanı stub'lanır.

Testler şunları kapsar: health, veritabanı kesintisinde 503 ve CORS; giriş, cookie bayrakları, yalnızca token özetinin saklanması ve origin kontrolü; ticket yaşam döngüsü, 404/422 yanıtları ve filtreler; gelen kutusu ve müşteri geçmişi; bilgi bankası yetkileri (agent yayınlayamaz, 403); triage doğrulaması (geçersiz ID'lerin düşürülmesi, triage'ın müşteriye mesaj göndermemesi); sağlayıcı hatasında 502 ve başarısız `agent_run` kaydı; anahtar yokken 503; örüntü tespitinin 6 benzer ticket'ı bulup kontrol ticket'larını dışarıda bırakması; olay onayı olmadan toplu uygulamanın reddedilmesi; ortak yanıtın kişiselleştirilmesi; maliyetin yalnızca gerçek çağrılarda hesaplanması; idempotent seed; demo reset ucunun token gerektirmesi ve numaralandırmayı sıfırlaması.

Yerel tarayıcı smoke testi (2026-10-18, `AI_DEMO_MODE=1`): giriş, dashboard, ticket listesi, triage çalıştırma ve uygulama, örüntü taraması (6 ticket'lık PC-5 grubu), olay onayı, çözüm paketi, 6 ticket'a ortak yanıt uygulama (`Merhaba Kerem,` olarak kişiselleşti), gelen kutusu, bilgi bankası yayınla/kaldır ve müşteri geçmişi elle denendi.

## Deploy

Render (API + PostgreSQL, `render.yaml` Blueprint), Vercel (frontend, kök dizin `web`), Cloudflare DNS. Adımlar ve canlı doğrulama komutları: [docs/deployment.md](docs/deployment.md). Sunum akışı: [docs/demo-script.md](docs/demo-script.md).

## Sınırlamalar

- Kanallar simüle edilir; gerçek e-posta/sohbet/telefon entegrasyonu yoktur. SLA, makro ve tetikleyiciler uygulama içi kurallardır (Twilio/WhatsApp/SSO yok).
- Benzerlik araması basit bir TF-IDF ve önek kökleme kullanır; büyük hacimde vektör veritabanı gerekir.
- Örüntü taraması elle tetiklenir (arka plan işi yok); her taramada en fazla birkaç grup LLM'e gönderilir.
- Cookie oturumu frontend ve API aynı üst alan adı altında (`*.mehmetdogandev.com`) olduğu için çalışır. `*.vercel.app` önizleme adresinden giriş yapılamaz.
- Render ücretsiz katmanında API uykuya geçer; ilk istek 30-60 saniye sürebilir. Ücretsiz Postgres 30 gün sonra sona erer.
- Lisans maliyeti karşılaştırması bir senaryo tahminidir; Stanley Black & Decker'in gerçek sözleşmesi bilinmemektedir.

## Metrik tablosu

Ayrıntılı kayıt ve ölçüm yöntemleri: [METRICS.md](METRICS.md).

| Metrik | Değer |
|--------|-------|
| Toplam token maliyeti, geliştirme ($) | ~44,1 M token (Cursor Usage: günlük 79,9 M − jokerai-jai 35,8 M), plan dahilinde. API ile ödenseydi tahmini: Grok Build 12,5 $ · Claude Sonnet 5.5 19,5 $ · Grok 4.7 30,9 $ · Claude Opus 5.5 39 $ (varsayımlar METRICS.md'de) |
| Toplam token maliyeti, canlı ürün içi AI ($) | 0,00366 (8 gpt-4o-mini çağrısı, `agent_runs`'tan; triage ticket başına ~0,0003 $) |
| Toplam çalışma süresi (saat) | 0,99 (3 agent oturumu; saatler METRICS.md'de) |
| Satır sayısı (LOC) | 7.242 boş olmayan satır (API 2.770, API test 493, web 3.911, kök 68) |
| Kullanılan model(ler) | Geliştirme: Cursor Agent, Auto modeli. Ürün içi ajan: OpenAI gpt-4o-mini |
| Coding agent(lar) | Cursor Agent |
| Agent oturum sayısı | 3 |

## Belgeye dayalı otomatik yanıt

Hedef: taleplerin yaklaşık %80'ini bot, sisteme yüklenmiş ürün belgelerinden (PDF) yanıtlasın; geri kalanı açık bir nedenle insana gitsin. Ajan yalnızca sistemdeki belgelere dayanan, doğrulamadan geçmiş ve risk taşımayan cevapları otomatik gönderir; geri kalan her şey insana gider.

```mermaid
flowchart LR
  T[Gelen talep] --> G[InputGuard]
  G --> R[Kural katmanı<br/>hukuk · güvenlik · öfke · yetki]
  R -->|risk| H[İnsan + neden]
  R --> C[Karar zinciri<br/>sınıflandırıcı → Gemini Flash-Lite]
  C -->|risk / diğer| H
  C --> D[Belge araması<br/>TF-IDF, 4-6 parça + sayfa no]
  D --> K{Kapsam kararı<br/>tam · kısmen · hayır + güven}
  K -->|tam değil / güven < 0.80| H
  K -->|tam| W[Adım adım yanıt<br/>yalnızca parçalardan, kaynaklı]
  W --> V{Doğrulama + kalite kapısı}
  V -->|desteklenmeyen iddia| H
  V -->|geçti| S[Gönder: AI notu + kaynaklar<br/>durum: müşteri yanıtı bekleniyor]
  S -->|müşteri tekrar yazarsa| H
```

- **Belgeler:** 7 ürün kılavuzu + 3 politika, sentetik (`api/db/seed_docs/source/*.yml` → `bin/rails docs:build_pdfs` → `api/db/seed_docs/pdf/`). PDF baytları veritabanında tutulur (Render'da disk yok), sayfa sayfa okunur, sayfa numarası korunarak parçalanır. Yönetici "Bilgi bankası → Belgeler" sekmesinden yeni PDF yükleyebilir (yalnızca `application/pdf`, sihirli bayt kontrolü, 15 MB).
- **Kapalı kararlar:** kapsam ve doğrulama soruları serbest metin değil, enum'lu JSON şemasıyla, temperature 0 ile sorulur. Kaynak gösterimi (`[PC-5 Kılavuzu, s.7]`) modele bırakılmaz; sistem parçanın sayfa numarasından ekler.
- **İnsana devir nedenleri:** "Belgelerde bulunamadı: …", "Güvenlik riski: …", "Risk / yetki sınırı", "Doğrulama başarısız", "Bot emin değil". Neden talepte rozet olarak, panelde dağılım olarak görünür; "belgelerde bulunamadı" soruları bilgi bankası boşluğu listesine düşer.
- **Ayarlar:** `AUTO_REPLY_ENABLED` (1), `AUTO_REPLY_MIN_CONFIDENCE` (0.80), `AUTO_REPLY_MAX_PER_TICKET` (1). Yönetici panelden kapatabilir.
- **Modeller:** iki sıralı Gemini zinciri (`GEMINI_DECISION_MODELS`, `GEMINI_GENERATION_MODELS`); 429 / 5xx / zaman aşımında sıradaki modele geçilir, hata veren model 5 dakika atlanır. `bin/rails ai:gemini_models` zincirleri Google'ın canlı model listesiyle doğrular.
- **Değerlendirme:** `bin/rails ai:eval` (`-- --dry-run` ağa çıkmaz) 100 etiketli talep (`api/db/eval/tickets.yml`) üzerinde çalışır; sonuç [`docs/eval-results.md`](docs/eval-results.md).

## Karar katmanı (yeni akış)

Talebin **hangi birime** gideceği ve **bot mu insan mı** cevaplayacağı artık üretken modelle değil, bir karar modeliyle verilir. Ayrıntılı plan: [`PLAN.md`](PLAN.md).

```
Gelen talep → InputGuard → kural katmanı → karar zinciri (klasik sınıflandırıcı → Gemini; isteğe bağlı embedding / Ollama)
            → güven düşük / "diğer" / risk var → insan onay kuyruğu
            → karar "bot" → KB pasajlarına dayalı taslak → kaynak kontrolü → gönder
```

- **Klasik sınıflandırıcı** (varsayılan): saf Ruby TF-IDF + lojistik regresyon; ücretsiz, deterministik, anahtar gerektirmez.
- **Gemini** (AI Studio ücretsiz katman): enum'lu JSON şemasıyla kısıtlı, temperature 0. **Ollama** (yerel açık ağırlıklı model) aynı arayüzle durur ama varsayılan olarak kapalıdır (`LOCAL_LLM_ENABLED=0`).
- **Embedding sınıflandırıcı** (isteğe bağlı): Gemini `gemini-embedding-001` vektörleri üzerinde aynı lojistik regresyon; "benzer örnekler" ile açıklanır.
- **Çoğunluk oyu** ve **gölge mod**: panelden seçilir. Gölge modda eski akış çalışır, yeni akışın ne yapacağı yalnızca kaydedilir.
- **OpenAI**: korunur, varsayılan zincirde kapalıdır.
- Üretken model yalnızca "bot" kararından sonra yanıt **taslağı** yazar; kaynak pasajla desteklenmeyen taslak gönderilmez.
- Her karar kaydı gerçekten çalışan sağlayıcıyı ve modeli, süreyi, maliyeti, güven skorlarını ve insana devir nedenini gösterir.

### Kurulum

```bash
cp api/.env.example api/.env             # GEMINI_API_KEY'i buraya yazın (boş bırakılırsa Gemini atlanır)
docker compose --profile api up -d       # demo verisi + 8 birim + 312 etiketli talep + eğitilmiş sınıflandırıcı
docker exec resolveiq-api bin/rails decision:smoke
```

Aşağıdaki komutlar konteynerde `docker exec resolveiq-api <komut>` ile, yerel Ruby'de `api/` içinden çalışır.

| Komut | Ne yapar |
|---|---|
| `bin/rails decision:seed` / `decision:reset` | Karar katmanı verisini yükler / sıfırlayıp yeniden kurar |
| `bin/rails decision:train` | Sınıflandırıcıyı eğitim verisi + insan düzeltmeleriyle yeniden eğitir |
| `bin/rails decision:train_embedding` | Etiketli talepleri gömer (Gemini) ve embedding sınıflandırıcıyı eğitir; ücretsiz kota dolarsa bekleyip kaldığı yerden sürer |
| `bin/rails decision:smoke` | Her sağlayıcıyı tek bir örnekle çağırır (anahtar ve şema doğrulaması) |
| `bin/rails 'decision:benchmark[classifier,gemini,embedding]'` | Sabit test setinde karşılaştırma tablosu üretir (`docs/benchmark/`) |

Akış ve sağlayıcı zinciri `.env` ile (`DECISION_FLOW`, `DECISION_CHAIN`, `DRAFT_CHAIN`) ya da yönetici olarak **Profil / AI → AI sağlayıcı paneli**nden değiştirilir. `DECISION_FLOW=legacy` eski üretken triage akışına döner. Kurallar: `api/config/decision_rules.yml`.

**KVKK notu:** Gemini ücretsiz katmanında gönderilen içerik Google ürünlerini geliştirmek için kullanılabilir. Gerçek müşteri verisi için yerel modeli ya da ücretli katmanı kullanın.
