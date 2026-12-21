import { createPinia, setActivePinia } from 'pinia';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { Router } from 'vue-router';

const {
  rpcMock,
  signOutMock,
  getSessionMock,
  refreshSessionMock,
  showWarningDialogMock,
  clearShopOrderQueryCacheMock,
  fetchMock,
  capturedGlobalFetch,
  localStorageMock,
  sessionStorageMock,
} = vi.hoisted(() => {
  const fetchMock = vi.fn();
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
      pathname: '/app/dashboard',
      search: '',
      reload: vi.fn(),
    },
    setTimeout: globalThis.setTimeout.bind(globalThis),
  });
  vi.stubGlobal('fetch', fetchMock);

  return {
    rpcMock: vi.fn(),
    signOutMock: vi.fn(),
    getSessionMock: vi.fn(),
    refreshSessionMock: vi.fn(),
    showWarningDialogMock: vi.fn(),
    clearShopOrderQueryCacheMock: vi.fn(),
    fetchMock,
    capturedGlobalFetch: { current: null as typeof fetch | null },
    localStorageMock,
    sessionStorageMock,
  };
});

vi.mock('#q-app', () => ({
  defineBoot: (fn: unknown) => fn,
}));

vi.mock('@supabase/supabase-js', () => ({
  createClient: vi.fn((_url: string, _key: string, opts?: { global?: { fetch?: typeof fetch } }) => {
    capturedGlobalFetch.current = opts?.global?.fetch ?? null;
    return {
      rpc: rpcMock,
      auth: {
        signOut: signOutMock,
        getSession: getSessionMock,
        refreshSession: refreshSessionMock,
        onAuthStateChange: vi.fn(),
      },
    };
  }),
}));

vi.mock('src/composables/useGlobalNetworkActivity', () => ({
  beginGlobalRequest: vi.fn(),
  endGlobalRequest: vi.fn(),
}));

vi.mock('src/utils/appFeedback', () => ({
  showWarningDialog: showWarningDialogMock,
}));

vi.mock('src/query/queryClient', () => ({
  clearShopOrderQueryCache: clearShopOrderQueryCacheMock,
}));

vi.mock('src/modules/shop_order/utils/catalogShop', () => ({
  getLastShopTypePath: vi.fn(() => 'catalog'),
}));



import 'src/boot/supabase';
import { useAuthStore, type AuthAccessSnapshot } from './stores/authStore';
import { useTenantStore } from 'src/modules/tenant/stores/tenantStore';
import { createAccessGuard, roleMatchesAllowed, type AccessRole } from './guards/accessGuard';
import {
  createShopAccessGuard,
  createShopSelectCompanyGuard,
} from './guards/createShopAccessGuard';
import { validateShopTenantSlug } from './guards/validateShopTenantSlug';
import { shopCustomerDashboardGuard } from 'src/modules/workspace/submodules/dashboard/routes/shopCustomerDashboardGuard';
import { createProxyAccessGuard } from 'src/modules/proxy_purchase/guards/createProxyAccessGuard';
import { createInvestorAccessGuard } from 'src/modules/people/submodules/investor_portal/guards/investorAccessGuard';
import { canAccessModule } from 'src/modules/workspace/submodules/navigation/modulePermissions';
import {
  handleUnauthorizedResponse,
  setAuthSessionRouter,
} from './utils/forceAuthLogout';
import { handleForbiddenResponse } from './utils/handleForbiddenResponse';
import tenantRoutes from 'src/modules/tenant/routes';
import dashboardRoutes from 'src/modules/workspace/submodules/dashboard/routes';

function buildAccessSnapshot(
  overrides: Partial<AuthAccessSnapshot> = {},
): Omit<AuthAccessSnapshot, 'schemaVersion'> {
  return {
    scope: 'app',
    matchedRole: 'admin',
    user: {
      id: 'user-1',
      email: 'admin@acme.test',
      fullName: 'Admin User',
      avatarUrl: null,
      provider: 'google',
    },
    member: {
      id: 101,
      email: 'admin@acme.test',
      role: 'admin',
      actorType: 'membership',
      name: 'Admin User',
      tenantId: 1,
      customerGroupId: null,
      isActive: true,
      createdAt: null,
      updatedAt: null,
    },
    tenant: {
      id: 1,
      name: 'Acme',
      slug: 'acme',
      isActive: true,
      parent_id: null,
    },
    customerGroup: null,
    activeModuleKeys: ['shop_order', 'global_shipment', 'global_stock'],
    effectiveGrants: [],
    tenantRoleId: null,
    isAdmin: true,
    permissionVersion: 1,
    savedAt: new Date().toISOString(),
    ...overrides,
  };
}

describe('2.1 Tenant Access Control, Auth & Route Guards', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    localStorageMock.clear();
    sessionStorageMock.clear();
    vi.clearAllMocks();
    rpcMock.mockReset();
    fetchMock.mockReset();
    signOutMock.mockResolvedValue({ error: null });
    getSessionMock.mockResolvedValue({ data: { session: null } });
    refreshSessionMock.mockResolvedValue({ data: { session: null }, error: null });
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  describe('A. Core Route Guard (createAccessGuard & roleMatchesAllowed)', () => {
    it('TC-2.1-01: unauthenticated user redirects to loginRoute with redirect query', async () => {
      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        allowedRoles: ['admin'],
      });

      const result = await guard({ fullPath: '/app/dashboard' });
      expect(result).toEqual({
        name: 'admin-login-page',
        query: { redirect: '/app/dashboard' },
      });
    });

    it('TC-2.1-02: inactive member (hasAccess = false) redirects to loginRoute', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        member: { ...base.member, isActive: false },
      });

      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
      });

      const result = await guard({ fullPath: '/app/orders' });
      expect(result).toEqual({
        name: 'admin-login-page',
        query: { redirect: '/app/orders' },
      });
    });

    it('TC-2.1-03: cross-scope access is blocked and redirects to target loginRoute', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_admin',
        member: { ...base.member, role: 'customer_admin', actorType: 'customer_group_member' },
        customerGroup: { id: 5, name: 'Buyer Co', isActive: true, accentColor: null },
      });

      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
      });

      const result = await guard({ fullPath: '/app/dashboard' });
      expect(result).toEqual({
        name: 'admin-login-page',
        query: { redirect: '/app/dashboard' },
      });
    });

    it('TC-2.1-04: missing tenant context redirects when requireTenantContext is true', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        tenant: null,
        member: { ...base.member, tenantId: null },
      });

      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        requireTenantContext: true,
      });

      const result = await guard({ fullPath: '/app/settings' });
      expect(result).toEqual({
        name: 'admin-login-page',
        query: { redirect: '/app/settings' },
      });
    });

    it('TC-2.1-05: missing customerGroupId redirects to missingCustomerGroupRoute', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_admin',
        member: {
          ...base.member,
          role: 'customer_admin',
          actorType: 'customer_group_member',
          customerGroupId: null,
        },
        customerGroup: null,
      });

      const guard = createAccessGuard({
        loginRoute: 'customer-login-page',
        requiredScope: 'shop',
        requireTenantContext: true,
        requireCustomerGroup: true,
        missingCustomerGroupRoute: (to) => ({
          name: 'shop-select-company-page',
          query: { redirect: to.fullPath },
        }),
      });

      const result = await guard({ fullPath: '/shop/acme/catalog/dashboard' });
      expect(result).toEqual({
        name: 'shop-select-company-page',
        query: { redirect: '/shop/acme/catalog/dashboard' },
      });
    });

    it('TC-2.1-06: owner and manager satisfy allowedRoles: ["admin"]', async () => {
      const authStore = useAuthStore();
      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        allowedRoles: ['admin'],
      });

      for (const role of ['owner', 'manager'] as AccessRole[]) {
        const base = buildAccessSnapshot();
        authStore.saveAccess({
          ...base,
          matchedRole: role,
          member: { ...base.member, role },
        });
        expect(await guard({ fullPath: '/app/access-control' })).toBe(true);
      }
    });

    it('TC-2.1-07: manager satisfies staff, but viewer is denied and redirected', async () => {
      const authStore = useAuthStore();
      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        allowedRoles: ['staff'],
      });

      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        matchedRole: 'manager',
        member: { ...base.member, role: 'manager' },
      });
      expect(await guard({ fullPath: '/app/settings' })).toBe(true);

      authStore.saveAccess({
        ...base,
        matchedRole: 'viewer',
        member: { ...base.member, role: 'viewer' },
      });
      const deniedResult = await guard({ fullPath: '/app/settings' });
      expect(showWarningDialogMock).toHaveBeenCalledWith(
        'You do not have permission to access this page.',
        'Access denied',
      );
      expect(deniedResult).toEqual({
        name: 'admin-login-page',
        query: { redirect: '/app/settings' },
      });
    });

    it('TC-2.1-08: roleMatchesAllowed never promotes non-app roles, and guard blocks them at role gate', async () => {
      expect(roleMatchesAllowed('customer_admin', ['admin', 'staff'])).toBe(false);
      expect(roleMatchesAllowed('superadmin', ['admin', 'staff'])).toBe(false);
      expect(roleMatchesAllowed('proxy_customer_admin', ['admin'])).toBe(false);
      expect(roleMatchesAllowed('investor_portal', ['staff'])).toBe(false);

      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'app',
        matchedRole: 'customer_admin',
        member: { ...base.member, role: 'customer_admin' },
      });

      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        allowedRoles: ['admin', 'staff'],
      });

      const result = await guard({ fullPath: '/app/dashboard' });
      expect(showWarningDialogMock).toHaveBeenCalled();
      expect(result).toEqual({
        name: 'admin-login-page',
        query: { redirect: '/app/dashboard' },
      });
    });

    it('TC-2.1-09: role denied on procurement module redirects to login screen', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        matchedRole: 'viewer',
        member: { ...base.member, role: 'viewer' },
        isAdmin: false,
      });

      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        allowedRoles: ['admin'],
        requiredModule: 'global_shipment',
      });

      const result = await guard({ fullPath: '/app/shipments' });
      expect(showWarningDialogMock).toHaveBeenCalled();
      expect(result).toEqual({
        name: 'admin-login-page',
        query: { redirect: '/app/shipments' },
      });
    });

    it('TC-2.1-10: role denied in shop and proxy scopes redirects to login screen', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();

      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_staff',
        member: {
          ...base.member,
          role: 'customer_staff',
          actorType: 'customer_group_member',
          customerGroupId: 5,
        },
        customerGroup: { id: 5, name: 'Buyer Co', isActive: true, accentColor: null },
      });
      const shopGuard = createAccessGuard({
        loginRoute: 'customer-login-page',
        requiredScope: 'shop',
        allowedRoles: ['customer_admin'],
      });
      expect(await shopGuard({ fullPath: '/shop/acme/catalog/admin-only' })).toEqual({
        name: 'customer-login-page',
        query: { redirect: '/shop/acme/catalog/admin-only' },
      });

      authStore.saveAccess({
        ...base,
        scope: 'proxy',
        matchedRole: 'proxy_customer_staff',
        member: {
          ...base.member,
          role: 'proxy_customer_staff',
          actorType: 'pp_people_group_member',
          customerGroupId: 9,
        },
        customerGroup: { id: 9, name: 'Proxy Co', isActive: true, accentColor: null },
      });
      const proxyGuard = createAccessGuard({
        loginRoute: 'proxy-login-page',
        requiredScope: 'proxy',
        allowedRoles: ['proxy_customer_admin'],
      });
      expect(await proxyGuard({ fullPath: '/acme/proxy/admin-only' })).toEqual({
        name: 'proxy-login-page',
        query: { redirect: '/acme/proxy/admin-only' },
      });
    });

    it('TC-2.1-35: mid-session revocation caught by checkFreshness() inside createAccessGuard', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot({ permissionVersion: 1 });
      authStore.saveAccess(base);
      sessionStorageMock.setItem(
        'brandwala.auth.freshness.timestamp',
        String(Date.now() - 301_000),
      );

      rpcMock
        .mockResolvedValueOnce({ data: 2, error: null })
        .mockResolvedValueOnce({
          data: {
            tenant_id: 1,
            tenant_name: 'Acme',
            tenant_slug: 'acme',
            tenant_is_active: true,
            member_id: 101,
            member_role: 'admin',
            member_is_active: false,
            active_module_keys: ['shop_order'],
            effective_grants: [],
            tenant_role_id: null,
            is_admin: false,
            permission_version: 2,
            tenant_preference: null,
            member_preference: null,
          },
          error: null,
        });

      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        allowedRoles: ['admin'],
      });

      const result = await guard({ fullPath: '/app/orders' });
      expect(result).toEqual({
        name: 'admin-login-page',
        query: { redirect: '/app/orders' },
      });
    });

    it('TC-2.1-36: platform scope calls checkFreshness() in createAccessGuard when TTL is expired', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'platform',
        matchedRole: 'superadmin',
        tenant: null,
        member: { ...base.member, role: 'superadmin', tenantId: null },
        permissionVersion: null,
      });
      sessionStorageMock.setItem(
        'brandwala.auth.freshness.timestamp',
        String(Date.now() - 301_000),
      );
      rpcMock.mockResolvedValueOnce({ data: { authenticated: true }, error: null });

      const guard = createAccessGuard({
        loginRoute: 'superadmin-login-page',
        requiredScope: 'platform',
        allowedRoles: ['superadmin'],
      });

      expect(await guard({ fullPath: '/platform/dashboard' })).toBe(true);
      expect(rpcMock).toHaveBeenCalledWith('get_platform_bootstrap_context');
    });

    it('TC-2.1-37: missingCustomerGroupRoute omitted falls back to loginRoute', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_admin',
        member: {
          ...base.member,
          role: 'customer_admin',
          actorType: 'customer_group_member',
          customerGroupId: null,
        },
        customerGroup: null,
      });

      const guard = createAccessGuard({
        loginRoute: 'customer-login-page',
        requiredScope: 'shop',
        requireCustomerGroup: true,
      });

      expect(await guard({ fullPath: '/shop/acme/catalog/orders' })).toEqual({
        name: 'customer-login-page',
        query: { redirect: '/shop/acme/catalog/orders' },
      });
    });

    it('TC-2.1-38: missing member.role blocks access without throwing in roleMatchesAllowed', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        member: { ...base.member, role: '' as AccessRole },
      });

      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        allowedRoles: ['admin'],
      });

      expect(await guard({ fullPath: '/app/dashboard' })).toEqual({
        name: 'admin-login-page',
        query: { redirect: '/app/dashboard' },
      });
    });

    it('TC-2.1-39: deny target returns loginRoute even when tenantSlug is null', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();

      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_staff',
        tenant: null,
        member: {
          ...base.member,
          role: 'customer_staff',
          tenantId: 1,
          customerGroupId: 5,
        },
        customerGroup: { id: 5, name: 'Buyer Co', isActive: true, accentColor: null },
      });
      const shopGuard = createAccessGuard({
        loginRoute: 'customer-login-page',
        requiredScope: 'shop',
        allowedRoles: ['customer_admin'],
      });
      expect(await shopGuard({ fullPath: '/shop/acme/catalog/admin' })).toEqual({
        name: 'customer-login-page',
        query: { redirect: '/shop/acme/catalog/admin' },
      });

      authStore.saveAccess({
        ...base,
        scope: 'proxy',
        matchedRole: 'proxy_customer_staff',
        tenant: null,
        member: {
          ...base.member,
          role: 'proxy_customer_staff',
          tenantId: 1,
          customerGroupId: 9,
        },
        customerGroup: { id: 9, name: 'Proxy Co', isActive: true, accentColor: null },
      });
      const proxyGuard = createAccessGuard({
        loginRoute: 'proxy-login-page',
        requiredScope: 'proxy',
        allowedRoles: ['proxy_customer_admin'],
      });
      expect(await proxyGuard({ fullPath: '/acme/proxy/admin' })).toEqual({
        name: 'proxy-login-page',
        query: { redirect: '/acme/proxy/admin' },
      });
      expect(showWarningDialogMock).toHaveBeenCalledTimes(2);
    });

    it('TC-2.1-40: validateAccess is skipped on role failure and overrides navigation when gates pass', async () => {
      const authStore = useAuthStore();
      const validateAccess = vi.fn(() => ({ name: 'custom-route' }));
      const guard = createAccessGuard({
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        allowedRoles: ['admin'],
        validateAccess,
      });

      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        matchedRole: 'viewer',
        member: { ...base.member, role: 'viewer' },
      });
      await guard({ fullPath: '/app/orders' });
      expect(validateAccess).not.toHaveBeenCalled();

      authStore.saveAccess(base);
      const result = await guard({ fullPath: '/app/orders' });
      expect(validateAccess).toHaveBeenCalledTimes(1);
      expect(result).toEqual({ name: 'custom-route' });
    });

  });

  describe('B. Scope-Specific Guards (shop, proxy, investor, app tenant routes)', () => {
    it('TC-2.1-11: validateShopTenantSlug passes when route slug matches session slug', () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        tenant: { id: 1, name: 'Acme', slug: 'acme', isActive: true },
      });

      const result = validateShopTenantSlug({
        authStore,
        to: { fullPath: '/shop/acme/catalog/orders', params: { tenantSlug: 'acme' } },
      });
      expect(result).toBe(true);
    });

    it('TC-2.1-12: validateShopTenantSlug redirects to shop login on mismatched slug', () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        tenant: { id: 1, name: 'Acme', slug: 'acme', isActive: true },
      });

      const result = validateShopTenantSlug({
        authStore,
        to: { fullPath: '/shop/other/catalog/orders', params: { tenantSlug: 'other' } },
      });
      expect(result).toEqual({
        name: 'customer-login-page',
        params: { tenantSlug: 'other', shopType: 'catalog' },
        query: { redirect: '/shop/other/catalog/orders' },
      });
    });

    it('TC-2.1-13: validateShopTenantSlug redirects with invalid_tenant when session slug is missing', () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        tenant: null,
        member: { ...base.member, tenantId: 1 },
      });

      const result = validateShopTenantSlug({
        authStore,
        to: { fullPath: '/shop/acme/catalog/orders', params: { tenantSlug: 'acme' } },
      });
      expect(result).toEqual({
        name: 'customer-login-page',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
        query: { login_error: 'invalid_tenant' },
      });
    });

    it('TC-2.1-14: shopCustomerDashboardGuard rejects non-customer_group_member actorType', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_admin',
        member: {
          ...base.member,
          role: 'customer_admin',
          actorType: 'membership',
          customerGroupId: 5,
        },
        customerGroup: { id: 5, name: 'Buyer Co', isActive: true, accentColor: null },
      });

      const result = await shopCustomerDashboardGuard({
        fullPath: '/shop/acme/catalog/dashboard',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
      });
      expect(result).toEqual({
        name: 'customer-login-page',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
        query: { login_error: 'no_membership' },
      });
    });

    it('TC-2.1-15: createShopSelectCompanyGuard allows authenticated shop user without customerGroup', () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_admin',
        member: {
          ...base.member,
          role: 'customer_admin',
          actorType: 'customer_group_member',
          customerGroupId: null,
        },
        customerGroup: null,
      });

      const guard = createShopSelectCompanyGuard();
      const result = guard({
        fullPath: '/shop/acme/catalog/select-company',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
      });
      expect(result).toBe(true);
    });

    it('TC-2.1-16: createProxyAccessGuard allows proxy_supplier_admin, denies proxy-scoped admin to /{slug}/proxy, and redirects app scope to proxy login', async () => {
      const authStore = useAuthStore();
      const guard = createProxyAccessGuard();
      const base = buildAccessSnapshot();

      authStore.saveAccess({
        ...base,
        scope: 'proxy',
        matchedRole: 'proxy_supplier_admin',
        member: {
          ...base.member,
          role: 'proxy_supplier_admin',
          actorType: 'pp_people_group_member',
          customerGroupId: 12,
        },
        customerGroup: { id: 12, name: 'Supplier Co', isActive: true, accentColor: null },
      });
      expect(await guard({ fullPath: '/acme/proxy', params: { tenantSlug: 'acme' } })).toBe(true);

      // Proxy scope + group present, but role is 'admin' (fails role gate -> deny target)
      authStore.saveAccess({
        ...base,
        scope: 'proxy',
        matchedRole: 'admin',
        member: {
          ...base.member,
          role: 'admin',
          actorType: 'pp_people_group_member',
          customerGroupId: 12,
        },
        customerGroup: { id: 12, name: 'Supplier Co', isActive: true, accentColor: null },
      });
      expect(await guard({ fullPath: '/acme/proxy/orders', params: { tenantSlug: 'acme' } })).toEqual({
        name: 'proxy-login-page',
        params: { tenantSlug: 'acme' },
        query: { redirect: '/acme/proxy/orders' },
      });
      expect(showWarningDialogMock).toHaveBeenCalledWith(
        'You do not have permission to access this page.',
        'Access denied',
      );

      // Wrong scope ('app') -> fails scope gate -> redirects to proxy login
      authStore.saveAccess({
        ...base,
        scope: 'app',
        matchedRole: 'admin',
        member: { ...base.member, role: 'admin' },
      });
      expect(await guard({ fullPath: '/acme/proxy', params: { tenantSlug: 'acme' } })).toEqual({
        name: 'proxy-login-page',
        params: { tenantSlug: 'acme' },
        query: { redirect: '/acme/proxy' },
      });
    });

    it('TC-2.1-17: createInvestorAccessGuard requires investor_portal in activeModuleKeys', () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'investor',
        matchedRole: 'investor_portal',
        member: { ...base.member, role: 'investor_portal' },
        activeModuleKeys: [],
      });

      const guard = createInvestorAccessGuard({ loginRoute: 'investor-login-page' });
      expect(guard({ fullPath: '/investor' })).toEqual({
        name: 'investor-login-page',
        query: { redirect: '/investor' },
      });
    });

    it('TC-2.1-18: admin-tenant-details rewrites mismatched :id to selectedTenant.id', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        tenant: { id: 10, name: 'Acme', slug: 'acme', isActive: true },
        member: { ...base.member, tenantId: 10 },
      });

      const adminTenantsRoute = tenantRoutes.find((r) => r.name === 'admin-tenants');
      const detailsRoute = adminTenantsRoute?.children?.find(
        (c) => c.name === 'admin-tenant-details',
      );
      const beforeEnter = detailsRoute?.beforeEnter as (to: unknown) => Promise<unknown>;

      const result = await beforeEnter({
        name: 'admin-tenant-details',
        fullPath: '/app/tenants/99',
        params: { id: '99' },
        query: {},
      });
      expect(result).toEqual({
        name: 'admin-tenant-details',
        params: { id: 10 },
        query: {},
      });
    });

    it('TC-2.1-19: admin-dashboard validateAccess redirects to admin-tenant-list when selectedTenant and tenant are null', async () => {
      const authStore = useAuthStore();
      const tenantStore = useTenantStore();
      const base = buildAccessSnapshot();
      // Authenticated app user with member.tenantId set (so requireTenantContext passes),
      // while authStore.tenant and tenantStore.selectedTenant are null
      authStore.saveAccess({
        ...base,
        tenant: null,
        member: { ...base.member, tenantId: 1 },
      });
      tenantStore.clearSelectedTenant();

      const appRoute = dashboardRoutes.find((r) => r.path === '/app');
      const dashRoute = appRoute?.children?.find((c) => c.name === 'admin-dashboard');
      const beforeEnter = dashRoute?.beforeEnter as (to: unknown) => Promise<unknown>;

      const result = await beforeEnter({ fullPath: '/app/dashboard', params: {} });
      expect(result).toEqual({ name: 'admin-tenant-list' });
    });

    it('TC-2.1-41: shopCustomerDashboardGuard canonicalizes missing tenantSlug or shopType', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_admin',
        tenant: { id: 1, name: 'Acme', slug: 'acme', isActive: true },
        member: {
          ...base.member,
          role: 'customer_admin',
          actorType: 'customer_group_member',
          tenantId: 1,
          customerGroupId: 5,
        },
        customerGroup: { id: 5, name: 'Buyer Co', isActive: true, accentColor: null },
      });

      expect(
        await shopCustomerDashboardGuard({
          fullPath: '/shop/dashboard',
          params: {},
        }),
      ).toEqual({
        name: 'customer-dashboard',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
      });

      expect(
        await shopCustomerDashboardGuard({
          fullPath: '/shop/acme/dashboard',
          params: { tenantSlug: 'acme' },
        }),
      ).toEqual({
        name: 'customer-dashboard',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
      });
    });

    it('TC-2.1-42: createShopSelectCompanyGuard rejects unauthenticated, wrong scope, and missing tenantId', () => {
      const authStore = useAuthStore();
      const guard = createShopSelectCompanyGuard();
      const target = {
        fullPath: '/shop/acme/catalog/select-company',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
      };
      const expectedLogin = {
        name: 'customer-login-page',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
        query: { redirect: '/shop/acme/catalog/select-company' },
      };

      expect(guard(target)).toEqual(expectedLogin);

      const base = buildAccessSnapshot();
      authStore.saveAccess({ ...base, scope: 'app' });
      expect(guard(target)).toEqual(expectedLogin);

      authStore.saveAccess({
        ...base,
        scope: 'shop',
        tenant: null,
        member: { ...base.member, tenantId: null },
      });
      expect(guard(target)).toEqual(expectedLogin);
    });

    it('TC-2.1-43: createInvestorAccessGuard handles valid access, wrong scope, and wrong role', () => {
      const authStore = useAuthStore();
      const guard = createInvestorAccessGuard({ loginRoute: 'investor-login-page' });
      const base = buildAccessSnapshot();

      authStore.saveAccess({
        ...base,
        scope: 'investor',
        matchedRole: 'investor_portal',
        member: { ...base.member, role: 'investor_portal', isActive: true },
        activeModuleKeys: ['investor_portal'],
      });
      expect(guard({ fullPath: '/investor' })).toBe(true);

      authStore.saveAccess({
        ...base,
        scope: 'app',
        matchedRole: 'investor_portal',
        activeModuleKeys: ['investor_portal'],
      });
      expect(guard({ fullPath: '/investor' })).toEqual({
        name: 'investor-login-page',
        query: { redirect: '/investor' },
      });

      authStore.saveAccess({
        ...base,
        scope: 'investor',
        matchedRole: 'admin',
        activeModuleKeys: ['investor_portal'],
      });
      expect(guard({ fullPath: '/investor' })).toEqual({
        name: 'investor-login-page',
        query: { redirect: '/investor' },
      });
    });

    it('TC-2.1-43d: createInvestorAccessGuard blocks inactive investor member', () => {
      const authStore = useAuthStore();
      const guard = createInvestorAccessGuard({ loginRoute: 'investor-login-page' });
      const base = buildAccessSnapshot();

      authStore.saveAccess({
        ...base,
        scope: 'investor',
        matchedRole: 'investor_portal',
        member: { ...base.member, role: 'investor_portal', isActive: false },
        activeModuleKeys: ['investor_portal'],
      });

      expect(guard({ fullPath: '/investor' })).toEqual({
        name: 'investor-login-page',
        query: { redirect: '/investor' },
      });
    });

    it('TC-2.1-44: admin-tenant-details and admin-tenant-preferences rewrite slug mismatch and redirect when no tenant selected', async () => {
      const authStore = useAuthStore();
      const tenantStore = useTenantStore();
      const adminTenantsRoute = tenantRoutes.find((r) => r.name === 'admin-tenants');

      for (const routeName of ['admin-tenant-details', 'admin-tenant-preferences'] as const) {
        const child = adminTenantsRoute?.children?.find((c) => c.name === routeName);
        const beforeEnter = child?.beforeEnter as (to: unknown) => Promise<unknown>;

        const base = buildAccessSnapshot();
        authStore.saveAccess({
          ...base,
          tenant: { id: 10, name: 'Acme', slug: 'acme', isActive: true },
          member: { ...base.member, tenantId: 10 },
        });

        // (a) ID matches (10), but route slug ('other') !== selectedTenantSlug ('acme')
        const mismatchResult = await beforeEnter({
          name: routeName,
          fullPath: `/other/app/tenants/10`,
          params: { id: '10', tenantSlug: 'other' },
          query: {},
        });
        expect(mismatchResult).toEqual({
          name: routeName,
          params: { id: 10 },
          query: {},
        });

        // (b) selectedTenant is null -> redirects to admin-tenant-list
        authStore.saveAccess({
          ...base,
          tenant: null,
          member: { ...base.member, tenantId: 10 },
        });
        tenantStore.clearSelectedTenant();

        const noSelectedResult = await beforeEnter({
          name: routeName,
          fullPath: `/app/tenants/10`,
          params: { id: '10' },
          query: {},
        });
        expect(noSelectedResult).toEqual({ name: 'admin-tenant-list' });
      }
    });

  });

  describe('C. Module & Tenant Hierarchy Permissions (canAccessModule)', () => {
    it('TC-2.1-20: superadmin (isAdmin: false) and isAdmin: true (non-superadmin) independently bypass effectiveGrants on active modules', () => {
      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'superadmin',
          moduleKey: 'shop_order',
          activeModuleKeys: ['shop_order'],
          action: 'edit',
          effectiveGrants: [],
          isAdmin: false,
        }),
      ).toBe(true);

      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'staff',
          moduleKey: 'shop_order',
          activeModuleKeys: ['shop_order'],
          action: 'edit',
          effectiveGrants: [],
          isAdmin: true,
        }),
      ).toBe(true);
    });

    it('TC-2.1-21: non-admin requires matching effectiveGrants action', () => {
      const common = {
        scope: 'app' as const,
        tenantId: 1,
        role: 'staff' as const,
        moduleKey: 'shop_order' as const,
        activeModuleKeys: ['shop_order'],
        effectiveGrants: [{ module_key: 'shop_order', action: 'view' }],
        isAdmin: false,
      };

      expect(canAccessModule({ ...common, action: 'view' })).toBe(true);
      expect(canAccessModule({ ...common, action: 'edit' })).toBe(false);
    });

    it('TC-2.1-22: child tenant allows global_stock view, blocks global_stock edit and global_shipment', () => {
      const tenantStore = useTenantStore();
      const childTenant = { id: 2, name: 'Child', slug: 'child', parent_id: 1, is_active: true };
      tenantStore.items = [childTenant] as never;
      tenantStore.setSelectedTenant(childTenant);

      const common = {
        scope: 'app' as const,
        tenantId: 2,
        role: 'admin' as const,
        activeModuleKeys: ['global_stock', 'global_shipment'],
        isAdmin: true,
      };

      expect(canAccessModule({ ...common, moduleKey: 'global_stock', action: 'view' })).toBe(true);
      expect(canAccessModule({ ...common, moduleKey: 'global_stock', action: 'edit' })).toBe(false);
      expect(canAccessModule({ ...common, moduleKey: 'global_shipment', action: 'view' })).toBe(
        false,
      );
    });

    it('TC-2.1-23: child tenant blocks investor modules, cashbook, and invoice_brand', () => {
      const tenantStore = useTenantStore();
      const childTenant = { id: 2, name: 'Child', slug: 'child', parent_id: 1, is_active: true };
      tenantStore.items = [childTenant] as never;
      tenantStore.setSelectedTenant(childTenant);

      for (const moduleKey of [
        'investor_capital',
        'investor_portal',
        'cashbook',
        'invoice_brand',
      ] as const) {
        expect(
          canAccessModule({
            scope: 'app',
            tenantId: 2,
            role: 'admin',
            moduleKey,
            activeModuleKeys: [moduleKey],
            isAdmin: true,
          }),
        ).toBe(false);
      }
    });

    it('TC-2.1-24: inventory module is allowed only on child tenants', () => {
      const tenantStore = useTenantStore();
      const rootTenant = { id: 1, name: 'Root', slug: 'root', parent_id: null, is_active: true };
      const childTenant = { id: 2, name: 'Child', slug: 'child', parent_id: 1, is_active: true };
      tenantStore.items = [rootTenant, childTenant] as never;
      tenantStore.setSelectedTenant(rootTenant);

      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'admin',
          moduleKey: 'inventory',
          activeModuleKeys: ['inventory'],
          isAdmin: true,
        }),
      ).toBe(false);

      tenantStore.setSelectedTenant(childTenant);
      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 2,
          role: 'admin',
          moduleKey: 'inventory',
          activeModuleKeys: ['inventory'],
          isAdmin: true,
        }),
      ).toBe(true);
    });

    it('TC-2.1-45: superadmin and isAdmin are still blocked on inactive modules', () => {
      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'superadmin',
          moduleKey: 'shop_order',
          activeModuleKeys: [],
          action: 'view',
          isAdmin: false,
        }),
      ).toBe(false);

      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'admin',
          moduleKey: 'shop_order',
          activeModuleKeys: [],
          action: 'view',
          isAdmin: true,
        }),
      ).toBe(false);
    });

    it('TC-2.1-46: parent company blocks billing_profile (SALES_CHILD_CATALOG_MODULES)', () => {
      const tenantStore = useTenantStore();
      const parentTenant = { id: 1, name: 'Parent', slug: 'parent', parent_id: null, is_active: true };
      const childTenant = { id: 2, name: 'Child', slug: 'child', parent_id: 1, is_active: true };
      tenantStore.items = [parentTenant, childTenant] as never;
      tenantStore.setSelectedTenant(parentTenant);

      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'admin',
          moduleKey: 'billing_profile',
          activeModuleKeys: ['billing_profile'],
          isAdmin: true,
        }),
      ).toBe(false);
    });

    it('TC-2.1-47: child tenant allows procurement_fulfill view and blocks edit/create', () => {
      const tenantStore = useTenantStore();
      const childTenant = { id: 2, name: 'Child', slug: 'child', parent_id: 1, is_active: true };
      tenantStore.items = [childTenant] as never;
      tenantStore.setSelectedTenant(childTenant);

      const common = {
        scope: 'app' as const,
        tenantId: 2,
        role: 'admin' as const,
        moduleKey: 'procurement_fulfill' as const,
        activeModuleKeys: ['global_shipment'],
        isAdmin: true,
      };

      expect(canAccessModule({ ...common, action: 'view' })).toBe(true);
      expect(canAccessModule({ ...common, action: 'edit' })).toBe(false);
      expect(canAccessModule({ ...common, action: 'create' })).toBe(false);
    });

    it('TC-2.1-48: composite and aliased module keys resolve grants accurately without leaking', () => {
      const check = (
        moduleKey: Parameters<typeof canAccessModule>[0]['moduleKey'],
        activeModuleKeys: string[],
        effectiveGrants: Array<{ module_key: string; action: string }>,
      ) =>
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'staff',
          moduleKey,
          activeModuleKeys,
          effectiveGrants,
          action: 'view',
          isAdmin: false,
        });

      expect(check('people', ['cashbook'], [{ module_key: 'cashbook', action: 'view' }])).toBe(true);
      expect(check('procurement_demand', ['global_shipment'], [{ module_key: 'global_shipment', action: 'view' }])).toBe(true);
      expect(check('procurement_fulfill', ['global_shipment'], [{ module_key: 'global_shipment', action: 'view' }])).toBe(true);
      expect(check('product_based_costing', ['shop_order'], [{ module_key: 'shop_order', action: 'view' }])).toBe(true);
      expect(check('invoice_brand', ['global_invoice'], [{ module_key: 'global_invoice', action: 'view' }])).toBe(true);
      expect(check('recipient_profile', ['customer'], [{ module_key: 'customer', action: 'view' }])).toBe(true);
      expect(check('investor_profiles', ['investor_capital'], [{ module_key: 'investor_profiles', action: 'view' }])).toBe(true);
      expect(check('procurement_stock', ['global_shipment'], [{ module_key: 'global_shipment', action: 'view' }])).toBe(true);
      expect(check('shop_order', ['shop_order_mgmt'], [{ module_key: 'shop_order_mgmt', action: 'view' }])).toBe(true);

      // Unrelated grant must not leak access
      expect(check('people', ['cashbook'], [{ module_key: 'shop_order', action: 'view' }])).toBe(false);
      expect(check('invoice_brand', ['global_invoice'], [{ module_key: 'customer', action: 'view' }])).toBe(false);
    });

    it('TC-2.1-49: missing tenantId or missing customerGroupId in shop returns false in canAccessModule', () => {
      expect(
        canAccessModule({
          scope: 'app',
          tenantId: null,
          role: 'admin',
          moduleKey: 'shop_order',
          activeModuleKeys: ['shop_order'],
          effectiveGrants: [{ module_key: 'shop_order', action: 'view' }],
          isAdmin: true,
        }),
      ).toBe(false);

      expect(
        canAccessModule({
          scope: 'shop',
          tenantId: 1,
          customerGroupId: null,
          role: 'customer_admin',
          moduleKey: 'shop_order',
          activeModuleKeys: ['shop_order'],
          effectiveGrants: [{ module_key: 'shop_order', action: 'view' }],
          isAdmin: true,
        }),
      ).toBe(false);
    });

  });

  describe('D. Auth Store Persistence, Freshness & Silent Rebootstrap', () => {
    it('TC-2.1-25: invalid or outdated localStorage schema is ignored', () => {
      localStorageMock.setItem(
        'brandwala.auth.access.v4',
        JSON.stringify({ schemaVersion: 3, scope: 'app' }),
      );
      const authStore = useAuthStore();
      expect(authStore.access).toBeNull();
      expect(authStore.isAuthenticated).toBe(false);
    });

    it('TC-2.1-26: checkFreshness skips RPC within 5-minute TTL', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot());
      sessionStorageMock.setItem(
        'brandwala.auth.freshness.timestamp',
        String(Date.now() - 60_000),
      );

      await authStore.checkFreshness();
      expect(rpcMock).not.toHaveBeenCalled();
    });

    it('TC-2.1-27: expired TTL + changed permissionVersion triggers silentRebootstrap', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot({ permissionVersion: 1 }));
      sessionStorageMock.setItem(
        'brandwala.auth.freshness.timestamp',
        String(Date.now() - 301_000),
      );

      rpcMock
        .mockResolvedValueOnce({ data: 2, error: null })
        .mockResolvedValueOnce({
          data: {
            tenant_id: 1,
            tenant_name: 'Acme',
            tenant_slug: 'acme',
            tenant_is_active: true,
            member_id: 101,
            member_role: 'staff',
            member_is_active: true,
            active_module_keys: ['shop_order'],
            effective_grants: [{ module_key: 'shop_order', action: 'view' }],
            tenant_role_id: 4,
            is_admin: false,
            permission_version: 2,
            tenant_preference: null,
            member_preference: null,
          },
          error: null,
        });

      await authStore.checkFreshness();
      expect(rpcMock).toHaveBeenCalledWith('get_tenant_permission_version', { p_tenant_id: 1 });
      expect(rpcMock).toHaveBeenCalledWith('get_app_bootstrap_context', {
        p_email: 'admin@acme.test',
        p_tenant_id: 1,
        p_membership_id: 101,
      });
      expect(authStore.permissionVersion).toBe(2);
      expect(authStore.effectiveGrants).toEqual([{ module_key: 'shop_order', action: 'view' }]);
    });

    it('TC-2.1-28: platform checkFreshness clears access when unauthenticated', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'platform',
        matchedRole: 'superadmin',
        tenant: null,
        member: { ...base.member, role: 'superadmin', tenantId: null },
        permissionVersion: null,
      });
      sessionStorageMock.setItem(
        'brandwala.auth.freshness.timestamp',
        String(Date.now() - 301_000),
      );

      rpcMock.mockResolvedValueOnce({ data: { authenticated: false }, error: null });

      await authStore.checkFreshness();
      expect(rpcMock).toHaveBeenCalledWith('get_platform_bootstrap_context');
      expect(authStore.isAuthenticated).toBe(false);
      expect(authStore.access).toBeNull();
    });

    it('TC-2.1-29: shop and proxy silentRebootstrap return false when customerGroup.id is missing', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();

      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_admin',
        customerGroup: null,
      });
      expect(await authStore.silentRebootstrap()).toBe(false);
      expect(rpcMock).not.toHaveBeenCalled();

      authStore.saveAccess({
        ...base,
        scope: 'proxy',
        matchedRole: 'proxy_customer_admin',
        customerGroup: null,
      });
      expect(await authStore.silentRebootstrap()).toBe(false);
      expect(rpcMock).not.toHaveBeenCalled();
    });

    it('TC-2.1-50: expired TTL with unchanged permissionVersion updates timestamp without silentRebootstrap', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot({ permissionVersion: 3 }));
      const staleTs = Date.now() - 301_000;
      sessionStorageMock.setItem('brandwala.auth.freshness.timestamp', String(staleTs));

      rpcMock.mockResolvedValueOnce({ data: 3, error: null });

      await authStore.checkFreshness();
      expect(rpcMock).toHaveBeenCalledTimes(1);
      expect(rpcMock).toHaveBeenCalledWith('get_tenant_permission_version', { p_tenant_id: 1 });
      const updatedTs = Number(sessionStorageMock.getItem('brandwala.auth.freshness.timestamp'));
      expect(updatedTs).toBeGreaterThan(staleTs);
    });

    it('TC-2.1-51: checkFreshness RPC rejection does not crash, wipe session, or advance timestamp', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot({ permissionVersion: 1 }));
      const staleTs = Date.now() - 301_000;
      sessionStorageMock.setItem('brandwala.auth.freshness.timestamp', String(staleTs));

      const errorSpy = vi.spyOn(console, 'error').mockImplementation(() => undefined);
      rpcMock.mockRejectedValueOnce(new Error('Network error'));

      await expect(authStore.checkFreshness()).resolves.toBeUndefined();
      expect(authStore.isAuthenticated).toBe(true);
      expect(sessionStorageMock.getItem('brandwala.auth.freshness.timestamp')).toBe(
        String(staleTs),
      );
      errorSpy.mockRestore();
    });

    it('TC-2.1-52: silentRebootstrap updates hasAccess to false when member_is_active becomes false', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot({ permissionVersion: 1 }));

      rpcMock.mockResolvedValueOnce({
        data: {
          tenant_id: 1,
          tenant_name: 'Acme',
          tenant_slug: 'acme',
          tenant_is_active: true,
          member_id: 101,
          member_role: 'admin',
          member_is_active: false,
          active_module_keys: ['shop_order'],
          effective_grants: [],
          tenant_role_id: null,
          is_admin: false,
          permission_version: 2,
          tenant_preference: null,
          member_preference: null,
        },
        error: null,
      });

      const ok = await authStore.silentRebootstrap();
      expect(ok).toBe(true);
      expect(authStore.hasAccess).toBe(false);
    });

    it('TC-2.1-53: malformed freshness.timestamp in sessionStorage triggers freshness RPC', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot({ permissionVersion: 1 }));
      sessionStorageMock.setItem('brandwala.auth.freshness.timestamp', 'not-a-number');

      rpcMock.mockResolvedValueOnce({ data: 1, error: null });

      await authStore.checkFreshness();
      expect(rpcMock).toHaveBeenCalledWith('get_tenant_permission_version', { p_tenant_id: 1 });
    });

    it('TC-2.1-54: concurrent checkFreshness calls are safe and idempotent', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot({ permissionVersion: 1 }));
      sessionStorageMock.setItem(
        'brandwala.auth.freshness.timestamp',
        String(Date.now() - 301_000),
      );

      rpcMock.mockResolvedValue({ data: 1, error: null });

      await Promise.all([authStore.checkFreshness(), authStore.checkFreshness()]);
      expect(authStore.isAuthenticated).toBe(true);
      expect(authStore.permissionVersion).toBe(1);
    });
  });

  describe('E. HTTP Interceptor, Session Expiry (401) & Forbidden (403)', () => {
    it('TC-2.1-30: trackedFetch attaches x-selected-tenant-id and x-selected-customer-group-id for shop', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_admin',
        tenant: { id: 7, name: 'Acme', slug: 'acme', isActive: true },
        member: { ...base.member, role: 'customer_admin', tenantId: 7, customerGroupId: 12 },
        customerGroup: { id: 12, name: 'Buyer Co', isActive: true, accentColor: null },
      });

      fetchMock.mockResolvedValueOnce(new Response(JSON.stringify({ ok: true }), { status: 200 }));

      expect(capturedGlobalFetch.current).not.toBeNull();
      const baseUrl = import.meta.env.VITE_SUPABASE_URL || 'https://example.supabase.co';
      await capturedGlobalFetch.current!(`${baseUrl}/rest/v1/orders`);

      const [, init] = fetchMock.mock.calls[0]!;
      const headers = new Headers((init as RequestInit).headers);
      expect(headers.get('x-selected-tenant-id')).toBe('7');
      expect(headers.get('x-selected-customer-group-id')).toBe('12');
    });

    it('TC-2.1-31: 401 on monitored endpoint refreshes session and retries once with retry header', async () => {
      fetchMock
        .mockResolvedValueOnce(new Response(null, { status: 401 }))
        .mockResolvedValueOnce(new Response(JSON.stringify({ ok: true }), { status: 200 }));

      refreshSessionMock.mockResolvedValueOnce({
        data: { session: { access_token: 'fresh-token' } },
        error: null,
      });
      getSessionMock.mockResolvedValueOnce({
        data: { session: { access_token: 'fresh-token' } },
      });

      const baseUrl = import.meta.env.VITE_SUPABASE_URL || 'https://example.supabase.co';
      const response = await capturedGlobalFetch.current!(`${baseUrl}/rest/v1/orders`);
      expect(response.status).toBe(200);
      expect(fetchMock).toHaveBeenCalledTimes(2);

      const retryHeaders = new Headers((fetchMock.mock.calls[1]![1] as RequestInit).headers);
      expect(retryHeaders.get('Authorization')).toBe('Bearer fresh-token');
      expect(retryHeaders.get('x-brandwala-auth-retry')).toBe('1');
    });

    it('TC-2.1-32: handleUnauthorizedResponse clears access and redirects to scope login', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot({ scope: 'app' }));

      const replaceMock = vi.fn().mockResolvedValue(undefined);
      const mockRouter = {
        currentRoute: {
          value: {
            name: 'admin-orders',
            path: '/app/orders',
            fullPath: '/app/orders',
            params: {},
            query: {},
            meta: {},
          },
        },
        replace: replaceMock,
      } as unknown as Router;

      setAuthSessionRouter(mockRouter);
      await handleUnauthorizedResponse();

      expect(authStore.isAuthenticated).toBe(false);
      expect(signOutMock).toHaveBeenCalled();
      expect(replaceMock).toHaveBeenCalledWith({
        name: 'admin-login-page',
        params: {},
        query: {
          login_error: 'session_expired',
          redirect: '/app/orders',
        },
      });
    });

    it('TC-2.1-33: handleUnauthorizedResponse in shop scope clears shop query cache', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      authStore.saveAccess({
        ...base,
        scope: 'shop',
        matchedRole: 'customer_admin',
        tenant: { id: 1, name: 'Acme', slug: 'acme', isActive: true },
        member: { ...base.member, role: 'customer_admin', customerGroupId: 5 },
        customerGroup: { id: 5, name: 'Buyer Co', isActive: true, accentColor: null },
      });

      const replaceMock = vi.fn().mockResolvedValue(undefined);
      const mockRouter = {
        currentRoute: {
          value: {
            name: 'shop-orders',
            path: '/shop/acme/catalog/orders',
            fullPath: '/shop/acme/catalog/orders',
            params: { tenantSlug: 'acme', shopType: 'catalog' },
            query: {},
            meta: {},
          },
        },
        replace: replaceMock,
      } as unknown as Router;

      setAuthSessionRouter(mockRouter);
      await handleUnauthorizedResponse();

      expect(clearShopOrderQueryCacheMock).toHaveBeenCalled();
      expect(replaceMock).toHaveBeenCalledWith({
        name: 'customer-login-page',
        params: { tenantSlug: 'acme', shopType: 'catalog' },
        query: {
          login_error: 'session_expired',
          redirect: '/shop/acme/catalog/orders',
        },
      });
    });

    it('TC-2.1-34: handleForbiddenResponse deduplicates identical messages within 2000ms', async () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-12-09T12:00:00Z'));

      const make403 = () =>
        new Response(JSON.stringify({ message: 'Forbidden action' }), {
          status: 403,
          headers: { 'Content-Type': 'application/json' },
        });

      await handleForbiddenResponse(make403());
      await handleForbiddenResponse(make403());
      expect(showWarningDialogMock).toHaveBeenCalledTimes(1);

      vi.advanceTimersByTime(2001);
      await handleForbiddenResponse(make403());
      expect(showWarningDialogMock).toHaveBeenCalledTimes(2);
    });

    it('TC-2.1-55: header isolation across app and platform scopes', async () => {
      const authStore = useAuthStore();
      const base = buildAccessSnapshot();
      const baseUrl = import.meta.env.VITE_SUPABASE_URL || 'https://example.supabase.co';

      authStore.saveAccess({
        ...base,
        scope: 'app',
        tenant: { id: 7, name: 'Acme', slug: 'acme', isActive: true },
        member: { ...base.member, tenantId: 7, customerGroupId: 12 },
      });
      fetchMock.mockResolvedValueOnce(new Response('{}', { status: 200 }));
      await capturedGlobalFetch.current!(`${baseUrl}/rest/v1/orders`);

      const appHeaders = new Headers((fetchMock.mock.calls[0]![1] as RequestInit).headers);
      expect(appHeaders.get('x-selected-tenant-id')).toBe('7');
      expect(appHeaders.get('x-selected-customer-group-id')).toBeNull();

      authStore.saveAccess({
        ...base,
        scope: 'platform',
        matchedRole: 'superadmin',
        tenant: null,
        member: { ...base.member, role: 'superadmin', tenantId: null, customerGroupId: null },
      });
      fetchMock.mockResolvedValueOnce(new Response('{}', { status: 200 }));
      await capturedGlobalFetch.current!(`${baseUrl}/rest/v1/tenants`);

      const platformInit = fetchMock.mock.calls[1]![1] as RequestInit | undefined;
      const platformHeaders = new Headers(platformInit?.headers);
      expect(platformHeaders.get('x-selected-tenant-id')).toBeNull();
      expect(platformHeaders.get('x-selected-customer-group-id')).toBeNull();
    });

    it('TC-2.1-56: single-flight tryRefreshSession() under 3 concurrent 401 responses', async () => {
      const baseUrl = import.meta.env.VITE_SUPABASE_URL || 'https://example.supabase.co';
      fetchMock
        .mockResolvedValueOnce(new Response(null, { status: 401 }))
        .mockResolvedValueOnce(new Response(null, { status: 401 }))
        .mockResolvedValueOnce(new Response(null, { status: 401 }))
        .mockResolvedValueOnce(new Response('{}', { status: 200 }))
        .mockResolvedValueOnce(new Response('{}', { status: 200 }))
        .mockResolvedValueOnce(new Response('{}', { status: 200 }));

      refreshSessionMock.mockResolvedValue({
        data: { session: { access_token: 'single-flight-token' } },
        error: null,
      });
      getSessionMock.mockResolvedValue({
        data: { session: { access_token: 'single-flight-token' } },
      });

      const responses = await Promise.all([
        capturedGlobalFetch.current!(`${baseUrl}/rest/v1/a`),
        capturedGlobalFetch.current!(`${baseUrl}/rest/v1/b`),
        capturedGlobalFetch.current!(`${baseUrl}/rest/v1/c`),
      ]);

      expect(responses.map((r) => r.status)).toEqual([200, 200, 200]);
      expect(refreshSessionMock).toHaveBeenCalledTimes(1);
    });

    it('TC-2.1-57: 401 on /functions/v1/ and /storage/v1/ refreshes, while /auth/v1/token is bypassed', async () => {
      const baseUrl = import.meta.env.VITE_SUPABASE_URL || 'https://example.supabase.co';
      fetchMock
        .mockResolvedValueOnce(new Response(null, { status: 401 }))
        .mockResolvedValueOnce(new Response('{}', { status: 200 }))
        .mockResolvedValueOnce(new Response(null, { status: 401 }))
        .mockResolvedValueOnce(new Response('{}', { status: 200 }))
        .mockResolvedValueOnce(new Response(null, { status: 401 }));

      refreshSessionMock.mockResolvedValue({
        data: { session: { access_token: 't1' } },
        error: null,
      });
      getSessionMock.mockResolvedValue({
        data: { session: { access_token: 't1' } },
      });

      expect((await capturedGlobalFetch.current!(`${baseUrl}/functions/v1/fn`)).status).toBe(200);
      expect((await capturedGlobalFetch.current!(`${baseUrl}/storage/v1/object/a`)).status).toBe(
        200,
      );
      expect(refreshSessionMock).toHaveBeenCalledTimes(2);

      const authRes = await capturedGlobalFetch.current!(`${baseUrl}/auth/v1/token`);
      expect(authRes.status).toBe(401);
      expect(refreshSessionMock).toHaveBeenCalledTimes(2);
    });

    it('TC-2.1-58: request already carrying x-brandwala-auth-retry: 1 skips refresh and logs out', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot({ scope: 'app' }));

      const replaceMock = vi.fn().mockResolvedValue(undefined);
      setAuthSessionRouter({
        currentRoute: {
          value: {
            name: 'admin-orders',
            path: '/app/orders',
            fullPath: '/app/orders',
            params: {},
            query: {},
            meta: {},
          },
        },
        replace: replaceMock,
      } as unknown as Router);

      const baseUrl = import.meta.env.VITE_SUPABASE_URL || 'https://example.supabase.co';
      fetchMock.mockResolvedValueOnce(new Response(null, { status: 401 }));

      const res = await capturedGlobalFetch.current!(`${baseUrl}/rest/v1/orders`, {
        headers: { 'x-brandwala-auth-retry': '1' },
      });
      expect(res.status).toBe(401);
      expect(refreshSessionMock).not.toHaveBeenCalled();
    });

    it('TC-2.1-59: 401 while already on a login route does not redirect or nest redirect query', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildAccessSnapshot({ scope: 'app' }));

      const replaceMock = vi.fn().mockResolvedValue(undefined);
      setAuthSessionRouter({
        currentRoute: {
          value: {
            name: 'admin-login-page',
            path: '/app/login',
            fullPath: '/app/login',
            params: {},
            query: {},
            meta: {},
          },
        },
        replace: replaceMock,
      } as unknown as Router);

      await handleUnauthorizedResponse();
      expect(replaceMock).not.toHaveBeenCalled();
      expect(authStore.hasAccess).toBe(false);
    });

    it('TC-2.1-60: 403 deduplication window expiry, distinct messages, and non-JSON fallback', async () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-12-09T14:00:00Z'));

      const make403 = (msg: string) =>
        new Response(JSON.stringify({ message: msg }), {
          status: 403,
          headers: { 'Content-Type': 'application/json' },
        });

      // Distinct messages within 500ms both show
      await handleForbiddenResponse(make403('Error A'));
      vi.advanceTimersByTime(500);
      await handleForbiddenResponse(make403('Error B'));
      expect(showWarningDialogMock).toHaveBeenCalledTimes(2);

      // Same message after > 2000ms shows again
      vi.advanceTimersByTime(2100);
      await handleForbiddenResponse(make403('Error A'));
      expect(showWarningDialogMock).toHaveBeenCalledTimes(3);

      // Non-JSON body falls back gracefully
      await handleForbiddenResponse(new Response('plain text', { status: 403 }));
      expect(showWarningDialogMock).toHaveBeenCalledWith(
        'You do not have permission to perform this action.',
        'Access denied',
      );
    });
  });
});
