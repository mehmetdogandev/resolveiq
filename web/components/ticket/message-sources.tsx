import { ExternalLink, FileText } from "lucide-react";
import { API_URL } from "@/lib/api";
import type { MessageSource } from "@/lib/types";

/** Opens the PDF in a new tab, directly on the cited page. */
export function sourceUrl(source: Pick<MessageSource, "document_id" | "page_number">) {
  return `${API_URL}/api/v1/documents/${source.document_id}/file#page=${source.page_number}`;
}

const pages = (s: MessageSource) => (s.page_end > s.page_number ? `s.${s.page_number}-${s.page_end}` : `s.${s.page_number}`);
const CITATION = /(\[[^[\]\n]+, s\.\d+(?:-\d+)?\])/g;

/** Message text where every inline citation such as [PC-5 Kılavuzu, s.13] is a link to that PDF page. */
export function MessageBody({ body, sources, className }: { body: string; sources?: MessageSource[]; className?: string }) {
  const byCitation = new Map((sources ?? []).map((s) => [s.citation, s]));
  if (byCitation.size === 0) return <p className={className}>{body}</p>;
  return (
    <p className={className}>
      {body.split(CITATION).map((part, i) => {
        const source = byCitation.get(part);
        return source ? (
          <a key={i} href={sourceUrl(source)} target="_blank" rel="noreferrer" className="font-medium text-accent-700 underline decoration-dotted hover:decoration-solid" title="Kaynağı bu sayfada aç">
            {part}
          </a>
        ) : (
          <span key={i}>{part}</span>
        );
      })}
    </p>
  );
}

/** The documents and pages a bot answer was written from, as links under the message. */
export function MessageSources({ sources }: { sources?: MessageSource[] }) {
  if (!sources || sources.length === 0) return null;
  return (
    <div className="mt-3 border-t border-slate-200 pt-2">
      <p className="text-[11px] font-semibold uppercase tracking-wide text-slate-500">Kaynaklar</p>
      <ul className="mt-1.5 flex flex-wrap gap-1.5">
        {sources.map((s) => (
          <li key={`${s.document_id}-${s.page_number}`}>
            <a
              href={sourceUrl(s)}
              target="_blank"
              rel="noreferrer"
              title={`${s.document_title}${s.section_title ? ` · ${s.section_title}` : ""} — PDF'i bu sayfada aç`}
              className="inline-flex items-center gap-1.5 rounded-md border border-slate-300 bg-white px-2 py-1 text-xs font-medium text-slate-800 hover:border-accent-500 hover:text-accent-700"
            >
              <FileText className="size-3.5 text-accent-600" aria-hidden />
              {s.short_title}, {pages(s)}
              {s.section_title && <span className="hidden font-normal text-slate-500 sm:inline">· {s.section_title}</span>}
              <ExternalLink className="size-3 text-slate-400" aria-hidden />
            </a>
          </li>
        ))}
      </ul>
    </div>
  );
}
