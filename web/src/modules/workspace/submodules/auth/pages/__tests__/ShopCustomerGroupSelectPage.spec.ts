import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  listShopLoginGroupsMock,
  bootstrapShopCustomerGroupMock,
  clearShopOrderQueryCacheMock,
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
    listShopLoginGroupsMock: vi.fn(),
    bootstrapShopCustomerGroupMock: vi.fn(),
    clearShopOrderQueryCacheMock: vi.fn(),
    showErrorNotificationMock: vi.fn(),
    routerReplaceMock: vi.fn().mockResolvedValue(undefined),
    mockRoute: {
      path: '/shop/acme/catalog/select-company',
      fullPath: '/shop/acme/catalog/select-company',
      params: { tenantSlug: 'acme', shopType: 'catalog' } as Record<string, unknown>,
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

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key: string) => key,
  }),
}));

vi.mock('../../utils/shopCustomerGroupSession', () => ({
  listShopLoginGroups: listShopLoginGroupsMock,
  bootstrapShopCustomerGroup: bootstrapShopCustomerGroupMock,
}));

vi.mock('src/query/queryClient', () => ({
  clearShopOrderQueryCache: clearShopOrderQueryCacheMock,
}));

vi.mock('src/utils/appFeedback', () => ({
  showErrorNotification: showErrorNotificationMock,
}));

import { useAuthStore, type AuthAccessSnapshot } from '../../stores/authStore';
import { useTenantStore } from 'src/modules/tenant/stores/tenantStore';
import ShopCustomerGroupSelectPage from '../ShopCustomerGroupSelectPage.vue';

function buildShopSnapshot(
  overrides: Partial<AuthAccessSnapshot> = {},
): Omit<AuthAccessSnapshot, 'savedAt'> {
  return {
    scope: 'shop',
    matchedRole: 'customer_admin',
    user: {
      id: 'u-1',
      email: 'buyer@acme.test',
      fullName: 'Buyer',
      avatarUrl: null,
      provider: 'google',
    },
    member: {
      id: 1,
      email: 'buyer@acme.test',
      role: 'customer_admin',
      actorType: 'customer_group_member',
      name: 'Buyer',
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
  mount(ShopCustomerGroupSelectPage, {
    global: {
      plugins: [Quasar],
      mocks: {
        $t: (key: string) => key,
      },
      stubs: {
        PageInitialLoader: { template: '<div data-test="loader" />' },
      },
    },
  });

describe('ShopCustomerGroupSelectPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    localStorage.clear();
    sessionStorage.clear();
    mockRoute.path = '/shop/acme/catalog/select-company';
    mockRoute.fullPath = '/shop/acme/catalog/select-company';
    mockRoute.params = { tenantSlug: 'acme', shopType: 'catalog' };
    mockRoute.query = {};
  });

  it('loads and renders shop customer groups and switches group on click', async () => {
    const authStore = useAuthStore();
    const tenantStore = useTenantStore();
    authStore.saveAccess({
      ...buildShopSnapshot(),
      savedAt: new Date().toISOString(),
    });

    listShopLoginGroupsMock.mockResolvedValueOnce([
      {
        has_match: true,
        matched_role: 'admin',
        member_id: 101,
        member_name: 'Buyer',
        member_email: 'buyer@acme.test',
        member_tenant_id: 10,
        customer_group_id: 501,
        customer_group_name: 'Alpha Retail',
        member_is_active: true,
        customer_group_is_active: true,
        member_created_at: null,
        member_updated_at: null,
      },
      {
        has_match: true,
        matched_role: 'staff',
        member_id: 102,
        member_name: 'Buyer',
        member_email: 'buyer@acme.test',
        member_tenant_id: 10,
        customer_group_id: 502,
        customer_group_name: 'Beta Wholesale',
        member_is_active: true,
        customer_group_is_active: true,
        member_created_at: null,
        member_updated_at: null,
      },
    ]);

    const fullSnapshot = buildShopSnapshot({
      customerGroup: { id: 502, name: 'Beta Wholesale', isActive: true, accentColor: null },
      member: {
        id: 102,
        email: 'buyer@acme.test',
        role: 'customer_staff',
        actorType: 'customer_group_member',
        name: 'Buyer',
        tenantId: 10,
        customerGroupId: 502,
        isActive: true,
        createdAt: null,
        updatedAt: null,
      },
      matchedRole: 'customer_staff',
    });
    bootstrapShopCustomerGroupMock.mockResolvedValueOnce(fullSnapshot);

    const wrapper = mountPage();
    await flushPromises();

    expect(listShopLoginGroupsMock).toHaveBeenCalledWith('buyer@acme.test', 10, 'vendor_catalog');
    expect(wrapper.find('[data-test="shop-select-company-501"]').text()).toContain('Alpha Retail');
    expect(wrapper.find('[data-test="shop-select-company-502"]').text()).toContain('Beta Wholesale');

    await wrapper.find('[data-test="shop-select-company-502"]').trigger('click');
    await flushPromises();

    expect(bootstrapShopCustomerGroupMock).toHaveBeenCalledWith(
      expect.objectContaining({
        email: 'buyer@acme.test',
        tenantId: 10,
        memberId: 102,
        shopType: 'vendor_catalog',
      }),
    );
    expect(authStore.customerGroupId).toBe(502);
    expect(tenantStore.selectedTenantId).toBe(10);
    expect(clearShopOrderQueryCacheMock).toHaveBeenCalledTimes(1);
    expect(routerReplaceMock).toHaveBeenCalledWith({
      name: 'customer-dashboard',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
    });
  });

  it('prevents double-submit while bootstrapShopCustomerGroup is in flight', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildShopSnapshot(), savedAt: new Date().toISOString() });

    listShopLoginGroupsMock.mockResolvedValueOnce([
      {
        has_match: true,
        matched_role: 'admin',
        member_id: 101,
        member_name: 'Buyer',
        member_email: 'buyer@acme.test',
        member_tenant_id: 10,
        customer_group_id: 501,
        customer_group_name: 'Alpha Retail',
        member_is_active: true,
        customer_group_is_active: true,
        member_created_at: null,
        member_updated_at: null,
      },
    ]);

    let resolveBootstrap!: (val: unknown) => void;
    bootstrapShopCustomerGroupMock.mockImplementationOnce(
      () => new Promise((resolve) => (resolveBootstrap = resolve)),
    );

    const wrapper = mountPage();
    await flushPromises();

    const btn = wrapper.find('[data-test="shop-select-company-501"]');
    await btn.trigger('click');
    await btn.trigger('click');

    expect(bootstrapShopCustomerGroupMock).toHaveBeenCalledTimes(1);
    expect((btn.element as HTMLButtonElement).disabled).toBe(true);

    resolveBootstrap(null);
    await flushPromises();
  });

  it('clears access and redirects to login when bootstrapShopCustomerGroup returns null or throws', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildShopSnapshot(), savedAt: new Date().toISOString() });

    listShopLoginGroupsMock.mockResolvedValueOnce([
      {
        has_match: true,
        matched_role: 'admin',
        member_id: 101,
        member_name: 'Buyer',
        member_email: 'buyer@acme.test',
        member_tenant_id: 10,
        customer_group_id: 501,
        customer_group_name: 'Alpha Retail',
        member_is_active: true,
        customer_group_is_active: true,
        member_created_at: null,
        member_updated_at: null,
      },
    ]);
    bootstrapShopCustomerGroupMock.mockRejectedValueOnce(new Error('RPC failed'));

    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="shop-select-company-501"]').trigger('click');
    await flushPromises();

    expect(showErrorNotificationMock).toHaveBeenCalled();
    expect(authStore.isAuthenticated).toBe(false);
    expect(routerReplaceMock).toHaveBeenCalledWith({
      name: 'customer-login-page',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
      query: {},
    });
  });

  // BUG-HUNT: when session/user is missing, ShopCustomerGroupSelectPage shows errorMessage instead of redirecting to login
  it('BUG-HUNT: redirects to login when authStore user or tenantId is missing on mount', async () => {
    mountPage();
    await flushPromises();

    expect(listShopLoginGroupsMock).not.toHaveBeenCalled();
    expect(routerReplaceMock).toHaveBeenCalledWith(
      expect.objectContaining({
        name: 'customer-login-page',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
      }),
    );
  });

  // BUG-HUNT: ShopCustomerGroupSelectPage does not reject cross-tenant or external redirect query params
  it('BUG-HUNT: ignores cross-tenant redirect query param and navigates to own tenant dashboard', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({ ...buildShopSnapshot(), savedAt: new Date().toISOString() });
    mockRoute.query = { redirect: '/shop/other-tenant/catalog/orders' };

    listShopLoginGroupsMock.mockResolvedValueOnce([
      {
        has_match: true,
        matched_role: 'admin',
        member_id: 101,
        member_name: 'Buyer',
        member_email: 'buyer@acme.test',
        member_tenant_id: 10,
        customer_group_id: 501,
        customer_group_name: 'Alpha Retail',
        member_is_active: true,
        customer_group_is_active: true,
        member_created_at: null,
        member_updated_at: null,
      },
    ]);
    bootstrapShopCustomerGroupMock.mockResolvedValueOnce(
      buildShopSnapshot({
        customerGroup: { id: 501, name: 'Alpha Retail', isActive: true, accentColor: null },
      }),
    );

    const wrapper = mountPage();
    await flushPromises();
    await wrapper.find('[data-test="shop-select-company-501"]').trigger('click');
    await flushPromises();

    expect(routerReplaceMock).toHaveBeenCalledWith({
      name: 'customer-dashboard',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
    });
  });
});
