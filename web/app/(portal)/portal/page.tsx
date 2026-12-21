"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Plus } from "lucide-react";
import { Chat, CustomerStatusBadge } from "@/components/portal/chat";
import { usePortal } from "@/components/portal/portal-shell";
import {
  Card,
  EmptyState,
  ErrorState,
  LoadingBlock,
  cn,
} from "@/components/ui";
import { timeAgo } from "@/lib/format";
import { useApi } from "@/lib/hooks";
import type { TicketList } from "@/lib/types";

export default function PortalTicketsPage() {
  const { customer } = usePortal();
  const router = useRouter();
  const selected = Number(useSearchParams().get("t")) || null;
  const { data, error, mutate } = useApi<TicketList>(
    customer ? `/tickets?customer_id=${customer.id}` : null,
  );
  const tickets = data?.tickets ?? [];
  // A ticket id left in the address from another customer is ignored.
  const selectedId =
    selected && tickets.some((t) => t.id === selected) ? selected : null;

  return (
    <div className="grid h-full min-h-96 gap-5 lg:grid-cols-[340px_minmax(0,1fr)]">
      <Card className="flex min-h-0 flex-col overflow-hidden">
        <div className="flex shrink-0 items-center justify-between gap-2 border-b border-slate-100 px-4 py-3">
          <div>
            <h1 className="text-sm font-semibold text-slate-900">Taleplerim</h1>
            <p className="text-xs text-slate-500">
              {data ? `${tickets.length} talep` : " "}
            </p>
          </div>
          <Link
            href="/portal/new"
            className="inline-flex h-8 items-center gap-1 rounded-md bg-accent-600 px-3 text-xs font-medium text-white hover:bg-accent-700"
          >
            <Plus className="size-3.5" aria-hidden /> Yeni talep
          </Link>
        </div>
        <div className="min-h-0 flex-1 overflow-y-auto">
          {error && !data ? (
            <div className="p-3">
              <ErrorState
                message={error.message}
                onRetry={() => void mutate()}
              />
            </div>
          ) : !data ? (
            <LoadingBlock label="Talepler yükleniyor..." />
          ) : tickets.length === 0 ? (
            <EmptyState
              title="Henüz talebiniz yok"
              description="“Yeni talep” ile sorunuzu yazın; AI asistanı hemen yanıtlar."
            />
          ) : (
            <ul className="divide-y divide-slate-100">
              {tickets.map((t) => (
                <li key={t.id}>
                  <button
                    type="button"
                    onClick={() => router.replace(`/portal?t=${t.id}`)}
                    aria-current={t.id === selectedId ? "true" : undefined}
                    className={cn(
                      "block w-full px-4 py-3 text-left transition hover:bg-slate-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-accent-500",
                      t.id === selectedId &&
                        "bg-accent-50/70 hover:bg-accent-50/70",
                    )}
                  >
                    <p className="truncate text-sm font-medium text-slate-900">
                      {t.subject}
                    </p>
                    <div className="mt-1 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-slate-500">
                      <span>{t.number}</span>
                      <CustomerStatusBadge status={t.status} />
                      <time dateTime={t.updated_at}>
                        {timeAgo(t.updated_at)}
                      </time>
                    </div>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      </Card>

      <Card className="flex min-h-0 flex-col overflow-hidden">
        {selectedId ? (
          <Chat
            key={selectedId}
            ticketId={selectedId}
            onListChanged={() => void mutate()}
          />
        ) : (
          <div className="flex flex-1 items-center justify-center">
            <EmptyState
              title="Bir talep seçin"
              description="Soldan bir talep seçin ya da yeni bir talep açın; yazışma burada görünür."
            />
          </div>
        )}
      </Card>
    </div>
  );
}
