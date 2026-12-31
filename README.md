# ResolveIQ

> **Destek ekibiniz yazmasın, karar versin.**
> ResolveIQ, AI-native bir müşteri destek platformudur. Gelen talebi sınıflandırır, doğru birime yönlendirir, cevabı ürün belgelerinde varsa kaynak göstererek kendisi yanıtlar, yoksa nedenini yazıp insana devreder. Benzer şikayetlerden ortak sorunu çıkarır ve etkilenen tüm müşterilere tek onayla yanıt hazırlar.

**YZM-A615 AI Agent · Final projesi · Mavi Hap** · Mehmet Doğan

| | |
|---|---|
| Canlı demo | https://resolveiq.mehmetdogandev.com |
| Canlı API (health) | https://api-resolveiq.mehmetdogandev.com/api/v1/health |
| Repo | https://github.com/mehmetdogandev/resolveiq |
| Demo girişi | Giriş ekranındaki demo düğmeleri · parola `resolveiq2026` ([tüm hesaplar](#3-demo-bilgileri)) |
| Sunum | [`docs/pitch-deck.html`](docs/pitch-deck.html) · [`docs/pitch-deck.md`](docs/pitch-deck.md) |

## İçindekiler

1. [Problem ve çözüm](#1-problem-ve-çözüm)
2. [Kısa mimari](#2-kısa-mimari)
3. [Demo bilgileri](#3-demo-bilgileri)
4. [Sıfırdan kurulum](#4-sıfırdan-kurulum)
5. [`.env.example` ve gerekli değişkenler](#5-envexample-ve-gerekli-değişkenler)
6. [Çalıştırma komutları](#6-çalıştırma-komutları)
7. [Test adımları ve beklenen sonuçlar](#7-test-adımları-ve-beklenen-sonuçlar)
8. [5 dakikalık test senaryosu](#8-5-dakikalık-test-senaryosu)
9. [Bilinen eksikler ve çalışmayan kısımlar](#9-bilinen-eksikler-ve-çalışmayan-kısımlar)
10. [Yapay zekâ nerede kullanıldı, ne elle doğrulandı](#10-yapay-zekâ-nerede-kullanıldı-ne-elle-doğrulandı)
11. [Metrikler](#11-metrikler)
12. [Klasör yapısı ve diğer belgeler](#12-klasör-yapısı-ve-diğer-belgeler)

---

## 1. Problem ve çözüm

**Kimin, hangi problemi?** Yüksek hacimli müşteri desteği veren firmaların destek ekipleri. Örnek firma: ayda yaklaşık 10.000 ticket işleyen ve dört ülkedeki çağrı merkezini Zendesk'te toplayan Stanley Black & Decker ([Zendesk müşteri hikayeleri, üretim sektörü](https://www.zendesk.co.uk/customer/manufacturing/)). Klasik destek aracında uzman her talebi okur, sınıflandırır, kime gideceğine karar verir, makale arar ve yanıtı sıfırdan yazar. Aynı sorundan gelen altı şikayeti fark etmek de bir insanın hafızasına kalır.

**ResolveIQ ne yapar?** Bu adımları ajan hazırlar, insan yalnızca karar verir:

| Adım | Klasik destek aracında | ResolveIQ'da |
|------|------------------------|--------------|
| Sınıflandırma ve yönlendirme | Uzman okur, kategori/öncelik/birim seçer | Karar modeli birimi ve "bot mu, insan mı" kararını verir; gerekçesi ve güven skoru görünür |
| Belgede cevabı olan soru | Uzman kılavuzu açar, yanıtı yazar | Bot yanıtı ürün belgelerinden (PDF) yazar, sayfa numarasıyla kaynak gösterir |
| Belgede cevabı olmayan / riskli soru | Uzman fark ederse eskale eder | Bot uydurmaz; "Belgelerde bulunamadı", "Güvenlik riski" gibi açık bir nedenle onay kuyruğuna düşer |
| Ortak sorunu fark etme | Bir kişinin hatırlaması gerekir | Örüntü taraması grubu, kanıtı ve etkilenen müşterileri çıkarır (hipotez olarak) |
| Etkilenen her müşteriye yanıt | Tek tek yazılır | Tek ortak yanıt, adla kişiselleştirilip seçili ticket'lara tek onayla eklenir |

Ajan yalnızca sistemdeki belgelere dayanan, doğrulamadan geçmiş ve risk taşımayan cevapları otomatik gönderir; geri kalan her şey insana gider.

**Klonlanan iş akışları (Zendesk'in değer akışı, kendi marka ve kodumuzla):**

| # | İş akışı | Kapsam |
|---|----------|--------|
| A | Ticket yönetimi | Oluşturma, listeleme, filtre/sıralama, atama, durum ve öncelik, müşteri yanıtı ve iç not, çözme/yeniden açma, denetim kaydı |
| B | Birleşik gelen kutusu | E-posta, web formu ve canlı sohbet tek listede; müşteri geçmişi; benzer talep uyarısı |
| C | Bilgi bankası ve belgeler | Makale taslak/yayın (yalnızca yönetici yayınlar), PDF belge yükleme, ticket'a makale bağlama |
| D | SLA, makro, otomasyon | Önceliğe göre SLA hedefleri, makrolar, etiketler, toplu güncelleme, ticket birleştirme, tetikleyiciler |
| E | Help center, CSAT, rapor | Public yardım merkezi ve web formu, CSAT, FRT/çözüm/SLA/kanal raporları |
| F | Müşteri portalı | Müşteri gözünden talepler, bot ile yazışma, siparişler |

Zendesk'in adı, logosu, renkleri ve ekranları kullanılmaz. Tüm müşteri, ürün, sipariş ve ticket verisi **sentetiktir** (hayali marka: Northforge Tools; e-postalar `example.com` / `example.net`).

## 2. Kısa mimari

```mermaid
flowchart LR
  subgraph Vercel
    W["web/ · Next.js 16 (App Router)<br/>React 19 · TypeScript · Tailwind 4 · SWR"]
  end
  subgraph Render
    A["api/ · Rails 8.1 API-only (Puma)"]
    P[("PostgreSQL")]
  end
  G["Google Gemini<br/>(ücretsiz katman)"]
  O["OpenAI gpt-4o-mini<br/>(isteğe bağlı, ücretli)"]
  W -- "JSON /api/v1 + HttpOnly cookie" --> A
  A --> P
  A -- "karar yedeği + yanıt taslağı" --> G
  A -. "profil tercihi: ücretli" .-> O
```

- **Monorepo:** `web/` (önyüz) ve `api/` (arka uç) yalnızca `/api/v1` JSON API'si üzerinden konuşur. LLM anahtarları yalnızca Rails tarafındadır; tarayıcıya giden tek değişken `NEXT_PUBLIC_API_URL`'dir.
- **İş mantığı** servis nesnelerindedir (`api/app/services/`); controller'lar yalnızca parametre, yetki ve HTTP durum kodu ile ilgilenir.

**Karar ve yanıt akışı** (`api/app/services/decision/`):

```mermaid
flowchart LR
  T[Gelen talep] --> G[InputGuard<br/>prompt injection taraması]
  G -->|şüpheli| H[İnsan onay kuyruğu]
  G --> R[Kural katmanı<br/>hukuk · güvenlik · küfür · spam]
  R -->|risk| H
  R --> C[Karar zinciri<br/>TF-IDF + lojistik regresyon → Gemini]
  C --> S{Güven eşiği}
  S -->|düşük / diğer| H
  S -->|insan| A[Birime ata]
  S -->|bot| D[Belge araması + yanıt taslağı]
  D --> Q{Kapsam ve doğrulama}
  Q -->|kaldı| H
  Q -->|geçti| M[Otomatik yanıt + sayfa kaynakları]
```

| Katman | Görev | Dosya |
|--------|-------|-------|
| InputGuard + XML izolasyon | Enjeksiyon denemesinde LLM hiç çağrılmaz (0 token), talep insana gider | `input_guard.rb`, `prompt_isolation.rb` |
| Kural katmanı | Hukuki tehdit, güvenlik (duman/kıvılcım), küfür, spam modelden önce yakalanır | `decision/rule_layer.rb`, `config/decision_rules.yml` |
| Karar modeli (varsayılan) | Saf Ruby TF-IDF + lojistik regresyon; ücretsiz, deterministik, anahtar gerektirmez | `decision/classifier/*` |
| Karar yedeği | Gemini, enum'lu JSON şeması, temperature 0; 429/5xx/zaman aşımında sıradaki model | `decision/providers/gemini.rb`, `llm/gemini_client.rb` |
| Belgeye dayalı yanıt | PDF parçaları sayfa numarasıyla saklanır; kaynak atfını model değil sistem ekler | `document_retriever.rb`, `decision/document_answerer.rb` |
| Eski ajanlar | Triage, örüntü tespiti, çözüm paketi (insan onaylı) | `triage_agent.rb`, `pattern_detector.rb`, `resolution_agent.rb` |
| Şeffaflık | Her çağrı sağlayıcı, model, süre, token, maliyet ve devir nedeniyle kaydedilir | `agent_runs`, `ticket_decisions` tabloları |

**Güvenlik:** bcrypt parola; oturum belirteci `HttpOnly; SameSite=Lax` cookie'de, veritabanında yalnızca SHA-256 özeti; rol kontrolü sunucuda (403); GET dışı isteklerde Origin izin listesi; girişte 10/dk, AI uçlarında 30/dk hız sınırı; prompt'lara müşteri adı gitmez (`PiiScrubber`).

Ayrıntı: [`docs/architecture.md`](docs/architecture.md) · karar katmanı planı: [`PLAN.md`](PLAN.md).

## 3. Demo bilgileri

Canlı adres: **https://resolveiq.mehmetdogandev.com** — giriş ekranındaki demo düğmelerine tıklamak yeterlidir. Tüm hesapların parolası: **`resolveiq2026`** (yalnızca sentetik demo verisine erişir).

| Rol | Kullanıcı | E-posta | Parola |
|-----|-----------|---------|--------|
| Yönetici (manager) | Selin Aydın | `selin@resolveiq.demo` | `resolveiq2026` |
| Uzman (agent), Batarya ve Şarj | Burak Demir | `burak@resolveiq.demo` | `resolveiq2026` |
| Uzman (agent), Garanti ve İade | Ayşe Kara | `ayse@resolveiq.demo` | `resolveiq2026` |
| Uzman (agent), Teknik Destek | Emre Yılmaz | `emre@resolveiq.demo` | `resolveiq2026` |
| Müşteri | Giriş yok | Yönetici/uzman olarak girip menüden **Müşteri portalı**; public yardım merkezi: `/help` | — |

Yönetici ek olarak şunları yapabilir: olay onayı/reddi, toplu yanıt uygulama, makale yayını, PDF belge yükleme, AI sağlayıcı paneli, denetim kaydı. Uzman bu uçlarda `403` alır.

> Render ücretsiz katmanında API 15 dakika boşta kalınca uyur; ilk istek 30-60 saniye sürebilir. Önce [health adresini](https://api-resolveiq.mehmetdogandev.com/api/v1/health) açıp `"status":"ok"` görmeniz önerilir.

## 4. Sıfırdan kurulum

**Gereksinimler:** Git, Docker (Compose v2) ve Node.js 20.9+. Makinede Ruby gerekmez; API `ruby:3.3.12` konteynerinde çalışır. Yerel LLM gerekmez.

```bash
# 1) Repoyu klonla
git clone https://github.com/mehmetdogandev/resolveiq.git
cd resolveiq

# 2) API ortam dosyası (GEMINI_API_KEY boş bırakılabilir; bkz. bölüm 5)
cp api/.env.example api/.env

# 3) PostgreSQL (:5434) + Rails API (:3001)
#    İlk açılışta: bundle install, şema, demo verisi, 8 birim, 312 etiketli talep, eğitilmiş sınıflandırıcı
docker compose --profile api up -d
docker logs -f resolveiq-api        # "Listening on http://0.0.0.0:3001" görünene kadar bekleyin (ilk kurulum birkaç dakika)

# 4) Ürün belgelerini (PDF) üret ve yükle — PDF'ler repoda tutulmaz, kaynak YAML'dan üretilir
docker exec resolveiq-api bin/rails docs:build_pdfs
docker exec resolveiq-api bin/rails docs:seed

# 5) Önyüz
cd web
cp .env.example .env.local          # NEXT_PUBLIC_API_URL=http://localhost:3001
npm install
npm run dev                         # http://localhost:3000
```

Tarayıcıda http://localhost:3000 açılır; **Selin Aydın** demo düğmesiyle girilir.

**Kurulum doğrulaması:**

```bash
curl http://localhost:3001/api/v1/health
# Beklenen: {"status":"ok", ... "checks":{"database":"ok", ...}}
docker exec resolveiq-api bin/rails decision:smoke
# Beklenen: "classifier  TAMAM" satırı; anahtarı olmayan sağlayıcılar "ATLANDI" yazar
```

## 5. `.env.example` ve gerekli değişkenler

İki örnek dosya vardır: [`api/.env.example`](api/.env.example) ve [`web/.env.example`](web/.env.example). Gerçek değerler asla repoya girmez (`.env*` `.gitignore`'dadır).

**Yerel geliştirme için zorunlu değişken yoktur.** Veritabanı bağlantısı Compose'daki PostgreSQL'e, CORS `http://localhost:3000`'e varsayılan olarak ayarlıdır. Aşağıdaki tablo neyin ne zaman gerektiğini özetler:

| Değişken | Nerede | Gerekli mi? | Açıklama |
|----------|--------|-------------|----------|
| `NEXT_PUBLIC_API_URL` | `web/.env.local` | **Evet** | API adresi. Yerelde `http://localhost:3001` |
| `GEMINI_API_KEY` | `api/.env` | Önerilir | [AI Studio](https://aistudio.google.com/apikey) ücretsiz anahtarı. Boşsa Gemini atlanır: karar modeli çalışır, bot yanıtı için ya `AI_DEMO_MODE=1` ya da başka sağlayıcı gerekir |
| `AI_DEMO_MODE` | `api/.env` | Hayır | `1` = anahtar yokken açıkça etiketli deterministik fallback. Production'da ayarlanmaz |
| `OPENAI_API_KEY` | `api/.env` | Hayır | Ücretli yol (gpt-4o-mini); Profil / AI → "Ücretli API" seçilince kullanılır |
| `DECISION_FLOW` | `api/.env` | Hayır (`new`) | `new` = karar katmanı, `legacy` = eski üretken triage |
| `DECISION_CHAIN` / `DRAFT_CHAIN` | `api/.env` | Hayır | Sağlayıcı sırası. Varsayılan `classifier,gemini` / `gemini` |
| `DECISION_MIN_CONFIDENCE` / `DECISION_BOT_MIN_CONFIDENCE` | `api/.env` | Hayır (0.60 / 0.75) | Altında kalan karar insan onay kuyruğuna gider |
| `AUTO_REPLY_ENABLED` / `AUTO_REPLY_MIN_CONFIDENCE` / `AUTO_REPLY_MAX_PER_TICKET` | `api/.env` | Hayır (1 / 0.80 / 3) | Belgeye dayalı otomatik yanıt ayarları |
| `LOCAL_LLM_ENABLED` | `api/.env` | Hayır (0) | `1` + `docker compose --profile local-llm up -d` ile Ollama açılır |
| `DATABASE_URL`, `FRONTEND_ORIGIN`, `ALLOWED_HOSTS`, `SECRET_KEY_BASE`, `ADMIN_TOKEN` | Render | Yalnızca production | `FRONTEND_ORIGIN` yoksa production'da uygulama açılmaz. `ADMIN_TOKEN` demo reset ucunu korur |

Tüm değişkenler açıklamalarıyla `api/.env.example` içindedir. Production kurulumu: [`docs/deployment.md`](docs/deployment.md).

> **KVKK notu:** Gemini ücretsiz katmanında gönderilen içerik Google ürünlerini geliştirmek için kullanılabilir. Gerçek müşteri verisi için ücretli katmanı ya da yerel modeli kullanın. Bu repo yalnızca sentetik veriyle çalışır.

## 6. Çalıştırma komutları

| İş | Komut |
|----|-------|
| API + veritabanını başlat | `docker compose --profile api up -d` |
| Önyüzü başlat | `cd web && npm run dev` |
| Durdur | `docker compose --profile api down` |
| Demo verisini sıfırla | `docker exec resolveiq-api bin/rails demo:reset` |
| Karar katmanı verisini yeniden kur | `docker exec resolveiq-api bin/rails decision:reset` |
| Sınıflandırıcıyı yeniden eğit | `docker exec resolveiq-api bin/rails decision:train` |
| Sağlayıcıları tek örnekle dene | `docker exec resolveiq-api bin/rails decision:smoke` |
| Sağlayıcı karşılaştırması | `docker exec resolveiq-api bin/rails 'decision:benchmark[classifier,gemini]'` → [`docs/benchmark/`](docs/benchmark/results.md) |
| Gemini model zincirini doğrula | `docker exec resolveiq-api bin/rails ai:gemini_models` |
| 100 etiketli talepte değerlendirme | `docker exec resolveiq-api bin/rails ai:eval -- --dry-run` |

Ruby 3.3 makinede kuruluysa konteyner yerine: `docker compose up -d && cd api && bundle install && bin/rails db:prepare && bin/rails server -p 3001`.

## 7. Test adımları ve beklenen sonuçlar

```bash
# Arka uç (test veritabanını oluşturur, ağa çıkmaz, anahtar gerektirmez)
docker exec -e RAILS_ENV=test resolveiq-api bin/rails db:prepare
docker exec resolveiq-api bin/rails test

# Önyüz
cd web
npx eslint .
npx next typegen && npx tsc --noEmit
npm run build
```

| Adım | Beklenen sonuç |
|------|----------------|
| `bin/rails test` | Son satır `0 failures, 0 errors, 0 skips`. Repoda **105 test** tanımlıdır (9 entegrasyon + 2 servis test dosyası) |
| `npx eslint .` | Çıktı yok, çıkış kodu 0 |
| `npx tsc --noEmit` | Çıktı yok, çıkış kodu 0 |
| `npm run build` | `Compiled successfully`, rota tablosu basılır |

Kayıtlı koşular:

| Tarih | Ortam | Sonuç |
|-------|-------|-------|
| 2026-12-21 | `ruby:3.3.12` konteyneri | 91 test, 695 doğrulama, 0 hata, 0 atlanan (o tarihteki test sayısı; sonraki commit'lerde 14 test eklendi) |
| 2026-12-31 | Node 22, temiz klon (`npm ci`) | `npx eslint .` 0 hata · `npx tsc --noEmit` 0 hata |

**Testlerin kapsadıkları:** health ve veritabanı kesintisinde 503; giriş, cookie bayrakları, origin kontrolü; ticket yaşam döngüsü, 404/422; bilgi bankası yetkileri (uzman yayınlayamaz, 403); karar akışı (kural katmanı, güven eşiği, onay kuyruğunda onay/düzeltme, `legacy` bayrağında eski davranış); prompt injection'ın LLM çağrılmadan engellenmesi; belgeye dayalı yanıt (kapsam, doğrulama, kaynak atfı, insana devir nedenleri); Gemini zincirinde 429/zaman aşımı/şema hatasında sıradaki modele geçiş (HTTP katmanı stub'lanır); örüntü tespitinin 6 benzer ticket'ı bulup kontrol ticket'larını dışarıda bırakması; onaysız olaya toplu yanıtın reddi; maliyetin yalnızca gerçek çağrılarda hesaplanması; idempotent seed.

**Karar modeli benchmark'ı** (48 etiketli, eğitimde kullanılmamış sentetik talep; [`docs/benchmark/results.md`](docs/benchmark/results.md)):

| Sağlayıcı | Birim doğruluğu | İnsan→bot hatası (sistem) | Risk yakalama (sistem) | Ort. süre |
|-----------|-----------------|---------------------------|------------------------|-----------|
| Klasik sınıflandırıcı (varsayılan) | %54,2 (26/48) | %2,6 (1/39) | %100 (6/6) | 2,8 ms |
| Ollama `qwen2.5:3b-instruct` | %58,3 (28/48) | %0 (0/39) | %100 (6/6) | 10.844 ms |
| Ollama `gemma3:1b` | %25,0 (12/48) | %0 (0/39) | %100 (6/6) | 4.390 ms |

## 8. 5 dakikalık test senaryosu

Canlı adreste ya da yerelde aynı adımlar geçerlidir.

| # | Yapılacak | Görülmesi gereken |
|---|-----------|-------------------|
| 1 | Siteyi aç, **Selin Aydın** demo düğmesine tıkla | Dashboard açılır; açık talep, acil, atanmamış ve SLA ihlali kartları dolu gelir. Altta "API bağlı" yazar |
| 2 | Menüden **Demo merkezi → Belgeler (PDF)** | Yüklü belgeler listelenir (7 kılavuz + 3 politika). Liste boşsa bkz. [bilinen eksik 1](#9-bilinen-eksikler-ve-çalışmayan-kısımlar) |
| 3 | **Demo merkezi → Hazır talep örnekleri** → "Soğukta batarya şarj olmuyor" kartında **Bu talebi oluştur** | Birkaç saniyede "Bot yanıtladı" rozeti; adım adım yanıt ve `[PC-5 Kılavuzu, s.…]` kaynakları. Kaynağa tıklayınca PDF o sayfada açılır |
| 4 | "Batarya şişti, duman çıktı" kartında **Bu talebi oluştur** | "Birime aktarıldı" rozeti. Bot çözüm önermez; neden "Güvenlik riski" |
| 5 | "Başka marka batarya" kartında **Bu talebi oluştur** | "Birime aktarıldı"; neden "Belgelerde bulunamadı". Bot uydurma yanıt vermez |
| 6 | Menüden **Onay kuyruğu** | Riskli ya da düşük güvenli kararlar "İnsan onayı bekliyor" sekmesinde, tümü "Tüm kararlar" sekmesinde listelenir; satır açılınca karar gerekçesi, güven skorları, devir nedeni, çalışan sağlayıcı ve model görünür. **Onayla** ya da **Düzelt** |
| 7 | Menüden **Müşteri portalı** | Aynı talepler müşteri gözünden görünür; bot mesajı "AI asistanı" olarak etiketlidir |
| 8 | Menüden **AI Insights → Örüntü taraması çalıştır** | PC-5 soğuk hava grubu "Önerildi (hipotez)" olarak gelir: ortak belirtiler, kanıt, etkilenen müşteriler. **Ortak sorun olarak onayla → Çözüm paketi hazırla → Uygula** ile seçili ticket'lara adla kişiselleştirilmiş ortak yanıt eklenir |
| 9 | Çıkış yap, **Burak Demir** ile gir, AI Insights'ta bir olayı onaylamayı dene | Yetki hatası: sunucu `403` döner (yalnızca yönetici onaylar) |

İlk sürümün 5 dakikalık sunum akışı: [`docs/demo-script.md`](docs/demo-script.md).

## 9. Bilinen eksikler ve çalışmayan kısımlar

Gizlenen bir kısım yoktur; bilinen her eksik aşağıdadır.

**Çalışmayan / elle adım isteyen**

1. **Ürün PDF'leri repoda yok, otomatik yüklenmiyor.** `.gitignore`'daki `*.pdf` kuralı `api/db/seed_docs/pdf/` klasörünü de dışarıda bırakır. Temiz klonda ve Render deploy'unda `db:seed` belge bulamaz; belge yokken bot "Belgelerde bulunamadı" diyerek **her talebi insana devreder**. Yerelde çözüm: bölüm 4'teki `docs:build_pdfs` + `docs:seed`. Canlıda (Render'da `prawn` yalnızca geliştirme grubunda olduğu için PDF üretilemez) PDF'ler yönetici olarak **Demo merkezi → Belgeler (PDF)** ekranından elle yüklenir.
2. **`docs/eval-results.md` repoda yok.** `bin/rails ai:eval` komutu çalışır ve bu dosyayı üretir, ancak gerçek (Gemini'li) koşunun çıktısı commit edilmedi. Karar modeli için ölçülmüş tek tablo `docs/benchmark/results.md`'dir; Gemini ve OpenAI satırları orada "çalıştırılmadı" olarak durur.
3. **Canlı sürüm bir commit geride olabilir.** Canlı API'nin sürümü health yanıtındaki `version` alanında görünür; `main`'deki son commit ile farklıysa Render/Vercel yeniden deploy edilmelidir.
4. **Giriş `*.vercel.app` önizleme adreslerinde çalışmaz.** Cookie oturumu, önyüz ve API aynı üst alan adı altında (`*.mehmetdogandev.com`) olduğu için çalışır.
5. **İlk istek yavaş.** Render ücretsiz katmanında API uykuya geçer (30-60 sn). Ücretsiz PostgreSQL 30 gün sonra silinir; yeniden kurulum `docs/deployment.md`'dedir.

**Kapsam dışı / basitleştirilmiş**

6. **Kanallar simüledir.** Gerçek e-posta, sohbet, telefon, WhatsApp/SMS entegrasyonu yoktur; ticket'ın `channel` alanı kaynağı temsil eder. SSO ve çok kiracılılık yoktur.
7. **Karar modelinin doğruluğu sınırlı.** 48 örnekli sentetik test setinde birim doğruluğu %54,2. Sistem bu yüzden güven eşiğinin altındaki her kararı insana gönderir (otomatik karar oranı %41,7). Veri sentetiktir; sonuçlar gerçek müşteri verisini temsil etmez.
8. **Benzerlik araması basit.** TF-IDF ve önek kökleme kullanılır; vektör veritabanı (pgvector) yoktur. Büyük hacimde yetersiz kalır.
9. **Arka plan işi yok.** Örüntü taraması elle tetiklenir; AI çağrıları kullanıcı isteğiyle senkron çalışır.
10. **Gemini ücretsiz kota.** Kota dolduğunda zincir sıradaki modele geçer; hepsi dolarsa talep insana gider. Embedding sınıflandırıcı eğitimi kota yüzünden yarıda kalıp kaldığı yerden sürer ([`HATA_GUNLUGU.md`](HATA_GUNLUGU.md) #6).
11. **Bazı belgeler eski sürümü anlatır.** `METRICS.md` (0,99 saat, 7.242 LOC, 39 test) ve `docs/architecture.md`'nin ilk bölümü 18 Ekim'deki ilk sürümün ölçümleridir; sonraki karar katmanı ve belge botu çalışması için süre/token ölçümü tutulmadı. `docs/demo-script.md` içindeki `sunum/` klasörü repoda değildir (`.gitignore`).
12. **Lisans maliyeti karşılaştırması bir senaryodur.** 500 ajan × 169 $ örnek satırı Stanley Black & Decker'ın gerçek sözleşmesi değildir.

Geliştirme sırasında karşılaşılan gerçek hatalar ve kök nedenleri: [`HATA_GUNLUGU.md`](HATA_GUNLUGU.md).

## 10. Yapay zekâ nerede kullanıldı, ne elle doğrulandı

**Geliştirmede:** Kod, Cursor Agent (Auto model) ile yazıldı. Mimari kararlar, kapsam, karar katmanına geçiş (hocanın geri bildirimi üzerine: kapalı seçenekli kararlar üretken modelle değil karar modeliyle) ve her commit'in incelenmesi elle yapıldı.

**Üründe:**

| Nerede | Model | İnsan kontrolü |
|--------|-------|----------------|
| Birim ve bot/insan kararı | Saf Ruby TF-IDF + lojistik regresyon; yedek Gemini (enum'lu şema) | Eşik altı her karar onay kuyruğunda; düzeltmeler yeniden eğitime girer |
| Belgeden yanıt yazma ve doğrulama | Gemini Flash-Lite zinciri | Yalnızca kapsam "tam" + doğrulama geçti + risk yok ise otomatik gider; yönetici panelden kapatabilir |
| Triage, örüntü tespiti, çözüm paketi | Gemini (varsayılan) / OpenAI gpt-4o-mini (ücretli tercih) | Hiçbiri kendiliğinden uygulanmaz; olay onaylanmadan toplu yanıt reddedilir |

**Elle / otomatik doğrulananlar:** 105 otomatik test (sağlayıcılar stub, ağ yok); sabit test setinde benchmark; canlıda uçtan uca akış (giriş, triage, örüntü taraması, olay onayı, toplu yanıt — sonuç tablosu `docs/deployment.md` §8); Gemini gecikme ölçümü ve zincir sırasının düzeltilmesi (`HATA_GUNLUGU.md` #11); repoda gerçek anahtar/kişisel veri olmadığının kontrolü.

## 11. Metrikler

Ayrıntı ve ölçüm yöntemi: [`METRICS.md`](METRICS.md). Değerler **18 Ekim 2026'daki ilk sürüme** aittir.

| Metrik | Değer |
|--------|-------|
| Geliştirme token'ı | ~44,1 M (Cursor Usage; plan dahilinde). API eşdeğeri tahmini 12-39 $ |
| Canlı ürün içi AI maliyeti | 0,00366 $ (8 gpt-4o-mini çağrısı; triage ticket başına ~0,0003 $) |
| Çalışma süresi | 0,99 saat (3 agent oturumu) |
| Satır sayısı | 7.242 boş olmayan satır (ilk sürüm) |
| Coding agent / model | Cursor Agent, Auto · ürün içi: Gemini Flash-Lite (varsayılan), OpenAI gpt-4o-mini (isteğe bağlı) |

## 12. Klasör yapısı ve diğer belgeler

```
resolveiq/
├── api/                      Rails 8.1 API-only
│   ├── app/controllers/api/v1/   HTTP uçları
│   ├── app/services/             iş kuralları ve AI akışları
│   │   └── decision/             karar katmanı (kurallar, sınıflandırıcı, sağlayıcılar, zincir)
│   ├── config/decision_rules.yml kural katmanı
│   ├── db/seeds/decision/        312 etiketli talep
│   ├── db/seed_docs/source/      ürün kılavuzu ve politika kaynakları (YAML → PDF)
│   ├── db/eval/tickets.yml       100 etiketli değerlendirme talebi
│   ├── test/                     105 test
│   └── .env.example
├── web/                      Next.js 16 önyüz
│   ├── app/(app)/                destek paneli ekranları
│   ├── app/(portal)/             müşteri portalı
│   ├── app/help/                 public yardım merkezi
│   └── .env.example
├── docs/                     mimari, deploy, demo akışı, benchmark, sunum
├── docker-compose.yml        PostgreSQL + API (+ isteğe bağlı Ollama)
├── render.yaml               Render Blueprint
├── PLAN.md                   karar katmanı planı
├── METRICS.md                ölçüm kaydı
└── HATA_GUNLUGU.md           hata günlüğü
```

| Belge | İçerik |
|-------|--------|
| [`docs/architecture.md`](docs/architecture.md) | Katmanlar, veri modeli, hata sözleşmesi, AI boru hattı |
| [`docs/deployment.md`](docs/deployment.md) | Render + Vercel + Cloudflare adımları, canlı doğrulama sonuçları |
| [`docs/benchmark/results.md`](docs/benchmark/results.md) | Karar sağlayıcıları karşılaştırması |
| [`PLAN.md`](PLAN.md) | Karar katmanı tasarımı ve iş listesi |
| [`HATA_GUNLUGU.md`](HATA_GUNLUGU.md) | Gerçek hatalar, kök nedenler, çözümler |
