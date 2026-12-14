"use client";

import { ShieldAlert, ShieldCheck, UserRound } from "lucide-react";
import { formatUsd } from "@/lib/format";
import { SOURCE_LABEL, TIER_LABEL } from "@/lib/labels";
import type { AgentRun } from "@/lib/types";
import { AiSourceBadge } from "../badges";
import { Badge } from "../ui";

const TIER_TONE: Record<string, "teal" | "blue" | "violet" | "amber" | "red" | "slate"> = {
  repeatable: "teal",
  light_generative: "blue",
  deep_generative: "violet",
  needs_human: "amber",
  blocked_injection: "red",
};

/** Full decision transparency card shown after every agent run. */
export function AgentPanel({ run }: { run: AgentRun<unknown> }) {
  const tier = run.execution_tier;
  const tokens = run.tokens_in + run.tokens_out;

  return (
    <div className="mt-3 rounded-lg border border-slate-200 bg-slate-50/80 p-3 text-xs text-slate-600">
      <div className="flex flex-wrap items-center gap-2">
        <p className="text-[11px] font-semibold uppercase tracking-wide text-slate-500">Ajan karar & şeffaflık</p>
        {tier && <Badge tone={TIER_TONE[tier] ?? "slate"}>{TIER_LABEL[tier]}</Badge>}
        <AiSourceBadge run={run} />
        {run.guard_status === "blocked" ? (
          <Badge tone="red">
            <ShieldAlert className="size-3" aria-hidden />
            InputGuard
          </Badge>
        ) : run.guard_status === "passed" ? (
          <Badge tone="green">
            <ShieldCheck className="size-3" aria-hidden />
            Girdi temiz
          </Badge>
        ) : null}
      </div>

      {run.decision_reason && <p className="mt-2 leading-relaxed text-slate-700">{run.decision_reason}</p>}

      <dl className="mt-2 grid gap-1.5 sm:grid-cols-2">
        <div>
          <dt className="text-[10px] uppercase text-slate-400">Kaynak</dt>
          <dd>
            {SOURCE_LABEL[run.source] ?? run.source}
            {run.model ? ` · ${run.model}` : ""}
          </dd>
        </div>
        <div>
          <dt className="text-[10px] uppercase text-slate-400">Gecikme</dt>
          <dd>{run.latency_ms != null ? `${(run.latency_ms / 1000).toFixed(2)} sn` : "—"}</dd>
        </div>
        <div>
          <dt className="text-[10px] uppercase text-slate-400">Token</dt>
          <dd>{tokens} {run.source === "openai" ? `· ${formatUsd(run.cost_usd)} (tahmini)` : "· $0"}</dd>
        </div>
        <div>
          <dt className="text-[10px] uppercase text-slate-400">can_execute</dt>
          <dd>{run.can_execute ? "true" : "false"}</dd>
        </div>
      </dl>

      {run.status === "needs_human" && run.needs_human_reasons?.length > 0 && (
        <div className="mt-2 rounded-md border border-amber-200 bg-amber-50 p-2 text-amber-900">
          <p className="flex items-center gap-1.5 font-medium">
            <UserRound className="size-3.5" aria-hidden />
            İnsan müdahalesi gerekli
          </p>
          <ul className="mt-1 list-inside list-disc space-y-0.5">
            {run.needs_human_reasons.map((r) => (
              <li key={r}>{r}</li>
            ))}
          </ul>
        </div>
      )}

      {run.status === "blocked_injection" && (
        <div className="mt-2 rounded-md border border-red-200 bg-red-50 p-2 text-red-900">
          <p className="font-medium">Güvenlik engeli — LLM çağrılmadı (0 token)</p>
          {run.guard_matches?.length > 0 && (
            <ul className="mt-1 list-inside list-disc">
              {run.guard_matches.slice(0, 4).map((m) => (
                <li key={`${m.label}-${m.excerpt}`}>
                  {m.label}
                  {m.excerpt ? `: “${m.excerpt}”` : ""}
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  );
}
