import { beforeEach, describe, expect, it, vi } from 'vitest';
import { supabase } from 'src/boot/supabase';
import { cashbookRepository } from '../cashbookRepository';

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: vi.fn(),
    from: vi.fn(),
  },
}));

describe('cashbookRepository point pots', () => {
  beforeEach(() => {
    vi.mocked(supabase.rpc).mockReset();
    vi.mocked(supabase.from).mockReset();
  });

  it('syncCashbookPointPots uses staff RPC instead of inserting into cashbook_point_pots', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({
      data: { success: true },
      error: null,
    } as never);

    await cashbookRepository.syncCashbookPointPots(10, 42, ['bdt', 'USD']);

    expect(supabase.rpc).toHaveBeenCalledWith('sync_cashbook_point_pots_for_staff', {
      p_tenant_id: 10,
      p_point_id: 42,
      p_currency_codes: ['BDT', 'USD'],
    });
    expect(supabase.from).not.toHaveBeenCalled();
  });

  it('listCashbookPointPotsForPoints loads via list_cashbook_point_pots_for_staff', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({
      data: {
        pots: [
          {
            id: 1,
            cashbook_point_id: 42,
            tenant_id: 10,
            currency_code: 'BDT',
            amount: 0,
          },
        ],
      },
      error: null,
    } as never);

    const rows = await cashbookRepository.listCashbookPointPotsForPoints(10, [42]);

    expect(supabase.rpc).toHaveBeenCalledWith('list_cashbook_point_pots_for_staff', {
      p_tenant_id: 10,
      p_point_ids: [42],
    });
    expect(rows).toEqual([
      {
        id: 1,
        cashbook_point_id: 42,
        tenant_id: 10,
        currency_code: 'BDT',
        amount: 0,
      },
    ]);
    expect(supabase.from).not.toHaveBeenCalled();
  });
});