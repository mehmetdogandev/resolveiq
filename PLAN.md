# ResolveIQ — Karar Katmanı Planı

## Context

Hocanın geri bildirimi: ticket sisteminin iki kapalı seçenekli çekirdek kararı (hangi birim? bot mu insan mı?) üretken modelle (GPT-4o / şu an `TriageAgent` içinde tek LLM çağrısı) verilmemeli; bir **karar modeli** ile verilmeli, ücretsiz/yerel/açık ağırlıklı seçenekler izlenmeli. Üretken model yalnızca "bot cevaplasın" kararından sonra RAG taslağı yazmalı.

Kapsam: P0 bu iterasyonda uygulanır. Model paneli kararı: **dürüst panel + ürün adı** — yönetici panelden gerçekten çalışacak sağlayıcı/modeli seçer; arayüzde marka adı ("ResolveIQ Karar Motoru") görünebilir ama gerçek sağlayıcı+model talep detayındaki karar kaydında, loglarda ve benchmark'ta her zaman açık yazar. "Görünen model ≠ çalışan model" kurulmayacak.


## 1. Mevcut durum envanteri (özet)

Rails 8.1 API (`api/`, Ruby 3.3.12, Postgres) + Next.js 16 (`web/`). 52 entegrasyon testi.

| Hazır (yeniden kullanılacak) | Dosya |
|---|---|
| LLM giriş noktası, Ollama + OpenAI istemcileri, test double | `api/app/services/llm.rb`, `llm/ollama_client.rb`, `llm/openai_client.rb` |
| Ajan sarmalayıcı + çağrı logu (kaynak, model, süre, token, maliyet, insana devir nedeni) | `agent_runner.rb`, `models/agent_run.rb` |
| Prompt injection taraması / izolasyon / PII maskeleme | `input_guard.rb`, `prompt_isolation.rb`, `pii_scrubber.rb` |
| Yetki-hukuk kalıpları, acil kelimeler | `execution_policy.rb` (`AUTHORITY_PATTERNS`), `triage_agent.rb` (`URGENT_WORDS`) |
| KB getirme (token örtüşmesi), kaynak kontrolü, otomatik gönderim | `kb_retriever.rb`, `draft_quality_gate.rb`, `triage_auto_sender.rb` |
| Türkçe tokenizasyon/TF-IDF | `similarity_index.rb` |
| Kural motoru, SLA, audit log, seed/reset | `automation_engine.rb`, `sla_assigner.rb`, `audit_log.rb`, `demo_seed.rb`, `lib/tasks/demo.rake` |
| Triage paneli, run şeffaflık paneli, profil AI ayarı | `web/components/ticket/triage-panel.tsx`, `ai/agent-panel.tsx`, `app/(app)/settings/page.tsx` |

Eksikler: karar modeli yok (birim/öncelik kararını üretken LLM veriyor); Gemini yok; fallback zinciri yok (kullanıcı tercihi katı local|paid); insan onay kuyruğu yok; etiketli veri/benchmark yok; kanal sadece email/web/chat; `.env` yükleyici (dotenv) yok; birim taksonomisi (8 birim) yok — mevcut `Catalog::TEAMS` 4 ekip.

Ortam notu: makinede Ruby 2.6 ve `node_modules` yok, Docker var → testler `ruby:3.3.12` konteynerinde + compose Postgres ile koşulacak; `web` için `npm ci`.

## 2. Hedef mimari

```mermaid
flowchart LR
  T[Gelen talep] --> G[InputGuard]
  G -->|injection| H[İnsan onay kuyruğu]
  G --> R[Kural katmanı]
  R -->|risk/hukuk/güvenlik/spam| H
  R --> C[Decision::Chain<br/>klasik → Gemini → Ollama → OpenAI]
  C --> S{SafetyPolicy<br/>güven<eşik · diğer · risk=var}
  S -->|evet| H
  S -->|cevaplayan=insan| A[Birime ata]
  S -->|bot| D[RAG + taslak üretken LLM]
  D --> Q{DraftQualityGate<br/>kaynak var mı}
  Q -->|hayır| H
  Q -->|evet| M[Gönder + kaynak doküman]
  H -->|onay/düzeltme| L[(decision_examples)] --> TR[Yeniden eğitim]
```

Feature flag `decision_flow = legacy | new` (P1: `shadow`). `legacy` bugünkü `TriageAgent` akışının aynısı; varsayılan test ortamında `legacy` → mevcut testler değişmeden geçer.

## 3. Karar formatı ve sağlayıcı katmanı — yeni `api/app/services/decision/`

- `schema.rb` — enumlar (birim 8, cevaplayan 2, oncelik 4, risk 2, cevap_dokumanda_var_mi 2), JSON şeması, `valid?`. Sonuç: her alan için `{deger, guven, dagilim}`.
- `providers/base.rb` — arayüz: `decide(text:, context:) → Decision::Result(fields, provider, model, latency_ms, tokens, cost_usd, raw)`; hatalar `ProviderError` (quota/timeout/http/schema).
- `providers/classifier.rb` — **gerçek karar modeli (varsayılan)**. Saf Ruby, bağımlılıksız: özellik = `SimilarityIndex.tokens` kelime kökleri + karakter 3–5-gram (hash'li TF-IDF); her alan için softmax lojistik regresyon, sabit seed'li, deterministik. Güven = softmax olasılığı. "Neden bu birim?" = en yüksek katkılı terimler. Model ağırlıkları `decision_models` tablosunda (Render'da disk yok). P1: özellik kaynağı olarak Gemini (`gemini-embedding-001`, `taskType: CLASSIFICATION`) / Ollama (`/api/embed`, `embeddinggemma`) embedding'i — benchmark'ta yan yana.
- `providers/gemini.rb` + `llm/gemini_client.rb` — `x-goog-api-key`, temperature 0, enum'lu şema ile JSON çıktı; 429/503/timeout → `ProviderError`. Model listesi `GET /v1beta/models` ile **canlı** çekilir (`supportedGenerationMethods`), panelde gösterilir — hiçbir model adı sabit kodlanmaz.
- `providers/ollama.rb` — mevcut `OllamaClient`'a `format: <json şema>` + `temperature: 0` modu eklenir (bugün yalnız `format: "json"`).
- `providers/openai.rb` — mevcut istemci, varsayılan zincirde kapalı.
- `chain.rb` — sıralı fallback; şemaya uymazsa aynı sağlayıcıda **1 kez** yeniden dener, yine uymazsa insana. Her deneme loglanır. (Çoğunluk oyu: P1.)
- `rule_layer.rb` — başlangıç kuralları `api/config/decision_rules.yml`: hukuki tehdit, güvenlik (duman/kıvılcım), küfür/öfke, spam, çok kısa metin → kısa devre. `ExecutionPolicy::AUTHORITY_PATTERNS` ve `URGENT_WORDS` yeniden kullanılır.
- `safety_policy.rb` — eşik altı / "diğer" / risk=var → `pending_review` + devir nedeni.
- `pipeline.rb` — Guard → kurallar → zincir → politika → `TicketDecision` kaydı; karar "bot" ise `draft_writer.rb` (KbRetriever + üretken zincir + `DraftQualityGate` + `TriageAutoSender`; cevabın altına kaynak makaleler).
- `AiSettings` (`app/services/ai_settings.rb`) — env varsayılanı + `app_settings` tablosundan panel override: `decision_flow`, `decision_chain`, sağlayıcı başına model, `draft_chain`, eşikler, `product_label`. Anahtarlar yalnız ENV'de.

`.env` (dotenv-rails, dev/test) — `api/.env.example`'a eklenecek, değerler boş:

```
GEMINI_API_KEY=            # AI Studio anahtarı — sen dolduracaksın
GEMINI_DECISION_MODEL=     # boşsa panelden/otomatik seçilir
GEMINI_DRAFT_MODEL=
GEMINI_TIMEOUT_SECONDS=20
DECISION_FLOW=new          # legacy | new
DECISION_CHAIN=classifier,gemini,ollama   # örnekler: ollama | gemini | classifier,gemini,ollama
DRAFT_CHAIN=gemini,ollama
DECISION_MIN_CONFIDENCE=0.60
DECISION_BOT_MIN_CONFIDENCE=0.75
LOCAL_LLM_MODEL=qwen2.5:3b   # mevcut varsayılan `qwen2.5:3b-instruct` Ollama kütüphane sayfasında görünmüyor — doğrulanıp düzeltilecek
OPENAI_API_KEY=            # opsiyonel, kapalı
```

## 4. Model öneri tablosu (doğrulama durumu ile)

| Görev | Seçenek | Kaynak / durum |
|---|---|---|
| Karar (varsayılan) | Saf Ruby TF-IDF + lojistik regresyon | RAM ~MB, ms seviyesinde, kota yok, deterministik |
| Karar yedeği (bulut) | Gemini ücretsiz katman, enum şemalı | Fiyat sayfasında ücretsiz görünenler (kısmen özet, **AI Studio'da doğrulanmalı**): `gemini-3.5-flash-lite`, `gemini-3.1-flash-lite`, `gemini-2.5-flash-lite`, `gemini-3.8-flash`; sayfada `gemini-decision-1/2` (ücretsiz 200 RPM / 10.000 RPD) de geçiyor — **anahtarla `models.list` üzerinden doğrulanmalı**. Ücretsiz katmanda veri "ürünleri geliştirmek için kullanılır: Evet" |
| Karar yedeği (yerel) | `gemma3:1b` (806 MB), `qwen2.5:3b` (1.9 GB, Qwen lisansı), `gemma3:4b` (3.4 GB), `qwen3:4b` (2.5 GB), `llama3.2:3b` (2.0 GB; Türkçe resmi destekte yok) | ollama.com/library; Türkçe başarımı sayfalarda **belirtilmiyor → benchmark ile ölçülecek**. Min. donanım: 8 GB RAM'de ≤4b modeller (tahmin, ölçülecek) |
| Embedding (P1) | `gemini-embedding-001` (CLASSIFICATION), yerel `embeddinggemma` (622 MB, 100+ dil), `bge-m3` (1.2 GB) | doğrulandı; boyutlar sayfada yok |
| Risk filtresi (P2) | `shieldgemma:2b` | yalnız İngilizce → Türkçe için uygun değil |
| Taslak | Gemini flash-lite / yerel gemma3:4b / (ops.) OpenAI | — |

Gemini yapılandırılmış çıktı: güncel doküman Interactions API'yi (`response_format`) öne çıkarıyor; `generateContent` + `responseMimeType/responseSchema` sayfada artık anlatılmıyor. İstemci `generateContent` ile yazılacak, anahtar girilince `rake decision:smoke` ile doğrulanacak; çalışmazsa Interactions uç noktasına çevrilecek (tek dosya).

## 5. Zombi modernizasyonu

- Korunan davranışlar: tüm `/api/v1` uçları ve yanıt şekilleri, `tickets/:id/triage` sözleşmesi (`run`, `ticket`, `auto_sent`; yeni akışta ek `decision` alanı), mevcut tablolar, email/web/chat akışları, kullanıcı `local|paid` tercihi.
- İlk iş: değişiklikten önce mevcut 52 testi koştur (baz çizgi).
- Adaptör: `AiController#triage` → `TriageFlow` (`AiSettings.decision_flow`'a göre eski `TriageAgent` veya `Decision::Pipeline`). Migration'lar geri alınabilir; flag `legacy` yapılınca sistem bugünkü hâline döner.
- Zendesk'e göre gelişmiş taraf (PLAN.md'de açık yazılacak): karar modeliyle yönlendirme, güvenli insana devir, doküman tabanlı cevap, kararın açıklanması, tamamen ücretsiz/yerel çalışabilme.

## 6. Seed — `api/app/services/decision_seed.rb` + `api/db/seeds/decision/*`

`DemoSeed` aynen kalır (testler ona bağlı); `DecisionSeed` ayrı, `db/seeds.rb` ve `demo:reset`'ten çağrılır; `rake decision:seed` / `decision:reset` tek komut.
- `departments` (8 birim; açıklama, SLA dk, eski ekip eşlemesi), temsilciler 4 → 10 (birim, yetenek, dil), müşteriler 15 → 40 (kanal tercihi, VIP), ürünler 7 → ~18 (`Catalog::PRODUCTS` + `PRODUCT_SPECS`: model kodu, garanti ayı, batarya tipi), KB: garanti koşulları, iade/kargo politikası, SSS, batarya bakım rehberi, kılavuzlar — bazı konular **bilerek yok**.
- `tickets.jsonl`: ≥300 etiketli Türkçe talep (5 etiket + kanal + ürün), dengeli birimler, çok konulu, yazım hatalı/WhatsApp üslubu, öfkeli/hukuki/güvenlik (hepsi insan), spam, birkaç İngilizce, birkaç injection. Sabit `split` alanı %70/15/15. `decision_examples` tablosuna yüklenir; ~25'i demo için gerçek ticket olarak da açılır.
- Seed sonunda sınıflandırıcı eğitilir (`rake decision:train`).
- `companies` (2–3 firma) → P1; gerçek kiracı izolasyonu P2.

## 7. Değerlendirme — `rake decision:benchmark[providers]`

Sabit test seti üzerinde sağlayıcı başına: birim doğruluğu + macro-F1, bot/insan hata oranı, **"insan olmalıydı → bota gitti" oranı ayrı**, riskli talep yakalama (recall), şemaya uyum, ort. süre, maliyet. Çıktı `docs/benchmark/results.md` + `.csv`. Ücretsiz kota için `BENCH_RPM` ile yavaşlatma. Anahtar/Ollama yoksa o satır "çalıştırılmadı" yazar — uydurma sayı yok.

## 8. Veri modeli ve arayüz

Migration'lar (hepsi `down` ile): `ticket_decisions` (alanlar, güven jsonb, sağlayıcı, model, süre, maliyet, denemeler jsonb, akış, durum `auto|pending_review|approved|corrected`, devir nedeni, açıklama), `decision_examples`, `decision_models`, `app_settings`, `departments`; `users` +department/skills/languages; `customers` +preferred_channel/vip; kanal check'ine `sms`,`whatsapp`; `agent_runs.source` check'ine `gemini`,`classifier`.

API: `GET/PATCH /ai_settings` (yönetici), `GET /ai_settings/models` (canlı Gemini + Ollama listesi), `GET /decisions?status=`, `POST /decisions/:id/approve|correct`.

Web: `components/ticket/decision-panel.tsx` (Neden bu birim, güven çubukları, sağlayıcı+model, devir nedeni; triage panelinin üstünde), `app/(app)/review-queue/page.tsx` + menü, `settings/page.tsx`'e yönetici "AI sağlayıcı paneli" (akış, zincir, model seçimi, eşikler, ürün adı, Gemini'de KVKK uyarısı), `ai-insights`'a karar logu; `lib/types.ts`, `lib/labels.ts`. `web/AGENTS.md` gereği önce `node_modules/next/dist/docs` okunacak.

## 9. Güvenlik / KVKK

Uzak sağlayıcıya giden her metin `PiiScrubber`'dan geçer; loglarda maskeli metin; anahtarlar yalnız ENV, API yanıtlarında asla; ücretsiz Gemini gerçek müşteri verisiyle kullanılmamalı uyarısı (panel + PLAN.md); müşteri metni `PromptIsolation` ile sarılır, karar çıktısı enum'la kısıtlı olduğundan injection karar alanına metin sızdıramaz; InputGuard eşleşmesi → insan.

## 10. Test planı

Yeni: `api/test/services/decision/*` (şema, sınıflandırıcı determinizmi, zincir fallback: kota/timeout/şema-retry, kural katmanı, güvenlik politikası), `api/test/integration/decision_flow_test.rb` (new akış, kuyruk onay/düzeltme, flag legacy'de eski davranış), ayar uçlarında yetki. Sağlayıcılar testte stub; ağ çağrısı yok. Mevcut 52 test değişmeden geçmeli.

## 11. İş listesi

**P0 (uygulanacak; ~6 commit)**
1. `PLAN.md` (bu planın tam hâli, 12 bölüm) + baz test koşusu — 30 dk — bitti: dosya repoda, 52 test yeşil.
2. Migration'lar + modeller + `AiSettings` + dotenv + `.env.example` — 1 sa — bitti: `db:migrate` / `db:rollback` temiz.
3. `DecisionSeed` + 300+ etiketli talep + KB + kurallar — 2 sa — bitti: `rake decision:reset` tek komut, split sayıları 70/15/15.
4. Karar katmanı (şema, sınıflandırıcı+eğitim, Gemini, Ollama, zincir, kurallar, politika, pipeline, taslak) + testler — 3 sa — bitti: testler yeşil; anahtarsız yapılandırmada klasik→Ollama uçtan uca çalışır.
5. API uçları + `TriageFlow` adaptörü + feature flag — 1 sa — bitti: flag iki yönde çalışır.
6. Web: karar paneli, onay kuyruğu, yönetici paneli — 2 sa — bitti: `npm run lint` + `build` temiz, tarayıcıda akış denendi.
7. Benchmark görevi + tablo — 45 dk — bitti: klasik satırı gerçek sayılarla; Gemini/Ollama satırları anahtar/servis varsa.

**P1:** çoğunluk oyu, gölge mod, düzeltmelerden yeniden eğitim butonu, embedding özellikleri, `companies`, `HATA_GUNLUGU.md`, demo senaryosu (10–12 dk) ve 5 zor soru.
**P2:** gerçek çok kiracılılık, SMS/WhatsApp kanal entegrasyonu, ShieldGemma/Natural Language moderasyonu, pgvector RAG.

## 12. Riskler / açık sorular

- Gemini model adları ve ücretsiz limitler hızlı değişiyor; panel canlı liste kullanır, tablo "doğrulanmalı" notlu.
- Gemini istemcisi anahtarsız uçtan uca denenemez → `rake decision:smoke` anahtarı girdikten sonra senin çalıştırman gerekecek.
- 300 seed talep sentetik; sınıflandırıcı skoru gerçek veriyi temsil etmez (sunumda açık söylenmeli).
- Küçük yerel modellerin Türkçe başarımı bilinmiyor; benchmark gösterecek.

## Doğrulama

1. Docker'da `bin/rails test` (önce ve sonra). 2. `rake decision:reset && rake decision:benchmark[classifier]` → tablo oluşur. 3. API + web'i ayağa kaldır; yönetici girişi → riskli talep kuyruğa düşer → onay/düzeltme → `decision_examples` artar; bot kararı → kaynaklı taslak; panelden zincir/flag değiştir → karar kaydında gerçek sağlayıcı+model değişir. 4. `git log` — commit'ler main'de, push yok, `.env` izlenmiyor.
