"use client";

import { useEffect, useRef, useState, type FormEvent } from "react";
import { Bot, CheckCircle2, Clock, Send } from "lucide-react";
import { useSession } from "@/components/session";
import {
  MessageBody,
  MessageSources,
} from "@/components/ticket/message-sources";
import {
  Badge,
  Button,
  ErrorState,
  Field,
  Input,
  LoadingBlock,
  Select,
  Spinner,
  Textarea,
  cn,
  type Tone,
} from "@/components/ui";
import { api, errorMessage } from "@/lib/api";
import { formatDateTime } from "@/lib/format";
import { useApi } from "@/lib/hooks";
import type {
  TicketDetail,
  TicketMessage,
  TicketStatus,
  TicketSummary,
} from "@/lib/types";

/** Status as the customer reads it, not as the support team does. */
const CUSTOMER_STATUS: Record<TicketStatus, { label: string; tone: Tone }> = {
  open: { label: "İnceleniyor", tone: "blue" },
  in_progress: { label: "İnceleniyor", tone: "blue" },
  pending: { label: "Yanıtınız bekleniyor", tone: "amber" },
  resolved: { label: "Çözüldü", tone: "green" },
};

const BOT_ORIGINS: TicketMessage["origin"][] = [
  "ai_auto",
  "ai_handoff",
  "ai_question",
];
const THINKING = "AI asistanı talebinizi inceliyor…";

export function CustomerStatusBadge({ status }: { status: TicketStatus }) {
  const { label, tone } = CUSTOMER_STATUS[status];
  return <Badge tone={tone}>{label}</Badge>;
}

function mmss(ms: number) {
  const total = Math.max(0, Math.ceil(ms / 1000));
  return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`;
}

/** "Is it solved?" banner with a live countdown to the automatic close. Keyed by deadline, so it restarts cleanly. */
function ResolveBanner({
  deadline,
  busy,
  onConfirm,
  onExpire,
}: {
  deadline: string;
  busy: boolean;
  onConfirm: () => void;
  onExpire: () => void;
}) {
  const target = new Date(deadline).getTime();
  const [now, setNow] = useState<number | null>(null);
  const expire = useRef(onExpire);
  useEffect(() => {
    expire.current = onExpire;
  }, [onExpire]);

  useEffect(() => {
    let overdue = 0;
    const tick = () => {
      const current = Date.now();
      setNow(current);
      // Past the deadline the server closes the ticket on the next request; ask again every few seconds until it does.
      if (current >= target && overdue++ % 3 === 0) expire.current();
    };
    const first = window.setTimeout(tick, 0);
    const timer = window.setInterval(tick, 1000);
    return () => {
      window.clearTimeout(first);
      window.clearInterval(timer);
    };
  }, [target]);

  const remaining = now == null ? null : target - now;

  return (
    <div
      className="shrink-0 border-t border-emerald-200 bg-emerald-50 px-4 py-3"
      role="status"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="min-w-0">
          <p className="text-sm font-semibold text-emerald-900">
            Sorununuz çözüldü mü?
          </p>
          <p className="mt-0.5 flex items-center gap-1 text-xs text-emerald-800">
            <Clock className="size-3.5 shrink-0" aria-hidden />
            {remaining != null && remaining <= 0 ? (
              "Süre doldu; talep çözüldü olarak kapatılıyor…"
            ) : (
              <span>
                Yanıt vermezseniz talep{" "}
                <strong className="tabular-nums">
                  {remaining == null ? "–:––" : mmss(remaining)}
                </strong>{" "}
                sonra çözüldü olarak kapanır.
              </span>
            )}
          </p>
          <p className="mt-0.5 text-[11px] text-emerald-700">
            Sorun devam ediyorsa aşağıya yazın; mesaj yazmanız talebi açık
            tutar.
          </p>
        </div>
        <Button variant="accent" size="sm" loading={busy} onClick={onConfirm}>
          <CheckCircle2 className="size-3.5" aria-hidden /> Evet, çözüldü
        </Button>
      </div>
    </div>
  );
}

export function NewTicketForm({
  customerId,
  onCreated,
  onCancel,
  initial,
}: {
  customerId: number;
  onCreated: (ticket: TicketSummary) => void;
  onCancel: () => void;
  initial?: { product?: string; subject?: string; description?: string };
}) {
  const { meta } = useSession();
  const [product, setProduct] = useState(initial?.product ?? "");
  const [subject, setSubject] = useState(initial?.subject ?? "");
  const [description, setDescription] = useState(initial?.description ?? "");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (subject.trim().length < 5)
      return setError("Konu en az 5 karakter olmalı");
    if (description.trim().length < 10)
      return setError("Açıklama en az 10 karakter olmalı");
    setBusy(true);
    setError(null);
    try {
      const res = await api<{ ticket: TicketSummary }>("/tickets", {
        method: "POST",
        body: {
          ticket: {
            customer_id: customerId,
            subject: subject.trim(),
            description: description.trim(),
            product: product || null,
            channel: "web",
          },
        },
      });
      onCreated(res.ticket);
    } catch (err) {
      setError(errorMessage(err));
      setBusy(false);
    }
  }

  return (
    <form onSubmit={submit} className="space-y-4 p-5" noValidate>
      <Field label="Ürün" htmlFor="portal-product">
        <Select
          id="portal-product"
          value={product}
          onChange={(e) => setProduct(e.target.value)}
          disabled={busy}
        >
          <option value="">Genel</option>
          {meta.products.map((p) => (
            <option key={p.code} value={p.code}>
              {p.name}
            </option>
          ))}
        </Select>
      </Field>
      <Field label="Konu" htmlFor="portal-subject">
        <Input
          id="portal-subject"
          value={subject}
          onChange={(e) => setSubject(e.target.value)}
          maxLength={200}
          disabled={busy}
        />
      </Field>
      <Field label="Sorununuzu anlatın" htmlFor="portal-description">
        <Textarea
          id="portal-description"
          rows={7}
          value={description}
          onChange={(e) => setDescription(e.target.value)}
          disabled={busy}
        />
      </Field>
      {error && (
        <p className="text-xs text-red-600" role="alert">
          {error}
        </p>
      )}
      {busy && <Spinner label={THINKING} />}
      <div className="flex justify-end gap-2">
        <Button
          type="button"
          variant="ghost"
          size="sm"
          onClick={onCancel}
          disabled={busy}
        >
          Vazgeç
        </Button>
        <Button type="submit" variant="accent" size="sm" loading={busy}>
          Talebi gönder
        </Button>
      </div>
    </form>
  );
}

function ChatMessages({
  messages,
  thinking,
}: {
  messages: TicketMessage[];
  thinking: boolean;
}) {
  const listRef = useRef<HTMLDivElement>(null);
  const lastId = messages.at(-1)?.id;

  // Keep the newest message in view.
  useEffect(() => {
    const el = listRef.current;
    if (el) el.scrollTop = el.scrollHeight;
  }, [lastId, messages.length, thinking]);

  return (
    <div
      ref={listRef}
      className="min-h-0 flex-1 overflow-y-auto bg-slate-50/50 px-4 py-4"
    >
      <ol className="space-y-3" aria-label="Mesajlar">
        {messages.map((m) => {
          const mine = m.author_type === "customer";
          const bot = BOT_ORIGINS.includes(m.origin);
          return (
            <li
              key={m.id}
              className={cn("flex", mine ? "justify-end" : "justify-start")}
            >
              <div
                className={cn(
                  "max-w-[80%] rounded-2xl px-3.5 py-2.5",
                  mine
                    ? "rounded-br-sm bg-navy-800 text-white"
                    : "rounded-bl-sm border border-slate-200 bg-white text-slate-800",
                )}
              >
                <p
                  className={cn(
                    "mb-0.5 flex items-center gap-1 text-[11px] font-medium",
                    mine ? "text-slate-300" : "text-slate-500",
                  )}
                >
                  {bot && (
                    <Bot className="size-3 text-accent-600" aria-hidden />
                  )}
                  {mine
                    ? "Siz"
                    : bot
                      ? "AI asistanı"
                      : m.author_type === "system"
                        ? "Destek ekibi"
                        : m.author_name}
                  <time
                    className="font-normal opacity-80"
                    dateTime={m.created_at}
                  >
                    · {formatDateTime(m.created_at)}
                  </time>
                </p>
                <MessageBody
                  body={m.body}
                  sources={m.sources}
                  className="whitespace-pre-wrap text-sm leading-relaxed"
                />
                <MessageSources sources={m.sources} />
              </div>
            </li>
          );
        })}
        {thinking && (
          <li className="flex justify-start">
            <div className="rounded-2xl rounded-bl-sm border border-accent-100 bg-accent-50 px-3.5 py-2.5">
              <Spinner label={THINKING} />
            </div>
          </li>
        )}
      </ol>
    </div>
  );
}

export function Chat({
  ticketId,
  onListChanged,
}: {
  ticketId: number;
  onListChanged: () => void;
}) {
  const { data, error, mutate } = useApi<{ ticket: TicketDetail }>(
    `/tickets/${ticketId}`,
  );
  const [body, setBody] = useState("");
  const [busy, setBusy] = useState<"reply" | "resolve" | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

  if (error && !data) {
    return (
      <div className="p-4">
        <ErrorState message={error.message} onRetry={() => void mutate()} />
      </div>
    );
  }
  if (!data) return <LoadingBlock label="Talep yükleniyor..." />;

  const ticket = data.ticket;
  const resolved = ticket.status === "resolved";
  // Internal notes never reach the customer.
  const messages = ticket.messages.filter((m) => !m.internal);

  async function act(kind: "reply" | "resolve") {
    const text = body.trim();
    if (kind === "reply" && !text) return setActionError("Mesaj boş olamaz");
    setBusy(kind);
    setActionError(null);
    try {
      const res =
        kind === "reply"
          ? await api<{ ticket: TicketDetail }>(
              `/tickets/${ticketId}/customer_reply`,
              { method: "POST", body: { body: text } },
            )
          : await api<{ ticket: TicketDetail }>(
              `/tickets/${ticketId}/customer_resolve`,
              { method: "POST" },
            );
      if (kind === "reply") setBody("");
      await mutate({ ticket: res.ticket }, { revalidate: false });
      onListChanged();
    } catch (err) {
      setActionError(errorMessage(err));
    } finally {
      setBusy(null);
    }
  }

  function refresh() {
    void mutate();
    onListChanged();
  }

  const boxLabel = resolved ? "Talebi yeniden aç ve yaz" : "Mesajınız";

  return (
    <>
      <div className="flex shrink-0 flex-wrap items-start justify-between gap-2 border-b border-slate-100 px-4 py-3">
        <div className="min-w-0">
          <h2 className="truncate text-sm font-semibold text-slate-900">
            {ticket.subject}
          </h2>
          <p className="mt-0.5 text-xs text-slate-500">
            {ticket.number} · {ticket.product_name ?? "Genel"} ·{" "}
            {formatDateTime(ticket.created_at)}
          </p>
        </div>
        <CustomerStatusBadge status={ticket.status} />
      </div>

      <ChatMessages messages={messages} thinking={busy === "reply"} />

      {ticket.auto_resolve_at && !resolved && busy !== "reply" && (
        <ResolveBanner
          key={ticket.auto_resolve_at}
          deadline={ticket.auto_resolve_at}
          busy={busy === "resolve"}
          onConfirm={() => void act("resolve")}
          onExpire={refresh}
        />
      )}

      <form
        className="shrink-0 border-t border-slate-200 p-3"
        onSubmit={(e) => {
          e.preventDefault();
          void act("reply");
        }}
      >
        <label
          htmlFor="portal-message"
          className="text-xs font-medium text-slate-700"
        >
          {boxLabel}
        </label>
        <div className="mt-1 flex items-end gap-2">
          <Textarea
            id="portal-message"
            rows={2}
            className="resize-none"
            value={body}
            onChange={(e) => setBody(e.target.value)}
            onKeyDown={(e) => {
              // Enter sends, Shift+Enter starts a new line.
              if (
                e.key === "Enter" &&
                !e.shiftKey &&
                !e.nativeEvent.isComposing
              ) {
                e.preventDefault();
                void act("reply");
              }
            }}
            disabled={busy !== null}
            placeholder={
              resolved
                ? "Sorun devam ediyorsa yazın; talep yeniden açılır."
                : "Mesajınızı yazın… (Enter gönderir, Shift+Enter yeni satır)"
            }
          />
          <Button
            type="submit"
            variant="accent"
            loading={busy === "reply"}
            disabled={busy !== null}
            className="shrink-0"
          >
            {busy !== "reply" && <Send className="size-4" aria-hidden />} Gönder
          </Button>
        </div>
        {actionError && (
          <p className="mt-1 text-xs text-red-600" role="alert">
            {actionError}
          </p>
        )}
      </form>
    </>
  );
}
