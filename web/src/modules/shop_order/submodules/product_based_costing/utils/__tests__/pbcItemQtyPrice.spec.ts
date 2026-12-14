import { describe, expect, it } from 'vitest';
import { assertPbcItemQtyAndPrice, pbcItemQtyPriceError } from '../pbcItemQtyPrice';

describe('pbc item quantity and price', () => {
  it('blocks quantity 0 or less', () => {
    expect(pbcItemQtyPriceError({ quantity: 0 })).toBe('Quantity must be at least 1.');
    expect(pbcItemQtyPriceError({ quantity: -2 })).toBe('Quantity must be at least 1.');
  });

  it('blocks a negative price', () => {
    expect(pbcItemQtyPriceError({ price_gbp: -0.01 })).toBe('Price cannot be negative.');
  });

  it('allows a positive quantity and a zero price', () => {
    expect(pbcItemQtyPriceError({ quantity: 1, price_gbp: 0 })).toBeNull();
    expect(() => assertPbcItemQtyAndPrice({ quantity: 2, price_gbp: 10 })).not.toThrow();
  });
});
