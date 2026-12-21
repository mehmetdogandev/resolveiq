"use client";

import Link from "next/link";
import { MessageSquarePlus } from "lucide-react";
import { OrdersList } from "@/components/orders-list";
import { usePortal } from "@/components/portal/portal-shell";
import { Card, ErrorState, LoadingBlock, PageHeader } from "@/components/ui";
import { useApi } from "@/lib/hooks";
import type { Order } from "@/lib/types";

export default function PortalOrdersPage() {
  const { customer } = usePortal();
  const { data, error, mutate } = useApi<{ orders: Order[] }>(
    customer ? `/customers/${customer.id}/orders` : null,
  );

  return (
    <div className="mx-auto w-full max-w-3xl">
      <PageHeader
        title="Siparişlerim"
        description="Bir talep açtığınızda AI asistanı sipariş numaranızı ve tarihleri buradan kendisi bulur; sizden istemez."
      />
      <Card>
        {error && !data ? (
          <div className="p-4">
            <ErrorState message={error.message} onRetry={() => void mutate()} />
          </div>
        ) : !data ? (
          <LoadingBlock label="Siparişler yükleniyor..." />
        ) : (
          <OrdersList
            orders={data.orders}
            emptyText="Kayıtlı siparişiniz yok."
            action={(order) => (
              <Link
                href={`/portal/new?order=${encodeURIComponent(order.number)}${order.product ? `&product=${encodeURIComponent(order.product)}` : ""}`}
                className="inline-flex items-center gap-1 text-xs font-medium text-accent-700 hover:underline"
              >
                <MessageSquarePlus className="size-3.5" aria-hidden /> Bu
                siparişle ilgili talep aç
              </Link>
            )}
          />
        )}
      </Card>
    </div>
  );
}
