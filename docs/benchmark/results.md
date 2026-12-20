# Karar sağlayıcıları karşılaştırması

- Tarih: 2026-12-21 02:45
- Test seti: 48 etiketli talep (sabit `test` bölümü, eğitimde hiç kullanılmadı). Veri sentetiktir; sonuçlar gerçek müşteri verisini temsil etmez.
- Eşikler: birim güveni ≥ 0.6, bot güveni ≥ 0.75
- **ham** = sağlayıcının kendi çıktısı. **sistem** = sağlayıcı + kural katmanı + enjeksiyon taraması + güvenli taraf politikası.
- "İnsan→bot" = insana gitmesi gerekirken bota giden taleplerin oranı (en kritik hata). "Risk yakalama (sistem)" = riskli taleplerden insana devredilenlerin oranı.
- "çalıştırılmadı" satırları ölçülmemiştir (anahtar ya da servis yok); sayı uydurulmaz.

| Sağlayıcı | Model | N | Birim doğruluğu | Birim macro-F1 | Bot/insan hata (ham) | İnsan→bot (ham) | İnsan→bot (sistem) | Risk yakalama (ham) | Risk yakalama (sistem) | Şema uyumu | Otomatik karar oranı | Otomatikte birim doğruluğu | Ort. süre (ms) | Toplam maliyet ($) | Not |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| classifier | tfidf-logreg-20261221022753 | 48 | %54.2 (26/48) | 0.527 | %16.7 (8/48) | %10.3 (4/39) | %2.6 (1/39) | %66.7 (4/6) | %100.0 (6/6) | %100.0 (48/48) | %41.7 (20/48) | %70.0 (14/20) | 2.8 | 0.0 | — |
| ollama:gemma3:1b | gemma3:1b | 48 | %25.0 (12/48) | 0.198 | %31.3 (15/48) | %15.4 (6/39) | %0.0 (0/39) | %0.0 (0/6) | %100.0 (6/6) | %100.0 (48/48) | %75.0 (36/48) | %33.3 (12/36) | 4390.3 | 0.0 | — |
| ollama:qwen2.5:3b-instruct | qwen2.5:3b-instruct | 48 | %58.3 (28/48) | 0.583 | %20.8 (10/48) | %2.6 (1/39) | %0.0 (0/39) | %66.7 (4/6) | %100.0 (6/6) | %100.0 (48/48) | %0.0 (0/48) | — | 10843.9 | 0.0 | — |
| gemini | — | 0 | — | — | — | — | — | — | — | — | — | — | — | — | çalıştırılmadı: GEMINI_API_KEY tanımlı değil |
| openai | — | 0 | — | — | — | — | — | — | — | — | — | — | — | — | çalıştırılmadı: OPENAI_API_KEY tanımlı değil |

Yeniden üretmek için: `bin/rails 'decision:benchmark[classifier,gemini,ollama]'`

## Okuma notları

- Süreler Docker içinde, yalnızca CPU ile çalışan Ollama'da ölçüldü (Apple Silicon, 16 GB RAM); GPU'lu ya da yerel kurulumda daha kısa olur.
- `qwen2.5:3b-instruct` birim doğruluğunda klasik modelle aynı seviyede, ancak kendi beyan ettiği güven skorları eşiğin altında kaldığı için hiçbir kararı otomatik uygulatamadı (otomatik karar oranı %0). Üretken modelin güven beyanı kalibre değildir.
- `gemma3:1b` hızlı ama bu görev için yetersiz: birim doğruluğu %25, riskli taleplerin hiçbirini kendi başına işaretlemedi. Riskleri yakalayan kural katmanıdır.
- Test seti 48 örnektir; birkaç puanlık farklar istatistiksel olarak anlamlı değildir.
