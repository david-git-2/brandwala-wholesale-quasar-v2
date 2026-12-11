import { describe, expect, it } from 'vitest';
import { sumBundleBoxWeightKg } from '../../utils/bundleWeight';

describe('ProxyPurchaseArBillsPage cargo weight prefill', () => {
  it('sums weight_kg across all boxes in the bundle', () => {
    expect(
      sumBundleBoxWeightKg([
        { weight_kg: 10 },
        { weight_kg: 12.345 },
        { weight_kg: 0.655 },
      ]),
    ).toBe(23);
  });

  it('rounds to 3 decimal places and ignores null/undefined weights', () => {
    expect(
      sumBundleBoxWeightKg([
        { weight_kg: 1.1114 },
        { weight_kg: null },
        { weight_kg: undefined },
        { weight_kg: 2.2222 },
      ]),
    ).toBe(3.334);
  });

  it('returns 0 when there are no boxes or total weight is 0', () => {
    expect(sumBundleBoxWeightKg([])).toBe(0);
    expect(sumBundleBoxWeightKg([{ weight_kg: 0 }, { weight_kg: null }])).toBe(0);
  });
});
