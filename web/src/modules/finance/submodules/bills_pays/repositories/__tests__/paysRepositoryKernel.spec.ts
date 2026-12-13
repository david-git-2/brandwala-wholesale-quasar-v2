import { beforeEach, describe, expect, it, vi } from 'vitest';
import { supabase } from 'src/boot/supabase';
import { paysRepository } from '../paysRepository';

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

describe('paysRepository kernel desk', () => {
  beforeEach(() => {
    vi.mocked(supabase.rpc).mockReset();
    vi.mocked(supabase.from).mockReset();
  });

  it('listPays uses list_kernel_pays_desk for workspace tenant', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({
      data: { success: true, total: 0, rows: [] },
      error: null,
    } as never);

    await paysRepository.listPays({ tenantId: 42, booksTenantId: 99, pageSize: 10 });

    expect(supabase.rpc).toHaveBeenCalledWith('list_kernel_pays_desk', {
      p_tenant_id: 42,
      p_side: undefined,
      p_search: undefined,
      p_limit: 10,
      p_offset: 0,
    });
    expect(supabase.from).not.toHaveBeenCalled();
  });

  it('getPayById loads kernel detail only', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({
      data: {
        success: true,
        id: 5,
        kind: 'payment',
        books_amount: 10,
        currency_code: 'BDT',
        allocations: [],
      },
      error: null,
    } as never);

    await paysRepository.getPayById(5, 42);

    expect(supabase.rpc).toHaveBeenCalledWith('get_profile_kernel_pay_detail_for_staff', {
      p_tenant_id: 42,
      p_pays_id: 5,
    });
    expect(supabase.from).not.toHaveBeenCalled();
  });
});