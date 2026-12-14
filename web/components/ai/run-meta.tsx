import { AgentPanel } from "./agent-panel";
import type { AgentRun } from "@/lib/types";

/** Provenance + decision transparency under every AI result. */
export function RunMeta({ run }: { run: AgentRun<unknown> }) {
  return <AgentPanel run={run} />;
}
