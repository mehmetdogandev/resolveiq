"use client";

import { useState } from "react";
import { Sparkles, Zap } from "lucide-react";
import { api, errorMessage } from "@/lib/api";
import { ProviderPanel } from "@/components/ai/provider-panel";
import { useSession } from "@/components/session";
import { Badge, Button, Card, CardHeader, PageHeader, cn } from "@/components/ui";
import type { AiProviderPreference, Me } from "@/lib/types";

export default function SettingsPage() {
  const { me, meta, refreshMe, refreshMeta } = useSession();
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const pref = me.ai_provider_preference === "paid" ? "paid" : "gemini";

  async function setPreference(next: AiProviderPreference) {
    if (next === pref) return;
    setSaving(true);
    setError(null);
    setOk(null);
    try {
      const res = await api<{ user: Me }>("/me", { method: "PATCH", body: { ai_provider_preference: next } });
      refreshMe(res.user);
      refreshMeta();
      setOk(next === "paid" ? "Ücretli OpenAI modeline geçildi." : "Ücretsiz Gemini modeline dönüldü.");
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setSaving(false);
    }
  }

  return (
    <>
      <PageHeader title="Profil & AI ayarları" description="Varsayılan yol yerel ücretsiz LLM; istediğinizde ücretli API’ye anında geçin." />

      <div className="grid gap-4 lg:grid-cols-2">
        <Card>
          <CardHeader title="Hesap" description="Oturum bilgileriniz" />
          <dl className="space-y-2 px-4 pb-4 text-sm">
            <div className="flex justify-between gap-4">
              <dt className="text-slate-500">Ad</dt>
              <dd className="font-medium text-slate-900">{me.name}</dd>
            </div>
            <div className="flex justify-between gap-4">
              <dt className="text-slate-500">E-posta</dt>
              <dd className="font-medium text-slate-900">{me.email}</dd>
            </div>
            <div className="flex justify-between gap-4">
              <dt className="text-slate-500">Rol</dt>
              <dd className="font-medium text-slate-900">{me.role === "manager" ? "Yönetici" : "Destek uzmanı"}</dd>
            </div>
            <div className="flex justify-between gap-4">
              <dt className="text-slate-500">Ekip</dt>
              <dd className="font-medium text-slate-900">{me.team_name}</dd>
            </div>
          </dl>
        </Card>

        <Card>
          <CardHeader
            title="AI model tercihi"
            description="Eski (üretken triage) akışı, örüntü taraması ve çözüm ajanları için kişisel tercih. Anahtarlar tarayıcıya gitmez."
          />
          <div className="space-y-3 px-4 pb-4">
            <button
              type="button"
              disabled={saving}
              onClick={() => void setPreference("gemini")}
              className={cn(
                "flex w-full items-start gap-3 rounded-lg border p-3 text-left transition",
                pref === "gemini" ? "border-accent-500 bg-accent-50 ring-2 ring-accent-100" : "border-slate-200 hover:border-slate-300",
              )}
            >
              <Sparkles className="mt-0.5 size-5 text-teal-700" aria-hidden />
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-2">
                  <p className="text-sm font-semibold text-slate-900">Ücretsiz (Google Gemini)</p>
                  {pref === "gemini" && <Badge tone="teal">Aktif</Badge>}
                </div>
                <p className="mt-1 text-xs text-slate-600">
                  Google Gemini ücretsiz katmanı. Token ücreti yok; yerel model çalıştırılmaz.
                  {meta.ai.gemini_configured === false && " Sunucuda GEMINI_API_KEY tanımlı değil."}
                </p>
                {meta.ai.models && (
                  <dl className="mt-2 space-y-1.5 text-xs">
                    {([
                      ["Karar zinciri", meta.ai.models.decision],
                      ["Üretim zinciri", meta.ai.models.generation],
                    ] as const).map(([label, chain]) => (
                      <div key={label}>
                        <dt className="font-medium text-slate-700">{label}</dt>
                        <dd className="mt-0.5 flex flex-wrap items-center gap-1">
                          {chain.map((id, i) => (
                            <span key={id} className="flex items-center gap-1">
                              {i > 0 && <span className="text-slate-400" aria-hidden>→</span>}
                              <code className="rounded bg-white px-1.5 py-0.5 text-[11px] text-slate-700 ring-1 ring-slate-200">{id}</code>
                            </span>
                          ))}
                        </dd>
                      </div>
                    ))}
                    <p className="text-slate-500">Kota, hata ya da zaman aşımında sıradaki modele geçilir.</p>
                  </dl>
                )}
              </div>
            </button>

            <button
              type="button"
              disabled={saving || meta.ai.openai_configured === false}
              onClick={() => void setPreference("paid")}
              className={cn(
                "flex w-full items-start gap-3 rounded-lg border p-3 text-left transition",
                pref === "paid" ? "border-accent-500 bg-accent-50 ring-2 ring-accent-100" : "border-slate-200 hover:border-slate-300",
                meta.ai.openai_configured === false && "opacity-60",
              )}
            >
              <Zap className="mt-0.5 size-5 text-amber-600" aria-hidden />
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-2">
                  <p className="text-sm font-semibold text-slate-900">Ücretli API (OpenAI)</p>
                  {pref === "paid" && <Badge tone="amber">Aktif</Badge>}
                </div>
                <p className="mt-1 text-xs text-slate-600">
                  {meta.ai.paid_model ?? "gpt-4o-mini"} — daha hızlı / güçlü; kullanım başına tahmini ücret.
                  {meta.ai.openai_configured === false && " Sunucuda OPENAI_API_KEY tanımlı değil."}
                </p>
              </div>
            </button>

            {error && <p className="text-sm text-red-600">{error}</p>}
            {ok && <p className="text-sm text-emerald-700">{ok}</p>}
            <Button type="button" variant="secondary" disabled={saving} onClick={() => void setPreference(pref === "paid" ? "gemini" : "paid")}>
              {saving ? "Kaydediliyor..." : pref === "paid" ? "Ücretsiz modele dön" : "Ücretli modele geç"}
            </Button>
          </div>
        </Card>

        {me.role === "manager" && <ProviderPanel />}
      </div>
    </>
  );
}
