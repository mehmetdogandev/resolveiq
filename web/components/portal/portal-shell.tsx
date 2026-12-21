"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import {
  createContext,
  useContext,
  useSyncExternalStore,
  type ReactNode,
} from "react";
import {
  ArrowLeft,
  LifeBuoy,
  MessagesSquare,
  Package,
  PlusCircle,
  type LucideIcon,
} from "lucide-react";
import { useSession } from "@/components/session";
import { Select, cn } from "@/components/ui";
import type { Meta } from "@/lib/types";

type Customer = Meta["customers"][number];
type PortalValue = {
  customer: Customer | null;
  setCustomerId: (id: number) => void;
};

const PortalContext = createContext<PortalValue | null>(null);

/** The customer the portal is shown as. In the demo the visitor picks one; there is no customer sign-in. */
export function usePortal() {
  const value = useContext(PortalContext);
  if (!value) throw new Error("usePortal must be used inside PortalShell");
  return value;
}

const KEY = "resolveiq_portal_customer";
const EVENT = "resolveiq-portal-customer";

function subscribe(onChange: () => void) {
  window.addEventListener("storage", onChange);
  window.addEventListener(EVENT, onChange);
  return () => {
    window.removeEventListener("storage", onChange);
    window.removeEventListener(EVENT, onChange);
  };
}

const NAV: {
  href: string;
  label: string;
  hint: string;
  icon: LucideIcon;
  exact?: boolean;
}[] = [
  {
    href: "/portal",
    label: "Taleplerim",
    hint: "Yazışmalar ve durum",
    icon: MessagesSquare,
    exact: true,
  },
  {
    href: "/portal/new",
    label: "Yeni talep",
    hint: "Sorunuzu yazın",
    icon: PlusCircle,
  },
  {
    href: "/portal/orders",
    label: "Siparişlerim",
    hint: "Kargo ve garanti",
    icon: Package,
  },
];

export function PortalShell({ children }: { children: ReactNode }) {
  const { meta } = useSession();
  const pathname = usePathname();
  // Remembered across reloads; the server render has no storage, so it starts from the first customer.
  const stored = useSyncExternalStore(
    subscribe,
    () => window.localStorage.getItem(KEY),
    () => null,
  );
  const customer =
    meta.customers.find((c) => String(c.id) === stored) ??
    meta.customers[0] ??
    null;

  function setCustomerId(id: number) {
    window.localStorage.setItem(KEY, String(id));
    window.dispatchEvent(new Event(EVENT));
  }

  return (
    <PortalContext.Provider value={{ customer, setCustomerId }}>
      <div className="flex h-dvh w-full overflow-hidden bg-slate-50">
        <aside className="flex w-64 shrink-0 flex-col border-r border-slate-200 bg-white">
          <div className="flex items-center gap-2.5 border-b border-slate-100 px-5 py-4">
            <span className="flex size-9 items-center justify-center rounded-lg bg-accent-600 text-white">
              <LifeBuoy className="size-5" aria-hidden />
            </span>
            <div className="min-w-0">
              <p className="truncate text-sm font-semibold text-slate-900">
                Northforge Destek
              </p>
              <p className="text-[11px] text-slate-500">Müşteri portalı</p>
            </div>
          </div>

          <nav
            className="flex-1 space-y-1 overflow-y-auto p-3"
            aria-label="Portal menüsü"
          >
            {NAV.map((item) => {
              const active = item.exact
                ? pathname === item.href
                : pathname.startsWith(item.href);
              return (
                <Link
                  key={item.href}
                  href={item.href}
                  aria-current={active ? "page" : undefined}
                  className={cn(
                    "flex items-center gap-3 rounded-lg px-3 py-2.5 transition focus-visible:outline-2 focus-visible:outline-accent-500",
                    active
                      ? "bg-accent-50 text-accent-900"
                      : "text-slate-700 hover:bg-slate-50",
                  )}
                >
                  <item.icon
                    className={cn(
                      "size-5 shrink-0",
                      active ? "text-accent-700" : "text-slate-400",
                    )}
                    aria-hidden
                  />
                  <span className="min-w-0">
                    <span className="block text-sm font-medium">
                      {item.label}
                    </span>
                    <span className="block truncate text-[11px] text-slate-500">
                      {item.hint}
                    </span>
                  </span>
                </Link>
              );
            })}
          </nav>

          <div className="space-y-3 border-t border-slate-100 p-4">
            <div>
              <label
                htmlFor="portal-customer"
                className="text-[11px] font-medium uppercase tracking-wide text-slate-500"
              >
                Görüntülenen müşteri (demo)
              </label>
              <Select
                id="portal-customer"
                className="mt-1 text-xs"
                value={customer ? String(customer.id) : ""}
                onChange={(e) => setCustomerId(Number(e.target.value))}
              >
                {meta.customers.length === 0 && (
                  <option value="">Müşteri yok</option>
                )}
                {meta.customers.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                    {c.company ? ` · ${c.company}` : ""}
                  </option>
                ))}
              </Select>
            </div>
            <Link
              href="/dashboard"
              className="flex items-center gap-1.5 text-xs text-slate-500 hover:text-slate-900"
            >
              <ArrowLeft className="size-3.5" aria-hidden /> Destek paneline dön
            </Link>
          </div>
        </aside>

        <div className="flex min-w-0 flex-1 flex-col">
          <header className="flex h-14 shrink-0 items-center justify-between border-b border-slate-200 bg-white px-6">
            <p className="text-sm text-slate-600">
              {customer ? (
                <>
                  Hoş geldiniz,{" "}
                  <span className="font-semibold text-slate-900">
                    {customer.name}
                  </span>
                </>
              ) : (
                "Müşteri seçin"
              )}
            </p>
            <p className="text-xs text-slate-500">
              Sorularınızı önce AI asistanı yanıtlar; gerekirse bir uzmana
              aktarır.
            </p>
          </header>
          <main className="relative min-h-0 flex-1 overflow-y-auto p-6 [scrollbar-gutter:stable]">
            {children}
          </main>
        </div>
      </div>
    </PortalContext.Provider>
  );
}
