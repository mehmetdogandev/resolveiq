"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from "react";
import { BarChart3, BookOpen, ClipboardCheck, FlaskConical, Inbox, LayoutDashboard, LogOut, MessagesSquare, PanelLeft, Search, Settings, Sparkles, Ticket, X } from "lucide-react";
import { api } from "@/lib/api";
import { useApi } from "@/lib/hooks";
import { SIDEBAR_STATE_COOKIE } from "@/lib/sidebar-state";
import type { Dashboard } from "@/lib/types";
import { ApiStatus } from "./api-status";
import { Logo, LogoMark } from "./logo";
import { useSession } from "./session";
import { cn } from "./ui";

const NAV = [
  { href: "/dashboard", label: "Dashboard", icon: LayoutDashboard },
  { href: "/demo", label: "Demo merkezi", icon: FlaskConical },
  { href: "/tickets", label: "Ticket'lar", icon: Ticket },
  { href: "/inbox", label: "Gelen kutusu", icon: Inbox },
  { href: "/review-queue", label: "Onay kuyruğu", icon: ClipboardCheck },
  { href: "/customer-portal", label: "Müşteri paneli", icon: MessagesSquare },
  { href: "/knowledge", label: "Bilgi bankası", icon: BookOpen },
  { href: "/ai-insights", label: "AI Insights", icon: Sparkles },
  { href: "/reports", label: "Raporlar", icon: BarChart3 },
  { href: "/settings", label: "Profil / AI", icon: Settings },
];

function NavLinks({ onNavigate, collapsed = false }: { onNavigate?: () => void; collapsed?: boolean }) {
  const pathname = usePathname();
  return (
    <nav className="mt-6 space-y-0.5" aria-label="Ana menü">
      {NAV.map(({ href, label, icon: Icon }) => {
        const active = pathname === href || pathname.startsWith(`${href}/`);
        return (
          <Link
            key={href}
            href={href}
            onClick={onNavigate}
            aria-current={active ? "page" : undefined}
            aria-label={collapsed ? label : undefined}
            title={collapsed ? label : undefined}
            className={cn(
              "flex h-9 items-center gap-2.5 overflow-hidden whitespace-nowrap rounded-md px-2.5 text-sm transition focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent-500",
              active ? "bg-white/10 font-medium text-white" : "text-slate-300 hover:bg-white/5 hover:text-white",
            )}
          >
            <Icon className={cn("size-4 shrink-0", active && "text-accent-500")} aria-hidden />
            {!collapsed && label}
          </Link>
        );
      })}
    </nav>
  );
}

export function AppShell({ children, defaultOpen = true }: { children: ReactNode; defaultOpen?: boolean }) {
  const { me } = useSession();
  const router = useRouter();
  const [mobileOpen, setMobileOpen] = useState(false);
  const [open, setOpen] = useState(defaultOpen);

  // Desktop: collapse to an icon rail (remembered in a cookie). Mobile: open the drawer.
  const toggleSidebar = useCallback(() => {
    if (window.matchMedia("(min-width: 1024px)").matches) {
      setOpen((current) => {
        document.cookie = `${SIDEBAR_STATE_COOKIE}=${!current}; path=/; max-age=${60 * 60 * 24 * 365}; samesite=lax`;
        return !current;
      });
    } else {
      setMobileOpen((current) => !current);
    }
  }, []);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key.toLowerCase() === "b" && (event.metaKey || event.ctrlKey)) {
        event.preventDefault();
        toggleSidebar();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [toggleSidebar]);
  const [query, setQuery] = useState("");
  const { data: dashboard } = useApi<Dashboard>("/dashboard", { refreshInterval: 60000 });
  const pending = dashboard?.pending_actions.length ?? 0;

  function onSearch(event: FormEvent) {
    event.preventDefault();
    const q = query.trim();
    router.push(q ? `/tickets?q=${encodeURIComponent(q)}` : "/tickets");
  }

  async function logout() {
    await api("/auth/logout", { method: "DELETE" }).catch(() => undefined);
    router.replace("/login");
  }

  const sidebar = (collapsed: boolean) => (
    <>
      <div className={cn("flex h-8 items-center", collapsed ? "justify-center" : "px-2")}>
        <Link href="/dashboard" aria-label="ResolveIQ ana sayfa">
          {collapsed ? <LogoMark /> : <Logo inverted />}
        </Link>
      </div>
      <NavLinks collapsed={collapsed} onNavigate={() => setMobileOpen(false)} />
      {!collapsed && (
        <div className="mt-auto w-54 space-y-3 px-2">
          <p className="rounded-md bg-white/5 px-2.5 py-2 text-[11px] leading-snug text-slate-400">
            Tüm müşteri ve ürün verileri sentetiktir (hayali marka: Northforge Tools).
          </p>
          <ApiStatus compact />
        </div>
      )}
    </>
  );

  return (
    // The shell is exactly one viewport tall: sidebar and top bar stay put, only <main> scrolls.
    <div className="flex h-dvh w-full overflow-hidden">
      <aside
        data-state={open ? "expanded" : "collapsed"}
        className={cn(
          "hidden h-full shrink-0 flex-col overflow-hidden bg-navy-900 py-4 transition-[width,padding] duration-200 ease-linear lg:flex",
          open ? "w-60 px-3" : "w-14 px-2",
        )}
      >
        {sidebar(!open)}
      </aside>

      {mobileOpen && (
        <div className="fixed inset-0 z-40 lg:hidden" role="dialog" aria-modal="true" aria-label="Menü">
          <button type="button" className="absolute inset-0 bg-navy-950/60" aria-label="Menüyü kapat" onClick={() => setMobileOpen(false)} />
          <aside className="relative flex h-full w-64 flex-col bg-navy-900 px-3 py-4">
            <button type="button" onClick={() => setMobileOpen(false)} className="absolute right-3 top-4 text-slate-300" aria-label="Menüyü kapat">
              <X className="size-5" />
            </button>
            {sidebar(false)}
          </aside>
        </div>
      )}

      <div className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden">
        <header className="z-30 flex h-14 shrink-0 items-center gap-3 border-b border-slate-200 bg-white px-4">
          <button
            type="button"
            className="flex size-9 shrink-0 items-center justify-center rounded-md text-slate-600 hover:bg-slate-100 hover:text-slate-900 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent-500"
            onClick={toggleSidebar}
            aria-label="Sol paneli aç / kapat"
            aria-expanded={open}
            title="Sol paneli aç / kapat (Ctrl/⌘ + B)"
          >
            <PanelLeft className="size-5" aria-hidden />
          </button>
          <form onSubmit={onSearch} className="relative max-w-md flex-1" role="search">
            <Search className="pointer-events-none absolute left-2.5 top-1/2 size-4 -translate-y-1/2 text-slate-400" aria-hidden />
            <label htmlFor="global-search" className="sr-only">
              Ticket ara
            </label>
            <input
              id="global-search"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder="Ticket no, konu, müşteri veya ürün ara..."
              className="h-9 w-full rounded-md border border-slate-200 bg-slate-50 pl-8 pr-3 text-sm placeholder:text-slate-400 focus:border-accent-500 focus:bg-white focus:outline-none focus:ring-2 focus:ring-accent-100"
            />
          </form>
          <div className="ml-auto flex items-center gap-3">
            <Link
              href="/dashboard#pending"
              className="relative flex items-center gap-1.5 rounded-md px-2 py-1.5 text-xs font-medium text-slate-600 hover:bg-slate-100"
              title="AI'ın hazırladığı ve onayınızı bekleyen işler"
            >
              <Sparkles className="size-4 text-accent-600" aria-hidden />
              <span className="hidden sm:inline">Onay bekleyen</span>
              <span
                className={cn(
                  "min-w-5 rounded-full px-1.5 py-0.5 text-center text-[11px]",
                  pending > 0 ? "bg-accent-600 text-white" : "bg-slate-100 text-slate-500",
                )}
              >
                {pending}
              </span>
            </Link>
            <div className="flex items-center gap-2 border-l border-slate-200 pl-3">
              <Link href="/settings" className="flex items-center gap-2 rounded-md px-1 py-0.5 hover:bg-slate-100" title="Profil ve AI ayarları">
                <span className="flex size-8 items-center justify-center rounded-full bg-navy-800 text-xs font-semibold text-white" aria-hidden>
                  {me.initials}
                </span>
                <div className="hidden leading-tight sm:block">
                  <p className="text-sm font-medium text-slate-900">{me.name}</p>
                  <p className="text-[11px] text-slate-500">
                    {me.role === "manager" ? "Yönetici" : "Destek uzmanı"} · {me.ai_provider_preference === "paid" ? "Ücretli AI" : "Ücretsiz AI"}
                  </p>
                </div>
              </Link>
              <button type="button" onClick={() => void logout()} className="rounded-md p-1.5 text-slate-500 hover:bg-slate-100 hover:text-slate-900" aria-label="Çıkış yap" title="Çıkış yap">
                <LogOut className="size-4" />
              </button>
            </div>
          </div>
        </header>
        {/* Every page gets the same box: full width of the area next to the sidebar, full remaining height, scrolling inside. */}
        <main className="relative min-h-0 flex-1 overflow-x-hidden overflow-y-auto p-4 [scrollbar-gutter:stable] sm:p-6">
          <div className="flex min-h-full w-full min-w-0 flex-col">{children}</div>
        </main>
      </div>
    </div>
  );
}
