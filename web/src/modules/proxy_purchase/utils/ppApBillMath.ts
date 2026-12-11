import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppOrderLineCheckoutWebPrice } from './ppOrderLineWebPrice';

/** AP bills: placed minus UK refund, minus already billed. */
export function ppApBillableQty(line: PpOrderLine): number {
  const refund = (line.purchase_batches ?? []).reduce(
    (s, b) => s + (b.uk_refund_qty ?? 0),
    0,
  );
  const cap = Math.max(0, (line.placed_qty ?? 0) - refund);
  const billed = line.ap_billed_qty ?? 0;
  return Math.max(0, cap - billed);
}

export function ppApLineTotal(line: PpOrderLine): number {
  const unitPrice = ppOrderLineCheckoutWebPrice(line) ?? 0;
  return Math.round(ppApBillableQty(line) * Number(unitPrice) * 100) / 100;
}