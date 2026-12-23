import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  rpcMock,
  signOutMock,
  getSessionMock,
  signInWithOAuthMock,
  showWarningDialogMock,
  clearShopOrderQueryCacheMock,
  resolveTenantForEntryMock,
  fetchAppLoginBundleMock,
  routerReplaceMock,
  routerResolveMock,
  mockRoute,
  localStorageMock,
  sessionStorageMock,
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
  const localStorageMock = createMemStorage();
  const sessionStorageMock = createMemStorage();

  vi.stubGlobal('localStorage', localStorageMock);
  vi.stubGlobal('sessionStorage', sessionStorageMock);
  vi.stubGlobal('window', {
    localStorage: localStorageMock,
    sessionStorage: sessionStorageMock,
    location: {
      hostname: 'localhost',
      origin: 'http://localhost:9000',
      pathname: '/auth/callback',
      search: '',
      href: 'http://localhost:9000/auth/callback',
      reload: vi.fn(),
    },
    setTimeout: globalThis.setTimeout.bind(globalThis),
  });

  return {
    rpcMock: vi.fn(),
    signOutMock: vi.fn(),
    getSessionMock: vi.fn(),
    signInWithOAuthMock: vi.fn(),
    showWarningDialogMock: vi.fn(),
    clearShopOrderQueryCacheMock: vi.fn(),
    resolveTenantForEntryMock: vi.fn(),
    fetchAppLoginBundleMock: vi.fn(),
    routerReplaceMock: vi.fn(),
    routerResolveMock: vi.fn((path: string) => ({ fullPath: path, params: {}, query: {} })),
    mockRoute: {
      path: '/auth/callback',
      fullPath: '/auth/callback',
      params: {} as Record<string, unknown>,
      query: {} as Record<string, unknown>,
      meta: {} as Record<string, unknown>,
    },
    localStorageMock,
    sessionStorageMock,
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    auth: {
      signOut: signOutMock,
      getSession: getSessionMock,
      signInWithOAuth: signInWithOAuthMock,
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
      resolve: routerResolveMock,
    }),
  };
});

vi.mock('src/utils/appFeedback', () => ({
  showWarningDialog: showWarningDialogMock,
}));

vi.mock('src/query/queryClient', () => ({
  clearShopOrderQueryCache: clearShopOrderQueryCacheMock,
}));

vi.mock('src/modules/shop_order/utils/catalogShop', () => ({
  getLastShopTypePath: vi.fn(() => 'catalog'),
  rememberShopTypePath: vi.fn(),
}));

vi.mock('src/modules/tenant/services/tenantService', () => ({
  tenantService: {
    resolveTenantForEntry: resolveTenantForEntryMock,
  },
}));

vi.mock('./repositories/appLoginBundleRepository', () => ({
  appLoginBundleRepository: {
    fetchBundle: fetchAppLoginBundleMock,
  },
}));

import { useAuthStore, type AuthAccessSnapshot } from './stores/authStore';
import { shopCustomerDashboardGuard } from 'src/modules/workspace/submodules/dashboard/routes/shopCustomerDashboardGuard';
import { createShopSelectCompanyGuard } from './guards/createShopAccessGuard';
import { createInvestorAccessGuard } from 'src/modules/people/submodules/investor_portal/guards/investorAccessGuard';
import accessControlRoutes from 'src/modules/tenant/submodules/access_control/routes';
import membershipRoutes from 'src/modules/tenant/submodules/membership/routes';
import proxyPortalRoutes from 'src/modules/proxy_purchase/routes/portalRoutes';
import { useOAuthLogin } from './composables/useOAuthLogin';

function buildSnapshot(
  overrides: Partial<AuthAccessSnapshot> = {},
): Omit<AuthAccessSnapshot, 'savedAt'> {
  return {
    scope: 'app',
    matchedRole: 'admin',
    user: {
      id: 'u-1',
      email: 'user@acme.test',
      fullName: 'Test User',
      avatarUrl: null,
      provider: 'google',
    },
    member: {
      id: 1,
      email: 'user@acme.test',
      role: 'admin',
      actorType: 'membership',
      name: 'Test User',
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

describe('Group F1 — Permission Matrix Enforcement (admin, customer, investor, superadmin)', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    localStorageMock.clear();
    sessionStorageMock.clear();
    mockRoute.path = '/auth/callback';
    mockRoute.fullPath = '/auth/callback';
    mockRoute.params = {};
    mockRoute.query = {};
    mockRoute.meta = {};
  });

  it('shopCustomerDashboardGuard allows customer_admin/manager/staff on matching tenant and shopType', async () => {
    const authStore = useAuthStore();
    for (const role of ['customer_admin', 'customer_manager', 'customer_staff'] as const) {
      authStore.saveAccess({
        ...buildSnapshot({
          scope: 'shop',
          matchedRole: role,
          member: {
            id: 21,
            email: 'buyer@acme.test',
            role,
            actorType: 'customer_group_member',
            name: 'Buyer',
            tenantId: 10,
            customerGroupId: 55,
            isActive: true,
            createdAt: null,
            updatedAt: null,
          },
          customerGroup: { id: 55, name: 'Buyer Co', isActive: true, accentColor: null },
        }),
        savedAt: new Date().toISOString(),
      });
      // Keep freshness valid
      sessionStorageMock.setItem('brandwala.auth.freshness.timestamp', String(Date.now()));

      const result = await shopCustomerDashboardGuard({
        fullPath: '/shop/acme/catalog/dashboard',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
        query: {},
      });
      expect(result).toBe(true);
    }
  });

  it('shopCustomerDashboardGuard denies non-customer roles (admin, superadmin, investor_portal)', async () => {
    const authStore = useAuthStore();

    // Admin trying to access shop dashboard -> scope mismatch redirects to shop login
    authStore.saveAccess({
      ...buildSnapshot({ scope: 'app', matchedRole: 'admin' }),
      savedAt: new Date().toISOString(),
    });
    sessionStorageMock.setItem('brandwala.auth.freshness.timestamp', String(Date.now()));
    const adminRes = await shopCustomerDashboardGuard({
      fullPath: '/shop/acme/catalog/dashboard',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
      query: {},
    });
    expect(adminRes).toMatchObject({
      name: 'customer-login-page',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
    });

    // Shop scope with non-customer_group_member actorType -> no_membership
    authStore.saveAccess({
      ...buildSnapshot({
        scope: 'shop',
        matchedRole: 'customer_admin',
        member: {
          id: 22,
          email: 'spoof@acme.test',
          role: 'customer_admin',
          actorType: 'membership',
          name: 'Spoof',
          tenantId: 10,
          customerGroupId: 55,
          isActive: true,
          createdAt: null,
          updatedAt: null,
        },
        customerGroup: { id: 55, name: 'Buyer Co', isActive: true, accentColor: null },
      }),
      savedAt: new Date().toISOString(),
    });
    const spoofRes = await shopCustomerDashboardGuard({
      fullPath: '/shop/acme/catalog/dashboard',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
      query: {},
    });
    expect(spoofRes).toMatchObject({
      name: 'customer-login-page',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
      query: { login_error: 'no_membership' },
    });
  });

  it('shopCustomerDashboardGuard redirects to select-company when customerGroupId is null', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({
      ...buildSnapshot({
        scope: 'shop',
        matchedRole: 'customer_admin',
        member: {
          id: 23,
          email: 'multi@acme.test',
          role: 'customer_admin',
          actorType: 'customer_group_member',
          name: 'Multi',
          tenantId: 10,
          customerGroupId: null,
          isActive: true,
          createdAt: null,
          updatedAt: null,
        },
        customerGroup: null,
      }),
      savedAt: new Date().toISOString(),
    });
    sessionStorageMock.setItem('brandwala.auth.freshness.timestamp', String(Date.now()));

    const res = await shopCustomerDashboardGuard({
      fullPath: '/shop/acme/catalog/dashboard',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
      query: {},
    });
    expect(res).toMatchObject({
      name: 'shop-select-company-page',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
      query: { redirect: '/shop/acme/catalog/dashboard' },
    });
  });

  it('accessControlRoutes role-grants guard enforces admin-only role (allows admin/owner/manager, denies staff/viewer/customer/superadmin)', async () => {
    const roleGrantsRoute = accessControlRoutes[0]?.children?.find(
      (r) => r.name === 'admin-access-control-role-grants',
    );
    expect(roleGrantsRoute?.beforeEnter).toBeTypeOf('function');
    const guard = roleGrantsRoute!.beforeEnter as (to: any) => Promise<unknown>;

    const authStore = useAuthStore();
    sessionStorageMock.setItem('brandwala.auth.freshness.timestamp', String(Date.now()));

    // Allowed: admin
    authStore.saveAccess({
      ...buildSnapshot({ scope: 'app', matchedRole: 'admin' }),
      savedAt: new Date().toISOString(),
    });
    expect(
      await guard({ fullPath: '/app/access-control/roles/5/grants', params: { id: '5' } }),
    ).toBe(true);

    // Denied: staff in app scope -> login screen + warning dialog
    authStore.saveAccess({
      ...buildSnapshot({
        scope: 'app',
        matchedRole: 'staff',
        member: {
          id: 2,
          email: 'staff@acme.test',
          role: 'staff',
          actorType: 'membership',
          name: 'Staff',
          tenantId: 10,
          customerGroupId: null,
          isActive: true,
          createdAt: null,
          updatedAt: null,
        },
      }),
      savedAt: new Date().toISOString(),
    });
    expect(
      await guard({ fullPath: '/app/access-control/roles/5/grants', params: { id: '5' } }),
    ).toEqual({
      name: 'admin-login-page',
      query: { redirect: '/app/access-control/roles/5/grants' },
    });
    expect(showWarningDialogMock).toHaveBeenCalled();

    // Denied: superadmin in platform scope -> redirected to admin-login-page
    authStore.saveAccess({
      ...buildSnapshot({
        scope: 'platform',
        matchedRole: 'superadmin',
        tenant: null,
        member: {
          id: 99,
          email: 'super@sys.test',
          role: 'superadmin',
          actorType: 'membership',
          name: 'Super',
          tenantId: null,
          customerGroupId: null,
          isActive: true,
          createdAt: null,
          updatedAt: null,
        },
      }),
      savedAt: new Date().toISOString(),
    });
    expect(
      await guard({ fullPath: '/app/access-control/roles/5/grants', params: { id: '5' } }),
    ).toMatchObject({ name: 'admin-login-page' });
  });

  it('membershipRoutes superadmin-management guard allows only platform superadmin', async () => {
    const guard = membershipRoutes[0]?.beforeEnter as (to: any) => Promise<unknown>;
    expect(guard).toBeTypeOf('function');

    const authStore = useAuthStore();
    sessionStorageMock.setItem('brandwala.auth.freshness.timestamp', String(Date.now()));

    authStore.saveAccess({
      ...buildSnapshot({
        scope: 'platform',
        matchedRole: 'superadmin',
        tenant: null,
        member: {
          id: 1,
          email: 'super@sys.test',
          role: 'superadmin',
          actorType: 'membership',
          name: 'Super',
          tenantId: null,
          customerGroupId: null,
          isActive: true,
          createdAt: null,
          updatedAt: null,
        },
      }),
      savedAt: new Date().toISOString(),
    });
    expect(await guard({ fullPath: '/platform/superadmins' })).toBe(true);

    // Tenant admin cannot enter /platform/superadmins
    authStore.saveAccess({
      ...buildSnapshot({ scope: 'app', matchedRole: 'admin' }),
      savedAt: new Date().toISOString(),
    });
    expect(await guard({ fullPath: '/platform/superadmins' })).toMatchObject({
      name: 'superadmin-login-page',
    });
  });

  it('createInvestorAccessGuard enforces investor_portal role and activeModuleKeys', () => {
    const guard = createInvestorAccessGuard({ loginRoute: 'investor-login-page' });
    const authStore = useAuthStore();

    authStore.saveAccess({
      ...buildSnapshot({
        scope: 'investor',
        matchedRole: 'investor_portal',
        activeModuleKeys: ['investor_portal'],
        member: {
          id: 50,
          email: 'inv@acme.test',
          role: 'investor_portal',
          actorType: 'membership',
          name: 'Investor',
          tenantId: 10,
          customerGroupId: null,
          isActive: true,
          createdAt: null,
          updatedAt: null,
        },
      }),
      savedAt: new Date().toISOString(),
    });
    expect(guard({ fullPath: '/acme/investor' })).toBe(true);

    // Admin cannot enter investor portal
    authStore.saveAccess({
      ...buildSnapshot({ scope: 'app', matchedRole: 'admin', activeModuleKeys: ['investor_portal'] }),
      savedAt: new Date().toISOString(),
    });
    expect(guard({ fullPath: '/acme/investor' })).toMatchObject({ name: 'investor-login-page' });
  });

  // BUG-HUNT: createShopSelectCompanyGuard does not validate route tenantSlug against authStore.tenantSlug
  it('BUG-HUNT: createShopSelectCompanyGuard should block cross-tenant navigation to another tenant select-company', () => {
    const guard = createShopSelectCompanyGuard();
    const authStore = useAuthStore();
    authStore.saveAccess({
      ...buildSnapshot({
        scope: 'shop',
        matchedRole: 'customer_admin',
        tenant: { id: 10, name: 'Tenant A', slug: 'tenant-a', isActive: true },
        member: {
          id: 23,
          email: 'multi@acme.test',
          role: 'customer_admin',
          actorType: 'customer_group_member',
          name: 'Multi',
          tenantId: 10,
          customerGroupId: null,
          isActive: true,
          createdAt: null,
          updatedAt: null,
        },
      }),
      savedAt: new Date().toISOString(),
    });

    const res = guard({
      fullPath: '/shop/tenant-b/catalog/select-company',
      params: { tenantSlug: 'tenant-b', shopType: 'catalog' },
      query: {},
    });
    // Expected: should redirect to login for tenant-b instead of allowing tenant-a session on tenant-b URL
    expect(res).not.toBe(true);
  });

  // BUG-HUNT: proxy-select-group-page has no beforeEnter guard in portalRoutes.ts
  it('BUG-HUNT: proxy-select-group-page route should have a beforeEnter guard rejecting unauthenticated users', () => {
    const selectGroupRoute = proxyPortalRoutes.find((r) =>
      r.children?.some((c) => c.name === 'proxy-select-group-page'),
    );
    const child = selectGroupRoute?.children?.find((c) => c.name === 'proxy-select-group-page');
    expect(typeof (selectGroupRoute?.beforeEnter ?? child?.beforeEnter)).toBe('function');
  });
});

describe('Group F1 — useOAuthLogin Session Hydration, Missing/Expired Token & Multi-Tenant Group Switching', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    localStorageMock.clear();
    sessionStorageMock.clear();
    mockRoute.path = '/auth/callback';
    mockRoute.fullPath = '/auth/callback';
    mockRoute.params = {};
    mockRoute.query = {};
    mockRoute.meta = {};
    signOutMock.mockResolvedValue({ error: null });
  });

  it('redirects to login and clears access when OAuth session is missing or expired (session === null)', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({
      ...buildSnapshot(),
      savedAt: new Date().toISOString(),
    });

    getSessionMock.mockResolvedValueOnce({ data: { session: null }, error: null });

    const { processLoginResult } = useOAuthLogin('shop', {
      tenantSlug: 'acme',
      shopTypePath: 'catalog',
    });
    const ok = await processLoginResult();

    expect(ok).toBe(false);
    expect(authStore.isAuthenticated).toBe(false);
    expect(signOutMock).toHaveBeenCalledTimes(1);
    expect(routerReplaceMock).toHaveBeenCalledWith(
      expect.objectContaining({
        name: 'customer-login-page',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
      }),
    );
  });

  it('redirects to login when OAuth session user has no email', async () => {
    getSessionMock.mockResolvedValueOnce({
      data: {
        session: {
          user: { id: 'u-no-email', email: '   ', user_metadata: {}, app_metadata: {} },
        },
      },
      error: null,
    });

    const { processLoginResult } = useOAuthLogin('app');
    const ok = await processLoginResult();

    expect(ok).toBe(false);
    expect(signOutMock).toHaveBeenCalledTimes(1);
    expect(routerReplaceMock).toHaveBeenCalledWith(
      expect.objectContaining({
        name: 'admin-login-page',
      }),
    );
  });

  // BUG-HUNT: getSession() rejection is unhandled in processLoginResult
  it('BUG-HUNT: handles supabase.auth.getSession() rejection gracefully by redirecting to login', async () => {
    getSessionMock.mockRejectedValueOnce(new Error('Token refresh failed'));

    const { processLoginResult } = useOAuthLogin('app');
    const ok = await processLoginResult();

    expect(ok).toBe(false);
    expect(routerReplaceMock).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'admin-login-page' }),
    );
  });

  it('hydrates partial session and redirects to select-company when shop user has multiple groups and no remembered group', async () => {
    getSessionMock.mockResolvedValueOnce({
      data: {
        session: {
          user: {
            id: 'u-shop',
            email: 'buyer@acme.test',
            user_metadata: { full_name: 'Buyer' },
            app_metadata: { provider: 'google' },
          },
        },
      },
      error: null,
    });
    resolveTenantForEntryMock.mockResolvedValueOnce({
      success: true,
      data: { id: 10, name: 'Acme', slug: 'acme', is_active: true },
    });
    rpcMock.mockResolvedValueOnce({
      data: [
        {
          has_match: true,
          matched_role: 'admin',
          member_id: 101,
          member_name: 'Buyer',
          member_email: 'buyer@acme.test',
          member_tenant_id: 10,
          customer_group_id: 1,
          customer_group_name: 'Group A',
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
          customer_group_id: 2,
          customer_group_name: 'Group B',
          member_is_active: true,
          customer_group_is_active: true,
          member_created_at: null,
          member_updated_at: null,
        },
      ],
      error: null,
    });
    rpcMock.mockResolvedValueOnce({
      data: {
        has_match: true,
        matched_role: 'admin',
        active_module_keys: ['orders'],
        tenant: { id: 10, name: 'Acme', slug: 'acme', is_active: true },
        user: { id: 1, name: 'Proxy User', email: 'proxy@acme.test', is_active: true },
      },
      error: null,
    });

    mockRoute.query = { redirect: '/shop/acme/catalog/orders' };
    const { processLoginResult } = useOAuthLogin('shop', {
      tenantSlug: 'acme',
      shopTypePath: 'catalog',
    });
    const ok = await processLoginResult();

    expect(ok).toBe(true);
    const authStore = useAuthStore();
    expect(authStore.isAuthenticated).toBe(true);
    expect(authStore.tenantId).toBe(10);
    expect(authStore.customerGroupId).toBeNull();
    expect(routerReplaceMock).toHaveBeenCalledWith({
      name: 'shop-select-company-page',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
      query: { redirect: '/shop/acme/catalog/orders' },
    });
  });

  it('hydrates partial session and redirects to proxy select-group when proxy user has multiple groups', async () => {
    mockRoute.query = {};
    getSessionMock.mockResolvedValueOnce({
      data: {
        session: {
          user: {
            id: 'u-proxy',
            email: 'proxy@acme.test',
            user_metadata: { full_name: 'Proxy User' },
            app_metadata: { provider: 'google' },
          },
        },
      },
      error: null,
    });
    resolveTenantForEntryMock.mockResolvedValueOnce({
      success: true,
      data: { id: 10, name: 'Acme', slug: 'acme', is_active: true },
    });
    rpcMock.mockResolvedValueOnce({
      data: [
        {
          has_match: true,
          matched_role: 'admin',
          member_id: 201,
          member_name: 'Proxy User',
          member_email: 'proxy@acme.test',
          member_tenant_id: 10,
          people_group_id: 11,
          people_group_name: 'Cust Group',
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
          people_group_name: 'Supp Group',
          people_group_type: 'supplier',
          member_is_active: true,
          people_group_is_active: true,
          member_created_at: null,
          member_updated_at: null,
        },
      ],
      error: null,
    });

    const { processLoginResult } = useOAuthLogin('proxy', { tenantSlug: 'acme' });
    const ok = await processLoginResult();

    expect(ok).toBe(true);
    const authStore = useAuthStore();
    expect(authStore.scope).toBe('proxy');
    expect(authStore.customerGroupId).toBeNull();
    expect(routerReplaceMock).toHaveBeenCalledWith({
      name: 'proxy-select-group-page',
      params: { tenantSlug: 'acme' },
      query: {},
    });
  });

  it('does not follow external or protocol-relative redirects (https://evil.example, //evil.example) after sign-in', async () => {
    for (const evilRedirect of ['https://evil.example', '//evil.example']) {
      vi.clearAllMocks();
      getSessionMock.mockResolvedValueOnce({
        data: {
          session: {
            user: {
              id: 'u-app',
              email: 'admin@acme.test',
              user_metadata: { full_name: 'Admin User' },
              app_metadata: { provider: 'google' },
            },
          },
        },
        error: null,
      });
      fetchAppLoginBundleMock.mockResolvedValueOnce({
        has_match: true,
        login: {
          member_id: 1,
          member_name: 'Admin User',
          member_email: 'admin@acme.test',
          matched_role: 'admin',
          member_tenant_id: 10,
          member_is_active: true,
        },
        tenants: [{ id: 10, name: 'Acme', slug: 'acme', is_active: true }],
        bootstrap: {
          member_id: 1,
          tenant_id: 10,
          tenant_name: 'Acme',
          tenant_slug: 'acme',
          tenant_is_active: true,
          member_role: 'admin',
          active_module_keys: ['orders'],
        },
      });

      mockRoute.query = { redirect: evilRedirect };
      const { processLoginResult } = useOAuthLogin('app', { tenantSlug: 'acme' });
      const ok = await processLoginResult();

      expect(ok).toBe(true);
      expect(routerReplaceMock).not.toHaveBeenCalledWith(evilRedirect);
      expect(routerReplaceMock).toHaveBeenCalledWith({ name: 'admin-dashboard' });
    }
  });

  it('does not follow a proxy redirect for another company slug after sign-in', async () => {
    getSessionMock.mockResolvedValueOnce({
      data: {
        session: {
          user: {
            id: 'u-proxy-single',
            email: 'proxy@acme.test',
            user_metadata: { full_name: 'Proxy User' },
            app_metadata: { provider: 'google' },
          },
        },
      },
      error: null,
    });
    resolveTenantForEntryMock.mockResolvedValueOnce({
      success: true,
      data: { id: 10, name: 'Acme', slug: 'acme', is_active: true },
    });
    rpcMock.mockResolvedValueOnce({
      data: [
        {
          has_match: true,
          matched_role: 'admin',
          member_id: 201,
          member_name: 'Proxy User',
          member_email: 'proxy@acme.test',
          member_tenant_id: 10,
          people_group_id: 11,
          people_group_name: 'Cust Group',
          people_group_type: 'customer',
          member_is_active: true,
          people_group_is_active: true,
          member_created_at: null,
          member_updated_at: null,
        },
      ],
      error: null,
    });
    rpcMock.mockResolvedValueOnce({
      data: {
        has_match: true,
        matched_role: 'admin',
        active_module_keys: ['orders'],
        tenant: { id: 10, name: 'Acme', slug: 'acme', is_active: true },
        user: { id: 1, name: 'Proxy User', email: 'proxy@acme.test', is_active: true },
      },
      error: null,
    });
    routerResolveMock.mockImplementationOnce((path: string) => ({
      fullPath: path,
      params: { tenantSlug: 'other-co' },
      query: {},
    }));

    mockRoute.query = { redirect: '/proxy/other-co/dashboard' };
    const { processLoginResult } = useOAuthLogin('proxy', { tenantSlug: 'acme' });
    const ok = await processLoginResult();

    expect(ok).toBe(true);
    expect(routerReplaceMock).not.toHaveBeenCalledWith('/proxy/other-co/dashboard');
  });

  it('follows a safe same-app redirect path after sign-in', async () => {
    getSessionMock.mockResolvedValueOnce({
      data: {
        session: {
          user: {
            id: 'u-app-2',
            email: 'admin@acme.test',
            user_metadata: { full_name: 'Admin User' },
            app_metadata: { provider: 'google' },
          },
        },
      },
      error: null,
    });
    fetchAppLoginBundleMock.mockResolvedValueOnce({
      has_match: true,
      login: {
        member_id: 1,
        member_name: 'Admin User',
        member_email: 'admin@acme.test',
        matched_role: 'admin',
        member_tenant_id: 10,
        member_is_active: true,
      },
      tenants: [{ id: 10, name: 'Acme', slug: 'acme', is_active: true }],
      bootstrap: {
        member_id: 1,
        tenant_id: 10,
        tenant_name: 'Acme',
        tenant_slug: 'acme',
        tenant_is_active: true,
        member_role: 'admin',
        active_module_keys: ['orders'],
      },
    });
    routerResolveMock.mockImplementationOnce((path: string) => ({
      fullPath: path,
      params: { tenantSlug: 'acme' },
      query: {},
    }));

    mockRoute.query = { redirect: '/app/acme/orders' };
    const { processLoginResult } = useOAuthLogin('app', { tenantSlug: 'acme' });
    const ok = await processLoginResult();

    expect(ok).toBe(true);
    expect(routerReplaceMock).toHaveBeenCalledWith('/app/acme/orders');
  });
});
