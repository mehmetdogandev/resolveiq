"use client";

import Link from "next/link";
import { useState } from "react";
import { Check, ChevronRight, Pencil } from "lucide-react";
import { ChannelBadge } from "@/components/badges";
import { DecisionSummary } from "@/components/ai/decision-summary";
import { useSession } from "@/components/session";
import {
  Badge,
  Button,
  Card,
  EmptyState,
  ErrorState,
  LoadingBlock,
  PageHeader,
  Select,
  cn,
} from "@/components/ui";
import { api, errorMessage } from "@/lib/api";
import { timeAgo } from "@/lib/format";
import { useApi } from "@/lib/hooks";
import { DECISION_STATUS_LABEL } from "@/lib/labels";
import type {
  DecisionFieldName,
  DecisionList,
  DecisionSchemaField,
  TicketDecision,
} from "@/lib/types";

const TABS: { key: string; label: string }[] = [
  { key: "pending_review", label: DECISION_STATUS_LABEL.pending_review },
  { key: "approved", label: DECISION_STATUS_LABEL.approved },
  { key: "corrected", label: DECISION_STATUS_LABEL.corrected },
  { key: "auto", label: DECISION_STATUS_LABEL.auto },
  { key: "shadow", label: "Gölge mod" },
  { key: "all", label: "Tüm kararlar" },
];

function ReviewCard({
  decision,
  schema,
  onDone,
  open,
  onToggle,
}: {
  decision: TicketDecision;
  schema: DecisionSchemaField[];
  onDone: () => void;
  open: boolean;
  onToggle: () => void;
}) {
  const { meta } = useSession();
  const [editing, setEditing] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [values, setValues] = useState<Record<string, string>>(() =>
    Object.fromEntries(
      schema.map((f) => [f.field, decision.fields[f.field] ?? ""]),
    ),
  );
  const pending = decision.status === "pending_review";
  const incomplete = schema.some((f) => !decision.fields[f.field]);

  async function submit(kind: "approve" | "correct") {
    setBusy(true);
    setError(null);
    try {
      const changed = Object.fromEntries(
        schema
          .filter(
            (f) =>
              values[f.field] && values[f.field] !== decision.fields[f.field],
          )
          .map((f) => [f.field, values[f.field]]),
      );
      if (kind === "correct" && Object.keys(changed).length === 0) {
        setError("Düzeltmek için en az bir alanı değiştirin.");
        return;
      }
      await api(`/decisions/${decision.id}/${kind}`, {
        method: "POST",
        body: kind === "correct" ? { fields: changed } : undefined,
      });
      onDone();
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  }

  const unit = decision.field_labels?.birim;
  const confidence = decision.confidences?.birim;
  const risky = decision.fields.risk === "var";
  const panelId = `decision-${decision.id}`;

  return (
    <li className={cn(open && "bg-slate-50/60")}>
      <button
        type="button"
        onClick={onToggle}
        aria-expanded={open}
        aria-controls={panelId}
        className="flex w-full items-center gap-3 px-4 py-2.5 text-left transition hover:bg-slate-50 focus-visible:outline-2 focus-visible:outline-accent-500"
      >
        <ChevronRight
          className={cn(
            "size-4 shrink-0 text-slate-400 transition-transform",
            open && "rotate-90",
          )}
          aria-hidden
        />
        <span className="w-24 shrink-0 font-mono text-xs text-slate-500">
          {decision.ticket?.number ?? `#${decision.ticket_id}`}
        </span>
        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm font-medium text-slate-900">
            {decision.ticket?.subject ?? "Talep"}
          </span>
          <span className="block truncate text-xs text-slate-500">
            {decision.ticket?.customer_name}
            {decision.ticket?.description
              ? ` · ${decision.ticket.description}`
              : ""}
          </span>
        </span>
        <span className="hidden shrink-0 items-center gap-1.5 md:flex">
          {risky && <Badge tone="red">Riskli</Badge>}
          {unit && <Badge tone="blue">{unit}</Badge>}
          {confidence != null && (
            <Badge
              tone={
                confidence >= 0.75
                  ? "green"
                  : confidence >= 0.6
                    ? "amber"
                    : "red"
              }
            >
              %{Math.round(confidence * 100)}
            </Badge>
          )}
        </span>
        <span className="w-20 shrink-0 text-right text-xs text-slate-500">
          {timeAgo(decision.created_at)}
        </span>
      </button>
      {open && (
        <div
          id={panelId}
          className="grid gap-4 border-t border-slate-100 px-4 pb-4 pt-3 lg:grid-cols-[minmax(0,1fr)_360px]"
        >
          <div className="min-w-0">
            {decision.ticket && (
              <>
                <div className="flex flex-wrap items-center gap-2 text-xs text-slate-500">
                  <Link
                    href={`/tickets/${decision.ticket.id}`}
                    className="font-medium text-accent-700 hover:underline"
                  >
                    Talebi aç ({decision.ticket.number})
                  </Link>
                  <ChannelBadge channel={decision.ticket.channel} />
                </div>
                <p className="mt-1 whitespace-pre-wrap text-sm leading-relaxed text-slate-700">
                  {decision.ticket.description}
                </p>
              </>
            )}

            {pending && (
              <div className="mt-4 space-y-3">
                {editing && (
                  <div className="grid gap-2 sm:grid-cols-2">
                    {schema.map((f) => (
                      <label key={f.field} className="text-xs text-slate-600">
                        {f.title}
                        <Select
                          className="mt-1 h-8 text-xs"
                          value={values[f.field] ?? ""}
                          onChange={(e) =>
                            setValues((v) => ({
                              ...v,
                              [f.field as DecisionFieldName]: e.target.value,
                            }))
                          }
                        >
                          <option value="" disabled>
                            Seçin
                          </option>
                          {f.options.map((o) => (
                            <option key={o.value} value={o.value}>
                              {o.label}
                            </option>
                          ))}
                        </Select>
                      </label>
                    ))}
                  </div>
                )}
                {error && <ErrorState message={error} />}
                <div className="flex flex-wrap gap-2">
                  {editing ? (
                    <>
                      <Button
                        variant="accent"
                        size="sm"
                        loading={busy}
                        onClick={() => void submit("correct")}
                      >
                        <Check className="size-3.5" aria-hidden /> Düzeltmeyi
                        kaydet
                      </Button>
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => setEditing(false)}
                      >
                        Vazgeç
                      </Button>
                    </>
                  ) : (
                    <>
                      <Button
                        variant="accent"
                        size="sm"
                        loading={busy}
                        disabled={incomplete}
                        onClick={() => void submit("approve")}
                      >
                        <Check className="size-3.5" aria-hidden /> Kararı onayla
                      </Button>
                      <Button
                        variant="secondary"
                        size="sm"
                        onClick={() => setEditing(true)}
                      >
                        <Pencil className="size-3.5" aria-hidden /> Düzelt
                      </Button>
                    </>
                  )}
                </div>
                <p className="text-[11px] text-slate-500">
                  {incomplete && !editing
                    ? "Model bazı alanları dolduramadı; onaylamak için önce düzeltin. "
                    : ""}
                  Onay ve düzeltmeler etiketli veriye eklenir; sınıflandırıcı bu
                  veriyle yeniden eğitilebilir.
                </p>
              </div>
            )}
            {!pending && decision.reviewed_by_name && (
              <p className="mt-3 text-xs text-slate-500">
                {decision.reviewed_by_name} ·{" "}
                {DECISION_STATUS_LABEL[decision.status].toLocaleLowerCase("tr")}{" "}
                · {timeAgo(decision.reviewed_at)}
              </p>
            )}
          </div>
          <DecisionSummary
            decision={decision}
            productLabel={meta.ai.product_label}
          />
        </div>
      )}
    </li>
  );
}

export default function ReviewQueuePage() {
  const { meta } = useSession();
  const [status, setStatus] = useState("pending_review");
  const [page, setPage] = useState(1);
  const [openIds, setOpenIds] = useState<number[]>([]);
  const toggle = (id: number) =>
    setOpenIds((ids) =>
      ids.includes(id) ? ids.filter((x) => x !== id) : [...ids, id],
    );
  const { data, error, mutate } = useApi<DecisionList>(
    `/decisions?status=${status}&page=${page}`,
    { keepPreviousData: true },
  );

  return (
    <>
      <PageHeader
        title="Onay kuyruğu"
        description="Düşük güvenli, riskli ya da 'diğer' çıkan yönlendirme kararları burada insan onayını bekler."
      />

      {meta.ai.decision_flow !== "new" && (
        <p className="mb-4 rounded-lg border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-900">
          {meta.ai.decision_flow === "shadow"
            ? "Gölge mod etkin: talepleri eski akış yanıtlıyor, karar katmanı yalnızca ne yapacağını kaydediyor (Gölge mod sekmesi)."
            : "Şu an eski (üretken triage) akışı etkin. Yeni karar katmanını yönetici Profil / AI sayfasından açabilir."}
        </p>
      )}

      <div
        className="mb-4 flex flex-wrap gap-1.5"
        role="tablist"
        aria-label="Karar durumu"
      >
        {TABS.map((tab) => {
          const count =
            tab.key === "all"
              ? undefined
              : data?.counts[tab.key as TicketDecision["status"]];
          return (
            <button
              key={tab.key}
              type="button"
              role="tab"
              aria-selected={status === tab.key}
              onClick={() => {
                setStatus(tab.key);
                setPage(1);
              }}
              className={cn(
                "rounded-full border px-3 py-1 text-xs transition",
                status === tab.key
                  ? "border-accent-500 bg-accent-50 font-medium text-accent-800"
                  : "border-slate-200 text-slate-600 hover:border-slate-300",
              )}
            >
              {tab.label}
              {count != null ? ` (${count})` : ""}
            </button>
          );
        })}
      </div>

      {status === "shadow" &&
        data?.shadow_summary &&
        data.shadow_summary.total > 0 && (
          <Card className="mb-4">
            <div className="grid gap-3 p-4 text-sm sm:grid-cols-4">
              <div>
                <p className="text-xs text-slate-500">Gölge karar</p>
                <p className="text-lg font-semibold text-slate-900">
                  {data.shadow_summary.total}
                </p>
              </div>
              <div>
                <p className="text-xs text-slate-500">
                  Yeni akış insana devrederdi
                </p>
                <p className="text-lg font-semibold text-slate-900">
                  {data.shadow_summary.would_handoff}
                </p>
              </div>
              <div>
                <p className="text-xs text-slate-500">
                  Eski akış yanıtladı, yeni akış devrederdi
                </p>
                <p
                  className={cn(
                    "text-lg font-semibold",
                    data.shadow_summary.legacy_sent_but_new_would_handoff > 0
                      ? "text-red-700"
                      : "text-slate-900",
                  )}
                >
                  {data.shadow_summary.legacy_sent_but_new_would_handoff}
                </p>
              </div>
              <div>
                <p className="text-xs text-slate-500">Öncelik uyumu</p>
                <p className="text-lg font-semibold text-slate-900">
                  {data.shadow_summary.priority_compared > 0
                    ? `${data.shadow_summary.priority_match} / ${data.shadow_summary.priority_compared}`
                    : "—"}
                </p>
              </div>
            </div>
          </Card>
        )}

      {error && !data && (
        <ErrorState message={error.message} onRetry={() => void mutate()} />
      )}
      {!data && !error && <LoadingBlock label="Kararlar yükleniyor..." />}
      {data && data.decisions.length === 0 && (
        <EmptyState
          title={
            status === "pending_review"
              ? "Onay bekleyen karar yok"
              : "Bu durumda karar yok"
          }
          description="Bir ticket'ta “Karar ver” çalıştırıldığında, güvenli tarafta kalınması gereken talepler buraya düşer."
        />
      )}
      {data && data.decisions.length > 0 && (
        <Card>
          <div className="flex items-center justify-between border-b border-slate-100 px-4 py-2 text-xs text-slate-500">
            <span>
              {data.decisions.length} karar · satıra tıklayınca ayrıntı açılır
            </span>
            <span className="flex gap-3">
              <button
                type="button"
                className="hover:text-slate-900"
                onClick={() => setOpenIds(data.decisions.map((d) => d.id))}
              >
                Tümünü aç
              </button>
              <button
                type="button"
                className="hover:text-slate-900"
                onClick={() => setOpenIds([])}
              >
                Tümünü kapat
              </button>
            </span>
          </div>
          <ul className="divide-y divide-slate-100">
            {data.decisions.map((decision) => (
              <ReviewCard
                key={`${decision.id}-${decision.status}`}
                decision={decision}
                schema={data.schema}
                onDone={() => void mutate()}
                open={openIds.includes(decision.id)}
                onToggle={() => toggle(decision.id)}
              />
            ))}
          </ul>
        </Card>
      )}

      {data && data.meta.total_pages > 1 && (
        <div className="mt-4 flex items-center justify-end gap-2 text-xs text-slate-600">
          <Button
            variant="secondary"
            size="sm"
            disabled={page <= 1}
            onClick={() => setPage(page - 1)}
          >
            Önceki
          </Button>
          <span>
            {page} / {data.meta.total_pages}
          </span>
          <Button
            variant="secondary"
            size="sm"
            disabled={page >= data.meta.total_pages}
            onClick={() => setPage(page + 1)}
          >
            Sonraki
          </Button>
        </div>
      )}
    </>
  );
}
