import { Suspense } from "react";
import { PortalShell } from "@/components/portal/portal-shell";
import { SessionProvider } from "@/components/session";
import { LoadingBlock } from "@/components/ui";

/** The customer portal: its own shell and menu, separate from the support team's app. */
export default function PortalLayout({ children }: LayoutProps<"/">) {
  return (
    <Suspense fallback={<LoadingBlock label="Yükleniyor..." />}>
      <SessionProvider>
        <PortalShell>{children}</PortalShell>
      </SessionProvider>
    </Suspense>
  );
}
