import { describe, expect, it } from 'vitest';
import {
  ppArDescriptionStoreFeesFromLines,
  ppParseDeliveryChargeFromDescription,
} from '../ppArStoreExtrasFallback';
import type { PpOrderLine } from '../../types/ppPurchaseRequest';

describe('ppArStoreExtrasFallback', () => {
  it('parses delivery charge from description', () => {
    expect(ppParseDeliveryChargeFromDescription('BLACK MIX Medium delivery charge 3.99')).toBe(
      3.99,
    );
    expect(ppParseDeliveryChargeFromDescription('no fee here')).toBe(0);
  });

  it('sums description shipping once per order', () => {
    const line = {
      id: 5,
      origin_order_number: '301-0068097-7192732',
      description: 'delivery charge 3.99',
    } as PpOrderLine;
    expect(ppArDescriptionStoreFeesFromLines([line, { ...line, id: 6 }])).toEqual({
      shippingFee: 3.99,
      taxFee: 0,
      otherFee: 0,
    });
  });
});