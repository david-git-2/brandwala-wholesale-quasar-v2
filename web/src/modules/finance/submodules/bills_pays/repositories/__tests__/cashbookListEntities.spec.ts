import { beforeEach, describe, expect, it, vi } from 'vitest';
import { supabase } from 'src/boot/supabase';
import { cashbookRepository } from '../cashbookRepository';

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: vi.fn(),
    from: vi.fn(),
  },
}));

describe('cashbookRepository.listEntities', () => {
  beforeEach(() => {
    vi.mocked(supabase.rpc).mockReset();
  });

  it('defaults to BDT when currencyCode is omitted', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({ data: [], error: null } as never);

    await cashbookRepository.listEntities({ tenantId: 1, entityType: 'customer' });

    expect(supabase.rpc).toHaveBeenCalledWith('list_cashbook_entities_for_staff', {
      p_tenant_id: 1,
      p_entity_type: 'customer',
      p_search: null,
      p_limit: 100,
      p_offset: 0,
      p_currency_code: 'BDT',
    });
  });

  it('passes null for all currencies on the cashbook list', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({ data: [], error: null } as never);

    await cashbookRepository.listEntities({
      tenantId: 1,
      entityType: 'vendor',
      currencyCode: null,
    });

    expect(supabase.rpc).toHaveBeenCalledWith(
      'list_cashbook_entities_for_staff',
      expect.objectContaining({ p_currency_code: null }),
    );
  });

  it('maps currency_code from each list row', async () => {
    vi.mocked(supabase.rpc).mockResolvedValue({
      data: [
        {
          entity_id: 9,
          entity_type: 'customer',
          name: 'Acme',
          code: null,
          caption: null,
          available_balance: 25,
          pending_balance: 0,
          locked_balance: 0,
          total_balance: 25,
          currency_code: 'USD',
          source_uuid: null,
        },
      ],
      error: null,
    } as never);

    const rows = await cashbookRepository.listEntities({
      tenantId: 1,
      entityType: 'customer',
      currencyCode: null,
    });

    expect(rows).toHaveLength(1);
    expect(rows[0]?.currency_code).toBe('USD');
    expect(rows[0]?.available_balance).toBe(25);
  });
});