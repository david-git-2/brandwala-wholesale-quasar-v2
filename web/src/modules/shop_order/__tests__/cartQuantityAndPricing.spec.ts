import { describe, expect, it } from 'vitest';
import {
  adjustQtyByMoq,
  resolveShopCartItemMoq,
  VENDOR_CATALOG_DEFAULT_MOQ,
} from '../utils/cartQuantityUtils';
import {
  getCartDisplayUnitAmount,
  getCartLineBuyerSubtotalAmount,
  getCartLineSubtotalAmount,
  sumCartBuyerSubtotal,
  sumCartSubtotal,
} from '../utils/cartPriceUtils';
import {
  effectiveResellUnitPrice,
  hasPendingResellDiscount,
} from '../utils/dropshipReviewPricingUtils';
import type { ShopCartItem } from '../repositories/shopCartRepository';

const makeCartItem = (overrides: Partial<ShopCartItem> = {}): ShopCartItem =>
  ({
    id: 1,
    product_id: 10,
    name: 'Test Item',
    quantity: 1,
    unit_price: { amount: 200, currency_id: 1, code: 'BDT', symbol: '৳' },
    sell_price: { amount: 350, currency_id: 1, code: 'BDT', symbol: '৳' },
    resell_minimum_price: { amount: 500, currency_id: 1, code: 'BDT', symbol: '৳' },
    ...overrides,
  }) as ShopCartItem;

describe('Cart Quantity Clamping & MOQ (TC-QTY-01..03, TC-QTY-05)', () => {
  it('TC-QTY-01: clamps lower bound to default MOQ (6) in vendor_catalog when product MOQ <= 6', () => {
    const moq = resolveShopCartItemMoq({ minimum_order_quantity: 4 }, 'vendor_catalog');
    expect(moq).toBe(VENDOR_CATALOG_DEFAULT_MOQ);
    expect(adjustQtyByMoq(6, -1, moq)).toBe(6);
    expect(adjustQtyByMoq(6, -6, moq)).toBe(6);
  });

  it('TC-QTY-02: resolves product-specific MOQ > 6 and floors fractional MOQ', () => {
    expect(resolveShopCartItemMoq({ minimum_order_quantity: 12 }, 'vendor_catalog')).toBe(12);
    expect(resolveShopCartItemMoq({ minimum_order_quantity: 12.8 }, 'vendor_catalog')).toBe(12);
    expect(adjustQtyByMoq(12, -1, 12)).toBe(12);
  });

  it('TC-QTY-03: resolves MOQ step 1 for fixed_price and dropship regardless of product MOQ', () => {
    expect(resolveShopCartItemMoq({ minimum_order_quantity: 10 }, 'fixed_price')).toBe(1);
    expect(resolveShopCartItemMoq({ minimum_order_quantity: 10 }, 'dropship')).toBe(1);
    expect(adjustQtyByMoq(2, -1, 1)).toBe(1);
  });

  it('TC-QTY-05: adjustQtyByMoq does not clamp upper bound locally (defers stock validation to save)', () => {
    // Available stock is 3, current qty is 3; incrementing twice yields 5 locally
    const afterFirst = adjustQtyByMoq(3, 1, 1);
    const afterSecond = adjustQtyByMoq(afterFirst, 1, 1);
    expect(afterSecond).toBe(5);
  });
});

describe('Cart Pricing & Resell Discount Utilities (TC-PRC-04, TC-PRC-05)', () => {
  it('TC-PRC-04: vendor_catalog displays unit_price (buy price) while fixed_price/dropship display sell_price', () => {
    const item = makeCartItem({ quantity: 2 });
    expect(getCartDisplayUnitAmount('vendor_catalog', item)).toBe(200);
    expect(getCartLineSubtotalAmount('vendor_catalog', item, 2)).toBe(400);
    expect(getCartLineBuyerSubtotalAmount('vendor_catalog', item, 2)).toBe(400);

    expect(getCartDisplayUnitAmount('fixed_price', item)).toBe(350);
    expect(getCartLineSubtotalAmount('fixed_price', item, 2)).toBe(700);
    expect(getCartLineBuyerSubtotalAmount('fixed_price', item, 2)).toBe(700);

    expect(getCartDisplayUnitAmount('dropship', item)).toBe(350);
    expect(sumCartSubtotal('dropship', [item])).toBe(700);
    expect(sumCartBuyerSubtotal('dropship', [item])).toBe(400);
  });

  it('TC-PRC-05: treats requested_resell_discount_price = 0 as pending discount, and ignores null/negative', () => {
    expect(hasPendingResellDiscount(0)).toBe(true);
    expect(effectiveResellUnitPrice(800, 0)).toBe(0);

    expect(hasPendingResellDiscount(null)).toBe(false);
    expect(effectiveResellUnitPrice(800, null)).toBe(800);

    expect(hasPendingResellDiscount(-10)).toBe(false);
    expect(effectiveResellUnitPrice(800, -10)).toBe(800);
  });
});
