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

import { shopPermissionsRepository } from '../shopPermissionsRepository';

describe('shopPermissionsRepository.listCustomerGroupsByBooksTenantId', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('uses list_customer_accounts RPC instead of querying customer_groups', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [
        {
          customer_group_id: 2,
          group_name: 'Beta Traders',
          is_active: true,
          accent_color: '#112233',
        },
        {
          customer_group_id: 1,
          group_name: 'Acme Wholesale',
          is_active: false,
          accent_color: null,
        },
      ],
      error: null,
    });

    const groups = await shopPermissionsRepository.listCustomerGroupsByBooksTenantId(42);

    expect(fromMock).not.toHaveBeenCalled();
    expect(rpcMock).toHaveBeenCalledWith('list_customer_accounts', {
      p_tenant_id: 42,
      p_search: null,
    });
    expect(groups).toEqual([
      { id: 1, name: 'Acme Wholesale', is_active: false, accent_color: null },
      { id: 2, name: 'Beta Traders', is_active: true, accent_color: '#112233' },
    ]);
  });
});