"use client";

import { useState } from "react";
import { MessageSquareReply } from "lucide-react";
import { api, errorMessage } from "@/lib/api";
import type { TicketDetail } from "@/lib/types";
import { Button, Textarea } from "../ui";

/**
 * Channels are simulated, so the customer's follow-up is recorded here. After a bot
 * reply any follow-up hands the ticket to a person (the bot answers a ticket once).
 */
export function CustomerReply({ ticket, onChange }: { ticket: TicketDetail; onChange: (t: TicketDetail) => void }) {
  const [open, setOpen] = useState(false);
  const [body, setBody] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const botReplied = ticket.messages.some((m) => m.origin === "ai_auto");

  async function submit() {
    if (!body.trim()) return setError("Mesaj boş olamaz");
    setBusy(true);
    setError(null);
    try {
      const res = await api<{ ticket: TicketDetail }>(`/tickets/${ticket.id}/customer_reply`, { method: "POST", body: { body } });
      setBody("");
      setOpen(false);
      onChange(res.ticket);
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  }

  if (!open) {
    return (
      <button type="button" onClick={() => setOpen(true)} className="inline-flex items-center gap-1.5 text-xs font-medium text-slate-600 hover:text-slate-900">
        <MessageSquareReply className="size-3.5" aria-hidden /> Müşteri yanıtı ekle (kanal simülasyonu)
      </button>
    );
  }

  return (
    <div className="rounded-xl border border-slate-200 bg-white p-3">
      <label htmlFor="customer-reply" className="text-xs font-medium text-slate-700">
        Müşterinin yazdığı yanıt
      </label>
      <Textarea id="customer-reply" rows={3} className="mt-1" value={body} onChange={(e) => setBody(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing && !busy) {
            e.preventDefault();
            void submit();
          }
        }}
        placeholder="Örn. Denedim olmadı, bir temsilciyle görüşmek istiyorum." />
      {botReplied && <p className="mt-1 text-[11px] text-slate-500">Bu talebi bot yanıtladı; müşteri tekrar yazınca bot yeniden bakar, çözemezse talebi bir uzmana aktarır.</p>}
      {error && <p className="mt-1 text-xs text-red-600">{error}</p>}
      <div className="mt-2 flex gap-2">
        <Button size="sm" variant="secondary" loading={busy} onClick={() => void submit()}>
          Müşteri adına kaydet
        </Button>
        <Button size="sm" variant="ghost" onClick={() => setOpen(false)}>
          Vazgeç
        </Button>
      </div>
    </div>
  );
}
