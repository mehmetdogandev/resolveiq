"use client";

import { Bot, Check, Database, FileText, UserRound, X } from "lucide-react";
import { API_URL } from "@/lib/api";
import { percent } from "@/lib/format";
import type { DocumentAnswer, DocumentChunk } from "@/lib/types";
import { OrdersList } from "../orders-list";
import { Badge } from "../ui";

const CHECK_LABEL: Record<string, string> = {
  retrieval: "Belge parçası bulundu",
  coverage: "Belgeler soruyu tam karşılıyor",
  confidence: "Güven eşiğin üstünde",
  draft: "Kaynaklı taslak yazıldı",
  quality_gate: "Kalite kontrolü",
  verification: "Her iddia belgeyle doğrulandı",
  sent: "Müşteriye gönderildi",
  understanding: "Talep anlaşıldı / eksik bilgi soruldu",
  provider: "Model yanıtı",
  records: "Müşteri kayıtlarına bakıldı",
};
const COVERAGE_LABEL = { tam: "Tam", kismen: "Kısmen", hayir: "Yok", other: "Belirsiz" } as const;
const REASON_BADGE: Record<string, string> = {
  not_in_docs: "Belgelerde yok",
  partial: "Belgelerde kısmen var",
  low_confidence: "Bot emin değil",
  safety: "Güvenlik riski",
  risk: "Risk / yetki sınırı",
  guard: "Talimat enjeksiyonu",
  verification_failed: "Doğrulama başarısız",
  no_draft: "Taslak çıkarılamadı",
  limit: "Otomatik yanıt sınırı",
  provider_error: "Model yanıt vermedi",
  other: "Konu dışı",
  unclear: "Soru anlaşılamadı",
};

/** Opens the PDF in a new tab on the cited page. */
export function pageUrl(chunk: Pick<DocumentChunk, "document_id" | "page_number">) {
  return `${API_URL}/api/v1/documents/${chunk.document_id}/file#page=${chunk.page_number}`;
}

export function HandoffBadge({ answer }: { answer?: DocumentAnswer | null }) {
  if (!answer?.outcome) return null;
  if (answer.outcome === "asked" && !answer.followup) {
    return (
      <Badge tone="teal">
        <Bot className="size-3" aria-hidden /> Bot müşteriden bilgi istedi — yanıt bekliyor
      </Badge>
    );
  }
  if (answer.outcome === "draft" && !answer.followup) {
    return (
      <Badge tone="teal">
        <Bot className="size-3" aria-hidden /> Bot yanıtı hazır — onayınızı bekliyor
      </Badge>
    );
  }
  if (answer.outcome === "sent" && !answer.followup) {
    return (
      <Badge tone="green">
        <Bot className="size-3" aria-hidden /> Bot yanıtladı
      </Badge>
    );
  }
  return (
    <Badge tone="amber">
      <UserRound className="size-3" aria-hidden /> İnsana devir: {answer.followup ? "Müşteri tekrar yazdı" : (REASON_BADGE[answer.reason_code ?? ""] ?? answer.reason_code)}
    </Badge>
  );
}

/** What the bot did with the product documents: passages with page numbers, and each check it passed or failed. */
export function DocumentAnswerPanel({ answer }: { answer?: DocumentAnswer | null }) {
  if (!answer?.outcome) return null;
  const sent = answer.outcome === "sent";
  const answered = sent || answer.outcome === "draft" || answer.outcome === "asked";
  const chunks = answer.chunks ?? [];
  const checks = answer.checks ?? [];
  const records = answer.records;
  const matched = records?.matched ?? [];

  return (
    <div className="space-y-2 rounded-lg border border-slate-200 p-3">
      <div className="flex flex-wrap items-center gap-1.5">
        <p className="mr-1 text-[11px] font-semibold uppercase tracking-wide text-slate-500">Belgeye dayalı yanıt</p>
        <HandoffBadge answer={answer} />
        {answer.partial && answered && (
          <Badge tone="amber" className="font-normal">
            Kısmi yanıt
          </Badge>
        )}
      </div>

      {answer.partial && answered && <p className="text-[11px] text-slate-500">Kısmi yanıt: belgeler sorunun yalnızca bir bölümünü karşılıyor.</p>}

      {(answer.followup?.reason || (!answered && answer.reason)) && (
        <p className="rounded-md border border-amber-200 bg-amber-50 px-2 py-1.5 text-amber-900">{answer.followup?.reason ?? answer.reason}</p>
      )}

      {answer.understood && (
        <p className="rounded-md bg-slate-50 px-2 py-1.5 text-slate-700">
          <span className="font-medium text-slate-900">Botun anladığı:</span> {answer.understood}
        </p>
      )}
      {answer.outcome === "asked" && (answer.questions ?? []).length > 0 && (
        <ul className="list-inside list-decimal text-slate-700">
          {(answer.questions ?? []).map((q) => (
            <li key={q}>{q}</li>
          ))}
        </ul>
      )}

      {answer.coverage && (
        <p className="text-slate-700">
          Belgeler soruyu karşılıyor mu? <strong>{COVERAGE_LABEL[answer.coverage.kapsam] ?? answer.coverage.kapsam}</strong> · güven{" "}
          <strong>{percent(answer.coverage.guven)}</strong>
          {answer.min_confidence != null && <span className="text-slate-500"> (eşik {percent(answer.min_confidence)})</span>}
        </p>
      )}

      {checks.length > 0 && (
        <ul className="space-y-0.5">
          {checks.map((c) => (
            <li key={c.name} className="flex items-start gap-1.5" title={c.detail}>
              {c.passed ? <Check className="mt-0.5 size-3.5 shrink-0 text-emerald-600" aria-hidden /> : <X className="mt-0.5 size-3.5 shrink-0 text-red-600" aria-hidden />}
              <span className={c.passed ? "text-slate-700" : "font-medium text-red-700"}>
                {CHECK_LABEL[c.name] ?? c.name}
                <span className="sr-only">{c.passed ? " (geçti)" : " (kaldı)"}</span>
              </span>
            </li>
          ))}
        </ul>
      )}

      {answer.verification && answer.verification.desteklenmeyen.length > 0 && (
        <div className="rounded-md bg-red-50 px-2 py-1.5 text-red-800">
          <p className="font-medium">Belgelerle desteklenmeyen iddialar</p>
          <ul className="mt-0.5 list-inside list-disc">
            {answer.verification.desteklenmeyen.map((claim) => (
              <li key={claim}>{claim}</li>
            ))}
          </ul>
        </div>
      )}

      {records && (
        <div>
          <p className="flex flex-wrap items-center gap-1.5 text-[11px] font-semibold uppercase tracking-wide text-slate-500">
            <Database className="size-3.5" aria-hidden /> Botun baktığı kayıtlar
            {records.tool && <code className="rounded bg-slate-100 px-1 py-0.5 font-mono text-[11px] font-normal normal-case tracking-normal text-slate-700">{records.tool}</code>}
          </p>
          {records.query && <p className="mt-1 text-slate-700">{records.query}</p>}
          {records.note && <p className="mt-1 rounded-md border border-amber-200 bg-amber-50 px-2 py-1.5 text-amber-900">{records.note}</p>}
          {matched.length > 0 ? (
            <div className="mt-1.5 overflow-hidden rounded-md border border-slate-200 [&_li]:px-2">
              <OrdersList orders={matched} />
            </div>
          ) : (
            <p className="mt-1 text-slate-500">
              Eşleşen sipariş yok
              {records.total_orders != null && <> · müşterinin toplam {records.total_orders} siparişi var</>}
            </p>
          )}
          {matched.length > 0 && records.total_orders != null && (
            <p className="mt-1 text-[11px] text-slate-500">
              Müşterinin {records.total_orders} siparişinden {matched.length} tanesi bu taleple eşleşti.
            </p>
          )}
        </div>
      )}

      {chunks.length > 0 && (
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-wide text-slate-500">{answered ? "Kullanılan belge parçaları" : "Bulunan belge parçaları"}</p>
          <ul className="mt-1 space-y-1.5">
            {chunks.map((chunk) => (
              <li key={chunk.id} className="rounded-md bg-slate-50 p-2">
                <a
                  href={pageUrl(chunk)}
                  target="_blank"
                  rel="noreferrer"
                  className="inline-flex items-center gap-1 font-medium text-accent-700 hover:underline"
                  title="PDF'i bu sayfada aç"
                >
                  <FileText className="size-3.5" aria-hidden />
                  {chunk.short_title}, {chunk.page_end > chunk.page_number ? `s.${chunk.page_number}-${chunk.page_end}` : `s.${chunk.page_number}`}
                </a>
                {chunk.section_title && <span className="ml-1 text-slate-500">· {chunk.section_title}</span>}
                <p className="mt-1 line-clamp-3 whitespace-pre-line text-[11px] leading-relaxed text-slate-600">{chunk.content}</p>
              </li>
            ))}
          </ul>
        </div>
      )}
    </div>
  );
}
