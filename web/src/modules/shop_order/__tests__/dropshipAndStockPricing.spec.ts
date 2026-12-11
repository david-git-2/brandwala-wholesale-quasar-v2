import { describe, expect, it } from 'vitest';
import {
  roundNearest5or0,
  roundUpToNearest50or100,
} from '../utils/shopPricingRound';
import {
  hasShopDisplayQuantityOverride,
  isStaleZeroShopDisplayOverride,
  resolveShopDisplayQuantity,
  shopPaddedDisplayQuantity,
} from '../utils/shopDisplayQuantity';
import {
  buildReturnItemsFromRows,
  mapConditionQtysToItems,
  returnableQty,
  totalReturnableQty,
  type ReturnRowInput,
} from '../utils/dropshipReturnUtils';
import { expectedCourierRemittanceNet } from '../utils/expectedCourierRemittanceNet';
import { buildDropshipMgmtPaymentReceivedMoney } from '../utils/dropshipManagementPaymentReceived';
import type { ShopOrder } from '../types';

describe('ShopPricingRound (ShopPricingPage.vue)', () => {
  it('roundUpToNearest50or100 rounds positive values up to next 50 step and returns 0 for <= 0', () => {
    expect(roundUpToNearest50or100(0)).toBe(0);
    expect(roundUpToNearest50or100(-25)).toBe(0);
    expect(roundUpToNearest50or100(1)).toBe(50);
    expect(roundUpToNearest50or100(50)).toBe(50);
    expect(roundUpToNearest50or100(51)).toBe(100);
    expect(roundUpToNearest50or100(349.9)).toBe(350);
    expect(roundUpToNearest50or100(350.1)).toBe(400);
  });

  it('roundNearest5or0 rounds positive values to nearest 5 step and returns 0 for <= 0', () => {
    expect(roundNearest5or0(0)).toBe(0);
    expect(roundNearest5or0(-10)).toBe(0);
    expect(roundNearest5or0(102)).toBe(100);
    expect(roundNearest5or0(103)).toBe(105);
    expect(roundNearest5or0(107.5)).toBe(110);
  });
});

describe('ShopDisplayQuantity (ShopPricingPage.vue)', () => {
  it('pads quantities > 2 by add, preserves <= 2, and clamps <= 0 to 0', () => {
    expect(shopPaddedDisplayQuantity(0, 6)).toBe(0);
    expect(shopPaddedDisplayQuantity(-3, 6)).toBe(0);
    expect(shopPaddedDisplayQuantity(1, 6)).toBe(1);
    expect(shopPaddedDisplayQuantity(2, 6)).toBe(2);
    expect(shopPaddedDisplayQuantity(3.9, 6)).toBe(9);
  });

  // BUG-HUNT: shopPaddedDisplayQuantity uses `Number(add) || 6`, so explicitly passing add = 0 silently falls back to 6 instead of 0
  it('respects explicit add = 0 without falling back to default 6', () => {
    expect(shopPaddedDisplayQuantity(10, 0)).toBe(10);
  });

  it('ignores stale zero override when actual stock > 0 and respects original mode', () => {
    expect(isStaleZeroShopDisplayOverride(0, 5)).toBe(true);
    expect(isStaleZeroShopDisplayOverride(0, 0)).toBe(false);
    expect(hasShopDisplayQuantityOverride(0, 5)).toBe(false);
    expect(hasShopDisplayQuantityOverride(12, 5)).toBe(true);

    expect(resolveShopDisplayQuantity(5, 0, { displayAdd: 6 })).toBe(11);
    expect(resolveShopDisplayQuantity(5, 20, { displayAdd: 6 })).toBe(20);
    expect(resolveShopDisplayQuantity(5, 20, { quantityDisplayMode: 'original' })).toBe(5);
    expect(resolveShopDisplayQuantity(-2, 20, { quantityDisplayMode: 'original' })).toBe(0);
  });
});

describe('DropshipReturnUtils (DropshipReturnFinalizePage.vue)', () => {
  it('computes returnableQty using confirmed_quantity ?? quantity minus returned_quantity, clamped at 0', () => {
    expect(returnableQty({ quantity: 5, confirmed_quantity: 4, returned_quantity: 1 })).toBe(3);
    expect(returnableQty({ quantity: 5, confirmed_quantity: null, returned_quantity: 2 })).toBe(3);
    expect(returnableQty({ quantity: 2, confirmed_quantity: 2, returned_quantity: 5 })).toBe(0);
    expect(
      totalReturnableQty([
        { quantity: 5, confirmed_quantity: 4, returned_quantity: 1 },
        { quantity: 3, confirmed_quantity: null, returned_quantity: 0 },
      ]),
    ).toBe(6);
  });

  it('buildReturnItemsFromRows skips unselected/zero rows and enforces grade_tag_id and non-empty selection', () => {
    const emptyRows: ReturnRowInput[] = [
      { order_item_id: 1, selected: false, quantity: 2, grade_tag_id: 10, to_availability: 'held', note: '' },
      { order_item_id: 2, selected: true, quantity: 0, grade_tag_id: 10, to_availability: 'held', note: '' },
    ];
    expect(() => buildReturnItemsFromRows(emptyRows)).toThrow(
      'Select at least one line with return quantity greater than zero.',
    );

    const missingGrade: ReturnRowInput[] = [
      { order_item_id: 1, selected: true, quantity: 2, grade_tag_id: null, to_availability: 'held', note: '' },
    ];
    expect(() => buildReturnItemsFromRows(missingGrade)).toThrow('Each returned line needs a grade.');

    const valid = buildReturnItemsFromRows([
      ...emptyRows,
      { order_item_id: 3, selected: true, quantity: 2, grade_tag_id: 7, to_availability: 'unsellable', note: '' },
    ]);
    expect(valid).toEqual([
      { order_item_id: 3, returned_qty: 2, grade_tag_id: 7, to_availability: 'unsellable' },
    ]);
  });

  it('mapConditionQtysToItems distributes perfect/open_box/damaged across items and rejects mismatched totals', () => {
    const items = [
      { id: 10, confirmed_quantity: 2, returned_quantity: 0 },
      { id: 20, confirmed_quantity: 3, returned_quantity: 1 },
    ];
    expect(() => mapConditionQtysToItems(items, 0, 0, 0)).toThrow(
      'Return quantity must be greater than zero',
    );
    expect(() => mapConditionQtysToItems(items, 2, 1, 0)).toThrow(
      'Return quantities (3) must equal returnable total (4)',
    );
    expect(mapConditionQtysToItems(items, 1, 2, 1)).toEqual([
      { order_item_id: 10, returned_qty: 1, condition: 'perfect' },
      { order_item_id: 10, returned_qty: 1, condition: 'open_box' },
      { order_item_id: 20, returned_qty: 1, condition: 'open_box' },
      { order_item_id: 20, returned_qty: 1, condition: 'damaged' },
    ]);
  });
});

describe('Dropship Remittance & Payment Received (DropshipManagementPage.vue)', () => {
  it('calculates expectedCourierRemittanceNet clamped to >= 0', () => {
    expect(
      expectedCourierRemittanceNet({
        codCollectAmount: 1500,
        deliveryChargeAmount: 120,
        codChargeAmount: 15,
      }),
    ).toBe(1365);
    expect(
      expectedCourierRemittanceNet({
        codCollectAmount: 100,
        deliveryChargeAmount: 120,
        codChargeAmount: 15,
      }),
    ).toBe(0);
  });

  it('buildDropshipMgmtPaymentReceivedMoney computes courierPaysTenant and dropshipperProfit with overrides', () => {
    const order = {
      id: 42,
      order_no: 'DS-0042',
      collected_cod_amount: 1000,
      cod_collect_amount: 1000,
      delivery_charge_amount: 100,
      cod_charge_amount: 10,
      dropshipper_bill_amount: 700,
    } as ShopOrder;

    const money = buildDropshipMgmtPaymentReceivedMoney(order, {
      collectedCod: 1200,
      delivery: 120,
      codRate: 12,
    });
    expect(money.courierPaysTenant).toBe(1068);
    expect(money.customerArPaid).toBe(700);
    expect(money.dropshipperProfit).toBe(368);
    expect(money.remittanceRef).toBe('REMIT-42');
    expect(money.remittanceNote).toBe('Courier remittance order #DS-0042');
  });
});
