import { describe, expect, it } from 'vitest';
import { ppApBillableQty, ppApLineTotal } from '../ppApBillMath';
import { makeOrderLine, makePurchaseBatch } from './fixtures';

describe('ppApBillMath', () => {
  it('computes AP billable qty as placed minus UK refund minus already billed', () => {
    const line = makeOrderLine({
      placed_qty: 6,
      ap_billed_qty: 2,
      purchase_batches: [
        makePurchaseBatch({ id: 1, uk_refund_qty: 1 }),
        makePurchaseBatch({ id: 2, uk_refund_qty: 1 }),
      ],
    });
    expect(ppApBillableQty(line)).toBe(2);
  });

  it('clamps AP billable qty to zero when refunds + billed exceed placed', () => {
    const line = makeOrderLine({
      placed_qty: 2,
      ap_billed_qty: 2,
      purchase_batches: [makePurchaseBatch({ uk_refund_qty: 1 })],
    });
    expect(ppApBillableQty(line)).toBe(0);
  });

  it('computes AP line total using batch web_purchase_price and rounds to 2 decimals', () => {
    const line = makeOrderLine({
      placed_qty: 3,
      ap_billed_qty: 0,
      purchase_batches: [makePurchaseBatch({ web_purchase_price: 12.345 })],
    });
    expect(ppApLineTotal(line)).toBe(37.04);
  });
});
