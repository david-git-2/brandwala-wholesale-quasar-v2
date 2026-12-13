import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: vi.fn(),
    from: vi.fn(),
  },
}));

import type { CustomerAccount } from '../types/customer';
import { useCustomerAccountsStore } from '../stores/customerAccountsStore';

const sampleAccount = (groupId: number, name: string): CustomerAccount => ({
  id: groupId,
  customer_group_id: groupId,
  profile_id: groupId + 1000,
  group_name: name,
  admin_name: name,
  email: null,
  phone: '+880 1700000000',
  address: null,
  accent_color: '#B45F34',
  is_active: true,
  member_count: 0,
  wallet_available_balance: 0,
  created_at: '2026-01-01T00:00:00.000Z',
});

describe('customerAccountsStore cache', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
  });

  it('prepends a new account when tenant list is already loaded', () => {
    const store = useCustomerAccountsStore();
    store.loadedTenantIds[10] = true;
    store.byTenantId[10] = [sampleAccount(1, 'Existing')];

    store.upsertAccount(10, sampleAccount(2, 'New Co'));

    expect(store.byTenantId[10]).toHaveLength(2);
    expect(store.byTenantId[10][0].group_name).toBe('New Co');
    expect(store.byTenantId[10][1].group_name).toBe('Existing');
  });

  it('does not mutate cache when tenant was never loaded', () => {
    const store = useCustomerAccountsStore();
    store.upsertAccount(10, sampleAccount(2, 'New Co'));
    expect(store.byTenantId[10]).toBeUndefined();
  });

  it('removes deleted group from cached tenant list', () => {
    const store = useCustomerAccountsStore();
    store.loadedTenantIds[10] = true;
    store.byTenantId[10] = [sampleAccount(1, 'Keep'), sampleAccount(2, 'Drop')];

    store.removeAccount(10, 2);

    expect(store.byTenantId[10]).toHaveLength(1);
    expect(store.byTenantId[10][0].customer_group_id).toBe(1);
  });

  it('invalidateTenant clears loaded flag and rows', () => {
    const store = useCustomerAccountsStore();
    store.loadedTenantIds[10] = true;
    store.byTenantId[10] = [sampleAccount(1, 'Existing')];

    store.invalidateTenant(10);

    expect(store.loadedTenantIds[10]).toBeUndefined();
    expect(store.byTenantId[10]).toBeUndefined();
  });
});