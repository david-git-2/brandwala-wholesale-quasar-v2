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

  it('detects duplicate group name via find_customer_create_conflict and excludes self id', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { name_group_name: 'Acme Wholesale' },
      error: null,
    });
    rpcMock.mockResolvedValueOnce({
      data: { name_group_name: null },
      error: null,
    });

    await expect(customerRepository.isGroupNameTaken(10, '  acme wholesale ')).resolves.toBe(true);
    expect(rpcMock).toHaveBeenNthCalledWith(1, 'find_customer_create_conflict', {
      p_tenant_id: 10,
      p_phone: null,
      p_phone_country_code: null,
      p_group_name: 'acme wholesale',
      p_exclude_customer_group_id: null,
    });

    await expect(customerRepository.isGroupNameTaken(10, 'acme wholesale', 1)).resolves.toBe(false);
    expect(rpcMock).toHaveBeenNthCalledWith(2, 'find_customer_create_conflict', {
      p_tenant_id: 10,
      p_phone: null,
      p_phone_country_code: null,
      p_group_name: 'acme wholesale',
      p_exclude_customer_group_id: 1,
    });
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

  it('updateCustomer uses scoped staff RPC instead of table patches', async () => {
    rpcMock.mockResolvedValueOnce({ data: null, error: null });

    await customerRepository.updateCustomer({
      id: 1,
      tenant_id: 10,
      customer_group_id: 99,
      profile_id: 42,
      group_name: ' Acme ',
      admin_name: ' Billing ',
      phone: ' 01711223344 ',
      phone_country_code: ' +880 ',
      address: ' Addr ',
      accent_color: ' #abc ',
      is_active: false,
      email: ' a@b.com ',
    });

    expect(fromMock).not.toHaveBeenCalled();
    expect(rpcMock).toHaveBeenCalledWith('update_customer_account_for_staff', {
      p_tenant_id: 10,
      p_customer_group_id: 99,
      p_group_name: 'Acme',
      p_phone: '01711223344',
      p_phone_country_code: '+880',
      p_address: 'Addr',
      p_accent_color: '#abc',
      p_is_active: false,
      p_profile_id: 42,
      p_admin_name: 'Billing',
      p_email: 'a@b.com',
    });
  });
});
