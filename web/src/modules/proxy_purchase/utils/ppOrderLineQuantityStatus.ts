import type { PpOrderLine, PpOrderLinePlacementStatus } from '../types/ppPurchaseRequest';

export type PpQuantityStatusTone = 'neutral' | 'info' | 'warning' | 'success' | 'error';

export type PpLineQuantityStatus = {
  statusKey: PpOrderLinePlacementStatus;
  label: string;
  tone: PpQuantityStatusTone;
  description: string;
  warnings: string[];
};

const n = (v: number | null | undefined): number => {
  const num = Number(v ?? 0);
  return Number.isFinite(num) && num > 0 ? num : 0;
};

/**
 * Derive a quantity-based status label (supporting partial states),
 * a human-readable stage breakdown, and non-blocking mismatch warnings.
 */
export function derivePpLineQuantityStatus(line: PpOrderLine): PpLineQuantityStatus {
  const needed = n(line.needed_qty);
  const cart = n(line.cart_qty);
  const placed = n(line.placed_qty);
  const ukRecv = n(line.received_qty);
  const ukRefund = n(line.uk_refund_qty);
  const ukLost = n(line.uk_lost_qty);
  const inFlight = n(line.in_flight_qty);
  const localWh = n(line.local_warehouse_qty);
  const delivered = n(line.delivered_qty);
  const localLost = n(line.local_lost_qty);
  const localDmg = n(line.local_damaged_qty);

  const effectiveTarget = placed > 0 ? placed : needed;
  const ukAccounted = ukRecv + ukRefund + ukLost;
  const localTerminal = delivered + localLost + localDmg;

  const warnings: string[] = [];
  if (placed > 0 && ukAccounted > placed) {
    warnings.push(
      `UK received + refund + lost (${ukAccounted}) exceeds ordered (${placed})`,
    );
  }
  if (ukRecv > 0 && inFlight + localWh + localTerminal > ukRecv) {
    warnings.push(
      `Transit + local + delivered (${inFlight + localWh + localTerminal}) exceeds UK received (${ukRecv})`,
    );
  }
  if (ukRecv === 0 && (inFlight > 0 || localWh > 0 || localTerminal > 0)) {
    warnings.push('Transit/local/delivered quantities entered before UK received qty');
  }

  const parts: string[] = [];
  if (delivered > 0) parts.push(`${delivered} delivered`);
  if (localWh > 0) parts.push(`${localWh} local WH`);
  if (inFlight > 0) parts.push(`${inFlight} in flight`);
  if (ukRecv > 0) parts.push(`${ukRecv} UK recv`);
  if (ukRefund > 0) parts.push(`${ukRefund} UK refund`);
  if (ukLost > 0) parts.push(`${ukLost} UK lost`);
  if (localLost > 0) parts.push(`${localLost} local lost`);
  if (localDmg > 0) parts.push(`${localDmg} local dmg`);
  if (!parts.length && placed > 0) parts.push(`${placed} ordered`);
  if (!parts.length && cart > 0) parts.push(`${cart} in cart`);

  const description = parts.length ? parts.join(' · ') : `${needed} requested`;

  if (line.status === 'cancelled' || line.placement_status === 'cancelled') {
    return { statusKey: 'cancelled', label: 'Cancelled', tone: 'error', description, warnings };
  }
  if (line.status === 'draft' || line.placement_status === 'draft') {
    return { statusKey: 'draft', label: 'Draft', tone: 'neutral', description, warnings };
  }

  const allAccountedDelivered =
    delivered > 0 && ukRefund + ukLost + localTerminal >= effectiveTarget;
  if (allAccountedDelivered) {
    return { statusKey: 'delivered', label: 'Delivered', tone: 'success', description, warnings };
  }
  if (delivered > 0) {
    return {
      statusKey: 'delivered',
      label: `Partially delivered (${delivered}/${effectiveTarget})`,
      tone: 'success',
      description,
      warnings,
    };
  }
  if (localWh > 0) {
    const label =
      localWh + localLost + localDmg >= ukRecv && ukRecv > 0
        ? 'Local warehouse'
        : `Partially local (${localWh}/${effectiveTarget})`;
    return { statusKey: 'local_warehouse', label, tone: 'info', description, warnings };
  }
  if (inFlight > 0) {
    const label =
      inFlight >= ukRecv && ukRecv > 0
        ? 'In flight'
        : `Partially in flight (${inFlight}/${effectiveTarget})`;
    return { statusKey: 'in_flight', label, tone: 'info', description, warnings };
  }
  if (ukRecv > 0) {
    const label =
      ukAccounted >= effectiveTarget
        ? 'UK received'
        : `Partially UK received (${ukRecv}/${effectiveTarget})`;
    return { statusKey: 'cargo_warehouse', label, tone: 'warning', description, warnings };
  }
  if (ukRefund + ukLost > 0 && ukRefund + ukLost >= effectiveTarget) {
    return {
      statusKey: 'lost',
      label: 'UK closed (refund/lost)',
      tone: 'error',
      description,
      warnings,
    };
  }
  if (placed > 0) {
    const label =
      placed >= needed ? 'Ordered' : `Partially ordered (${placed}/${needed})`;
    return { statusKey: 'order_placed', label, tone: 'info', description, warnings };
  }
  if (cart > 0) {
    const label = cart >= needed ? 'In cart' : `Partially in cart (${cart}/${needed})`;
    return { statusKey: 'added_to_cart', label, tone: 'warning', description, warnings };
  }

  return { statusKey: 'requested', label: 'Requested', tone: 'neutral', description, warnings };
}

export function derivePpOrderQuantitySummary(lines: readonly PpOrderLine[]): PpLineQuantityStatus {
  if (!lines.length) {
    return {
      statusKey: 'requested',
      label: 'No items',
      tone: 'neutral',
      description: '—',
      warnings: [],
    };
  }
  const totals = lines.reduce(
    (acc, l) => ({
      needed: acc.needed + n(l.needed_qty),
      cart: acc.cart + n(l.cart_qty),
      placed: acc.placed + n(l.placed_qty),
      ukRecv: acc.ukRecv + n(l.received_qty),
      ukRefund: acc.ukRefund + n(l.uk_refund_qty),
      ukLost: acc.ukLost + n(l.uk_lost_qty),
      inFlight: acc.inFlight + n(l.in_flight_qty),
      localWh: acc.localWh + n(l.local_warehouse_qty),
      delivered: acc.delivered + n(l.delivered_qty),
      localLost: acc.localLost + n(l.local_lost_qty),
      localDmg: acc.localDmg + n(l.local_damaged_qty),
    }),
    {
      needed: 0,
      cart: 0,
      placed: 0,
      ukRecv: 0,
      ukRefund: 0,
      ukLost: 0,
      inFlight: 0,
      localWh: 0,
      delivered: 0,
      localLost: 0,
      localDmg: 0,
    },
  );

  const synthetic: PpOrderLine = {
    ...lines[0]!,
    needed_qty: totals.needed,
    cart_qty: totals.cart,
    placed_qty: totals.placed,
    received_qty: totals.ukRecv,
    uk_refund_qty: totals.ukRefund,
    uk_lost_qty: totals.ukLost,
    in_flight_qty: totals.inFlight,
    local_warehouse_qty: totals.localWh,
    delivered_qty: totals.delivered,
    local_lost_qty: totals.localLost,
    local_damaged_qty: totals.localDmg,
    status: lines.every((l) => l.status === 'cancelled') ? 'cancelled' : 'processing',
    placement_status: lines.every((l) => l.placement_status === 'cancelled')
      ? 'cancelled'
      : 'processing',
  };
  const status = derivePpLineQuantityStatus(synthetic);
  const warnings = lines.flatMap((l) => derivePpLineQuantityStatus(l).warnings);
  return { ...status, warnings };
}
