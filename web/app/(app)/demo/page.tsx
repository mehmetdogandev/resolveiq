"use client";

import Link from "next/link";
import { useState, type FormEvent } from "react";
import { Bot, ExternalLink, FileText, MessagesSquare, Package, Send, Sparkles, Trash2 } from "lucide-react";
import { DocumentsTab } from "@/components/knowledge/documents-tab";
import { useSession } from "@/components/session";
import { MessageBody, MessageSources } from "@/components/ticket/message-sources";
import { Badge, Button, Card, CardHeader, EmptyState, ErrorState, Field, Input, LoadingBlock, PageHeader, Select, Spinner, Textarea, cn, type Tone } from "@/components/ui";
import { api, errorMessage } from "@/lib/api";
import { useApi } from "@/lib/hooks";
import type { ManagedProduct, TicketDetail, TicketMessage, TicketSummary } from "@/lib/types";

type Example = {
  key: string;
  group: "Bot yanıtlar" | "Bot kayda bakar" | "Bot önce sorar" | "İnsana gider";
  product: string | null;
  subject: string;
  description: string;
  expected: string;
  followup?: string;
};

const EXAMPLES: Example[] = [
  {
    key: "battery-cold",
    group: "Bot yanıtlar",
    product: "pc5_battery",
    subject: "Soğukta batarya şarj olmuyor",
    description: "PC-5 bataryam garajda soğukta kaldı, şarj cihazına takınca şarj olmuyor. Ne yapmalıyım?",
    expected: "Bot, PC-5 kılavuzundan adım adım ve sayfa kaynaklı yanıt verir.",
    followup: "Teşekkürler. Peki bu bataryanın garanti süresi ne kadar?",
  },
  {
    key: "charger-red",
    group: "Bot yanıtlar",
    product: "qc2_charger",
    subject: "Şarj aleti kırmızı yanıp sönüyor",
    description: "QC-2 şarj cihazına bataryayı takınca kırmızı ışık yanıp sönüyor, şarj etmiyor. Ne yapmalıyım?",
    expected: "Bot, QC-2 kılavuzundaki sorun giderme adımlarını gönderir.",
  },
  {
    key: "return-period",
    group: "Bot yanıtlar",
    product: null,
    subject: "İade süresi",
    description: "Aldığım ürünü kaç gün içinde iade edebilirim?",
    expected: "Bot, Garanti ve İade Politikası'ndan yanıt verir.",
  },
  {
    key: "cargo-tracking",
    group: "Bot yanıtlar",
    product: null,
    subject: "Kargo takip numarası",
    description: "Siparişimin kargo takip numarasını nereden öğrenebilirim?",
    expected: "Bot, Sipariş ve Kargo Koşulları'ndan yanıt verir.",
  },
  {
    key: "order-where",
    group: "Bot kayda bakar",
    product: null,
    subject: "Siparişim nerede",
    description: "Son siparişim hâlâ gelmedi, kargo takip numaram neydi?",
    expected: "Bot sipariş kaydını kendisi bulur: sipariş no, kargo firması ve takip numarasını yazar.",
  },
  {
    key: "return-battery",
    group: "Bot kayda bakar",
    product: "pc5_battery",
    subject: "İade etmek istiyorum",
    description: "Aldığım PC-5 bataryayı iade edebilir miyim? Süresi geçmiş midir?",
    expected: "Bot teslim tarihini kayıttan bulur, iade politikasındaki süreyle karşılaştırır; sipariş numarası sormaz.",
  },
  {
    key: "warranty-charger",
    group: "Bot kayda bakar",
    product: "qc2_charger",
    subject: "Garantim devam ediyor mu",
    description: "QC-2 şarj cihazımın garantisi hâlâ geçerli mi?",
    expected: "Bot satın alma tarihini kayıttan bulur ve garanti süresini belgeden söyler.",
  },
  {
    key: "not-working",
    group: "Bot önce sorar",
    product: null,
    subject: "Ürün çalışmıyor",
    description: "Aldığım alet çalışmıyor, ne yapacağım?",
    expected: "Ürün belli değil: bot önce hangi model olduğunu sorar, yanıt gelince çözer.",
    followup: "QC-2 şarj cihazı. Bataryayı takınca kırmızı ışık hızlı hızlı yanıp sönüyor.",
  },
  {
    key: "warranty",
    group: "Bot önce sorar",
    product: null,
    subject: "Garanti",
    description: "Ürünüm bozuldu, garantiden yararlanmak istiyorum.",
    expected: "Bot ürünü ve sorunu sorar.",
    followup: "VC-20 matkap, 8 ay önce aldım, faturam var. Mandren dönmüyor.",
  },
  {
    key: "bulk-discount",
    group: "İnsana gider",
    product: "vc20_drill",
    subject: "Toplu alım indirimi",
    description: "Firmamız için 40 adet VC-20 matkap alacağız, kurumsal indirim yapıyor musunuz?",
    expected: "Belgelerde yok: bot talebi özetleyip Satış Öncesi ekibine aktarır.",
  },
  {
    key: "battery-smoke",
    group: "İnsana gider",
    product: "pc5_battery",
    subject: "Batarya şişti, duman çıktı",
    description: "Batarya şarjdayken şişti ve duman çıktı.",
    expected: "Güvenlik riski: bot çözüm önermez, güvenlik uyarısıyla Teknik Destek'e aktarır.",
  },
  {
    key: "other-brand",
    group: "İnsana gider",
    product: null,
    subject: "Başka marka batarya",
    description: "Elimde başka marka bir batarya var, adaptörle sizin matkapta kullanabilir miyim?",
    expected: "Belgelerde yok: bot uydurmaz, uzmana aktarır.",
  },
];

const GROUP_TONE: Record<Example["group"], Tone> = { "Bot yanıtlar": "green", "Bot kayda bakar": "violet", "Bot önce sorar": "teal", "İnsana gider": "amber" };
const BOT_ORIGINS: TicketMessage["origin"][] = ["ai_auto", "ai_handoff", "ai_question"];
const THINKING = "AI asistanı talebi inceliyor…";

type RunState = { busy: "create" | "followup" | null; ticket: TicketDetail | null; error: string | null; followupSent: boolean };
const IDLE: RunState = { busy: null, ticket: null, error: null, followupSent: false };

type NewTicket = { subject: string; description: string; product: string | null };

/** Creates the ticket (the bot decides and answers during the call), then loads the full ticket to show what it did. */
async function createTicket(customerId: number, input: NewTicket): Promise<TicketDetail> {
  const created = await api<{ ticket: TicketSummary }>("/tickets", {
    method: "POST",
    body: { ticket: { customer_id: customerId, subject: input.subject, description: input.description, product: input.product, channel: "web" } },
  });
  const detail = await api<{ ticket: TicketDetail }>(`/tickets/${created.ticket.id}`);
  return detail.ticket;
}

function outcomeBadge(ticket: TicketDetail): { label: string; tone: Tone } {
  switch (ticket.latest_decision?.answer?.outcome) {
    case "sent":
      return { label: "Bot yanıtladı", tone: "green" };
    case "asked":
      return { label: "Bot müşteriden bilgi istedi", tone: "teal" };
    case "handoff":
      return { label: "Birime aktarıldı", tone: "amber" };
    default:
      return { label: "Karar bekliyor", tone: "slate" };
  }
}

function TicketResult({ ticket }: { ticket: TicketDetail }) {
  const badge = outcomeBadge(ticket);
  const botMessage = ticket.messages.filter((m) => !m.internal && BOT_ORIGINS.includes(m.origin)).at(-1);

  return (
    <div className="space-y-2 rounded-lg border border-slate-200 bg-slate-50/70 p-3">
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-xs font-semibold text-slate-900">{ticket.number}</span>
        <Badge tone={badge.tone}>{badge.label}</Badge>
      </div>
      {botMessage ? (
        <div className="rounded-md border border-slate-200 bg-white p-2.5">
          <p className="mb-1 flex items-center gap-1 text-[11px] font-medium text-slate-500">
            <Bot className="size-3 text-accent-600" aria-hidden /> AI asistanı
          </p>
          <MessageBody body={botMessage.body} sources={botMessage.sources} className="max-h-56 overflow-y-auto whitespace-pre-wrap text-sm leading-relaxed text-slate-800" />
          <MessageSources sources={botMessage.sources} />
        </div>
      ) : (
        <p className="text-xs text-slate-500">Bot bu talebe henüz müşteriye görünen bir mesaj yazmadı.</p>
      )}
      <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs font-medium">
        <Link href={`/tickets/${ticket.id}`} className="inline-flex items-center gap-1 text-accent-700 hover:underline">
          <ExternalLink className="size-3.5" aria-hidden /> Talebi aç
        </Link>
        <Link href="/customer-portal" className="inline-flex items-center gap-1 text-accent-700 hover:underline">
          <MessagesSquare className="size-3.5" aria-hidden /> Müşteri panelinde gör
        </Link>
      </div>
    </div>
  );
}

function ExampleCard({
  example,
  productName,
  state,
  disabled,
  onCreate,
  onFollowup,
}: {
  example: Example;
  productName: string;
  state: RunState;
  disabled: boolean;
  onCreate: () => void;
  onFollowup: () => void;
}) {
  return (
    <Card className="flex flex-col gap-3 p-4">
      <div className="flex flex-wrap items-center gap-2">
        <Badge tone={GROUP_TONE[example.group]}>{example.group}</Badge>
        <span className="text-xs text-slate-500">{productName}</span>
      </div>
      <div>
        <h3 className="text-sm font-semibold text-slate-900">{example.subject}</h3>
        <p className="mt-1 whitespace-pre-wrap text-sm leading-relaxed text-slate-700">{example.description}</p>
      </div>
      <p className="text-xs text-slate-500">
        <span className="font-medium text-slate-700">Beklenen:</span> {example.expected}
      </p>

      {state.ticket && <TicketResult ticket={state.ticket} />}
      {state.busy && <Spinner label={THINKING} />}
      {state.error && (
        <p className="text-xs text-red-600" role="alert">
          {state.error}
        </p>
      )}

      {state.ticket && example.followup && !state.followupSent && (
        <div className="rounded-lg border border-dashed border-slate-300 p-3">
          <p className="text-[11px] font-medium text-slate-500">Müşterinin sıradaki yanıtı</p>
          <p className="mt-0.5 text-sm text-slate-700">{example.followup}</p>
          <Button variant="secondary" size="sm" className="mt-2" loading={state.busy === "followup"} disabled={state.busy !== null} onClick={onFollowup}>
            {state.busy !== "followup" && <Send className="size-3.5" aria-hidden />} Müşteri yanıtını gönder
          </Button>
        </div>
      )}

      <div className="mt-auto">
        <Button variant={state.ticket ? "ghost" : "accent"} size="sm" loading={state.busy === "create"} disabled={disabled || state.busy !== null} onClick={onCreate}>
          {state.busy !== "create" && <Sparkles className="size-3.5" aria-hidden />} {state.ticket ? "Yeniden oluştur" : "Bu talebi oluştur"}
        </Button>
      </div>
    </Card>
  );
}

function CustomTicketForm({ customerId }: { customerId: number | null }) {
  const { meta } = useSession();
  const [product, setProduct] = useState("");
  const [subject, setSubject] = useState("");
  const [description, setDescription] = useState("");
  const [state, setState] = useState<RunState>(IDLE);

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (customerId == null) return setState({ ...state, error: "Önce bir müşteri seçin" });
    if (subject.trim().length < 5) return setState({ ...state, error: "Konu en az 5 karakter olmalı" });
    if (description.trim().length < 10) return setState({ ...state, error: "Açıklama en az 10 karakter olmalı" });
    setState({ ...IDLE, busy: "create" });
    try {
      const ticket = await createTicket(customerId, { subject: subject.trim(), description: description.trim(), product: product || null });
      setState({ ...IDLE, ticket });
    } catch (err) {
      setState({ ...IDLE, error: errorMessage(err) });
    }
  }

  const busy = state.busy !== null;

  return (
    <Card>
      <CardHeader title="Kendi talebini yaz" description="Müşterinin ağzından serbest bir talep yazın; bot aynı şekilde inceler ve sonucu burada gösterir." />
      <div className="grid gap-4 p-4 lg:grid-cols-2">
        <form onSubmit={submit} className="space-y-3" noValidate>
          <Field label="Ürün" htmlFor="demo-product">
            <Select id="demo-product" value={product} onChange={(e) => setProduct(e.target.value)} disabled={busy}>
              <option value="">Genel</option>
              {meta.products.map((p) => (
                <option key={p.code} value={p.code}>
                  {p.name}
                </option>
              ))}
            </Select>
          </Field>
          <Field label="Konu" htmlFor="demo-subject">
            <Input id="demo-subject" value={subject} onChange={(e) => setSubject(e.target.value)} maxLength={200} disabled={busy} />
          </Field>
          <Field label="Açıklama" htmlFor="demo-description">
            <Textarea id="demo-description" rows={4} value={description} onChange={(e) => setDescription(e.target.value)} disabled={busy} />
          </Field>
          {state.error && (
            <p className="text-xs text-red-600" role="alert">
              {state.error}
            </p>
          )}
          <Button type="submit" variant="accent" size="sm" loading={busy} disabled={customerId == null}>
            Talebi oluştur
          </Button>
        </form>
        <div>
          {busy ? (
            <Spinner label={THINKING} />
          ) : state.ticket ? (
            <TicketResult ticket={state.ticket} />
          ) : (
            <p className="text-xs text-slate-500">Talebi oluşturduğunuzda botun kararı ve müşteriye yazdığı mesaj burada görünür.</p>
          )}
        </div>
      </div>
    </Card>
  );
}

function ExamplesSection() {
  const { meta } = useSession();
  const [customerId, setCustomerId] = useState<string>(() => (meta.customers[0] ? String(meta.customers[0].id) : ""));
  const [runs, setRuns] = useState<Record<string, RunState>>({});
  const customer = customerId ? Number(customerId) : null;

  function patch(key: string, next: Partial<RunState>) {
    setRuns((current) => ({ ...current, [key]: { ...(current[key] ?? IDLE), ...next } }));
  }

  async function create(example: Example) {
    if (customer == null) return;
    patch(example.key, { ...IDLE, busy: "create" });
    try {
      const ticket = await createTicket(customer, example);
      patch(example.key, { busy: null, ticket });
    } catch (err) {
      patch(example.key, { busy: null, error: errorMessage(err) });
    }
  }

  async function followup(example: Example, ticket: TicketDetail) {
    patch(example.key, { busy: "followup", error: null });
    try {
      const res = await api<{ ticket: TicketDetail }>(`/tickets/${ticket.id}/customer_reply`, { method: "POST", body: { body: example.followup } });
      patch(example.key, { busy: null, ticket: res.ticket, followupSent: true });
    } catch (err) {
      patch(example.key, { busy: null, error: errorMessage(err) });
    }
  }

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center gap-2">
        <label htmlFor="demo-customer" className="text-xs font-medium text-slate-600">
          Talebi açan müşteri
        </label>
        <Select id="demo-customer" className="w-72" value={customerId} onChange={(e) => setCustomerId(e.target.value)}>
          {meta.customers.length === 0 && <option value="">Müşteri yok</option>}
          {meta.customers.map((c) => (
            <option key={c.id} value={c.id}>
              {c.name}
              {c.company ? ` · ${c.company}` : ""}
            </option>
          ))}
        </Select>
        <p className="text-xs text-slate-500">Bot talebi oluşturma sırasında inceler; yanıt birkaç saniye sürer.</p>
      </div>

      <div className="grid gap-4 md:grid-cols-2 2xl:grid-cols-3">
        {EXAMPLES.map((example) => {
          const state = runs[example.key] ?? IDLE;
          const productName = example.product ? (meta.products.find((p) => p.code === example.product)?.name ?? example.product) : "Genel";
          return (
            <ExampleCard
              key={example.key}
              example={example}
              productName={productName}
              state={state}
              disabled={customer == null}
              onCreate={() => void create(example)}
              onFollowup={() => state.ticket && void followup(example, state.ticket)}
            />
          );
        })}
      </div>

      <CustomTicketForm customerId={customer} />
    </div>
  );
}

function ProductsSection() {
  const { me, refreshMeta } = useSession();
  const isManager = me.role === "manager";
  const { data, error, mutate } = useApi<{ products: ManagedProduct[] }>("/products");
  const [name, setName] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [formError, setFormError] = useState<string | null>(null);
  const [added, setAdded] = useState<ManagedProduct | null>(null);
  const [deleting, setDeleting] = useState<string | null>(null);
  const [listError, setListError] = useState<string | null>(null);

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (!name.trim()) return setFormError("Ürün adı zorunlu");
    setBusy(true);
    setFormError(null);
    setAdded(null);
    try {
      const res = await api<{ product: ManagedProduct }>("/products", {
        method: "POST",
        body: { product: { name: name.trim(), ...(code.trim() ? { code: code.trim() } : {}) } },
      });
      setAdded(res.product);
      setName("");
      setCode("");
      await mutate();
      refreshMeta();
    } catch (err) {
      setFormError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  }

  async function remove(product: ManagedProduct) {
    if (!window.confirm(`“${product.name}” ürünü silinsin mi?`)) return;
    setDeleting(product.code);
    setListError(null);
    try {
      await api(`/products/${encodeURIComponent(product.code)}`, { method: "DELETE" });
      if (added?.code === product.code) setAdded(null);
      await mutate();
      refreshMeta();
    } catch (err) {
      setListError(errorMessage(err));
    } finally {
      setDeleting(null);
    }
  }

  const products = data?.products ?? [];

  return (
    <div className="grid items-start gap-5 xl:grid-cols-[minmax(0,1fr)_360px]">
      <Card className="overflow-hidden">
        <CardHeader title="Ürünler" description="Talep formlarında ve belge yüklemede seçilebilen ürünler." />
        {listError && (
          <div className="p-3">
            <ErrorState message={listError} />
          </div>
        )}
        {error && !data ? (
          <div className="p-3">
            <ErrorState message={error.message} onRetry={() => void mutate()} />
          </div>
        ) : !data ? (
          <LoadingBlock label="Ürünler yükleniyor..." />
        ) : products.length === 0 ? (
          <EmptyState title="Henüz ürün yok" description="Sağdaki formdan ilk ürünü ekleyin." />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="border-b border-slate-100 text-xs text-slate-500">
                <tr>
                  <th scope="col" className="px-4 py-2 font-medium">
                    Ürün
                  </th>
                  <th scope="col" className="px-4 py-2 font-medium">
                    Kod
                  </th>
                  <th scope="col" className="px-4 py-2 text-right font-medium">
                    Belge
                  </th>
                  <th scope="col" className="px-4 py-2 text-right font-medium">
                    Talep
                  </th>
                  <th scope="col" className="px-4 py-2">
                    <span className="sr-only">İşlemler</span>
                  </th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {products.map((p) => (
                  <tr key={p.code}>
                    <td className="px-4 py-2.5">
                      <div className="flex flex-wrap items-center gap-2">
                        <span className="font-medium text-slate-900">{p.name}</span>
                        {p.custom && <Badge tone="violet">Özel</Badge>}
                      </div>
                    </td>
                    <td className="px-4 py-2.5 font-mono text-xs text-slate-600">{p.code}</td>
                    <td className="px-4 py-2.5 text-right tabular-nums text-slate-700">{p.documents}</td>
                    <td className="px-4 py-2.5 text-right tabular-nums text-slate-700">{p.tickets}</td>
                    <td className="px-4 py-2.5 text-right">
                      {p.custom && isManager && (
                        <Button variant="ghost" size="sm" loading={deleting === p.code} disabled={deleting !== null} onClick={() => void remove(p)} aria-label={`${p.name} ürününü sil`}>
                          {deleting !== p.code && <Trash2 className="size-3.5" aria-hidden />} Sil
                        </Button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>

      <Card>
        <CardHeader title="Yeni ürün ekle" description="Eklenen ürün tüm ürün seçimlerinde görünür." />
        {isManager ? (
          <form onSubmit={submit} className="space-y-3 p-4" noValidate>
            <Field label="Ürün adı" htmlFor="product-name">
              <Input id="product-name" value={name} onChange={(e) => setName(e.target.value)} maxLength={120} disabled={busy} required />
            </Field>
            <Field label="Kısa model kodu (isteğe bağlı)" htmlFor="product-code" hint="Örn. XR-9. Belge kısa adında bu kod geçerse bot müşterinin yazdığı metinden ürünü tanır.">
              <Input id="product-code" value={code} onChange={(e) => setCode(e.target.value)} maxLength={40} disabled={busy} />
            </Field>
            {formError && (
              <p className="text-xs text-red-600" role="alert">
                {formError}
              </p>
            )}
            <Button type="submit" variant="accent" size="sm" loading={busy}>
              Ürünü ekle
            </Button>
            {added && (
              <p className="rounded-md border border-emerald-200 bg-emerald-50 p-2.5 text-xs leading-relaxed text-emerald-800" role="status">
                <strong>{added.name}</strong> eklendi. Botun bu ürünle ilgili soruları yanıtlayabilmesi için “Belgeler (PDF)” bölümünden ürünün PDF&apos;ini yükleyin; kısa adı “XR-9 Kılavuzu” gibi model kodunu içeren bir ad
                olsun.
              </p>
            )}
          </form>
        ) : (
          <p className="p-4 text-sm text-slate-600">Ürün eklemek ve silmek için yönetici yetkisi gerekir. Listeyi görüntüleyebilirsiniz.</p>
        )}
      </Card>
    </div>
  );
}

const TABS = [
  ["examples", "Hazır talep örnekleri", Sparkles],
  ["documents", "Belgeler (PDF)", FileText],
  ["products", "Ürünler", Package],
] as const;

type TabKey = (typeof TABS)[number][0];

export default function DemoPage() {
  const [tab, setTab] = useState<TabKey>("examples");

  return (
    <>
      <PageHeader
        title="Demo merkezi"
        description="Tek tıkla örnek talep açın, botun ne yaptığını görün; belgeleri ve ürünleri buradan yönetin."
      />
      <div className="mb-4 flex gap-1 overflow-x-auto border-b border-slate-200" role="tablist" aria-label="Demo merkezi bölümleri">
        {TABS.map(([key, label, Icon]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={cn(
              "-mb-px inline-flex shrink-0 items-center gap-1.5 border-b-2 px-3 py-2 text-sm font-medium",
              tab === key ? "border-accent-600 text-accent-700" : "border-transparent text-slate-600 hover:text-slate-900",
            )}
          >
            <Icon className="size-4" aria-hidden /> {label}
          </button>
        ))}
      </div>

      {/* Stays mounted so the results of created tickets survive a visit to the other tabs. */}
      <div className={cn(tab !== "examples" && "hidden")}>
        <ExamplesSection />
      </div>
      {tab === "documents" && <DocumentsTab />}
      {tab === "products" && <ProductsSection />}
    </>
  );
}
