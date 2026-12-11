import { describe, expect, it } from 'vitest';
import { ppOrderLineCheckoutWebPrice } from '../ppOrderLineWebPrice';

describe('ppOrderLineCheckoutWebPrice', () => {
  it('returns the first finite batch web_purchase_price', () => {
    expect(
      ppOrderLineCheckoutWebPrice({
        purchase_batches: [
          { web_purchase_price: null },
          { web_purchase_price: 18.5 },
          { web_purchase_price: 22 },
        ],
      }),
    ).toBe(18.5);
  });

  it('returns 0 when a batch explicitly has web_purchase_price = 0', () => {
    expect(
      ppOrderLineCheckoutWebPrice({
        purchase_batches: [{ web_purchase_price: 0 }],
      }),
    ).toBe(0);
  });

  it('returns null when purchase_batches is missing, empty, or all null/non-finite', () => {
    expect(ppOrderLineCheckoutWebPrice({})).toBeNull();
    expect(ppOrderLineCheckoutWebPrice({ purchase_batches: [] })).toBeNull();
    expect(
      ppOrderLineCheckoutWebPrice({
        purchase_batches: [{ web_purchase_price: null }, { web_purchase_price: Number.NaN }],
      }),
    ).toBeNull();
  });
});
