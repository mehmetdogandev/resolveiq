import { cookies } from "next/headers";
import { Suspense } from "react";
import { AppShell } from "@/components/app-shell";
import { SessionProvider } from "@/components/session";
import { LoadingBlock } from "@/components/ui";
import { SIDEBAR_STATE_COOKIE, parseSidebarState } from "@/lib/sidebar-state";

export default async function AppLayout({ children }: LayoutProps<"/">) {
  // Missing / unknown value = open, so the sidebar renders in its saved state on first paint.
  const defaultOpen = parseSidebarState((await cookies()).get(SIDEBAR_STATE_COOKIE)?.value);
  return (
    <Suspense fallback={<LoadingBlock label="Yükleniyor..." />}>
      <SessionProvider>
        <AppShell defaultOpen={defaultOpen}>{children}</AppShell>
      </SessionProvider>
    </Suspense>
  );
}
