"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { GitBranch, RefreshCw } from "lucide-react";
import { api } from "@/lib/api";
import type { AgentRun, DraftOutput, TicketDecision, TicketDetail } from "@/lib/types";
import { AiErrorNotice } from "../ai/ai-unavailable";
import { DecisionSummary } from "../ai/decision-summary";
import { RunMeta } from "../ai/run-meta";
import { useSession } from "../session";
import { Button, Card, Spinner } from "../ui";
import type { Draft } from "./reply-composer";

type DecideResponse = {
  flow: "new";
  decision: TicketDecision;
  run: AgentRun<DraftOutput> | null;
  ticket: TicketDetail;
  auto_sent: boolean;
  auto_sent_skip: string | null;
};

/** New flow: rules -> decision model -> human queue, or a KB-grounded bot reply. */
export function DecisionPanel({
  ticket,
  autoRun,
  onTicket,
  onDraft,
}: {
  ticket: TicketDetail;
  autoRun: boolean;
  onTicket: (t: TicketDetail) => void;
  onDraft: (d: Draft) => void;
}) {
  const { meta } = useSession();
  const [running, setRunning] = useState(false);
  const [error, setError] = useState<unknown>(null);
  const [autoSent, setAutoSent] = useState(false);
  const autoStarted = useRef(false);
  const decision = ticket.latest_decision;
  const draftRun = decision?.draft_run ?? null;
  const draft = draftRun?.output;
  // Document-grounded answer line (when product documents are loaded).
  const docAnswer = decision?.answer?.outcome ? decision.answer : null;
  const docSent = docAnswer?.outcome === "sent";

  async function decide() {
    setRunning(true);
    setError(null);
    setAutoSent(false);
    try {
      const res = await api<DecideResponse>(`/tickets/${ticket.id}/triage`, { method: "POST" });
      onTicket(res.ticket);
      setAutoSent(res.auto_sent);
    } catch (err) {
      setError(err);
    } finally {
      setRunning(false);
    }
  }

  useEffect(() => {
    if (autoRun && !ticket.latest_decision && !autoStarted.current) {
      autoStarted.current = true;
      void decide();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [autoRun, ticket.latest_decision]);

  return (
    <Card className="border-accent-100">
      <div className="flex items-center justify-between gap-2 border-b border-accent-100 bg-accent-50/60 px-4 py-3">
        <h2 className="flex items-center gap-1.5 text-sm font-semibold text-slate-900">
          <GitBranch className="size-4 text-accent-600" aria-hidden /> Yönlendirme kararı
        </h2>
        {decision && !running && (
          <Button variant="ghost" size="sm" onClick={() => void decide()}>
            <RefreshCw className="size-3.5" aria-hidden /> Yeniden karar ver
          </Button>
        )}
      </div>
      <div className="space-y-3 p-4">
        {running && <Spinner label="Kurallar ve karar modeli çalışıyor…" />}
        {!decision && !running && !error && (
          <div className="space-y-2">
            <p className="text-xs text-slate-600">
              Talebin hangi birime gideceğine ve botun mu insanın mı cevaplayacağına karar modeli karar verir. Güven düşükse ya da risk varsa talep insan
              onayına düşer.
            </p>
            <Button variant="accent" size="sm" onClick={() => void decide()}>
              <GitBranch className="size-3.5" aria-hidden /> Karar ver
            </Button>
          </div>
        )}
        {error != null && <AiErrorNotice error={error} />}

        {decision && !running && (
          <>
            <DecisionSummary decision={decision} productLabel={meta.ai.product_label} />

            {decision.status === "pending_review" && (
              <Link href="/review-queue" className="inline-block text-xs font-medium text-accent-700 hover:underline">
                Onay kuyruğunda aç →
              </Link>
            )}

            {draftRun && (
              <div className="rounded-lg border border-teal-200 bg-teal-50/70 p-3">
                <p className="mb-1 text-[11px] font-semibold uppercase tracking-wide text-teal-800">
                  {docAnswer
                    ? docSent
                      ? "Bot yanıtı müşteriye gönderildi (belge kaynaklı)"
                      : draft?.draft_reply
                        ? "Uzman için taslak öneri — müşteriye gönderilmedi"
                        : "Bot yanıt yazmadı — talep insana devredildi"
                    : draft?.grounded
                      ? autoSent
                        ? "Gönderilen bot yanıtı (kaynaklı)"
                        : "Bot yanıt taslağı (kaynaklı)"
                      : "Taslak kaynakla desteklenmedi — gönderilmedi"}
                </p>
                {draft?.draft_reply ? (
                  <p className="whitespace-pre-wrap text-xs leading-relaxed text-slate-800">{draft.draft_reply}</p>
                ) : (
                  <p className="text-xs text-slate-600">
                    {docAnswer?.reason ?? "Bilgi bankasındaki pasajlar bu soruyu karşılamadı; yanıt uydurulmadı."}
                  </p>
                )}
                {draft && (draft.articles ?? []).length > 0 && (
                  <p className="mt-2 text-[11px] text-teal-900">
                    Kaynak doküman:{" "}
                    {draft.articles.map((a, i) => (
                      <span key={a.id}>
                        {i > 0 && ", "}
                        <Link href={`/knowledge/${a.slug}`} className="underline">
                          {a.title}
                        </Link>
                      </span>
                    ))}
                  </p>
                )}
                {draft?.grounded && draft.draft_origin === "kb_extractive" && (
                  <p className="mt-1 text-[11px] text-slate-600">Bu metin bir model tarafından yazılmadı; bilgi bankasındaki adımlar birebir alıntılandı.</p>
                )}
                {(draft?.grounded || docAnswer) && !autoSent && !docSent && draft?.draft_reply && (
                  <Button variant="secondary" size="sm" className="mt-2" onClick={() => onDraft({ body: draft.draft_reply, origin: "ai_draft" })}>
                    Taslağı yanıta yükle
                  </Button>
                )}
                <RunMeta run={draftRun} />
              </div>
            )}
          </>
        )}
      </div>
    </Card>
  );
}
