"use client";

import { useRouter, useSearchParams } from "next/navigation";
import { NewTicketForm } from "@/components/portal/chat";
import { usePortal } from "@/components/portal/portal-shell";
import { Card, EmptyState, PageHeader } from "@/components/ui";

export default function PortalNewTicketPage() {
  const { customer } = usePortal();
  const router = useRouter();
  const params = useSearchParams();
  const order = params.get("order");
  const product = params.get("product") ?? "";

  return (
    <div className="mx-auto w-full max-w-2xl">
      <PageHeader
        title="Yeni talep"
        description="Sorununuzu yazın. AI asistanı ürün belgelerine ve sipariş kayıtlarınıza bakarak yanıtlar; çözemezse ilgili ekibe aktarır."
      />
      <Card>
        {customer ? (
          <NewTicketForm
            key={`${customer.id}-${order ?? ""}`}
            customerId={customer.id}
            initial={{
              product,
              subject: order ? `${order} numaralı siparişim hakkında` : "",
            }}
            onCancel={() => router.push("/portal")}
            onCreated={(ticket) => router.push(`/portal?t=${ticket.id}`)}
          />
        ) : (
          <EmptyState
            title="Müşteri yok"
            description="Önce soldan bir müşteri seçin."
          />
        )}
      </Card>
    </div>
  );
}
