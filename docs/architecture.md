# ResolveIQ mimarisi

## Genel bakış

```mermaid
flowchart LR
  subgraph Vercel
    W["Next.js 16 App Router<br/>resolveiq.mehmetdogandev.com"]
  end
  subgraph Render["Render (Frankfurt)"]
    A["Rails 8.1 API (Puma)<br/>api-resolveiq.mehmetdogandev.com"]
    P[("PostgreSQL 17")]
  end
  subgraph LocalDev["Yerel Docker"]
    Ol["Ollama local LLM"]
  end
  O["OpenAI API<br/>gpt-4o-mini (profil: ücretli)"]
  W -- "fetch, credentials: include<br/>JSON + HttpOnly cookie" --> A
  A --> P
  A -- "InputGuard + HybridRouter" --> Ol
  A -- "user.ai_provider_preference=paid" --> O
```

- Monorepo: `web/` (frontend) ve `api/` (backend). İki uygulama yalnızca `/api/v1` altındaki JSON HTTP API ile konuşur.
- Frontend tamamen istemci tarafında veri çeker (SWR). Sunucu bileşenlerinde gizli bilgi yoktur. Tarayıcıya giden tek ortam değişkeni `NEXT_PUBLIC_API_URL`'dir.
- Varsayılan LLM: Docker Ollama. `OPENAI_API_KEY` yalnızca Render/env; kullanıcı Profil'den `paid` seçince kullanılır.
- AI boru hattı: `InputGuard` → `ExecutionPolicy` → `HybridExecutionRouter` → `AgentRunner` → `agent_runs` (şeffaflık alanları).

## Backend katmanları

| Katman | Dosyalar | Sorumluluk |
|--------|----------|------------|
| Controller | `app/controllers/api/v1/*` | Parametre, yetki, HTTP durum kodu. İş mantığı içermez |
| Concern | `Authentication`, `Authorization`, `OriginCheck` | Cookie oturumu, rol kontrolü (403), CSRF için Origin izin listesi |
| Servis | `TicketOperations`, `IncidentOperations`, `TriageAgent`, `TriageApplier`, `TriageAutoSender`, `PatternDetector`, `ResolutionAgent`, `AgentRunner`, `InputGuard`, `ExecutionPolicy`, `HybridExecutionRouter`, `RepeatableEngine`, `KbRetriever`, `KbDocumentTemplate`, `DraftQualityGate`, `Llm` (+ Ollama/OpenAI), `SimilarityIndex`, `PiiScrubber`, `DashboardMetrics`, `HealthCheck`, `DemoSeed` | Tüm iş kuralları ve AI akışları |
| Sunum | `TicketPresenter`, modellerdeki `summary_json` / `detail_json` | API yanıt şekli |
| Model | `User`, `Session`, `Customer`, `Ticket`, `TicketMessage`, `KnowledgeArticle`, `TicketArticle`, `Incident`, `IncidentTicket`, `AgentRun`, `AuditLog` | Doğrulama, enum, kapsam (scope) |

### Veri modeli

```mermaid
erDiagram
  USER ||--o{ SESSION : has
  USER ||--o{ TICKET : "assignee"
  CUSTOMER ||--o{ TICKET : opens
  TICKET ||--o{ TICKET_MESSAGE : has
  TICKET }o--o{ KNOWLEDGE_ARTICLE : "ticket_articles"
  INCIDENT }o--o{ TICKET : "incident_tickets (similarity)"
  AGENT_RUN }o--|| TICKET : "subject (polymorphic)"
  AGENT_RUN }o--|| INCIDENT : "subject (polymorphic)"
  INCIDENT }o--|| AGENT_RUN : detected_by_run
  AUDIT_LOG }o--|| USER : actor
```

Veritabanı kısıtları: enum alanlarında check constraint, çözülmüş ticket'ta `resolved_at` zorunluluğu, müşteri mesajlarının iç not olamaması, olay güveninin 0..1 aralığında olması, `lower(email)` ve ticket numarası için benzersiz indeksler, etiketlerde GIN indeksi.

### Hata sözleşmesi

Tüm hatalar `{ "error": "...", "code": "...", "details"?: {...} }` biçimindedir.

| Durum | Ne zaman |
|-------|----------|
| 400 | Eksik parametre, geçersiz işlem (ör. onaylanmamış olaya toplu yanıt) |
| 401 | Oturum yok veya süresi dolmuş |
| 403 | Rol yetkisi yok, izin verilmeyen Origin |
| 404 | Kayıt yok |
| 422 | Doğrulama hatası, alan bazlı `details` ile |
| 429 | Hız sınırı (giriş 10/dk, AI 30/dk) |
| 502 | AI sağlayıcı hatası (zaman aşımı, 5xx); başarısız `agent_run` kaydedilir |
| 503 | AI yapılandırılmamış (`ai_unavailable`, kurulum talimatıyla) veya health'te veritabanı kapalı |

## AI katmanı

### Boru hattı (guardrails)

`AgentRunner`: **InputGuard** → **ExecutionPolicy** → **HybridExecutionRouter** → RepeatableEngine veya **Llm** (+ **PromptIsolation** XML) → sanitize → **DraftQualityGate** / **KbRetriever**.

| Kapı | Davranış |
|------|----------|
| InputGuard | Konu, mesaj, artifact regex taraması; hit → `blocked_injection`, 0 token |
| ExecutionPolicy | Eksik metin / finans-hukuk yetki → `needs_human`, uydurma yok |
| HybridRouter | `repeatable` (onaylı benzer triage cache) / `light_generative` / `deep_generative` (etiket) |
| Sağlayıcı | `users.ai_provider_preference`: **local→Ollama**, **paid→OpenAI** (kademe sağlayıcı seçmez) |
| KbRetriever | Ürün + benzerlik; prompt’a makale **gövdesi/adımları** (yalnız title yasak) |
| DraftQualityGate | Ack-only (“bildiriminizi aldık…”) reddi; en az prosedür adımı şart |
| TriageAutoSender | Yalnız `grounded` draft müşteriye gider |

Pitch’teki “hafif=HF 7B / yoğun=OpenAI” ayrımı kodda **profil tercihine** bağlandı: local iken deep de Ollama.

### Bilgi bankasına dayalı çözüm

- Makale yazarlık sözleşmesi: `KbDocumentTemplate` (Belirtiler, Teşhis adımları, Kök nedenler, Söylenmeyecekler, Eskalasyon).
- Triage / resolution / pattern prompt’ları KB gövdesi taşır; müşteri metni prosedür adımlı olmalı.
- Generic isim+ürün “kaydı inceliyoruz” şablonları auto-send edilmez.

```mermaid
sequenceDiagram
  participant U as Uzman / Yönetici
  participant API as Rails API
  participant S as SimilarityIndex
  participant KB as KbRetriever
  participant L as Llm Ollama veya OpenAI
  participant DB as PostgreSQL
  U->>API: POST /ai/pattern_scan
  API->>S: Son 30 gün, ürün bazlı TF-IDF kümeleri
  S-->>API: Aday gruplar + ortak terimler
  API->>KB: Ürün makaleleri body
  API->>L: Grup + KB PII maskeli
  L-->>API: Belirtiler, kanıt, olası kök neden
  API->>DB: Incident proposed + AgentRun
  U->>API: POST triage veya prepare_resolution
  API->>KB: Ticket ürün makaleleri
  API->>L: Ticket + KB gövde
  L-->>API: Adımlı draft_reply veya customer_reply
  API->>API: DraftQualityGate
  API->>DB: AgentRun grounded + isteğe bağlı auto-reply
```

- **`Llm`**: `openai` / `ollama` / `fallback` (`AI_DEMO_MODE=1`) / `fake` (test) / `unavailable` (503).
- **`AgentRunner`**: `agent_runs` + şeffaflık alanları (`execution_tier`, `decision_reason`, guard).
- **Benzerlik**: Türkçe fold, TF-IDF; küme eşikleri 0,22 / 0,30; min 3 ticket.
- **Incident**: tarama yalnız `proposed`; onay olmadan toplu yanıt yok.

## Frontend yapısı

| Yol | Ekran |
|-----|-------|
| `/login` | Demo kullanıcı düğmeleri, form, API durumu |
| `/dashboard` | Veritabanından hesaplanan metrikler, onay bekleyen AI işleri, olaylar, dağılımlar, son AI çalıştırmaları, etkinlik |
| `/tickets`, `/tickets/new`, `/tickets/[id]` | Liste ve filtreler; oluşturma (isteğe bağlı otomatik triage); ticket çalışma alanı (konuşma, yanıt, triage, özellikler, ilişkili kayıtlar, bilgi bankası, çözüm önerisi) |
| `/inbox` | Birleşik gelen kutusu: liste + önizleme + müşteri geçmişi |
| `/customers/[id]` | Müşteri geçmişi |
| `/knowledge`, `/knowledge/new`, `/knowledge/[slug]` | Bilgi bankası listesi, oluşturma, görüntüleme/düzenleme, yayın |
| `/ai-insights` | Örüntü taraması, olay inceleme, çözüm paketi, AI çalıştırma geçmişi ve maliyet |

Ortak parçalar: `lib/api.ts` (tek fetch sarmalayıcısı, `ApiError`), `lib/types.ts` (API tipleri), `components/session.tsx` (oturum + meta), `components/ui.tsx` (tasarım bileşenleri).

## Kararlar

| Karar | Gerekçe |
|-------|---------|
| Cookie oturumu, token değil | JavaScript belirtece erişemez; aynı üst alan adında `SameSite=Lax` yeterli |
| Migration ve seed build adımında | Render ücretsiz planında pre-deploy yok; açılışta migration çalıştırmak güvensiz |
| Arka plan kuyruğu yok | Ücretsiz katmanda ayrı worker yok; AI çağrıları kullanıcı isteğiyle senkron ve kısa |
| LLM öncesi TF-IDF filtresi | Maliyeti düşürür, kanıtı şeffaf kılar, LLM'e yalnızca aday gruplar gider |
| Deterministik fallback etiketli ve isteğe bağlı | Demo güvenliği sağlar ama gerçek AI gibi sunulmaz |
| Yerel LLM (Ollama) varsayılan olarak kapalı | Sunum makinesinde yer yok; kod duruyor, `LOCAL_LLM_ENABLED=1` ile açılır. Ücretsiz sağlayıcı Gemini |
| Gemini iki zincir: karar (Flash-Lite) ve üretim | Kapalı seçenekli kararlar hızlı ve ucuz modelle, temperature 0; 429 / 5xx / zaman aşımında sıradaki model, hata veren model 5 dk atlanır |
| Otomatik yanıt yalnızca belgeye dayalı | Ajan yalnızca sistemdeki belgelere dayanan, doğrulamadan geçmiş ve risk taşımayan cevapları otomatik gönderir; geri kalan her şey insana gider. |
| Kaynak gösterimini sistem ekler | Model sayfa numarası uyduramaz; atıf, seçilen parçanın kayıtlı sayfasından gelir |
| PDF baytları veritabanında | Render ücretsiz planında kalıcı disk yok; SHA-256 ile tekrar yükleme engellenir |
| Clef (cloudflare/clef, OpenRouter) kullanılmadı | Karar modeli olarak değerlendirildi: 27B ağırlık yerelde çalışmadı; OpenRouter üzerinden ücretli; ayrı bir Decisions API'si var, OpenAI uyumlu sohbet ucu değil; AB bölgesel yönlendirme yok. `Llm` arayüzü korunduğu için bir Decisions API istemcisi tek sınıf olarak eklenebilir |

## Belgeye dayalı yanıt akışı

```mermaid
sequenceDiagram
  participant U as Uzman / kanal
  participant P as Decision::Pipeline
  participant R as Kurallar + karar zinciri
  participant D as DocumentRetriever
  participant G as Gemini (karar zinciri)
  participant W as Gemini (üretim zinciri)
  participant T as Ticket
  U->>P: talep (triage)
  P->>R: InputGuard, kurallar, birim / risk kararı
  alt risk, güvenlik, enjeksiyon ya da "diğer"
    R-->>P: engel + neden
    P->>T: insana devir (neden kaydı, onay kuyruğu)
  else engel yok
    P->>D: ürün filtresiyle 4-6 parça
    D-->>P: parçalar + sayfa numaraları
    P->>G: kapsam? (tam / kısmen / hayır + güven)
    alt tam değil ya da güven < eşik
      P->>T: insana devir ("Belgelerde bulunamadı: …") + uzmana taslak
    else tam ve güven ≥ 0.80
      P->>W: adım adım yanıt (yalnızca parçalardan)
      P->>G: doğrulama: her iddia parçada var mı?
      alt desteklenmeyen iddia ya da kalite kapısı kaldı
        P->>T: insana devir ("Doğrulama başarısız")
      else geçti
        P->>T: otomatik yanıt + AI notu + kaynaklar, durum "müşteri yanıtı bekleniyor"
      end
    end
  end
  Note over T: Müşteri tekrar yazarsa talep insana geçer (talep başına 1 otomatik yanıt)
```
