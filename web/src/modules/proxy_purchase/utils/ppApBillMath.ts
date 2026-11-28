import type { PpOrderLine } from '../types/ppPurchaseRequest';

/** AP bills: placed minus UK refund, minus already billed. */
export function ppApBillableQty(line: PpOrderLine): number {
  const cap = Math.max(
    0,
    (line.placed_qty ?? line.needed_qty ?? 0) - (line.uk_refund_qty ?? 0),
  );
  const billed = line.ap_billed_qty ?? 0;
  return Math.max(0, cap - billed);
}

export function ppApLineTotal(line: PpOrderLine): number {
  return Math.round(ppApBillableQty(line) * Number(line.unit_price ?? 0) * 100) / 100;
}