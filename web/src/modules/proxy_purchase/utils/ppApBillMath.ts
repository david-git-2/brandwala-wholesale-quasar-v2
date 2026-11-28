import type { PpOrderLine } from '../types/ppPurchaseRequest';

/** AP bills: remaining qty after prior AP bills on this line. */
export function ppApBillableQty(line: PpOrderLine): number {
  const cap = line.placed_qty ?? line.needed_qty ?? 0;
  const billed = line.ap_billed_qty ?? 0;
  return Math.max(0, cap - billed);
}

export function ppApLineTotal(line: PpOrderLine): number {
  return Math.round(ppApBillableQty(line) * Number(line.unit_price ?? 0) * 100) / 100;
}