import type { PpOrderLine } from '../types/ppPurchaseRequest';

/** AP bills: ordered/placed quantity (defaults placed, else needed). */
export function ppApBillableQty(line: PpOrderLine): number {
  return line.placed_qty ?? line.needed_qty ?? 0;
}

export function ppApLineTotal(line: PpOrderLine): number {
  return Math.round(ppApBillableQty(line) * Number(line.unit_price ?? 0) * 100) / 100;
}