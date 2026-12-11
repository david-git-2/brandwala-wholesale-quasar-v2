import type { PpOrderLine, PpOrderLinePlacementStatus } from '../types/ppPurchaseRequest';
import {
  type PpShipmentStatus,
  ppFurthestShipmentAllocationStatus,
  ppLineLabelFromShipmentStatus,
} from '../types/ppShipment';
import { ppArBillableQty, ppArLocalWarehouseCap } from './ppArBillMath';
import {
  computePpOrderLineStageQuantities,
  ppOrderLineBdPipelineAccounted,
} from './ppOrderLineStageQuantities';

export type PpQuantityStatusTone = 'neutral' | 'info' | 'warning' | 'success' | 'error';

export type PpLineQuantityStatusKey = PpOrderLinePlacementStatus | 'billed';

export type PpLineQuantityStatus = {
  statusKey: PpLineQuantityStatusKey;
  label: string;
  tone: PpQuantityStatusTone;
  description: string;
  warnings: string[];
};

const n = (v: number | null | undefined): number => {
  const num = Number(v ?? 0);
  return Number.isFinite(num) && num > 0 ? num : 0;
};

const SHIPMENT_STATUS_TO_PLACEMENT: Record<
  Exclude<PpShipmentStatus, 'cancelled'>,
  PpOrderLinePlacementStatus
> = {
  draft: 'processing',
  cargo_warehouse: 'cargo_warehouse',
  in_flight: 'in_flight',
  local_warehouse: 'local_warehouse',
};

function lineQuantityStatusFromShipments(
  line: PpOrderLine,
  description: string,
  warnings: string[],
): PpLineQuantityStatus | null {
  const furthest = ppFurthestShipmentAllocationStatus(line.shipment_allocations ?? []);
  if (!furthest || furthest === 'cancelled') return null;
  const tone: PpQuantityStatusTone =
    furthest === 'cargo_warehouse' || furthest === 'local_warehouse'
      ? 'success'
      : furthest === 'draft'
        ? 'info'
        : 'info';
  return {
    statusKey: SHIPMENT_STATUS_TO_PLACEMENT[furthest],
    label: ppLineLabelFromShipmentStatus(furthest),
    tone,
    description,
    warnings,
  };
}

function ppLineLocalWarehouseCaptionQty(line: PpOrderLine): number {
  const fromAlloc = (line.shipment_allocations ?? []).reduce((sum, a) => {
    const received = n(a.local_received_qty);
    const lost = n(a.local_lost_qty);
    const dmg = n(a.local_damaged_qty);
    const atLocal = a.status === 'local_warehouse' || a.status === 'delivered';
    const gross = atLocal
      ? Math.max(received, a.cargo_received_qty ?? 0, a.qty ?? 0)
      : received;
    return sum + Math.max(0, gross - lost - dmg);
  }, 0);
  return fromAlloc;
}

type PpLineForBilledStatus = PpOrderLine & { ar_bill_qty?: number };

/** Staff list uses `ar_billed_qty`; bill edit uses `billed_qty` / working `ar_bill_qty`. */
function ppLineArBilledQtyForStatus(line: PpLineForBilledStatus): number {
  const workingQty =
    line.ar_bill_qty != null && Number.isFinite(line.ar_bill_qty)
      ? Math.max(0, Number(line.ar_bill_qty))
      : 0;
  return Math.max(n(line.ar_billed_qty), n(line.billed_qty), workingQty);
}

function billedQuantityStatus(
  line: PpLineForBilledStatus,
  needed: number,
  description: string,
  warnings: string[],
): PpLineQuantityStatus | null {
  const arBilled = ppLineArBilledQtyForStatus(line);
  if (arBilled <= 0) return null;
  const effectiveNeeded = needed > 0 ? needed : n(line.needed_qty);
  const fullyBilled = arBilled >= effectiveNeeded;
  const label = fullyBilled
    ? 'Billed'
    : `Partially billed (${arBilled}/${effectiveNeeded || arBilled})`;
  return { statusKey: 'billed', label, tone: 'success', description, warnings };
}

/**
 * Derive a quantity-based status label (supporting partial states),
 * a human-readable stage breakdown, and non-blocking mismatch warnings.
 */
export function derivePpLineQuantityStatus(line: PpOrderLine): PpLineQuantityStatus {
  const stages = computePpOrderLineStageQuantities(line);
  const needed = stages.needed_qty;
  const cart = n(line.cart_qty);
  const placed = stages.placed_sum;
  const ukRecv = stages.uk_good;
  const ukRefund = stages.uk_refund;
  const ukLost = stages.uk_lost;
  const inFlight = stages.in_flight > 0 ? stages.in_flight : n(line.in_flight_qty);
  const localWh = ppLineLocalWarehouseCaptionQty(line);
  const ukReady = stages.uk_ready;
  const delivered = n(line.delivered_qty);
  const localLost = n(line.local_lost_qty);
  const localDmg = n(line.local_damaged_qty);

  const effectiveTarget = placed > 0 ? placed : needed;
  const ukAccounted = ukRecv + ukRefund + ukLost;
  const bdPipeline = ppOrderLineBdPipelineAccounted(line, inFlight, localWh);

  const warnings: string[] = [];
  if (placed > 0 && ukAccounted > placed) {
    warnings.push(
      `UK warehouse + refund + lost (${ukAccounted}) exceeds ordered (${placed})`,
    );
  }
  if (ukRecv > 0 && bdPipeline.bdAccounted > ukRecv) {
    warnings.push(
      `Transit + local + delivered (${bdPipeline.bdAccounted}) exceeds UK warehouse (${ukRecv})`,
    );
  }
  if (ukRecv === 0 && bdPipeline.bdAccounted > 0) {
    warnings.push('Transit/local/delivered quantities entered before UK warehouse qty');
  }
  const parts: string[] = [];
  if (delivered > 0) parts.push(`${delivered} delivered`);
  if (bdPipeline.localUndelivered > 0) {
    parts.push(`${bdPipeline.localUndelivered} local WH`);
  }
  if (inFlight > 0) parts.push(`${inFlight} in flight`);
  if (ukReady > 0) parts.push(`${ukReady} UK warehouse`);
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

  const arBilledForDeliver = ppLineArBilledQtyForStatus(line);
  const deliverTarget =
    arBilledForDeliver > 0
      ? Math.max(arBilledForDeliver, effectiveTarget)
      : effectiveTarget;
  if (
    line.placement_status === 'delivered' ||
    line.status === 'done' ||
    (delivered > 0 && delivered >= deliverTarget)
  ) {
    return { statusKey: 'delivered', label: 'Delivered', tone: 'success', description, warnings };
  }
  if (delivered > 0) {
    return {
      statusKey: 'delivered',
      label: `Partially delivered (${delivered}/${deliverTarget || delivered})`,
      tone: 'success',
      description,
      warnings,
    };
  }

  const billed = billedQuantityStatus(line, needed, description, warnings);
  if (billed) return billed;

  const fromShipments = lineQuantityStatusFromShipments(line, description, warnings);
  if (fromShipments) return fromShipments;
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
  if (stages.uk_ready > 0) {
    const label =
      stages.uk_ready >= effectiveTarget
        ? 'UK warehouse'
        : `Partially UK warehouse (${stages.uk_ready}/${effectiveTarget})`;
    return { statusKey: 'cargo_warehouse', label, tone: 'success', description, warnings };
  }
  if (ukRecv > 0) {
    const label =
      ukAccounted >= effectiveTarget
        ? 'UK warehouse'
        : `Partially UK warehouse (${ukRecv}/${effectiveTarget})`;
    return { statusKey: 'cargo_warehouse', label, tone: 'warning', description, warnings };
  }
  if (stages.uk_pending > 0 && placed > 0) {
    const label =
      stages.uk_pending >= placed
        ? 'UK ordered'
        : `Partially UK ordered (${stages.uk_pending}/${placed})`;
    return { statusKey: 'order_placed', label, tone: 'info', description, warnings };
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
  const merged = lines.reduce(
    (acc, l) => {
      const s = computePpOrderLineStageQuantities(l);
      return {
        needed: acc.needed + s.needed_qty,
        cart: acc.cart + n(l.cart_qty),
        placed: acc.placed + s.placed_sum,
        ukRecv: acc.ukRecv + s.uk_good,
        ukRefund: acc.ukRefund + s.uk_refund,
        ukLost: acc.ukLost + s.uk_lost,
        inFlight: acc.inFlight + (s.in_flight > 0 ? s.in_flight : n(l.in_flight_qty)),
        localWh: acc.localWh + ppArLocalWarehouseCap(l),
        delivered: acc.delivered + n(l.delivered_qty),
        localLost: acc.localLost + s.local_lost,
        localDmg: acc.localDmg + s.local_damaged,
        purchase_batches: [...(acc.purchase_batches ?? []), ...(l.purchase_batches ?? [])],
      };
    },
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
      purchase_batches: [] as PpOrderLine['purchase_batches'],
    },
  );

  const synthetic: PpOrderLine = {
    ...lines[0]!,
    needed_qty: merged.needed,
    cart_qty: merged.cart,
    placed_qty: merged.placed,
    in_flight_qty: merged.inFlight,
    local_warehouse_qty: merged.localWh,
    delivered_qty: merged.delivered,
    local_lost_qty: merged.localLost,
    local_damaged_qty: merged.localDmg,
    purchase_batches: merged.purchase_batches,
    status: lines.every((l) => l.status === 'cancelled') ? 'cancelled' : 'processing',
    placement_status: lines.every((l) => l.placement_status === 'cancelled')
      ? 'cancelled'
      : 'processing',
  };
  const status = derivePpLineQuantityStatus(synthetic);
  const warnings = lines.flatMap((l) => derivePpLineQuantityStatus(l).warnings);
  return { ...status, warnings };
}
