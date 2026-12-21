"use client";

import { useState } from "react";
import { ArrowDown, ArrowUp, RefreshCw, TriangleAlert } from "lucide-react";
import { api, errorMessage } from "@/lib/api";
import { useApi } from "@/lib/hooks";
import { PROVIDER_LABEL } from "@/lib/labels";
import type { AiModelLists, AiSettingsPayload, AiSettingsValues, DecisionProviderName } from "@/lib/types";
import { useSession } from "../session";
import { Badge, Button, Card, CardHeader, ErrorState, Input, LoadingBlock, Select, cn } from "../ui";

type DraftProvider = AiSettingsValues["draft_chain"][number];

function ChainEditor<T extends string>({
  title,
  hint,
  chain,
  options,
  status,
  onChange,
}: {
  title: string;
  hint: string;
  chain: T[];
  options: T[];
  status: AiSettingsPayload["providers"];
  onChange: (next: T[]) => void;
}) {
  const unused = options.filter((o) => !chain.includes(o));
  const move = (index: number, delta: number) => {
    const next = [...chain];
    const target = index + delta;
    if (target < 0 || target >= next.length) return;
    [next[index], next[target]] = [next[target], next[index]];
    onChange(next);
  };

  return (
    <div>
      <p className="text-xs font-semibold text-slate-900">{title}</p>
      <p className="mt-0.5 text-[11px] text-slate-500">{hint}</p>
      <ol className="mt-2 space-y-1.5">
        {chain.map((name, index) => {
          const info = status.find((p) => p.name === name);
          return (
            <li key={name} className="flex items-center gap-2 rounded-lg border border-slate-200 px-3 py-2 text-xs">
              <span className="flex size-5 shrink-0 items-center justify-center rounded-full bg-slate-900 text-[10px] font-semibold text-white">{index + 1}</span>
              <div className="min-w-0 flex-1">
                <p className="font-medium text-slate-900">{PROVIDER_LABEL[name] ?? name}</p>
                <p className={cn("truncate", info?.available ? "text-slate-500" : "text-amber-700")}>
                  {info?.available ? `Çalışacak model: ${info.model ?? "—"}` : `Kullanılamıyor: ${info?.reason ?? "bilinmiyor"} — zincirde atlanır`}
                </p>
              </div>
              <Button variant="ghost" size="sm" aria-label={`${name} yukarı`} disabled={index === 0} onClick={() => move(index, -1)}>
                <ArrowUp className="size-3.5" aria-hidden />
              </Button>
              <Button variant="ghost" size="sm" aria-label={`${name} aşağı`} disabled={index === chain.length - 1} onClick={() => move(index, 1)}>
                <ArrowDown className="size-3.5" aria-hidden />
              </Button>
              <Button variant="ghost" size="sm" disabled={chain.length === 1} onClick={() => onChange(chain.filter((c) => c !== name))}>
                Çıkar
              </Button>
            </li>
          );
        })}
      </ol>
      {unused.length > 0 && (
        <div className="mt-2 flex flex-wrap gap-1.5">
          {unused.map((name) => (
            <Button key={name} variant="secondary" size="sm" onClick={() => onChange([...chain, name])}>
              + {name}
            </Button>
          ))}
        </div>
      )}
    </div>
  );
}

/**
 * Manager-only panel: which flow is active and which providers / models really
 * run. What is saved here is exactly what the decision records later show.
 */
export function ProviderPanel() {
  const { refreshMeta } = useSession();
  const settings = useApi<AiSettingsPayload>("/ai_settings");
  const models = useApi<AiModelLists>("/ai_settings/models");
  // Unsaved edits; until the manager changes something the saved settings are shown.
  const [edits, setEdits] = useState<AiSettingsValues | null>(null);
  const [saving, setSaving] = useState(false);
  const [retraining, setRetraining] = useState<"tfidf" | "embedding" | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  if (settings.error && !settings.data) return <ErrorState message={settings.error.message} onRetry={() => void settings.mutate()} />;
  if (!settings.data) return <LoadingBlock label="AI ayarları yükleniyor..." />;

  const data = settings.data;
  const form = edits ?? data.settings;
  const set = <K extends keyof AiSettingsValues>(key: K, value: AiSettingsValues[K]) => setEdits({ ...form, [key]: value });
  const geminiModels = (models.data?.gemini.models ?? []).filter((m) => m.generate);
  const usesGemini = form.decision_chain.includes("gemini") || form.draft_chain.includes("gemini");

  async function save() {
    setSaving(true);
    setError(null);
    setMessage(null);
    try {
      const res = await api<AiSettingsPayload>("/ai_settings", { method: "PATCH", body: { settings: form } });
      await settings.mutate(res, { revalidate: false });
      setEdits(null);
      refreshMeta();
      setMessage("Kaydedildi. Yeni kararlar bu yapılandırmayla alınır.");
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setSaving(false);
    }
  }

  async function retrain(kind: "tfidf" | "embedding") {
    setRetraining(kind);
    setError(null);
    setMessage(null);
    try {
      await api(`/ai_settings/retrain?kind=${kind}`, { method: "POST" });
      await settings.mutate();
      setMessage(kind === "embedding" ? "Embedding sınıflandırıcı yeniden eğitildi." : "Sınıflandırıcı eğitim verisi ve insan düzeltmeleriyle yeniden eğitildi.");
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setRetraining(null);
    }
  }

  const trainCount = data.dataset.filter((d) => d.split === "train").reduce((sum, d) => sum + d.count, 0);
  const corrections = data.dataset.filter((d) => d.source !== "seed").reduce((sum, d) => sum + d.count, 0);

  return (
    <Card className="lg:col-span-2">
      <CardHeader
        title="AI sağlayıcı paneli"
        description="Hangi akışın ve hangi modelin çalışacağını buradan seçersiniz. Karar kayıtları her zaman gerçekten çalışan sağlayıcıyı ve modeli gösterir. Anahtarlar yalnızca sunucudaki .env dosyasında durur."
      />
      <div className="space-y-6 px-4 pb-4">
        <div>
          <p className="text-xs font-semibold text-slate-900">Akış (feature flag)</p>
          <div className="mt-2 grid gap-2 sm:grid-cols-3">
            {(
              [
                ["new", "Yeni: karar katmanı", "Kurallar → karar modeli → insan onayı ya da KB-temelli bot yanıtı. Üretken model yalnızca taslak yazar."],
                ["shadow", "Gölge: karşılaştır", "Talepleri eski akış yanıtlar; karar katmanı yalnızca ne yapacağını kaydeder. Geçişten önce farkı görmek için."],
                ["legacy", "Eski: üretken triage", "Birim, öncelik ve yanıt tek bir üretken model çağrısıyla üretilir (karşılaştırma için korunur)."],
              ] as const
            ).map(([value, title, text]) => (
              <button
                key={value}
                type="button"
                onClick={() => set("decision_flow", value)}
                aria-pressed={form.decision_flow === value}
                className={cn(
                  "rounded-lg border p-3 text-left transition",
                  form.decision_flow === value ? "border-accent-500 bg-accent-50 ring-2 ring-accent-100" : "border-slate-200 hover:border-slate-300",
                )}
              >
                <p className="flex items-center gap-2 text-sm font-semibold text-slate-900">
                  {title} {form.decision_flow === value && <Badge tone="teal">Seçili</Badge>}
                </p>
                <p className="mt-1 text-xs text-slate-600">{text}</p>
              </button>
            ))}
          </div>
        </div>

        <div className="grid gap-6 lg:grid-cols-2">
          <ChainEditor<DecisionProviderName>
            title="Karar zinciri"
            hint="Sırayla denenir; hata, kota ya da zaman aşımında bir sonrakine geçilir."
            chain={form.decision_chain}
            options={data.options.decision_providers}
            status={data.providers}
            onChange={(next) => set("decision_chain", next)}
          />
          <ChainEditor<DraftProvider>
            title="Taslak zinciri (yalnızca 'bot' kararından sonra)"
            hint="KB pasajlarına dayalı yanıt taslağını yazan üretken sağlayıcılar. Hiçbiri yanıt vermezse KB adımları birebir alıntılanır."
            chain={form.draft_chain}
            options={data.options.draft_providers as DraftProvider[]}
            status={data.providers}
            onChange={(next) => set("draft_chain", next)}
          />
        </div>

        <div>
          <p className="text-xs font-semibold text-slate-900">Karar stratejisi</p>
          <div className="mt-2 grid gap-2 sm:grid-cols-2">
            {(
              [
                ["fallback", "Sıralı yedekleme", "İlk yanıt veren sağlayıcının kararı kullanılır; diğerleri yalnızca hata, kota ya da zaman aşımında denenir."],
                ["majority", "Çoğunluk oyu", "Zincirdeki tüm sağlayıcılara sorulur, en çok oy alan seçenek kazanır. Güven = oy oranı; bölünmüş oy insana gider. Daha yavaş."],
              ] as const
            ).map(([value, title, text]) => (
              <button
                key={value}
                type="button"
                onClick={() => set("decision_strategy", value)}
                aria-pressed={form.decision_strategy === value}
                className={cn(
                  "rounded-lg border p-3 text-left transition",
                  form.decision_strategy === value ? "border-accent-500 bg-accent-50 ring-2 ring-accent-100" : "border-slate-200 hover:border-slate-300",
                )}
              >
                <p className="text-sm font-semibold text-slate-900">{title}</p>
                <p className="mt-1 text-xs text-slate-600">{text}</p>
              </button>
            ))}
          </div>
        </div>

        {usesGemini && (
          <p className="flex items-start gap-2 rounded-lg border border-amber-200 bg-amber-50 px-3 py-2 text-xs text-amber-900">
            <TriangleAlert className="mt-0.5 size-4 shrink-0" aria-hidden />
            Gemini ücretsiz katmanında gönderilen içerik Google ürünlerini geliştirmek için kullanılabilir. Demo verisiyle sorun yok; gerçek müşteri verisi (KVKK)
            için yerel modeli ya da ücretli katmanı kullanın. Metinler gönderilmeden önce e-posta, telefon ve seri numarasından arındırılır.
          </p>
        )}

        <div className="grid gap-4 lg:grid-cols-3">
          <div>
            <div className="flex items-center justify-between">
              <label htmlFor="gemini-decision" className="text-xs font-semibold text-slate-900">
                Gemini karar modeli
              </label>
              <button type="button" className="text-[11px] text-accent-700 hover:underline" onClick={() => void models.mutate()}>
                <RefreshCw className="mr-1 inline size-3" aria-hidden />
                Listeyi yenile
              </button>
            </div>
            <Select id="gemini-decision" className="mt-1 h-8 text-xs" value={form.gemini_decision_model} onChange={(e) => set("gemini_decision_model", e.target.value)}>
              <option value="">Otomatik (en yeni flash-lite)</option>
              {form.gemini_decision_model && !geminiModels.some((m) => m.id === form.gemini_decision_model) && (
                <option value={form.gemini_decision_model}>{form.gemini_decision_model}</option>
              )}
              {geminiModels.map((m) => (
                <option key={m.id} value={m.id}>
                  {m.id}
                </option>
              ))}
            </Select>
            <p className="mt-1 text-[11px] text-slate-500">
              {!data.keys.gemini
                ? "GEMINI_API_KEY tanımlı değil; liste boş."
                : models.data?.gemini.error
                  ? `Liste alınamadı: ${models.data.gemini.error}`
                  : `Anahtarınızın erişebildiği ${geminiModels.length} model Google'dan canlı listelendi. Ücretsiz kota bilgisi API'de yok; AI Studio'dan kontrol edin.`}
            </p>
          </div>
          <div>
            <label htmlFor="gemini-draft" className="text-xs font-semibold text-slate-900">
              Gemini taslak modeli
            </label>
            <Select id="gemini-draft" className="mt-1 h-8 text-xs" value={form.gemini_draft_model} onChange={(e) => set("gemini_draft_model", e.target.value)}>
              <option value="">Otomatik (en yeni flash-lite)</option>
              {form.gemini_draft_model && !geminiModels.some((m) => m.id === form.gemini_draft_model) && (
                <option value={form.gemini_draft_model}>{form.gemini_draft_model}</option>
              )}
              {geminiModels.map((m) => (
                <option key={m.id} value={m.id}>
                  {m.id}
                </option>
              ))}
            </Select>
          </div>
          <div>
            <label htmlFor="ollama-decision" className="text-xs font-semibold text-slate-900">
              Yerel karar modeli (Ollama)
            </label>
            <Select id="ollama-decision" className="mt-1 h-8 text-xs" value={form.ollama_decision_model} onChange={(e) => set("ollama_decision_model", e.target.value)}>
              <option value="">Varsayılan (LOCAL_LLM_MODEL)</option>
              {form.ollama_decision_model && !(models.data?.ollama.models ?? []).some((m) => m.id === form.ollama_decision_model) && (
                <option value={form.ollama_decision_model}>{form.ollama_decision_model}</option>
              )}
              {(models.data?.ollama.models ?? []).map((m) => (
                <option key={m.id} value={m.id}>
                  {m.id}
                  {m.size_bytes ? ` (${(m.size_bytes / 1e9).toFixed(1)} GB)` : ""}
                </option>
              ))}
            </Select>
            <p className="mt-1 text-[11px] text-slate-500">
              {models.data?.ollama.reachable ? "Ollama'da indirilmiş modeller listelendi." : "Yerel LLM kapalı ya da erişilemiyor (LOCAL_LLM_ENABLED=1 + docker compose --profile local-llm up -d)."}
            </p>
          </div>
        </div>

        <div className="rounded-lg border border-slate-200 p-3">
          <div className="flex flex-wrap items-start justify-between gap-3">
            <div className="min-w-0">
              <p className="text-sm font-semibold text-slate-900">Belgeye dayalı otomatik yanıt</p>
              <p className="mt-1 text-xs text-slate-600">
                Açıkken bot, yüklü ürün belgelerinde tam karşılığı olan, doğrulamadan geçen ve risk taşımayan talepleri kendisi yanıtlar. Kapalıyken hiçbir
                mesaj otomatik gönderilmez; tüm talepler insana gider.
              </p>
            </div>
            <button
              type="button"
              role="switch"
              aria-checked={form.auto_reply_enabled}
              aria-label="Belgeye dayalı otomatik yanıt"
              onClick={() => set("auto_reply_enabled", !form.auto_reply_enabled)}
              className={cn("relative h-6 w-11 shrink-0 rounded-full transition", form.auto_reply_enabled ? "bg-emerald-500" : "bg-slate-300")}
            >
              <span className={cn("absolute top-0.5 size-5 rounded-full bg-white shadow transition-all", form.auto_reply_enabled ? "left-[22px]" : "left-0.5")} />
            </button>
          </div>
          <div className="mt-3 grid gap-4 sm:grid-cols-2">
            <label className="text-xs font-semibold text-slate-900">
              Otomatik yanıt güven eşiği
              <Input
                type="number"
                min={0}
                max={1}
                step={0.05}
                className="mt-1 h-8 text-xs"
                value={form.auto_reply_min_confidence}
                onChange={(e) => set("auto_reply_min_confidence", Number(e.target.value))}
              />
              <span className="mt-1 block text-[11px] font-normal text-slate-500">Belge kapsamı güveni bunun altındaysa talep insana gider.</span>
            </label>
            <label className="text-xs font-semibold text-slate-900">
              Talep başına en fazla otomatik yanıt
              <Input
                type="number"
                min={0}
                max={5}
                step={1}
                className="mt-1 h-8 text-xs"
                value={form.auto_reply_max_per_ticket}
                onChange={(e) => set("auto_reply_max_per_ticket", Number(e.target.value))}
              />
              <span className="mt-1 block text-[11px] font-normal text-slate-500">Müşteri tekrar yazarsa talep bir uzmana devredilir.</span>
            </label>
          </div>
        </div>

        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <label className="text-xs font-semibold text-slate-900">
            Birim güven eşiği
            <Input
              type="number"
              min={0}
              max={1}
              step={0.05}
              className="mt-1 h-8 text-xs"
              value={form.min_confidence}
              onChange={(e) => set("min_confidence", Number(e.target.value))}
            />
            <span className="mt-1 block text-[11px] font-normal text-slate-500">Altındaysa talep insana gider.</span>
          </label>
          <label className="text-xs font-semibold text-slate-900">
            Bot güven eşiği
            <Input
              type="number"
              min={0}
              max={1}
              step={0.05}
              className="mt-1 h-8 text-xs"
              value={form.bot_min_confidence}
              onChange={(e) => set("bot_min_confidence", Number(e.target.value))}
            />
            <span className="mt-1 block text-[11px] font-normal text-slate-500">Bot yanıtı için gereken en düşük güven.</span>
          </label>
          <label className="text-xs font-semibold text-slate-900">
            Arayüzde görünen ad
            <Input className="mt-1 h-8 text-xs" value={form.product_label} maxLength={60} onChange={(e) => set("product_label", e.target.value)} />
            <span className="mt-1 block text-[11px] font-normal text-slate-500">Gerçek sağlayıcı ve model bu adın yanında gösterilir.</span>
          </label>
          <label className="flex items-start gap-2 text-xs text-slate-700">
            <input
              type="checkbox"
              className="mt-0.5 accent-accent-600"
              checked={form.escalate_low_confidence}
              onChange={(e) => set("escalate_low_confidence", e.target.checked)}
            />
            <span>
              <span className="font-semibold text-slate-900">Düşük güvende sıradakine sor</span>
              <span className="mt-1 block text-[11px] text-slate-500">İlk sağlayıcı eşiğin altındaysa zincirdeki bir sonraki de denenir.</span>
            </span>
          </label>
        </div>

        <div className="rounded-lg border border-slate-200 bg-slate-50/80 p-3 text-xs text-slate-700">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <p className="font-semibold text-slate-900">Klasik sınıflandırıcı (karar modeli)</p>
            <Button variant="secondary" size="sm" loading={retraining === "tfidf"} disabled={retraining !== null} onClick={() => void retrain("tfidf")}>
              Yeniden eğit
            </Button>
          </div>
          {data.classifier ? (
            <p className="mt-1">
              {data.classifier.name} · {data.classifier.trained_on} örnekle eğitildi · doğrulama birim doğruluğu{" "}
              {data.classifier.metrics.validation_accuracy_birim != null ? `%${Math.round(data.classifier.metrics.validation_accuracy_birim * 100)}` : "—"}
            </p>
          ) : (
            <p className="mt-1 text-amber-700">Henüz eğitilmiş model yok. Sunucuda `bin/rails decision:seed` çalıştırın.</p>
          )}
          <p className="mt-1 text-slate-500">
            Eğitim verisi: {trainCount} örnek ({corrections} tanesi insan onayı/düzeltmesinden). Test seti sabittir ve eğitime hiç girmez.
          </p>
        </div>

        <div className="rounded-lg border border-slate-200 bg-slate-50/80 p-3 text-xs text-slate-700">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <p className="font-semibold text-slate-900">Embedding sınıflandırıcı (karar modeli)</p>
            <Button variant="secondary" size="sm" loading={retraining === "embedding"} disabled={retraining !== null} onClick={() => void retrain("embedding")}>
              Embedding ile eğit
            </Button>
          </div>
          {data.embedding.model ? (
            <p className="mt-1">
              {data.embedding.model.name} · {data.embedding.model.trained_on} örnekle eğitildi · doğrulama birim doğruluğu{" "}
              {data.embedding.model.metrics.validation_accuracy_birim != null ? `%${Math.round(data.embedding.model.metrics.validation_accuracy_birim * 100)}` : "—"}
            </p>
          ) : (
            <p className="mt-1 text-amber-700">Henüz eğitilmedi. Zincire eklemeden önce eğitin; ilk eğitim tüm örnekleri vektöre çevirdiği için dakikalar sürebilir.</p>
          )}
          <p className="mt-1 text-slate-500">
            Vektör kaynağı: {data.embedding.identity} (.env: DECISION_EMBEDDING_PROVIDER / DECISION_EMBEDDING_MODEL). Açıklama olarak en benzer etiketli talepler gösterilir.
          </p>
        </div>

        {error && <ErrorState message={error} />}
        {message && <p className="text-sm text-emerald-700">{message}</p>}
        <Button variant="accent" loading={saving} onClick={() => void save()}>
          Ayarları kaydet
        </Button>
      </div>
    </Card>
  );
}
