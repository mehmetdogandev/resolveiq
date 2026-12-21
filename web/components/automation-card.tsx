"use client";

import Link from "next/link";
import { useState } from "react";
import { mutate as mutateAll } from "swr";
import { Bot, FilePlus2, UserRound } from "lucide-react";
import { api, errorMessage } from "@/lib/api";
import { percent, timeAgo } from "@/lib/format";
import type { AutomationMetrics } from "@/lib/types";
import { Badge, Button, Card, CardHeader, EmptyState } from "./ui";

/** Document-grounded bot: automatic resolution rate against the 80% target, hand-off reasons and knowledge gaps. */
export function AutomationCard({ data }: { data: AutomationMetrics }) {
  const rate = data.auto_rate ?? 0;
  const maxReason = Math.max(1, ...data.reasons.map((r) => r.count));
  const reached = data.auto_rate != null && rate >= data.target;
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<string | null>(null);

  // The bot works through open tickets nobody decided on yet, five per click (free-tier quota).
  async function answerPending() {
    setBusy(true);
    setNote(null);
    try {
      const res = await api<{ processed: number; answered: number; remaining: number }>("/ai/answer_pending", { method: "POST", body: { limit: 5 } });
      setNote(`${res.processed} talep işlendi: ${res.answered} tanesini bot yanıtladı, ${res.processed - res.answered} tanesi insana gitti. Kalan: ${res.remaining}.`);
      await mutateAll(() => true);
    } catch (err) {
      setNote(errorMessage(err));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="mt-4 grid gap-4 lg:grid-cols-3">
      <Card>
        <CardHeader
          title="Otomatik çözülme oranı"
          description={`Bot yalnızca belgede tam karşılığı olan, doğrulanmış ve risksiz yanıtları gönderir. ${data.documents} belge yüklü.`}
          action={!data.enabled ? <Badge tone="amber">Otomatik yanıt kapalı</Badge> : undefined}
        />
        {data.decided === 0 ? (
          <EmptyState title="Henüz karar yok" description="Bir talepte karar katmanını çalıştırın." />
        ) : (
          <div className="p-4">
            <div className="flex items-end justify-between">
              <p className={`text-3xl font-semibold leading-none ${reached ? "text-emerald-700" : "text-slate-900"}`}>{percent(rate)}</p>
              <p className="text-xs text-slate-500">
                {data.auto_answered} / {data.decided} talep
              </p>
            </div>
            <div className="relative mt-3 h-3 rounded-full bg-slate-100" role="img" aria-label={`Otomatik çözülme oranı ${percent(rate)}, hedef ${percent(data.target)}`}>
              <div className={`h-full rounded-full ${reached ? "bg-emerald-500" : "bg-accent-500"}`} style={{ width: `${Math.min(rate, 1) * 100}%` }} />
              <div className="absolute -top-1 h-5 w-0.5 bg-slate-900" style={{ left: `${data.target * 100}%` }} aria-hidden />
            </div>
            <div className="relative mt-1 h-4 text-[11px] text-slate-600">
              <span className="absolute -translate-x-1/2" style={{ left: `${data.target * 100}%` }}>
                hedef {percent(data.target)}
              </span>
            </div>
            <dl className="mt-3 grid grid-cols-2 gap-2 text-xs">
              <div className="rounded-md bg-slate-50 p-2">
                <dt className="flex items-center gap-1 text-slate-500">
                  <Bot className="size-3.5" aria-hidden /> Bot yanıtladı
                </dt>
                <dd className="mt-0.5 text-base font-semibold text-slate-900">{data.auto_answered}</dd>
              </div>
              <div className="rounded-md bg-slate-50 p-2">
                <dt className="flex items-center gap-1 text-slate-500">
                  <UserRound className="size-3.5" aria-hidden /> İnsana devir
                </dt>
                <dd className="mt-0.5 text-base font-semibold text-slate-900">
                  {data.handed_off} <span className="text-xs font-normal text-slate-500">({percent(data.handoff_rate)})</span>
                </dd>
              </div>
            </dl>
            {data.undecided > 0 && (
              <div className="mt-3 rounded-md border border-accent-100 bg-accent-50/60 p-2">
                <p className="text-xs text-slate-700">
                  <strong>{data.undecided}</strong> açık talebe henüz bakılmadı.
                </p>
                <Button size="sm" variant="accent" className="mt-1.5" loading={busy} onClick={() => void answerPending()}>
                  <Bot className="size-3.5" aria-hidden /> Sıradaki 5 talebi bota yanıtlat
                </Button>
              </div>
            )}
            {note && <p className="mt-2 text-xs text-slate-700">{note}</p>}
            {(data.in_progress ?? 0) > 0 && (
              <p className="mt-2 text-xs text-slate-600">
                <strong>{data.in_progress}</strong> talepte bot müşteriden bilgi bekliyor (henüz çözülmedi, devredilmedi).
              </p>
            )}
            <p className="mt-2 text-[11px] text-slate-500">Güven eşiği {percent(data.min_confidence)}. Oran, karar katmanından geçen talepler üzerinden hesaplanır.</p>
          </div>
        )}
      </Card>

      <Card>
        <CardHeader title="En sık insana devir nedenleri" description="Bot neden yanıt yazmadı?" />
        {data.reasons.length === 0 ? (
          <EmptyState title="Devir yok" />
        ) : (
          <ul className="space-y-2.5 p-4">
            {data.reasons.map((r) => (
              <li key={r.code}>
                <div className="flex justify-between text-xs">
                  <span className="text-slate-700">{r.label}</span>
                  <span className="font-medium text-slate-900">{r.count}</span>
                </div>
                <div className="mt-1 h-2 overflow-hidden rounded-full bg-slate-100">
                  <div className="h-full rounded-full bg-amber-500" style={{ width: `${(r.count / maxReason) * 100}%` }} />
                </div>
              </li>
            ))}
          </ul>
        )}
      </Card>

      <Card>
        <CardHeader title="Bilgi bankası boşlukları" description="Belgelerde karşılığı bulunamadığı için insana giden sorular." />
        {data.knowledge_gaps.length === 0 ? (
          <EmptyState title="Boşluk yok" description="Belgelerde bulunamayan soru kaydedilmedi." />
        ) : (
          <ul className="max-h-80 divide-y divide-slate-100 overflow-y-auto">
            {data.knowledge_gaps.map((gap) => {
              const params = new URLSearchParams({
                title: gap.subject ?? "Yeni makale",
                ...(gap.product ? { product: gap.product } : {}),
                body: `Müşteri sorusu (talep ${gap.ticket_number ?? gap.ticket_id}):\n${gap.question ?? ""}\n\nBelgelerde eksik: ${gap.reason ?? ""}\n\n1. `,
              });
              return (
                <li key={gap.decision_id} className="px-4 py-2.5 text-xs">
                  <Link href={`/tickets/${gap.ticket_id}`} className="font-medium text-slate-900 hover:underline">
                    {gap.subject ?? gap.question}
                  </Link>
                  <p className="mt-0.5 line-clamp-2 text-slate-600">{gap.reason}</p>
                  <div className="mt-1 flex items-center justify-between gap-2 text-[11px] text-slate-500">
                    <span>
                      {gap.product_name ?? "Genel"} · {timeAgo(gap.created_at)}
                    </span>
                    <Link href={`/knowledge/new?${params.toString()}`} className="inline-flex items-center gap-1 font-medium text-accent-700 hover:underline">
                      <FilePlus2 className="size-3.5" aria-hidden /> Makale taslağı oluştur
                    </Link>
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </Card>
    </div>
  );
}
