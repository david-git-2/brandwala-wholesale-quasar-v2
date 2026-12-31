import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  mockAuthStore,
  mockValidateShopTenantSlug,
  mockGetLastShopTypePath,
  mockGetShopDashboardRouteLocation,
  mockGetShopLoginRouteLocation,
  mockGetShopSelectCompanyRouteLocation,
  mockGetShopTypePathFromRoute,
  mockShowWarningDialog,
} = vi.hoisted(() => ({
  mockAuthStore: {
    isAuthenticated: true,
    hasAccess: true,
    scope: 'shop' as string | null,
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
    customerGroupId: 20 as number | null,
    actorType: 'customer_group_member' as string | null,
    matchedRole: 'customer_admin',
    activeModuleKeys: [] as string[],
    access: { effectiveGrants: [], isAdmin: false },
    member: { role: 'customer_admin' } as { role: string } | null,
    checkFreshness: vi.fn().mockResolvedValue(undefined),
  },
  mockValidateShopTenantSlug: vi.fn(),
  mockGetLastShopTypePath: vi.fn(),
  mockGetShopDashboardRouteLocation: vi.fn(),
  mockGetShopLoginRouteLocation: vi.fn(),
  mockGetShopSelectCompanyRouteLocation: vi.fn(),
  mockGetShopTypePathFromRoute: vi.fn(),
  mockShowWarningDialog: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {},
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => mockAuthStore,
}));

vi.mock('src/modules/workspace/submodules/auth/guards/validateShopTenantSlug', () => ({
  validateShopTenantSlug: mockValidateShopTenantSlug,
}));

vi.mock('src/modules/shop_order/utils/catalogShop', () => ({
  getLastShopTypePath: mockGetLastShopTypePath,
}));

vi.mock('src/modules/tenant/utils/tenantRouteContext', () => ({
  getShopDashboardRouteLocation: mockGetShopDashboardRouteLocation,
  getShopLoginRouteLocation: mockGetShopLoginRouteLocation,
  getShopSelectCompanyRouteLocation: mockGetShopSelectCompanyRouteLocation,
  getShopTypePathFromRoute: mockGetShopTypePathFromRoute,
}));

vi.mock('src/utils/appFeedback', () => ({
  showWarningDialog: mockShowWarningDialog,
}));

import { shopCustomerDashboardGuard } from '../shopCustomerDashboardGuard';

const resetAuthStore = () => {
  mockAuthStore.isAuthenticated = true;
  mockAuthStore.hasAccess = true;
  mockAuthStore.scope = 'shop';
  mockAuthStore.tenantId = 10;
  mockAuthStore.tenantSlug = 'acme';
  mockAuthStore.customerGroupId = 20;
  mockAuthStore.actorType = 'customer_group_member';
  mockAuthStore.member = { role: 'customer_admin' };
};

describe('shopCustomerDashboardGuard', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    resetAuthStore();
    mockValidateShopTenantSlug.mockReturnValue(true);
    mockGetLastShopTypePath.mockReturnValue('catalog');
    mockGetShopTypePathFromRoute.mockReturnValue('catalog');
    mockGetShopLoginRouteLocation.mockImplementation((_to, query) => ({
      name: 'shop-login-page',
      query,
    }));
    mockGetShopSelectCompanyRouteLocation.mockImplementation((_to, query) => ({
      name: 'shop-select-company',
      query,
    }));
    mockGetShopDashboardRouteLocation.mockImplementation((_to, slug, shopType) => ({
      name: 'customer-dashboard',
      params: { tenantSlug: slug, shopType },
    }));
  });

  it('allows access for authenticated customer_group_member with valid role, slug, and shopType', async () => {
    const to = {
      fullPath: '/shop/acme/catalog/dashboard',
      params: { tenantSlug: 'acme', shopType: 'catalog' },
    };

    const result = await shopCustomerDashboardGuard(to);

    expect(result).toBe(true);
    expect(mockAuthStore.checkFreshness).toHaveBeenCalledOnce();
    expect(mockValidateShopTenantSlug).toHaveBeenCalledWith({ authStore: mockAuthStore, to });
  });

  it('allows customer_manager and customer_staff roles', async () => {
    for (const role of ['customer_manager', 'customer_staff']) {
      mockAuthStore.member = { role };
      const result = await shopCustomerDashboardGuard({
        fullPath: '/shop/acme/stock/dashboard',
        params: { tenantSlug: 'acme', shopType: 'stock' },
      });
      expect(result).toBe(true);
    }
  });

  it('redirects unauthenticated users to shop login with redirect query', async () => {
    mockAuthStore.isAuthenticated = false;
    const to = { fullPath: '/shop/acme/catalog/dashboard', params: { tenantSlug: 'acme' } };

    const result = await shopCustomerDashboardGuard(to);

    expect(result).toEqual({
      name: 'shop-login-page',
      query: { redirect: '/shop/acme/catalog/dashboard' },
    });
  });

  it('redirects to shop login when scope is not shop or tenant context is missing', async () => {
    mockAuthStore.scope = 'app';
    const to = { fullPath: '/shop/acme/catalog/dashboard', params: { tenantSlug: 'acme' } };

    expect(await shopCustomerDashboardGuard(to)).toEqual({
      name: 'shop-login-page',
      query: { redirect: '/shop/acme/catalog/dashboard' },
    });

    mockAuthStore.scope = 'shop';
    mockAuthStore.tenantId = null;

    expect(await shopCustomerDashboardGuard(to)).toEqual({
      name: 'shop-login-page',
      query: { redirect: '/shop/acme/catalog/dashboard' },
    });
  });

  it('redirects to select-company route when customerGroupId is missing', async () => {
    mockAuthStore.customerGroupId = null;
    const to = { fullPath: '/shop/acme/catalog/dashboard', params: { tenantSlug: 'acme' } };

    const result = await shopCustomerDashboardGuard(to);

    expect(result).toEqual({
      name: 'shop-select-company',
      query: { redirect: '/shop/acme/catalog/dashboard' },
    });
  });

  it('denies disallowed roles and redirects to shop login', async () => {
    mockAuthStore.member = { role: 'admin' };
    const to = { fullPath: '/shop/acme/catalog/dashboard', params: { tenantSlug: 'acme' } };

    const result = await shopCustomerDashboardGuard(to);

    expect(mockShowWarningDialog).toHaveBeenCalledOnce();
    expect(result).toEqual({
      name: 'shop-login-page',
      query: { redirect: '/shop/acme/catalog/dashboard' },
    });
  });

  it('redirects with no_membership error when actorType is not customer_group_member', async () => {
    mockAuthStore.actorType = 'tenant_member';
    const to = { fullPath: '/shop/acme/catalog/dashboard', params: { tenantSlug: 'acme' } };

    const result = await shopCustomerDashboardGuard(to);

    expect(result).toEqual({
      name: 'shop-login-page',
      query: { login_error: 'no_membership' },
    });
  });

  it('redirects to authStore tenantSlug dashboard when route has no tenantSlug param', async () => {
    mockGetLastShopTypePath.mockReturnValue('stock');
    const to = { fullPath: '/shop/dashboard', params: {} };

    const result = await shopCustomerDashboardGuard(to);

    expect(mockGetLastShopTypePath).toHaveBeenCalledWith(10);
    expect(result).toEqual({
      name: 'customer-dashboard',
      params: { tenantSlug: 'acme', shopType: 'stock' },
    });
  });

  it('returns redirect from validateShopTenantSlug when tenant slug mismatches', async () => {
    const mismatchRedirect = { name: 'customer-dashboard', params: { tenantSlug: 'acme' } };
    mockValidateShopTenantSlug.mockReturnValue(mismatchRedirect);
    const to = { fullPath: '/shop/other/catalog/dashboard', params: { tenantSlug: 'other' } };

    const result = await shopCustomerDashboardGuard(to);

    expect(result).toEqual(mismatchRedirect);
  });

  it('redirects to last shopType when tenantSlug is present but routeShopType is missing', async () => {
    mockGetShopTypePathFromRoute.mockReturnValue(null);
    mockGetLastShopTypePath.mockReturnValue('dropship');
    const to = { fullPath: '/shop/acme/dashboard', params: { tenantSlug: 'acme' } };

    const result = await shopCustomerDashboardGuard(to);

    expect(mockGetLastShopTypePath).toHaveBeenCalledWith(10);
    expect(result).toEqual({
      name: 'customer-dashboard',
      params: { tenantSlug: 'acme', shopType: 'dropship' },
    });
  });
});
