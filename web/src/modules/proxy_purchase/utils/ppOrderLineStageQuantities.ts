import type { PpOrderLine } from '../types/ppPurchaseRequest';

const n = (v: number | null | undefined): number => {
  const num = Number(v ?? 0);
  return Number.isFinite(num) && num > 0 ? num : 0;
};

/** Mirrors `get_pp_order_line_stage_breakdown` using line list payload (batches + allocations). */
export type PpOrderLineStageQuantities = {
  needed_qty: number;
  placed_sum: number;
  uk_good: number;
  uk_pending: number;
  uk_ready: number;
  open_complaint: number;
  in_flight: number;
  unplaced_open: number;
  cancelled: number;
  uk_refund: number;
  uk_lost: number;
  cargo_lost: number;
  local_damaged: number;
  local_lost: number;
};

export function computePpOrderLineStageQuantities(line: PpOrderLine): PpOrderLineStageQuantities {
  const batches = line.purchase_batches ?? [];
  const needed = n(line.needed_qty);
  const cancelled = n(line.cancelled_qty);

  let placed_sum = batches.reduce((sum, b) => sum + n(b.placed_qty), 0);
  if (placed_sum === 0) placed_sum = n(line.placed_qty);

  const uk_good = batches.reduce((sum, b) => sum + n(b.uk_good_received), 0);

  const uk_refund = batches.reduce((sum, b) => sum + n(b.uk_refund_qty), 0);
  const uk_lost = batches.reduce((sum, b) => sum + n(b.uk_lost_qty), 0);

  const open_complaint = n(line.open_complaint_qty);

  const allocs = line.shipment_allocations ?? [];
  const cargo_shipped = allocs.reduce(
    (sum, a) => sum + Math.max(0, n(a.qty) - n(a.returned_to_uk_qty)),
    0,
  );
  const cargo_lost = allocs.reduce(
    (sum, a) => sum + n(a.cargo_handoff_lost_qty) + n(a.flight_lost_qty),
    0,
  );
  const local_received = allocs.reduce((sum, a) => sum + n(a.local_received_qty), 0);
  const local_damaged = allocs.reduce((sum, a) => sum + n(a.local_damaged_qty), 0);
  const local_lost = allocs.reduce((sum, a) => sum + n(a.local_lost_qty), 0);

  const in_flight = Math.max(
    0,
    cargo_shipped - cargo_lost - local_received - local_damaged - local_lost,
  );
  const uk_ready = Math.max(0, uk_good - cargo_shipped);
  const uk_pending = Math.max(0, placed_sum - uk_good - open_complaint - uk_refund - uk_lost);
  const unplaced_open = Math.max(0, needed - placed_sum - cancelled);

  return {
    needed_qty: needed,
    placed_sum,
    uk_good,
    uk_pending,
    uk_ready,
    open_complaint,
    in_flight,
    unplaced_open,
    cancelled,
    uk_refund,
    uk_lost,
    cargo_lost,
    local_damaged,
    local_lost,
  };
}

/** BD funnel after UK: transit, undelivered local stock, and terminal outcomes do not double-count. */
export function ppOrderLineBdPipelineAccounted(
  line: PpOrderLine,
  inFlight: number,
  localWhGross: number,
): {
  delivered: number;
  localTerminal: number;
  localUndelivered: number;
  bdAccounted: number;
} {
  const delivered = n(line.delivered_qty);
  const localTerminal = delivered + n(line.local_lost_qty) + n(line.local_damaged_qty);
  const localUndelivered = Math.max(0, localWhGross - localTerminal);
  const bdAccounted = Math.max(0, inFlight) + localUndelivered + localTerminal;
  return { delivered, localTerminal, localUndelivered, bdAccounted };
}

export function ppOrderLineStageQuantitiesToBreakdown(
  q: PpOrderLineStageQuantities,
): Record<string, number> {
  return {
    needed_qty: q.needed_qty,
    unplaced_open: q.unplaced_open,
    uk_pending: q.uk_pending,
    open_complaint: q.open_complaint,
    uk_ready: q.uk_ready,
    in_flight: q.in_flight,
    bd_warehouse: 0,
    packed: 0,
    delivered: 0,
    cancelled: q.cancelled,
    uk_refund: q.uk_refund,
    uk_lost: q.uk_lost,
    cargo_lost: q.cargo_lost,
    local_damaged: q.local_damaged,
    local_lost: q.local_lost,
  };
}