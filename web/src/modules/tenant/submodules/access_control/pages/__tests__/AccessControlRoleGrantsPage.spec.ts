import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  rpcMock,
  showSuccessNotificationMock,
  routerPushMock,
  mockRoute,
} = vi.hoisted(() => {
  const createMemStorage = (): Storage => {
    const store = new Map<string, string>();
    return {
      get length() {
        return store.size;
      },
      clear() {
        store.clear();
      },
      getItem(key: string) {
        return store.has(key) ? store.get(key)! : null;
      },
      key(index: number) {
        return Array.from(store.keys())[index] ?? null;
      },
      removeItem(key: string) {
        store.delete(key);
      },
      setItem(key: string, value: string) {
        store.set(key, String(value));
      },
    };
  };
  const ls = createMemStorage();
  const ss = createMemStorage();
  vi.stubGlobal('localStorage', ls);
  vi.stubGlobal('sessionStorage', ss);
  if (typeof window !== 'undefined') {
    Object.defineProperty(window, 'localStorage', { configurable: true, value: ls });
    Object.defineProperty(window, 'sessionStorage', { configurable: true, value: ss });
  }
  return {
    rpcMock: vi.fn(),
    showSuccessNotificationMock: vi.fn(),
    routerPushMock: vi.fn(),
    mockRoute: {
      path: '/acme/app/access-control/roles/7/grants',
      fullPath: '/acme/app/access-control/roles/7/grants',
      params: { tenantSlug: 'acme', id: '7' } as Record<string, unknown>,
      query: {} as Record<string, unknown>,
    },
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    auth: {
      signOut: vi.fn(),
      getSession: vi.fn(),
    },
  },
}));

vi.mock('vue-router', async (importOriginal) => {
  const actual = await importOriginal<typeof import('vue-router')>();
  return {
    ...actual,
    useRoute: () => mockRoute,
    useRouter: () => ({
      push: routerPushMock,
    }),
  };
});

vi.mock('src/composables/useBreadcrumbs', () => ({
  usePageBreadcrumbs: vi.fn(),
}));

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessNotificationMock,
}));

import {
  useAuthStore,
  type AuthAccessSnapshot,
} from 'src/modules/workspace/submodules/auth/stores/authStore';
import AccessControlRoleGrantsPage from '../AccessControlRoleGrantsPage.vue';

function buildAdminSnapshot(): Omit<AuthAccessSnapshot, 'savedAt'> {
  return {
    scope: 'app',
    matchedRole: 'admin',
    user: {
      id: 'u-admin',
      email: 'admin@acme.test',
      fullName: 'Admin',
      avatarUrl: null,
      provider: 'google',
    },
    member: {
      id: 1,
      email: 'admin@acme.test',
      role: 'admin',
      actorType: 'membership',
      name: 'Admin',
      tenantId: 10,
      customerGroupId: null,
      isActive: true,
      createdAt: null,
      updatedAt: null,
    },
    tenant: { id: 10, name: 'Acme', slug: 'acme', isActive: true },
    customerGroup: null,
    activeModuleKeys: ['cashbook'],
    effectiveGrants: [],
    tenantRoleId: null,
    isAdmin: true,
    permissionVersion: 1,
  };
}

const mountPage = (id = 7) =>
  mount(AccessControlRoleGrantsPage, {
    props: { id },
    global: {
      plugins: [Quasar],
      stubs: {
        QPage: { template: '<div class="q-page"><slot /></div>' },
      },
    },
  });

describe('AccessControlRoleGrantsPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    localStorage.clear();
    sessionStorage.clear();
  });

  it('loads grants matrix, filters out modules not enabled on tenant, and toggles individual grant', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildAdminSnapshot(), savedAt: new Date().toISOString() });

    rpcMock.mockImplementation((fnName: string) => {
      if (fnName === 'get_tenant_role_detail') {
        return Promise.resolve({ data: { id: 7, name: 'Accountant', scope: 'app' }, error: null });
      }
      if (fnName === 'list_configurable_module_actions') {
        return Promise.resolve({
          data: [
            { module_key: 'cashbook', action: 'view', description: 'View cashbook' },
            { module_key: 'cashbook', action: 'edit', description: 'Edit cashbook' },
            { module_key: 'disabled_mod', action: 'view', description: 'Should be hidden' },
          ],
          error: null,
        });
      }
      if (fnName === 'get_active_module_keys_for_tenant') {
        return Promise.resolve({ data: ['cashbook'], error: null });
      }
      if (fnName === 'list_tenant_role_grants') {
        return Promise.resolve({
          data: [{ tenant_role_id: 7, module_key: 'cashbook', action: 'view', allowed: true }],
          error: null,
        });
      }
      if (fnName === 'upsert_tenant_role_grant') {
        return Promise.resolve({ error: null });
      }
      return Promise.resolve({ data: null, error: null });
    });

    const wrapper = mountPage(7);
    await flushPromises();

    expect(wrapper.text()).toContain('Grants Matrix: Accountant');
    expect(wrapper.text()).toContain('cashbook');
    expect(wrapper.text()).not.toContain('disabled_mod');

    const toggles = wrapper.findAll('.q-toggle');
    expect(toggles).toHaveLength(2);

    // Click the 'edit' toggle (find by item label)
    const items = wrapper.findAll('.q-item');
    const editItem = items.find((item) => item.text().toLowerCase().includes('edit'));
    expect(editItem).toBeDefined();
    await editItem!.find('.q-toggle').trigger('click');
    await flushPromises();

    expect(rpcMock).toHaveBeenCalledWith('upsert_tenant_role_grant', {
      p_tenant_role_id: 7,
      p_module_key: 'cashbook',
      p_action: 'edit',
      p_allowed: true,
    });
    expect(showSuccessNotificationMock).toHaveBeenCalled();
  });

  it('setSectionGrants ("All on") only upserts actions that are currently false', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildAdminSnapshot(), savedAt: new Date().toISOString() });

    rpcMock.mockImplementation((fnName: string) => {
      if (fnName === 'get_tenant_role_detail') {
        return Promise.resolve({ data: { id: 7, name: 'Accountant', scope: 'app' }, error: null });
      }
      if (fnName === 'list_configurable_module_actions') {
        return Promise.resolve({
          data: [
            { module_key: 'cashbook', action: 'view', description: null },
            { module_key: 'cashbook', action: 'edit', description: null },
          ],
          error: null,
        });
      }
      if (fnName === 'get_active_module_keys_for_tenant') {
        return Promise.resolve({ data: ['cashbook'], error: null });
      }
      if (fnName === 'list_tenant_role_grants') {
        return Promise.resolve({
          data: [{ tenant_role_id: 7, module_key: 'cashbook', action: 'view', allowed: true }],
          error: null,
        });
      }
      if (fnName === 'upsert_tenant_role_grant') {
        return Promise.resolve({ error: null });
      }
      return Promise.resolve({ data: null, error: null });
    });

    const wrapper = mountPage(7);
    await flushPromises();

    const allOnBtn = wrapper.findAll('button').find((b) => b.text().includes('All on'));
    expect(allOnBtn).toBeDefined();
    await allOnBtn!.trigger('click');
    await flushPromises();

    const upsertCalls = rpcMock.mock.calls.filter(([name]) => name === 'upsert_tenant_role_grant');
    expect(upsertCalls).toHaveLength(1);
    expect(upsertCalls[0]![1]).toEqual({
      p_tenant_role_id: 7,
      p_module_key: 'cashbook',
      p_action: 'edit',
      p_allowed: true,
    });
  });

  it('shows pageError and preserves previous grant state when upsert_tenant_role_grant fails', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildAdminSnapshot(), savedAt: new Date().toISOString() });

    rpcMock.mockImplementation((fnName: string) => {
      if (fnName === 'get_tenant_role_detail') {
        return Promise.resolve({ data: { id: 7, name: 'Accountant', scope: 'app' }, error: null });
      }
      if (fnName === 'list_configurable_module_actions') {
        return Promise.resolve({
          data: [{ module_key: 'cashbook', action: 'edit', description: null }],
          error: null,
        });
      }
      if (fnName === 'get_active_module_keys_for_tenant') {
        return Promise.resolve({ data: ['cashbook'], error: null });
      }
      if (fnName === 'list_tenant_role_grants') {
        return Promise.resolve({ data: [], error: null });
      }
      if (fnName === 'upsert_tenant_role_grant') {
        return Promise.resolve({ error: { message: 'Permission denied by RLS' } });
      }
      return Promise.resolve({ data: null, error: null });
    });

    const wrapper = mountPage(7);
    await flushPromises();

    await wrapper.find('.q-toggle').trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain('Permission denied by RLS');
    expect(showSuccessNotificationMock).not.toHaveBeenCalled();
  });

  // BUG-HUNT: When get_tenant_role_detail returns data: null (role not found), roleData.scope throws TypeError
  it('BUG-HUNT: handles null roleData gracefully with a clear error instead of crashing on roleData.scope', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildAdminSnapshot(), savedAt: new Date().toISOString() });

    rpcMock.mockResolvedValueOnce({ data: null, error: null });

    const wrapper = mountPage(999);
    await flushPromises();

    expect(wrapper.text()).not.toContain('Cannot read properties of null');
  });

  // BUG-HUNT: When props.id is NaN (e.g. non-numeric route param), loadData still fires RPC with NaN
  it('BUG-HUNT: rejects invalid/NaN role id without calling get_tenant_role_detail', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildAdminSnapshot(), savedAt: new Date().toISOString() });

    mountPage(Number.NaN);
    await flushPromises();

    expect(rpcMock).not.toHaveBeenCalled();
  });
});
