import { beforeEach, describe, expect, it, vi } from 'vitest';

const mockState = vi.hoisted(() => ({
  tenantStore: {
    selectedTenant: { id: 1, parent_id: null } as { id: number; parent_id: number | null } | null,
    items: [{ id: 1, parent_id: null }] as { id: number; parent_id: number | null }[],
    availableAdminTenants: [] as { id: number; parent_id: number | null }[],
    hierarchyChildRefs: [] as { id: number; parent_id: number | null }[],
  },
  authStore: {
    scope: 'app' as 'app' | 'shop' | 'platform' | 'investor' | null,
    tenantId: 1 as number | null,
    customerGroupId: null as number | null,
    matchedRole: 'admin' as
      | 'superadmin'
      | 'admin'
      | 'owner'
      | 'manager'
      | 'staff'
      | 'viewer'
      | 'customer_admin'
      | 'customer_manager'
      | 'customer_staff'
      | null,
    activeModuleKeys: [] as string[],
    tenantSlug: 'acme' as string | null,
    access: {
      effectiveGrants: [] as { module_key: string; action: string }[],
      isAdmin: true,
    } as { effectiveGrants?: { module_key: string; action: string }[]; isAdmin?: boolean } | null,
  },
}));

vi.mock('src/modules/tenant/stores/tenantStore', () => ({
  useTenantStore: () => mockState.tenantStore,
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => mockState.authStore,
}));

import {
  useAppWorkspaceLinks,
  usePlatformWorkspaceLinks,
  useShopWorkspaceLinks,
} from '../useWorkspaceNavigation';

describe('useWorkspaceNavigation', () => {
  beforeEach(() => {
    mockState.tenantStore.selectedTenant = { id: 1, parent_id: null };
    mockState.tenantStore.items = [{ id: 1, parent_id: null }];
    mockState.tenantStore.availableAdminTenants = [];
    mockState.tenantStore.hierarchyChildRefs = [];

    mockState.authStore.scope = 'app';
    mockState.authStore.tenantId = 1;
    mockState.authStore.customerGroupId = null;
    mockState.authStore.matchedRole = 'admin';
    mockState.authStore.activeModuleKeys = [];
    mockState.authStore.tenantSlug = 'acme';
    mockState.authStore.access = { effectiveGrants: [], isAdmin: true };
  });

  describe('usePlatformWorkspaceLinks', () => {
    it('returns platform admin links sorted by weight for superadmin', () => {
      mockState.authStore.scope = 'platform';
      mockState.authStore.matchedRole = 'superadmin';

      const { links } = usePlatformWorkspaceLinks();
      expect(links.value.map((l) => l.title)).toEqual([
        'Dashboard',
        'Feature Catalog',
        'Global Reference',
        'Company',
        'Super Admins',
      ]);
    });

    it('returns empty links for non-superadmin on platform scope', () => {
      mockState.authStore.scope = 'platform';
      mockState.authStore.matchedRole = 'admin';

      const { links } = usePlatformWorkspaceLinks();
      expect(links.value).toEqual([]);
    });
  });

  describe('useShopWorkspaceLinks', () => {
    it('returns Home link with tenantSlug and excludes shop_cart from sidebar nav', () => {
      mockState.authStore.scope = 'shop';
      mockState.authStore.matchedRole = 'customer_admin';
      mockState.authStore.customerGroupId = 7;
      mockState.authStore.tenantSlug = 'brand-x';
      mockState.authStore.activeModuleKeys = ['shop_storefront', 'shop_cart', 'shop_order_mgmt'];
      mockState.authStore.access = {
        isAdmin: false,
        effectiveGrants: [
          { module_key: 'shop_storefront', action: 'view' },
          { module_key: 'shop_cart', action: 'view' },
          { module_key: 'shop_order_mgmt', action: 'view' },
        ],
      };

      const { links } = useShopWorkspaceLinks();
      expect(links.value[0]?.title).toBe('Home');
      expect(links.value[0]?.to).toBe('/shop/brand-x/catalog/dashboard');

      const titles = links.value.map((l) => l.title);
      expect(titles).toContain('Catalog');
      expect(titles).toContain('Orders');
      expect(titles).not.toContain('Cart');
    });

    it('falls back Home link to /shop/login when tenantSlug is null', () => {
      mockState.authStore.scope = 'shop';
      mockState.authStore.matchedRole = 'customer_staff';
      mockState.authStore.customerGroupId = 7;
      mockState.authStore.tenantSlug = null;

      const { links } = useShopWorkspaceLinks();
      expect(links.value[0]?.to).toBe('/shop/login');
    });

    it('groups koba_retail routes under a Koba Retail group in shop scope', () => {
      mockState.authStore.scope = 'shop';
      mockState.authStore.matchedRole = 'customer_admin';
      mockState.authStore.customerGroupId = 7;
      mockState.authStore.activeModuleKeys = ['koba_retail', 'shop_storefront'];
      mockState.authStore.access = {
        isAdmin: false,
        effectiveGrants: [
          { module_key: 'koba_retail', action: 'view' },
          { module_key: 'shop_storefront', action: 'view' },
        ],
      };

      const { links } = useShopWorkspaceLinks();
      const kobaGroup = links.value.find((l) => l.title === 'Koba Retail');
      expect(kobaGroup?.children?.map((c) => c.title)).toEqual(['Cart', 'Orders', 'Products']);
    });
  });

  describe('useAppWorkspaceLinks', () => {
    it('includes base links, hub groups, Settings, and Operating manual (_blank) for admin', () => {
      mockState.authStore.activeModuleKeys = [
        'shop_config',
        'shop_order_mgmt',
        'global_shipment',
        'global_invoice',
        'products',
        'reporting_treasury',
      ];

      const { links } = useAppWorkspaceLinks();
      const titles = links.value.map((l) => l.title);

      expect(titles).toContain('Dashboard');
      expect(titles).toContain('Tasks');
      expect(titles).toContain('Shop & Order');
      expect(titles).toContain('Procurement & Stock');
      expect(titles).toContain('Products');
      expect(titles).toContain('Bills & pays');
      expect(titles).toContain('Reports');
      expect(titles).toContain('Login links');
      expect(titles).toContain('Settings');
      expect(titles).toContain('Operating manual');

      // Weight ordering check: Dashboard (10) < Shop & Order (20) < Procurement (30) < Products (40) < Bills & pays (45) < Reports (50) < Login links (60) < Settings (70) < Operating manual (80)
      expect(titles.indexOf('Dashboard')).toBeLessThan(titles.indexOf('Shop & Order'));
      expect(titles.indexOf('Shop & Order')).toBeLessThan(titles.indexOf('Procurement & Stock'));
      expect(titles.indexOf('Procurement & Stock')).toBeLessThan(titles.indexOf('Products'));
      expect(titles.indexOf('Products')).toBeLessThan(titles.indexOf('Bills & pays'));
      expect(titles.indexOf('Bills & pays')).toBeLessThan(titles.indexOf('Reports'));
      expect(titles.indexOf('Reports')).toBeLessThan(titles.indexOf('Login links'));
      expect(titles.indexOf('Login links')).toBeLessThan(titles.indexOf('Settings'));
      expect(titles.indexOf('Settings')).toBeLessThan(titles.indexOf('Operating manual'));

      const manualLink = links.value.find((l) => l.title === 'Operating manual');
      expect(manualLink?.target).toBe('_blank');
      expect(manualLink?.to).toBe('/operating-manual');
    });

    it('hides Cart inside Koba Retail group for admin roles, but shows it for staff', () => {
      mockState.authStore.activeModuleKeys = ['koba_retail'];
      mockState.authStore.matchedRole = 'admin';
      mockState.authStore.access = { isAdmin: true, effectiveGrants: [] };

      const adminNav = useAppWorkspaceLinks();
      const adminKoba = adminNav.links.value.find((l) => l.title === 'Koba Retail');
      expect(adminKoba?.children?.some((c) => c.title === 'Cart')).toBe(false);

      mockState.authStore.matchedRole = 'staff';
      mockState.authStore.access = {
        isAdmin: false,
        effectiveGrants: [{ module_key: 'koba_retail', action: 'view' }],
      };

      const staffNav = useAppWorkspaceLinks();
      const staffKoba = staffNav.links.value.find((l) => l.title === 'Koba Retail');
      expect(staffKoba?.children?.some((c) => c.title === 'Cart')).toBe(true);
    });

    it('omits Tasks when tenantId is missing and omits Settings for staff without reference access', () => {
      mockState.authStore.tenantId = null;
      mockState.authStore.matchedRole = 'staff';
      mockState.authStore.access = { isAdmin: false, effectiveGrants: [] };

      const { links } = useAppWorkspaceLinks();
      const titles = links.value.map((l) => l.title);
      expect(titles).not.toContain('Tasks');
      expect(titles).not.toContain('Settings');
      expect(titles).toContain('Dashboard');
    });
  });
});
