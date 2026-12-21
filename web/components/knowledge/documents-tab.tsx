"use client";

import { useEffect, useRef, useState } from "react";
import { Download, Eye, FileText, Trash2, Upload, X } from "lucide-react";
import { useSession } from "@/components/session";
import { Badge, Button, Card, CardHeader, EmptyState, ErrorState, Field, Input, LoadingBlock, Select } from "@/components/ui";
import { API_URL, ApiError, api, errorMessage } from "@/lib/api";
import { timeAgo } from "@/lib/format";
import { useApi } from "@/lib/hooks";
import type { ProductDocument } from "@/lib/types";

type Payload = { documents: ProductDocument[]; doc_types: Record<string, string>; max_bytes: number; totals: { documents: number; chunks: number } };

const fileUrl = (doc: ProductDocument, download = false) => `${API_URL}/api/v1/documents/${doc.id}/file${download ? "?download=1" : ""}`;
const sizeLabel = (bytes: number) => (bytes >= 1024 * 1024 ? `${(bytes / 1024 / 1024).toFixed(1)} MB` : `${Math.round(bytes / 1024)} KB`);

/** Product documents (PDF) the bot answers from: list, preview, download and manager upload. */
export function DocumentsTab() {
  const { me, meta } = useSession();
  const isManager = me.role === "manager";
  const [product, setProduct] = useState("");
  const { data, error, isLoading, mutate } = useApi<Payload>(`/documents${product ? `?product=${product}` : ""}`, { keepPreviousData: true });
  const [preview, setPreview] = useState<ProductDocument | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [formError, setFormError] = useState<string | null>(null);
  const formRef = useRef<HTMLFormElement>(null);

  // Escape closes the preview.
  useEffect(() => {
    if (!preview) return;
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && setPreview(null);
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [preview]);

  async function upload(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    const file = form.get("file");
    setFormError(null);
    setMessage(null);
    if (!(file instanceof File) || file.size === 0) return setFormError("Bir PDF dosyası seçin.");
    if (file.type !== "application/pdf") return setFormError("Yalnızca PDF yüklenebilir.");
    if (data && file.size > data.max_bytes) return setFormError(`Dosya ${sizeLabel(data.max_bytes)} sınırını aşıyor.`);

    setBusy(true);
    try {
      // multipart: the JSON helper is not used so the browser sets the boundary itself.
      const res = await fetch(`${API_URL}/api/v1/documents`, { method: "POST", body: form, credentials: "include", headers: { Accept: "application/json" } });
      const body = (await res.json().catch(() => null)) as { document?: ProductDocument; error?: string } | null;
      if (!res.ok) throw new ApiError(res.status, body?.error ?? `Yükleme başarısız (${res.status})`, body);
      setMessage(`"${body?.document?.title}" yüklendi: ${body?.document?.page_count} sayfa, ${body?.document?.chunk_count} parça. Bot artık bu belgeden yanıt verebilir.`);
      formRef.current?.reset();
      await mutate();
    } catch (err) {
      setFormError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  }

  async function setStatus(doc: ProductDocument, status: ProductDocument["status"]) {
    await api(`/documents/${doc.id}`, { method: "PATCH", body: { status } });
    await mutate();
  }

  async function remove(doc: ProductDocument) {
    await api(`/documents/${doc.id}`, { method: "DELETE" });
    if (preview?.id === doc.id) setPreview(null);
    await mutate();
  }

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <Select aria-label="Ürün" value={product} onChange={(e) => setProduct(e.target.value)} className="h-8 w-60 text-xs">
          <option value="">Ürün: tümü</option>
          <option value="general">Genel (politika / katalog)</option>
          {meta.products.map((p) => (
            <option key={p.code} value={p.code}>
              {p.name}
            </option>
          ))}
        </Select>
        {data && (
          <p className="text-xs text-slate-500">
            {data.totals.documents} belge, {data.totals.chunks} aranabilir parça. Bot yalnızca yayındaki belgelerden yanıt verir.
          </p>
        )}
      </div>

      {error && !data ? (
        <ErrorState message={error.message} onRetry={() => void mutate()} />
      ) : isLoading && !data ? (
        <LoadingBlock />
      ) : data && data.documents.length === 0 ? (
        <Card>
          <EmptyState title="Belge yok" description="Bu filtrede belge bulunmuyor." />
        </Card>
      ) : (
        <Card>
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="border-b border-slate-200 text-[11px] uppercase tracking-wide text-slate-500">
                <tr>
                  <th className="px-4 py-2 font-medium">Belge</th>
                  <th className="px-3 py-2 font-medium">Ürün</th>
                  <th className="px-3 py-2 font-medium">Tür</th>
                  <th className="px-3 py-2 text-right font-medium">Sayfa</th>
                  <th className="px-3 py-2 text-right font-medium">Parça</th>
                  <th className="px-3 py-2 font-medium">Durum</th>
                  <th className="px-3 py-2 font-medium">
                    <span className="sr-only">İşlemler</span>
                  </th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {data?.documents.map((doc) => (
                  <tr key={doc.id} className={preview?.id === doc.id ? "bg-accent-50/60" : undefined}>
                    <td className="px-4 py-2.5">
                      <p className="flex items-center gap-1.5 font-medium text-slate-900">
                        <FileText className="size-3.5 shrink-0 text-accent-600" aria-hidden />
                        {doc.title}
                      </p>
                      <p className="mt-0.5 text-[11px] text-slate-500">
                        {doc.filename} · {sizeLabel(doc.byte_size)} · {doc.uploaded_by ? `${doc.uploaded_by} yükledi` : "seed"} · {timeAgo(doc.created_at)}
                      </p>
                    </td>
                    <td className="px-3 py-2.5 text-slate-700">{doc.product_name ?? "Genel"}</td>
                    <td className="px-3 py-2.5 text-slate-700">{doc.doc_type_label}</td>
                    <td className="px-3 py-2.5 text-right tabular-nums text-slate-700">{doc.page_count}</td>
                    <td className="px-3 py-2.5 text-right tabular-nums text-slate-700">{doc.chunk_count}</td>
                    <td className="px-3 py-2.5">
                      <Badge tone={doc.status === "published" ? "green" : "amber"}>{doc.status === "published" ? "Yayında" : "Taslak"}</Badge>
                    </td>
                    <td className="px-3 py-2.5">
                      <div className="flex items-center justify-end gap-1">
                        <Button variant="secondary" size="sm" onClick={() => setPreview(doc)}>
                          <Eye className="size-3.5" aria-hidden /> Önizle
                        </Button>
                        <a
                          href={fileUrl(doc, true)}
                          className="inline-flex h-7 items-center gap-1 rounded-md border border-slate-300 bg-white px-2 text-xs font-medium text-slate-700 hover:bg-slate-50"
                        >
                          <Download className="size-3.5" aria-hidden /> İndir
                        </a>
                        {isManager && (
                          <>
                            <Button variant="secondary" size="sm" onClick={() => void setStatus(doc, doc.status === "published" ? "draft" : "published")}>
                              {doc.status === "published" ? "Yayından kaldır" : "Yayınla"}
                            </Button>
                            <Button variant="secondary" size="sm" aria-label={`${doc.title} belgesini sil`} onClick={() => void remove(doc)}>
                              <Trash2 className="size-3.5 text-red-600" aria-hidden />
                            </Button>
                          </>
                        )}
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Card>
      )}

      {preview && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 sm:p-8" role="dialog" aria-modal="true" aria-label={`${preview.title} önizleme`}>
          <button type="button" className="absolute inset-0 bg-navy-950/60" aria-label="Önizlemeyi kapat" onClick={() => setPreview(null)} />
          <div className="relative flex h-full w-full max-w-5xl flex-col overflow-hidden rounded-xl bg-white shadow-2xl">
            <div className="flex shrink-0 items-center justify-between gap-3 border-b border-slate-200 px-4 py-3">
              <div className="min-w-0">
                <p className="truncate text-sm font-semibold text-slate-900">{preview.title}</p>
                <p className="text-xs text-slate-500">
                  {preview.page_count} sayfa · {sizeLabel(preview.byte_size)}
                </p>
              </div>
              <div className="flex shrink-0 items-center gap-2">
                <a
                  href={fileUrl(preview, true)}
                  className="inline-flex h-8 items-center gap-1 rounded-md border border-slate-300 bg-white px-2.5 text-xs font-medium text-slate-700 hover:bg-slate-50"
                >
                  <Download className="size-3.5" aria-hidden /> İndir
                </a>
                <Button variant="secondary" size="sm" onClick={() => setPreview(null)} autoFocus>
                  <X className="size-3.5" aria-hidden /> Kapat
                </Button>
              </div>
            </div>
            <iframe src={fileUrl(preview)} title={`${preview.title} önizleme`} className="min-h-0 w-full flex-1" />
          </div>
        </div>
      )}

      {isManager ? (
        <Card>
          <CardHeader
            title="Yeni belge yükle"
            description="PDF yüklenir yüklenmez sayfa sayfa okunur, parçalara bölünür ve bot için aranabilir olur. En fazla 15 MB."
          />
          <form ref={formRef} onSubmit={(e) => void upload(e)} className="grid gap-3 p-4 md:grid-cols-2">
            <Field label="PDF dosyası" htmlFor="doc-file">
              <input id="doc-file" name="file" type="file" accept="application/pdf" required className="block w-full text-xs text-slate-700 file:mr-3 file:rounded-md file:border file:border-slate-300 file:bg-white file:px-3 file:py-1.5 file:text-xs file:font-medium" />
            </Field>
            <Field label="Başlık" htmlFor="doc-title">
              <Input id="doc-title" name="title" placeholder="Boş bırakılırsa dosya adı kullanılır" maxLength={200} />
            </Field>
            <Field label="Kaynak gösterimindeki kısa ad" htmlFor="doc-short">
              <Input id="doc-short" name="short_title" placeholder="Örn. PC-5 Kılavuzu" maxLength={80} />
            </Field>
            <Field label="Ürün" htmlFor="doc-product">
              <Select id="doc-product" name="product" defaultValue="">
                <option value="">Genel (tüm ürünler)</option>
                {meta.products.map((p) => (
                  <option key={p.code} value={p.code}>
                    {p.name}
                  </option>
                ))}
              </Select>
            </Field>
            <Field label="Belge türü" htmlFor="doc-type">
              <Select id="doc-type" name="doc_type" defaultValue="manual">
                {Object.entries(data?.doc_types ?? { manual: "Kullanım kılavuzu" }).map(([code, label]) => (
                  <option key={code} value={code}>
                    {label}
                  </option>
                ))}
              </Select>
            </Field>
            <div className="flex items-end">
              <Button type="submit" variant="accent" loading={busy}>
                <Upload className="size-4" aria-hidden /> Yükle ve işle
              </Button>
            </div>
            {formError && <p className="text-sm text-red-600 md:col-span-2">{formError}</p>}
            {message && <p className="text-sm text-emerald-700 md:col-span-2">{message}</p>}
          </form>
        </Card>
      ) : (
        <p className="text-xs text-slate-500">Yeni belge yüklemek yönetici yetkisi gerektirir.</p>
      )}
    </div>
  );
}
