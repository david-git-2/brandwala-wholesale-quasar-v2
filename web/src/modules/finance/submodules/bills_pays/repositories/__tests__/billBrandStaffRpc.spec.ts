import { beforeEach, describe, expect, it, vi } from 'vitest';
import { supabase } from 'src/boot/supabase';
import { billsRepository } from '../billsRepository';

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: vi.fn(),
    from: vi.fn(),
  },
}));

describe('billsRepository invoice brand staff RPCs', () => {
  beforeEach(() => {
    vi.mocked(supabase.rpc).mockReset();
  });

  it('updateBillBrand calls save_invoice_brand_for_staff with workspace tenant', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({
      data: { success: true, brand: { id: 5, tenant_id: 1, name: 'A', address: '' } },
      error: null,
    } as never);

    await billsRepository.updateBillBrand({
      workspaceTenantId: 99,
      id: 5,
      patch: { name: 'A', address: 'Street' },
    });

    expect(supabase.rpc).toHaveBeenCalledWith('save_invoice_brand_for_staff', {
      p_tenant_id: 99,
      p_brand_id: 5,
      p_name: 'A',
      p_address: 'Street',
      p_branch: null,
      p_store: null,
      p_phone: null,
      p_whatsapp: null,
      p_email: null,
    });
  });

  it('deleteBillBrandTerm surfaces RPC errors', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({
      data: { success: false, error: 'term not found' },
      error: null,
    } as never);

    await expect(
      billsRepository.deleteBillBrandTerm({ workspaceTenantId: 1, id: 42 }),
    ).rejects.toThrow('term not found');
  });
});