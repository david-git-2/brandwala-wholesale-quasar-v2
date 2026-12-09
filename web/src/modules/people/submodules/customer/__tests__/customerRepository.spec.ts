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

import { customerRepository } from '../repositories/customerRepository';

describe('customerRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('returns false without querying when groupName is empty or whitespace', async () => {
    const taken = await customerRepository.isGroupNameTaken(10, '   ');
    expect(taken).toBe(false);
    expect(rpcMock).not.toHaveBeenCalled();
  });

  it('detects duplicate group name case-insensitively and excludes self id', async () => {
    rpcMock.mockResolvedValue({
      data: [
        { customer_group_id: 1, group_name: 'Acme Wholesale' },
        { customer_group_id: 2, group_name: 'Beta Traders' },
      ],
      error: null,
    });

    await expect(customerRepository.isGroupNameTaken(10, '  acme wholesale ')).resolves.toBe(true);
    await expect(customerRepository.isGroupNameTaken(10, 'acme wholesale', 1)).resolves.toBe(false);
  });

  it('findCreateConflict trims inputs and maps null conflict fields', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { phone_group_name: 'Existing Co', name_group_name: null },
      error: null,
    });

    const result = await customerRepository.findCreateConflict(10, {
      phone: ' 01711223344 ',
      phone_country_code: ' +880 ',
      group_name: ' New Co ',
    });

    expect(rpcMock).toHaveBeenCalledWith('find_customer_create_conflict', {
      p_tenant_id: 10,
      p_phone: '01711223344',
      p_phone_country_code: '+880',
      p_group_name: 'New Co',
    });
    expect(result).toEqual({
      phone_group_name: 'Existing Co',
      name_group_name: null,
    });
  });

  it('createCustomer trims fields and throws when RPC returns null data', async () => {
    rpcMock.mockResolvedValueOnce({ data: null, error: null });

    await expect(
      customerRepository.createCustomer({
        tenant_id: 10,
        group_name: '  Acme  ',
        phone: ' 01711223344 ',
        phone_country_code: ' +880 ',
      }),
    ).rejects.toThrow('Customer account was not created.');
  });

  it('findAdminEmailConflict returns null for blank email without calling RPC', async () => {
    const conflict = await customerRepository.findAdminEmailConflict(10, '   ');
    expect(conflict).toBeNull();
    expect(rpcMock).not.toHaveBeenCalled();
  });
});
