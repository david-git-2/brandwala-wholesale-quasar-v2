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

describe('shopCartRepository.updateShopCartCharges', () => {
  beforeEach(() => {
    rpcMock.mockReset();
    fromMock.mockReset();
    rpcMock.mockResolvedValue({
      data: { cart: { id: 42, shop_id: 10, items: [] } },
      error: null,
    });
  });

  it('uses update_shop_cart_charges RPC scoped by shop and expected cart id', async () => {
    const charges = { delivery_charge_amount: 50, cod_charge_amount: 10 };
    await shopCartRepository.updateShopCartCharges(10, 42, charges);

    expect(rpcMock).toHaveBeenCalledWith('update_shop_cart_charges', {
      p_shop_id: 10,
      p_charges: charges,
      p_expected_cart_id: 42,
    });
    expect(fromMock).not.toHaveBeenCalled();
  });
});