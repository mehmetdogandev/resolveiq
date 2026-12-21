import type { ReactNode } from "react";
import { Bot, ShieldCheck, Truck } from "lucide-react";
import { formatDate } from "@/lib/format";
import type { Order, OrderStatus } from "@/lib/types";
import { Badge, cn, type Tone } from "./ui";

const STATUS_TONE: Record<OrderStatus, Tone> = {
  preparing: "amber",
  shipped: "blue",
  delivered: "green",
  returned: "violet",
  cancelled: "red",
};

/** Compact list of a customer's orders. `highlight` marks the ones the bot looked at for its decision. */
export function OrdersList({
  orders,
  highlight,
  emptyText = "Sipariş yok.",
  action,
}: {
  orders: Order[];
  highlight?: number[];
  emptyText?: string;
  /** Extra line under each order, e.g. a link to open a request about it. */
  action?: (order: Order) => ReactNode;
}) {
  if (orders.length === 0)
    return <p className="px-4 py-3 text-xs text-slate-500">{emptyText}</p>;

  return (
    <ul className="divide-y divide-slate-100">
      {orders.map((order) => {
        const marked = highlight?.includes(order.id) ?? false;
        return (
          <li
            key={order.id}
            className={cn(
              "space-y-1 px-4 py-2.5 text-xs",
              marked && "bg-accent-50/60",
            )}
          >
            <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
              <span className="font-mono text-[11px] font-medium text-slate-900">
                {order.number}
              </span>
              <Badge tone={STATUS_TONE[order.status] ?? "slate"}>
                {order.status_label ?? order.status}
              </Badge>
              {marked && (
                <Badge tone="teal">
                  <Bot className="size-3" aria-hidden /> Bot baktı
                </Badge>
              )}
            </div>
            <p className="text-sm text-slate-800">
              {order.product_name ?? order.product ?? "Ürün belirtilmedi"}
              {order.quantity > 1 && (
                <span className="text-slate-500"> × {order.quantity}</span>
              )}
            </p>
            <p className="text-slate-500">
              Sipariş: {formatDate(order.ordered_at)}
              {order.delivered_at && (
                <> · Teslim: {formatDate(order.delivered_at)}</>
              )}
              {order.days_since_delivery != null && (
                <> · teslimden {order.days_since_delivery} gün geçti</>
              )}
            </p>
            {order.tracking_number && (
              <p className="flex flex-wrap items-center gap-1 text-slate-600">
                <Truck className="size-3.5 shrink-0" aria-hidden />
                {order.carrier && <span>{order.carrier} ·</span>}
                <span className="font-mono text-[11px]">
                  {order.tracking_number}
                </span>
              </p>
            )}
            {order.warranty_until && (
              <p
                className={cn(
                  "flex items-center gap-1",
                  order.in_warranty ? "text-emerald-700" : "text-slate-500",
                )}
              >
                <ShieldCheck className="size-3.5 shrink-0" aria-hidden />
                Garanti: {formatDate(order.warranty_until)}&apos;e kadar
                {order.in_warranty === false && " (süresi doldu)"}
              </p>
            )}
            {action && <div className="pt-1">{action(order)}</div>}
          </li>
        );
      })}
    </ul>
  );
}
