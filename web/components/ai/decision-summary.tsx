"use client";

import { ShieldAlert, UserRound } from "lucide-react";
import { percent } from "@/lib/format";
import {
  ATTEMPT_STATUS_LABEL,
  DECISION_STATUS_LABEL,
  DECISION_STATUS_TONE,
  PROVIDER_LABEL,
} from "@/lib/labels";
import type { DecisionFieldName, TicketDecision } from "@/lib/types";
import { Badge, cn } from "../ui";
import { DocumentAnswerPanel, HandoffBadge } from "./document-answer";

const FIELD_TITLE: Record<DecisionFieldName, string> = {
  birim: "Birim",
  cevaplayan: "Cevaplayan",
  oncelik: "Öncelik",
  risk: "Risk",
  cevap_dokumanda_var_mi: "Cevap dokümanda",
};
const FIELD_ORDER: DecisionFieldName[] = [
  "birim",
  "cevaplayan",
  "oncelik",
  "risk",
  "cevap_dokumanda_var_mi",
];

/**
 * The decision record: the five closed-option fields with confidence, why this
 * unit, the hand-off reason, and which provider + model actually produced it.
 */
/** `wide` flows the blocks into columns, for places where the summary has the full page width. */
export function DecisionSummary({
  decision,
  productLabel,
  wide = false,
}: {
  decision: TicketDecision;
  productLabel?: string;
  wide?: boolean;
}) {
  const forced = new Set(decision.explanation?.forced_by_rules ?? []);
  const terms = decision.explanation?.top_terms ?? [];
  const similar = decision.explanation?.similar_examples ?? [];
  const votes = decision.explanation?.votes ?? [];
  const shadow = decision.explanation?.shadow;
  const failed = decision.attempts.filter((a) => a.status !== "ok");

  return (
    <div
      className={cn(
        "text-xs",
        wide
          ? "gap-4 md:columns-2 [&>*]:mb-3 [&>*]:break-inside-avoid [&>*:first-child]:[column-span:all]"
          : "space-y-3",
      )}
    >
      <div className="flex flex-wrap items-center gap-1.5">
        <Badge tone={DECISION_STATUS_TONE[decision.status]}>
          {DECISION_STATUS_LABEL[decision.status]}
        </Badge>
        {decision.fields.risk === "var" && (
          <Badge tone="red">
            <ShieldAlert className="size-3" aria-hidden /> Riskli
          </Badge>
        )}
        <HandoffBadge answer={decision.answer} />
      </div>

      <DocumentAnswerPanel answer={decision.answer} />

      {shadow && (
        <div className="rounded-md border border-slate-200 bg-slate-50 p-2 text-slate-700">
          <p className="font-medium text-slate-900">
            Gölge karşılaştırma — bu karar uygulanmadı
          </p>
          <p className="mt-1">
            Yeni akış şunu yapardı:{" "}
            <strong>
              {shadow.would === "insan_onayi"
                ? "insan onayına gönderirdi"
                : shadow.would === "bot_yaniti"
                  ? "bot yanıtlardı"
                  : "birime atardı"}
            </strong>
            . Eski akış:{" "}
            {shadow.legacy.auto_sent
              ? "yanıtı otomatik gönderdi"
              : "otomatik göndermedi"}
            {shadow.legacy.priority
              ? `, öncelik ${shadow.legacy.priority}`
              : ""}
            {shadow.legacy.model
              ? ` (${shadow.legacy.source} · ${shadow.legacy.model})`
              : ""}
            .
          </p>
          {shadow.legacy_sent_but_new_would_handoff && (
            <p className="mt-1 font-medium text-red-700">
              Eski akış bu talebe kendi başına yanıt gönderdi; yeni akış insana
              devrederdi.
            </p>
          )}
        </div>
      )}

      <ul className="divide-y divide-slate-100 rounded-lg border border-slate-200">
        {FIELD_ORDER.map((field) => {
          const confidence = decision.confidences[field];
          const byRule = forced.has(field);
          return (
            <li key={field} className="flex items-center gap-2 px-3 py-2">
              <span className="w-28 shrink-0 text-slate-500">
                {FIELD_TITLE[field]}
              </span>
              <span className="min-w-0 flex-1 truncate font-medium text-slate-900">
                {decision.field_labels[field] ?? "—"}
              </span>
              {byRule ? (
                <span className="shrink-0 text-[11px] text-slate-500">
                  kural
                </span>
              ) : confidence != null ? (
                <span
                  className="flex shrink-0 items-center gap-1.5"
                  title={decision.explanation?.confidence_source}
                >
                  <span
                    className="h-1.5 w-14 overflow-hidden rounded-full bg-slate-100"
                    aria-hidden
                  >
                    <span
                      className={cn(
                        "block h-full rounded-full",
                        confidence >= 0.75
                          ? "bg-emerald-500"
                          : confidence >= 0.6
                            ? "bg-amber-500"
                            : "bg-red-500",
                      )}
                      style={{ width: `${Math.round(confidence * 100)}%` }}
                    />
                  </span>
                  <span className="w-8 text-right tabular-nums text-slate-600">
                    {percent(confidence)}
                  </span>
                </span>
              ) : null}
            </li>
          );
        })}
      </ul>

      {decision.handoff_reasons.length > 0 && (
        <div className="rounded-md border border-amber-200 bg-amber-50 p-2 text-amber-900">
          <p className="flex items-center gap-1.5 font-medium">
            <UserRound className="size-3.5" aria-hidden /> İnsana devir nedeni
          </p>
          <ul className="mt-1 list-inside list-disc space-y-0.5">
            {decision.handoff_reasons.map((reason) => (
              <li key={reason}>{reason}</li>
            ))}
          </ul>
        </div>
      )}

      <div>
        <p className="text-[11px] font-semibold uppercase tracking-wide text-slate-500">
          Neden bu birim?
        </p>
        {decision.rule_hits.length > 0 && (
          <p className="mt-1 text-slate-700">
            Kural eşleşmesi:{" "}
            {decision.rule_hits
              .map((hit) =>
                hit.match ? `${hit.name} (“${hit.match}”)` : hit.name,
              )
              .join(", ")}
          </p>
        )}
        {terms.length > 0 ? (
          <p className="mt-1 text-slate-700">
            Kararı en çok etkileyen ifadeler:{" "}
            {terms.map((t) => (
              <span
                key={t.term}
                className="mr-1 inline-block rounded bg-slate-100 px-1.5 py-0.5 text-[11px] text-slate-700"
              >
                {t.term}
              </span>
            ))}
          </p>
        ) : similar.length > 0 ? (
          <div className="mt-1 text-slate-700">
            <p>Etiketli geçmiş taleplerden en benzerleri:</p>
            <ul className="mt-1 space-y-1">
              {similar.map((s) => (
                <li
                  key={s.text}
                  className="rounded bg-slate-100 px-2 py-1 text-[11px]"
                >
                  “{s.text}” → <strong>{s.birim}</strong>{" "}
                  <span className="text-slate-500">
                    (benzerlik {percent(s.similarity)})
                  </span>
                </li>
              ))}
            </ul>
          </div>
        ) : decision.explanation?.kind === "llm_constrained" ? (
          <p className="mt-1 text-slate-600">
            Üretken model, verilen seçeneklerden birini seçmeye zorlanarak karar
            verdi; gerekçe metni üretmez.
          </p>
        ) : decision.rule_hits.length === 0 ? (
          <p className="mt-1 text-slate-500">Açıklama yok.</p>
        ) : null}
        {votes.length > 0 && (
          <ul className="mt-1 space-y-0.5 text-slate-700">
            {votes.map((v, i) => (
              <li key={`${v.provider}-${i}`}>
                {PROVIDER_LABEL[v.provider] ?? v.provider}
                {v.model ? ` (${v.model})` : ""}: birim{" "}
                <strong>{v.fields.birim}</strong>, cevaplayan{" "}
                <strong>{v.fields.cevaplayan}</strong>
              </li>
            ))}
          </ul>
        )}
        {decision.explanation?.confidence_source && (
          <p className="mt-1 text-[11px] text-slate-500">
            Güven skoru: {decision.explanation.confidence_source}
          </p>
        )}
      </div>

      <dl className="grid gap-1.5 rounded-lg border border-slate-200 bg-slate-50/80 p-3 sm:grid-cols-2">
        <div className="sm:col-span-2">
          <dt className="text-[10px] uppercase text-slate-400">Kararı veren</dt>
          <dd className="text-slate-700">
            {decision.provider ? (
              <>
                {productLabel ? `${productLabel} · ` : ""}
                {PROVIDER_LABEL[decision.provider] ?? decision.provider}
                {decision.model ? ` · ${decision.model}` : ""}
              </>
            ) : (
              "Model kararı yok (yalnızca kurallar)"
            )}
          </dd>
        </div>
        <div>
          <dt className="text-[10px] uppercase text-slate-400">Süre</dt>
          <dd>
            {decision.latency_ms != null ? `${decision.latency_ms} ms` : "—"}
          </dd>
        </div>
        <div>
          <dt className="text-[10px] uppercase text-slate-400">Maliyet</dt>
          <dd>${decision.cost_usd.toFixed(decision.cost_usd > 0 ? 5 : 0)}</dd>
        </div>
        {failed.length > 0 && (
          <div className="sm:col-span-2">
            <dt className="text-[10px] uppercase text-slate-400">
              Zincirde atlananlar
            </dt>
            <dd>
              {failed.map((a, i) => (
                <span key={`${a.provider}-${i}`} className="mr-2">
                  {a.provider}: {ATTEMPT_STATUS_LABEL[a.status] ?? a.status}
                </span>
              ))}
            </dd>
          </div>
        )}
      </dl>
    </div>
  );
}
