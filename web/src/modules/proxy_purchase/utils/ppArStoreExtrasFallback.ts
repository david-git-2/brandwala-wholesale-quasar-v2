import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { normalizePpOrderNumber } from './ppArBillSelection';

export type PpArStoreFeeFallback = {
  shippingFee: number;
  taxFee: number;
  otherFee: number;
};

const n = (v: number | null | undefined): number => {
  const num = Number(v ?? 0);
  return Number.isFinite(num) && num > 0 ? num : 0;
};

const DELIVERY_CHARGE_RE = /delivery\s+charge\s+(\d+(?:\.\d+)?)/i;

/** Parse store delivery from staff line description, e.g. "… delivery charge 3.99". */
export function ppParseDeliveryChargeFromDescription(description: string | null | undefined): number {
  if (!description?.trim()) return 0;
  const m = description.match(DELIVERY_CHARGE_RE);
  if (!m?.[1]) return 0;
  const val = Number(m[1]);
  return Number.isFinite(val) && val > 0 ? val : 0;
}

/** Sum batch store fees once per store order number on selected lines. */
export function ppArBatchStoreFeesFromLines(lines: readonly PpOrderLine[]): PpArStoreFeeFallback {
  const orderKeys = new Set<string>();
  for (const line of lines) {
    orderKeys.add(normalizePpOrderNumber(line.origin_order_number));
  }
  let shippingFee = 0;
  let taxFee = 0;
  let otherFee = 0;
  for (const orderKey of orderKeys) {
    let ship = 0;
    let tax = 0;
    let other = 0;
    for (const line of lines) {
      if (normalizePpOrderNumber(line.origin_order_number) !== orderKey) continue;
      for (const batch of line.purchase_batches ?? []) {
        if (normalizePpOrderNumber(batch.origin_order_number) !== orderKey) continue;
        ship = Math.max(ship, n(batch.store_delivery_charge));
        tax = Math.max(tax, n(batch.store_tax_amount));
        other = Math.max(other, n(batch.store_other_fee));
      }
    }
    shippingFee += ship;
    taxFee += tax;
    otherFee += other;
  }
  return { shippingFee, taxFee, otherFee };
}

export function ppArDescriptionStoreFeesFromLines(lines: readonly PpOrderLine[]): PpArStoreFeeFallback {
  const orderKeys = new Set<string>();
  for (const line of lines) {
    orderKeys.add(normalizePpOrderNumber(line.origin_order_number));
  }
  let shippingFee = 0;
  for (const orderKey of orderKeys) {
    let ship = 0;
    for (const line of lines) {
      if (normalizePpOrderNumber(line.origin_order_number) !== orderKey) continue;
      ship = Math.max(ship, ppParseDeliveryChargeFromDescription(line.description));
    }
    shippingFee += ship;
  }
  return { shippingFee, taxFee: 0, otherFee: 0 };
}