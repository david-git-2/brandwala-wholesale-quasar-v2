import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, fromMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  fromMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    from: fromMock,
  },
}));

import { shopCartRepository } from '../repositories/shopCartRepository';

describe('shopCartRepository.addToCart', () => {
  beforeEach(() => {
    rpcMock.mockReset();
    fromMock.mockReset();
    rpcMock.mockResolvedValue({
      data: { cart: { id: 1, shop_id: 10, items: [] } },
      error: null,
    });
  });

  it('passes stock id and allocation id separately without coalescing', async () => {
    await shopCartRepository.addToCart(10, 20, 300, 2, null, null, 400, 50, 'standard');

    expect(rpcMock).toHaveBeenCalledWith('add_to_shop_cart', {
      p_shop_id: 10,
      p_product_id: 20,
      p_global_stock_allocation_id: 300,
      p_quantity: 2,
      p_customer_sell_price_amount: null,
      p_customer_sell_price_currency_id: null,
      p_global_stock_id: 400,
      p_listing_id: 50,
      p_grade_slug: 'standard',
    });
  });
});