import { describe, expect, it, vi, beforeEach } from 'vitest';

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: vi.fn(),
  },
}));

import { supabase } from 'src/boot/supabase';
import { shopOrderRepository } from '../repositories/shopOrderRepository';

describe('shop catalog customer pricing (price tier from RPC)', () => {
  beforeEach(() => {
    vi.mocked(supabase.rpc).mockReset();
  });

  it('forwards tier-adjusted sell_price from browse_shop_catalog_for_customer', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({
      data: {
        data: [
          {
            product_id: 1,
            listing_id: 10,
            sell_price: { amount: 120, currency_id: 1, code: 'BDT', symbol: '৳' },
          },
        ],
        meta: { has_more: false, limit: 20 },
      },
      error: null,
    });

    const result = await shopOrderRepository.browseShopCatalog(5, 'demo-shop');

    expect(supabase.rpc).toHaveBeenCalledWith('browse_shop_catalog_for_customer', expect.objectContaining({
      p_tenant_id: 5,
      p_shop_slug: 'demo-shop',
    }));
    expect(result.data[0]?.sell_price?.amount).toBe(120);
  });
});