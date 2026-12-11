import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  listProxyLoginGroupsMock,
  bootstrapProxyPeopleGroupMock,
  showErrorNotificationMock,
  routerReplaceMock,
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
    listProxyLoginGroupsMock: vi.fn(),
    bootstrapProxyPeopleGroupMock: vi.fn(),
    showErrorNotificationMock: vi.fn(),
    routerReplaceMock: vi.fn().mockResolvedValue(undefined),
    mockRoute: {
      path: '/acme/proxy/select-group',
      fullPath: '/acme/proxy/select-group',
      params: { tenantSlug: 'acme' } as Record<string, unknown>,
      query: {} as Record<string, unknown>,
      meta: {} as Record<string, unknown>,
    },
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: vi.fn(),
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
      replace: routerReplaceMock,
    }),
  };
});

vi.mock('src/modules/workspace/submodules/auth/utils/proxyPeopleGroupSession', () => ({
  listProxyLoginGroups: listProxyLoginGroupsMock,
  bootstrapProxyPeopleGroup: bootstrapProxyPeopleGroupMock,
}));

vi.mock('src/utils/appFeedback', () => ({
  showErrorNotification: showErrorNotificationMock,
}));

import {
  useAuthStore,
  type AuthAccessSnapshot,
} from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useTenantStore } from 'src/modules/tenant/stores/tenantStore';
import ProxySelectGroupPage from '../portal/ProxySelectGroupPage.vue';

function buildProxySnapshot(
  overrides: Partial<AuthAccessSnapshot> = {},
): Omit<AuthAccessSnapshot, 'savedAt'> {
  return {
    scope: 'proxy',
    matchedRole: 'proxy_customer_admin',
    user: {
      id: 'u-proxy',
      email: 'proxy@acme.test',
      fullName: 'Proxy User',
      avatarUrl: null,
      provider: 'google',
    },
    member: {
      id: 201,
      email: 'proxy@acme.test',
      role: 'proxy_customer_admin',
      actorType: 'pp_people_group_member',
      name: 'Proxy User',
      tenantId: 10,
      customerGroupId: null,
      isActive: true,
      createdAt: null,
      updatedAt: null,
    },
    tenant: {
      id: 10,
      name: 'Acme',
      slug: 'acme',
      isActive: true,
    },
    customerGroup: null,
    activeModuleKeys: [],
    effectiveGrants: [],
    tenantRoleId: null,
    isAdmin: false,
    permissionVersion: 1,
    ...overrides,
  };
}

const mountPage = () =>
  mount(ProxySelectGroupPage, {
    global: {
      plugins: [Quasar],
      stubs: {
        PageInitialLoader: { template: '<div data-test="loader" />' },
      },
    },
  });

describe('ProxySelectGroupPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    localStorage.clear();
    sessionStorage.clear();
    mockRoute.path = '/acme/proxy/select-group';
    mockRoute.fullPath = '/acme/proxy/select-group';
    mockRoute.params = { tenantSlug: 'acme' };
    mockRoute.query = {};
  });

  it('lists proxy groups with formatted role labels and hydrates selected group on click', async () => {
    const authStore = useAuthStore();
    const tenantStore = useTenantStore();
    authStore.saveAccess({ ...buildProxySnapshot(), savedAt: new Date().toISOString() });

    listProxyLoginGroupsMock.mockResolvedValueOnce([
      {
        has_match: true,
        matched_role: 'admin',
        member_id: 201,
        member_name: 'Proxy User',
        member_email: 'proxy@acme.test',
        member_tenant_id: 10,
        people_group_id: 11,
        people_group_name: 'Cust Alpha',
        people_group_type: 'customer',
        member_is_active: true,
        people_group_is_active: true,
        member_created_at: null,
        member_updated_at: null,
      },
      {
        has_match: true,
        matched_role: 'staff',
        member_id: 202,
        member_name: 'Proxy User',
        member_email: 'proxy@acme.test',
        member_tenant_id: 10,
        people_group_id: 12,
        people_group_name: 'Supp Beta',
        people_group_type: 'supplier',
        member_is_active: true,
        people_group_is_active: true,
        member_created_at: null,
        member_updated_at: null,
      },
    ]);

    bootstrapProxyPeopleGroupMock.mockResolvedValueOnce(
      buildProxySnapshot({
        matchedRole: 'proxy_supplier_staff',
        customerGroup: { id: 12, name: 'Supp Beta', isActive: true, accentColor: null },
        member: {
          id: 202,
          email: 'proxy@acme.test',
          role: 'proxy_supplier_staff',
          actorType: 'pp_people_group_member',
          name: 'Proxy User',
          tenantId: 10,
          customerGroupId: 12,
          isActive: true,
          createdAt: null,
          updatedAt: null,
        },
      }),
    );

    const wrapper = mountPage();
    await flushPromises();

    const cards = wrapper.findAll('button.company-card');
    expect(cards).toHaveLength(2);
    expect(cards[0]!.text()).toContain('Cust Alpha');
    expect(cards[0]!.text()).toContain('Customer · Admin');
    expect(cards[1]!.text()).toContain('Supp Beta');
    expect(cards[1]!.text()).toContain('Supplier · Staff');

    await cards[1]!.trigger('click');
    await flushPromises();

    expect(bootstrapProxyPeopleGroupMock).toHaveBeenCalledWith(
      expect.objectContaining({
        email: 'proxy@acme.test',
        tenantId: 10,
        memberId: 202,
      }),
    );
    expect(authStore.customerGroupId).toBe(12);
    expect(tenantStore.selectedTenantId).toBe(10);
    expect(routerReplaceMock).toHaveBeenCalledWith({
      name: 'proxy-dashboard-page',
      params: { tenantSlug: 'acme' },
    });
  });

  it('clears access and redirects to proxy login when bootstrap returns null', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildProxySnapshot(), savedAt: new Date().toISOString() });

    listProxyLoginGroupsMock.mockResolvedValueOnce([
      {
        has_match: true,
        matched_role: 'admin',
        member_id: 201,
        member_name: 'Proxy User',
        member_email: 'proxy@acme.test',
        member_tenant_id: 10,
        people_group_id: 11,
        people_group_name: 'Cust Alpha',
        people_group_type: 'customer',
        member_is_active: true,
        people_group_is_active: true,
        member_created_at: null,
        member_updated_at: null,
      },
    ]);
    bootstrapProxyPeopleGroupMock.mockResolvedValueOnce(null);

    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('button.company-card').trigger('click');
    await flushPromises();

    expect(showErrorNotificationMock).toHaveBeenCalledWith('Could not open that group.');
    expect(authStore.isAuthenticated).toBe(false);
    expect(routerReplaceMock).toHaveBeenCalledWith({
      name: 'proxy-login-page',
      params: { tenantSlug: 'acme' },
      query: {},
    });
  });

  // BUG-HUNT: when authStore user or tenantId is missing on mount, ProxySelectGroupPage shows text error instead of redirecting to login
  it('BUG-HUNT: redirects to proxy login when session is missing on mount', async () => {
    mountPage();
    await flushPromises();

    expect(listProxyLoginGroupsMock).not.toHaveBeenCalled();
    expect(routerReplaceMock).toHaveBeenCalledWith({
      name: 'proxy-login-page',
      params: { tenantSlug: 'acme' },
      query: {},
    });
  });

  // BUG-HUNT: ProxySelectGroupPage blindly follows route.query.redirect even if it points to /login or /select-group
  it('BUG-HUNT: ignores unsafe auth/loop redirect query params (/login or /select-group) and redirects to proxy dashboard', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildProxySnapshot(), savedAt: new Date().toISOString() });
    mockRoute.query = { redirect: '/acme/proxy/select-group' };

    listProxyLoginGroupsMock.mockResolvedValueOnce([
      {
        has_match: true,
        matched_role: 'admin',
        member_id: 201,
        member_name: 'Proxy User',
        member_email: 'proxy@acme.test',
        member_tenant_id: 10,
        people_group_id: 11,
        people_group_name: 'Cust Alpha',
        people_group_type: 'customer',
        member_is_active: true,
        people_group_is_active: true,
        member_created_at: null,
        member_updated_at: null,
      },
    ]);
    bootstrapProxyPeopleGroupMock.mockResolvedValueOnce(
      buildProxySnapshot({
        customerGroup: { id: 11, name: 'Cust Alpha', isActive: true, accentColor: null },
      }),
    );

    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('button.company-card').trigger('click');
    await flushPromises();

    expect(routerReplaceMock).toHaveBeenCalledWith({
      name: 'proxy-dashboard-page',
      params: { tenantSlug: 'acme' },
    });
  });
});
