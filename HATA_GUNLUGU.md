# Hata günlüğü

Karar katmanı geliştirilirken karşılaşılan gerçek hatalar, kök nedenleri ve kalıcı çözümleri. Sayılar ve dosya yolları repodaki koddan ve `docs/benchmark/` çıktılarından alınmıştır.

| # | Belirti | Kök neden | Çözüm | Nerede |
|---|---------|-----------|-------|--------|
| 1 | Küçük yerel model (Ollama) karar yerine kendisine verilen şema ipucunu geri yazıyordu. | Düz "JSON modu" küçük modeli şemaya bağlamıyor. | Karar ve taslak çağrılarında JSON şemasının kendisi `format` olarak veriliyor (`strict_schema: true`), temperature 0. | `api/app/services/llm/ollama_client.rb`, `decision/providers/ollama.rb` |
| 2 | `qwen2.5:3b-instruct` birim doğruluğunda klasik modelle aynı seviyede ama hiçbir kararı otomatik uygulatamadı (otomatik karar oranı %0). | Üretken modelin kendi beyan ettiği güven skoru kalibre değil; eşiklerin altında kalıyor. | Varsayılan karar modeli klasik sınıflandırıcı (softmax olasılığı). Üretken modeller zincirde yedek; güven kaynağı karar kaydında yazıyor. | `docs/benchmark/results.md` |
| 3 | `gemma3:1b` riskli taleplerin hiçbirini kendi başına işaretlemedi (ham risk yakalama %0). | 1B parametreli model Türkçe risk ifadelerini ayırt edemiyor. | Risk kararı modele bırakılmıyor: kural katmanı (hukuk, güvenlik, küfür, spam) modelden önce çalışıyor; sistem düzeyinde yakalama 6/6. | `api/config/decision_rules.yml`, `decision/rule_layer.rb` |
| 4 | Ollama açıldıktan sonra uygulama bir süre "erişilemiyor" demeye devam ediyordu. | Erişilebilirlik sonucu süresiz önbelleğe alınmıştı. | Önbellek 5 saniyelik TTL'e indirildi. | `api/app/services/llm.rb` (`OLLAMA_CACHE_TTL`) |
| 5 | Yerel LLM kapatılınca eski ajanlar (örüntü taraması, çözüm paketi) 503 döndü. | Ücretsiz tercih ("local") doğrudan Ollama'ya bağlıydı; Gemini yalnızca yeni karar zincirinde vardı. | `LOCAL_LLM_ENABLED` bayrağı (varsayılan 0). Kapalıyken Ollama hiç yoklanmıyor, ücretsiz tercih Gemini'ye gidiyor; ücretli tercih hâlâ yalnız OpenAI. | `api/app/services/llm.rb` (`free_provider`) |
| 6 | Embedding eğitimi `Embedding kotası doldu (429)` ile yarıda kesildi (312 örneğin 104'ünde). | Gemini ücretsiz katmanının dakikalık embedding kotası. | Vektörler örnek başına veritabanına yazıldığı için eğitim kaldığı yerden sürüyor; toplu işlerde 429 gelince bekleyip yeniden deniyor (`patient: true`). Canlı karar beklemez, zincirde sıradaki sağlayıcıya geçer. | `decision/embedder.rb`, `classifier/embedding_trainer.rb` |
| 7 | "Panel anahtar değerlerini döndürmez" testi geliştirici makinesinde kırıldı (`gemini: true` bekleneni bozdu). | dotenv test ortamında da `api/.env` dosyasını yüklüyor; testler geliştiricinin gerçek anahtarını görüyordu. | Test başlangıcında sağlayıcı anahtarları ve `LOCAL_LLM_ENABLED` ortamdan siliniyor; testler ağ ve anahtar bağımsız. | `api/test/test_helper.rb` |
| 8 | Embedding testi `"Sipariş / Kargo"` bekliyordu, sistem `"Sipariş ve Kargo"` döndürdü. | Birim etiketi şemada değişmiş, test eski metinde kalmıştı. | Test, tek doğruluk kaynağı olan şema etiketine hizalandı. | `decision/schema.rb`, `test/services/decision/decision_units_test.rb` |
| 9 | Testlerde `Object#stub` bulunamadı. | Minitest 6 bu yardımcıyı içermiyor. | Tek metodu geçici değiştiren `with_stub` yardımcısı yazıldı. | `api/test/test_helper.rb` |
| 10 | Disk dolunca Docker servisi komutlara yanıt vermedi; geliştirme ortamı açılamadı. | Yerel model imajları ve ağırlıkları (Ollama) + build önbelleği diski doldurdu. | Yerel LLM isteğe bağlı compose profiline alındı (`--profile local-llm`); varsayılan kurulum yalnızca PostgreSQL + API. | `docker-compose.yml` |

## Çıkarılan dersler

- Kapalı seçenekli karar için üretken model hem yavaş hem kalibrasyonsuz; küçük bir sınıflandırıcı + kural katmanı daha öngörülebilir.
- Güvenlik modelin doğruluğuna değil, modelden önce ve sonra çalışan katmanlara (kural, enjeksiyon taraması, eşik politikası) dayanmalı.
- Ücretsiz kota bir hata değil, tasarım girdisi: her uzak çağrının bir yedeği ya da kaldığı yerden sürme yolu olmalı.
- Testler geliştirici ortamından (anahtar, çalışan servis) bağımsız olmalı.


## 11. Bot yanıtı 70-90 saniye sürüyordu ("AI cevap vermiyor")

- **Belirti:** Talepte karar çalışıyor ama yanıt dakikalar sonra geliyor; ekranda hiçbir şey olmuyormuş gibi görünüyor.
- **Neden:** Üretim zincirinin ilk modeli `gemini-3.8-flash` ücretsiz katmanda aşırı yüklüydü: 30-40 sn bekleyip zaman aşımına düşüyor ya da 503 dönüyordu; zincir ancak ondan sonra Flash-Lite'a geçiyordu.
- **Ölçüm:** Aynı istek `gemini-3.5-flash-lite` / `3.1-flash-lite` ile 1.0-1.5 sn, `3.8-flash` ile 40 sn zaman aşımı.
- **Çözüm:** Üretim zinciri Flash-Lite ile başlıyor (3.8-flash son çare), üretim zaman aşımı 30 → 15 sn, hata veren model 5 dakika atlanıyor (devre kesici). Uçtan uca süre 68-88 sn → 3-4 sn.
