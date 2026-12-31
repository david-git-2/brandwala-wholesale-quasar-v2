import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { defineComponent, nextTick } from 'vue';

const {
  fromMock,
  rpcMock,
  handleApiFailureMock,
  showSuccessNotificationMock,
  authState,
} = vi.hoisted(() => ({
  fromMock: vi.fn(),
  rpcMock: vi.fn(),
  handleApiFailureMock: vi.fn(),
  showSuccessNotificationMock: vi.fn(),
  authState: {
    membershipId: 42 as number | null,
    tenantId: 10 as number | null,
    user: { email: 'admin@example.com' } as { email?: string } | null,
  },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    from: fromMock,
    rpc: rpcMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  handleApiFailure: handleApiFailureMock,
  showSuccessNotification: showSuccessNotificationMock,
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

import { membershipRepository } from '../repositories/membershipRepository';
import { membershipService } from '../services/membershipService';
import { useMembershipStore } from '../stores/membershipStore';
import { useMembershipPreferenceStore } from '../stores/membershipPreferenceStore';
import { useMembershipPreference } from '../composables/useMembershipPreference';
import { useMembershipColumnPreference } from '../composables/useMembershipColumnPreference';

function createChain(result: { data?: unknown; error?: unknown }) {
  const chain: Record<string, any> = {};
  const resolve = () => Promise.resolve(result);
  for (const method of ['select', 'eq', 'order', 'insert', 'update', 'delete']) {
    chain[method] = vi.fn(() => chain);
  }
  chain.then = (onFulfilled: any, onRejected: any) => resolve().then(onFulfilled, onRejected);
  return chain;
}

describe('membershipRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('lists memberships and returns empty array when data is null', async () => {
    fromMock.mockReturnValue(createChain({ data: null, error: null }));
    expect(await membershipRepository.listMemberships()).toEqual([]);
    expect(fromMock).toHaveBeenCalledWith('memberships');
  });

  it('throws on listSuperadmins error', async () => {
    fromMock.mockReturnValue(createChain({ data: null, error: new Error('db down') }));
    await expect(membershipRepository.listSuperadmins()).rejects.toThrow('db down');
  });

  it('trims name on createMembership and throws if empty array returned', async () => {
    const insertChain = createChain({
      data: [{ id: 1, email: 'a@b.com', name: 'Alice', role: 'staff', is_active: true, tenant_id: 10 }],
      error: null,
    });
    fromMock.mockReturnValue(insertChain);

    const created = await membershipRepository.createMembership({
      tenant_id: 10,
      email: 'a@b.com',
      name: '  Alice  ',
      role: 'staff',
      is_active: true,
    });
    expect(created.id).toBe(1);
    expect(insertChain.insert).toHaveBeenCalledWith([
      expect.objectContaining({ name: 'Alice', tenant_id: 10, email: 'a@b.com' }),
    ]);

    fromMock.mockReturnValue(createChain({ data: [], error: null }));
    await expect(
      membershipRepository.createMembership({
        tenant_id: 10,
        email: 'a@b.com',
        role: 'staff',
        is_active: true,
      }),
    ).rejects.toThrow('Membership was not created.');
  });

  it('updates only defined fields in updateMembership', async () => {
    const updateChain = createChain({
      data: [{ id: 5, email: 'new@b.com', role: 'manager', is_active: false, tenant_id: 10 }],
      error: null,
    });
    fromMock.mockReturnValue(updateChain);

    const updated = await membershipRepository.updateMembership({
      id: 5,
      name: '   ',
      is_active: false,
    });
    expect(updated.id).toBe(5);
    expect(updateChain.update).toHaveBeenCalledWith({ name: null, is_active: false });
  });

  it('calls update_membership_preference_for_self RPC', async () => {
    rpcMock.mockResolvedValue({ data: [{ id: 42, preference: { ui: {} } }], error: null });
    const res = await membershipRepository.updateMembershipPreference({
      membershipId: 42,
      preference: { ui: {} },
    });
    expect(rpcMock).toHaveBeenCalledWith('update_membership_preference_for_self', {
      p_membership_id: 42,
      p_preference: { ui: {} },
    });
    expect(res.id).toBe(42);
  });
});

describe('membershipService & useMembershipStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('extracts nested error messages in membershipService', async () => {
    fromMock.mockReturnValue(
      createChain({ data: null, error: { error: { message: 'nested failure' } } }),
    );
    const res = await membershipService.listMemberships();
    expect(res).toEqual({ success: false, error: 'nested failure' });
  });

  it('store CRUD updates items and emits notifications', async () => {
    const store = useMembershipStore();

    fromMock.mockReturnValueOnce(
      createChain({
        data: [{ id: 1, email: 'one@example.com', role: 'admin', is_active: true, tenant_id: 10 }],
        error: null,
      }),
    );
    await store.fetchMembershipsByTenantId(10);
    expect(store.items).toHaveLength(1);
    expect(store.loading).toBe(false);

    fromMock.mockReturnValueOnce(
      createChain({
        data: [{ id: 2, email: 'two@example.com', role: 'staff', is_active: true, tenant_id: 10 }],
        error: null,
      }),
    );
    await store.createMembership({
      tenant_id: 10,
      email: 'two@example.com',
      role: 'staff',
      is_active: true,
    });
    expect(store.items.map((m) => m.id)).toEqual([1, 2]);
    expect(showSuccessNotificationMock).toHaveBeenCalledWith('Member created successfully.');

    fromMock.mockReturnValueOnce(
      createChain({
        data: [{ id: 2, email: 'two@example.com', role: 'manager', is_active: true, tenant_id: 10 }],
        error: null,
      }),
    );
    await store.updateMembership({ id: 2, role: 'manager' });
    expect(store.items.find((m) => m.id === 2)?.role).toBe('manager');

    fromMock.mockReturnValueOnce(createChain({ data: null, error: null }));
    await store.deleteMembership({ id: 1 });
    expect(store.items.map((m) => m.id)).toEqual([2]);
  });

  it('store records error and calls handleApiFailure on failure', async () => {
    const store = useMembershipStore();
    fromMock.mockReturnValue(createChain({ data: null, error: new Error('forbidden') }));

    const result = await store.fetchSuperadmins();
    expect(result.success).toBe(false);
    expect(store.error).toBe('forbidden');
    expect(handleApiFailureMock).toHaveBeenCalled();

    store.clearError();
    expect(store.error).toBeNull();
  });
});

describe('useMembershipPreferenceStore & composables', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    authState.membershipId = 42;
    authState.tenantId = 10;
    authState.user = { email: 'admin@example.com' };
  });

  it('loads bootstrap preference once and patches/saves cleanly', async () => {
    const prefStore = useMembershipPreferenceStore();
    rpcMock.mockResolvedValueOnce({
      data: [{ member_id: 42, member_preference: { ui: { testKey: ['a'] } } }],
      error: null,
    });

    const loaded = await prefStore.ensureLoaded(42, 'admin@example.com', 10);
    expect(loaded.success).toBe(true);
    expect(prefStore.loadedMembershipId).toBe(42);

    // Second call short-circuits without hitting RPC again
    const loadedAgain = await prefStore.ensureLoaded(42, 'admin@example.com', 10);
    expect(loadedAgain.success).toBe(true);
    expect(rpcMock).toHaveBeenCalledTimes(1);

    prefStore.patchPreferencePath(42, ['ui', 'testKey'], ['a', 'b']);
    rpcMock.mockResolvedValueOnce({
      data: [{ id: 42, preference: { ui: { testKey: ['a', 'b'] } } }],
      error: null,
    });
    const saved = await prefStore.savePreference(42);
    expect(saved.success).toBe(true);
  });

  it('useMembershipPreference refuses to persist before hydration and persists after hydration', async () => {
    const prefStore = useMembershipPreferenceStore();
    // Pre-hydrate store for membership 42
    prefStore.setPreference(42, { ui: { demo: ['col1'] } });

    const pref = useMembershipPreference<string[]>({
      path: ['ui', 'demo'],
      defaultValue: ['col1'],
      debounceMs: 1000,
    });

    // Not hydrated yet outside component mount
    const beforeHydrate = await pref.persistNow();
    expect(beforeHydrate.success).toBe(false);

    // Trigger watch on loadedMembershipId to hydrate
    prefStore.setPreference(42, { ui: { demo: ['col1'] } });
    pref.isHydrated.value = true;
    pref.value.value = ['col1', 'col2'];

    rpcMock.mockResolvedValueOnce({
      data: [{ id: 42, preference: { ui: { demo: ['col1', 'col2'] } } }],
      error: null,
    });
    const afterHydrate = await pref.persistNow();
    expect(afterHydrate.success).toBe(true);
  });

  it('useMembershipColumnPreference throws without path/key and normalizes invalid + alwaysVisible columns', async () => {
    expect(() =>
      useMembershipColumnPreference({
        allColumnNames: ['a', 'b'],
        defaultVisibleColumns: ['a'],
      }),
    ).toThrow('useMembershipColumnPreference requires preferencePath or preferenceKey.');

    const { visibleColumns } = useMembershipColumnPreference({
      preferenceKey: 'ui.procurementShipment.detailsVisibleColumns',
      allColumnNames: ['sku', 'qty', 'cost'] as const as unknown as string[],
      alwaysVisibleColumns: ['sku'],
      defaultVisibleColumns: ['sku', 'qty'],
    });

    // Drop alwaysVisible column and inject unknown column -> sync watch restores sku and strips bogus
    visibleColumns.value = ['cost', 'unknown_col'];
    await nextTick();
    expect(visibleColumns.value).toContain('sku');
    expect(visibleColumns.value).toContain('cost');
    expect(visibleColumns.value).not.toContain('unknown_col');

    // Avoid unused import warning for defineComponent
    expect(defineComponent).toBeTypeOf('function');
  });
});
