import { describe, expect, it } from 'vitest';
import type { CustomerOrderListItem } from '../types';
import {
  CUSTOMER_ORDERS_PAGE_SIZE,
  fetchAllCustomerShopOrdersPages,
  getNextCustomerOrdersOffset,
} from '../utils/customerOrdersPagination';

const stubOrder = (id: number): CustomerOrderListItem =>
  ({
    id,
    order_no: `ORD-${id}`,
    shop_name: 'Shop',
    shop_id: 1,
    status: 'confirmed',
    created_at: new Date().toISOString(),
    item_count: 1,
    total_amount: 100,
    currency_symbol: '৳',
  }) as CustomerOrderListItem;

describe('customer orders pagination (useCustomerOrdersQuery)', () => {
  it('requests the next offset only when the last page is full', () => {
    const fullPage = Array.from({ length: CUSTOMER_ORDERS_PAGE_SIZE }, (_, i) => stubOrder(i + 1));
    const shortPage = [stubOrder(99)];

    expect(getNextCustomerOrdersOffset(fullPage, [fullPage])).toBe(CUSTOMER_ORDERS_PAGE_SIZE);
    expect(getNextCustomerOrdersOffset(shortPage, [fullPage, shortPage])).toBeUndefined();
  });

  it('fetchAllCustomerShopOrdersPages follows offsets until a short page', async () => {
    const offsets: number[] = [];
    const orders = await fetchAllCustomerShopOrdersPages(async (offset) => {
      offsets.push(offset);
      if (offset === 0) {
        return Array.from({ length: CUSTOMER_ORDERS_PAGE_SIZE }, (_, i) => stubOrder(i + 1));
      }
      if (offset === CUSTOMER_ORDERS_PAGE_SIZE) {
        return [stubOrder(500)];
      }
      throw new Error('unexpected offset');
    });

    expect(offsets).toEqual([0, CUSTOMER_ORDERS_PAGE_SIZE]);
    expect(orders).toHaveLength(CUSTOMER_ORDERS_PAGE_SIZE + 1);
  });
});