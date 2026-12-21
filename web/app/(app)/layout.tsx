import { cookies } from "next/headers";
import { Suspense } from "react";
import { AppShell, SIDEBAR_STATE_COOKIE } from "@/components/app-shell";
import { SessionProvider } from "@/components/session";
import { LoadingBlock } from "@/components/ui";

export default async function AppLayout({ children }: LayoutProps<"/">) {
  // Missing / unknown value = open, so the sidebar renders in its saved state on first paint.
  const defaultOpen = (await cookies()).get(SIDEBAR_STATE_COOKIE)?.value !== "false";
  return (
    <Suspense fallback={<LoadingBlock label="Yükleniyor..." />}>
      <SessionProvider>
        <AppShell defaultOpen={defaultOpen}>{children}</AppShell>
      </SessionProvider>
    </Suspense>
  );
}
