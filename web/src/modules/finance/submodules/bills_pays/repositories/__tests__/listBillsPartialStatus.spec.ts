import { beforeEach, describe, expect, it, vi } from 'vitest';
import { supabase } from 'src/boot/supabase';
import { billsRepository } from '../billsRepository';

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

describe('billsRepository.listBills open allocations', () => {
  beforeEach(() => {
    vi.mocked(supabase.rpc).mockReset();
    vi.mocked(supabase.rpc).mockResolvedValue({ data: { rows: [] }, error: null } as never);
  });

  it('queries kernel partial status for issued open bills', async () => {
    await billsRepository.listBills({
      tenantId: 1,
      profileId: 9,
      invoiceStatus: 'issued',
      quickFilter: 'unpaid',
      arSide: 'they_owe',
    });

    expect(supabase.rpc).toHaveBeenCalledWith(
      'rpc_query_bills',
      expect.objectContaining({
        p_statuses: ['issued', 'partial'],
        p_has_due: true,
      }),
    );
  });
});