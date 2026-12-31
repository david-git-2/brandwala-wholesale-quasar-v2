import { beforeEach, describe, expect, it, vi } from 'vitest';

const mockState = vi.hoisted(() => ({
  tenantStore: {
    selectedTenant: null as { id: number; parent_id: number | null } | null,
    items: [] as { id: number; parent_id: number | null }[],
    availableAdminTenants: [] as { id: number; parent_id: number | null }[],
    hierarchyChildRefs: [] as { id: number; parent_id: number | null }[],
  },
  authStore: {
    scope: 'app' as 'app' | 'shop' | 'platform' | 'investor' | null,
    tenantId: 1 as number | null,
    customerGroupId: null as number | null,
    matchedRole: 'staff' as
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
      isAdmin: false,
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
  canAccessModule,
  getAccessibleModuleRoutes,
  hasCustomerGroupContextForScope,
  hasTenantContextForScope,
  resolveModuleAccess,
  useModulePermissions,
} from '../modulePermissions';

describe('modulePermissions', () => {
  beforeEach(() => {
    mockState.tenantStore.selectedTenant = { id: 1, parent_id: null };
    mockState.tenantStore.items = [{ id: 1, parent_id: null }];
    mockState.tenantStore.availableAdminTenants = [];
    mockState.tenantStore.hierarchyChildRefs = [];

    mockState.authStore.scope = 'app';
    mockState.authStore.tenantId = 1;
    mockState.authStore.customerGroupId = null;
    mockState.authStore.matchedRole = 'staff';
    mockState.authStore.activeModuleKeys = [];
    mockState.authStore.tenantSlug = 'acme';
    mockState.authStore.access = { effectiveGrants: [], isAdmin: false };
  });

  describe('context helpers', () => {
    it('validates tenant context only for interactive scopes with finite numeric tenantId', () => {
      expect(hasTenantContextForScope({ scope: 'app', tenantId: 10 })).toBe(true);
      expect(hasTenantContextForScope({ scope: 'shop', tenantId: 0 })).toBe(true);
      expect(hasTenantContextForScope({ scope: 'platform', tenantId: 10 })).toBe(false);
      expect(hasTenantContextForScope({ scope: null, tenantId: 10 })).toBe(false);
      expect(hasTenantContextForScope({ scope: 'app', tenantId: null })).toBe(false);
      expect(hasTenantContextForScope({ scope: 'app', tenantId: Number.NaN })).toBe(false);
      expect(hasTenantContextForScope({ scope: 'app', tenantId: Number.POSITIVE_INFINITY })).toBe(
        false,
      );
    });

    it('requires finite numeric customerGroupId only for shop scope', () => {
      expect(hasCustomerGroupContextForScope({ scope: 'app', customerGroupId: null })).toBe(true);
      expect(hasCustomerGroupContextForScope({ scope: 'platform', customerGroupId: undefined })).toBe(
        true,
      );
      expect(hasCustomerGroupContextForScope({ scope: 'shop', customerGroupId: 5 })).toBe(true);
      expect(hasCustomerGroupContextForScope({ scope: 'shop', customerGroupId: null })).toBe(false);
      expect(hasCustomerGroupContextForScope({ scope: 'shop', customerGroupId: Number.NaN })).toBe(
        false,
      );
    });
  });

  describe('canAccessModule & resolveModuleAccess', () => {
    it('allows superadmin and isAdmin without explicit grants when module is active', () => {
      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'superadmin',
          moduleKey: 'products',
          activeModuleKeys: ['products'],
        }),
      ).toBe(true);

      const adminRes = resolveModuleAccess({
        scope: 'app',
        tenantId: 1,
        role: 'staff',
        isAdmin: true,
        moduleKey: 'products',
        activeModuleKeys: ['products'],
      });
      expect(adminRes.allowed).toBe(true);
      expect(adminRes.roleAllowed).toBe(true);
      expect(adminRes.allowedActions).toEqual(['view']);
    });

    it('denies non-admin users when effectiveGrants are missing or lack the action', () => {
      const noGrants = resolveModuleAccess({
        scope: 'app',
        tenantId: 1,
        role: 'staff',
        moduleKey: 'products',
        activeModuleKeys: ['products'],
        effectiveGrants: null,
      });
      expect(noGrants.allowed).toBe(false);
      expect(noGrants.roleAllowed).toBe(false);
      expect(noGrants.allowedActions).toEqual([]);

      const wrongAction = resolveModuleAccess({
        scope: 'app',
        tenantId: 1,
        role: 'staff',
        moduleKey: 'products',
        activeModuleKeys: ['products'],
        action: 'delete',
        effectiveGrants: [{ module_key: 'products', action: 'view' }],
      });
      expect(wrongAction.allowed).toBe(false);
      expect(wrongAction.allowedActions).toEqual(['view']);
    });

    it('denies access when module is inactive even for superadmin', () => {
      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'superadmin',
          moduleKey: 'products',
          activeModuleKeys: [],
        }),
      ).toBe(false);
    });

    it('supports inherited module activation and grants (people, procurement_demand, product_based_costing, invoice_brand, recipient_profile)', () => {
      // people inherits from customer
      const peopleRes = resolveModuleAccess({
        scope: 'app',
        tenantId: 1,
        role: 'staff',
        moduleKey: 'people',
        activeModuleKeys: ['customer'],
        effectiveGrants: [{ module_key: 'customer', action: 'view' }],
      });
      expect(peopleRes.allowed).toBe(true);
      expect(peopleRes.allowedActions).toEqual(['view']);

      // procurement_demand inherits from global_shipment
      const demandRes = resolveModuleAccess({
        scope: 'app',
        tenantId: 1,
        role: 'staff',
        moduleKey: 'procurement_demand',
        activeModuleKeys: ['global_shipment'],
        effectiveGrants: [{ module_key: 'global_shipment', action: 'view' }],
      });
      expect(demandRes.allowed).toBe(true);
      expect(demandRes.allowedActions).toEqual(['view']);

      // product_based_costing inherits from shop_order_mgmt
      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'staff',
          moduleKey: 'product_based_costing',
          activeModuleKeys: ['shop_order_mgmt'],
          effectiveGrants: [{ module_key: 'shop_order_mgmt', action: 'view' }],
        }),
      ).toBe(true);

      // invoice_brand inherits from global_invoice
      const brandRes = resolveModuleAccess({
        scope: 'app',
        tenantId: 1,
        role: 'staff',
        moduleKey: 'invoice_brand',
        activeModuleKeys: ['global_invoice'],
        effectiveGrants: [{ module_key: 'global_invoice', action: 'edit' }],
        action: 'edit',
      });
      expect(brandRes.allowed).toBe(true);
      expect(brandRes.allowedActions).toEqual(['edit']);

      // recipient_profile inherits from sales_invoice
      const recipientRes = resolveModuleAccess({
        scope: 'app',
        tenantId: 1,
        role: 'staff',
        moduleKey: 'recipient_profile',
        activeModuleKeys: ['sales_invoice'],
        effectiveGrants: [{ module_key: 'sales_invoice', action: 'view' }],
      });
      expect(recipientRes.allowed).toBe(true);
    });

    it('enforces child-tenant restrictions on procurement, investor, cashbook, and invoice_brand', () => {
      mockState.tenantStore.selectedTenant = { id: 2, parent_id: 1 };
      mockState.tenantStore.items = [
        { id: 1, parent_id: null },
        { id: 2, parent_id: 1 },
      ];

      // Blocked on child: global_shipment, cashbook, invoice_brand, investor_capital
      for (const blockedKey of [
        'global_shipment',
        'procurement_demand',
        'cashbook',
        'invoice_brand',
        'investor_capital',
        'investor_profiles',
        'investor_portal',
      ] as const) {
        expect(
          canAccessModule({
            scope: 'app',
            tenantId: 2,
            role: 'superadmin',
            moduleKey: blockedKey,
            activeModuleKeys: [blockedKey, 'global_shipment'],
          }),
        ).toBe(false);
        expect(
          resolveModuleAccess({
            scope: 'app',
            tenantId: 2,
            role: 'superadmin',
            moduleKey: blockedKey,
            activeModuleKeys: [blockedKey, 'global_shipment'],
          }).allowed,
        ).toBe(false);
      }

      // global_stock on child: view allowed, edit denied
      const stockView = resolveModuleAccess({
        scope: 'app',
        tenantId: 2,
        role: 'staff',
        moduleKey: 'global_stock',
        activeModuleKeys: ['global_stock'],
        action: 'view',
        effectiveGrants: [
          { module_key: 'global_stock', action: 'view' },
          { module_key: 'global_stock', action: 'edit' },
        ],
      });
      expect(stockView.allowed).toBe(true);
      expect(stockView.allowedActions).toEqual(['view']);

      const stockEdit = resolveModuleAccess({
        scope: 'app',
        tenantId: 2,
        role: 'staff',
        moduleKey: 'global_stock',
        activeModuleKeys: ['global_stock'],
        action: 'edit',
        effectiveGrants: [
          { module_key: 'global_stock', action: 'view' },
          { module_key: 'global_stock', action: 'edit' },
        ],
      });
      expect(stockEdit.allowed).toBe(false);
      expect(stockEdit.roleAllowed).toBe(false);

      // inventory is allowed on child tenant
      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 2,
          role: 'superadmin',
          moduleKey: 'inventory',
          activeModuleKeys: ['inventory'],
        }),
      ).toBe(true);

      // billing_profile is allowed on child tenant
      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 2,
          role: 'superadmin',
          moduleKey: 'billing_profile',
          activeModuleKeys: ['billing_profile'],
        }),
      ).toBe(true);
    });

    it('blocks inventory and billing_profile on parent company tenant', () => {
      mockState.tenantStore.selectedTenant = { id: 1, parent_id: null };

      expect(
        canAccessModule({
          scope: 'app',
          tenantId: 1,
          role: 'superadmin',
          moduleKey: 'inventory',
          activeModuleKeys: ['inventory'],
        }),
      ).toBe(false);

      expect(
        resolveModuleAccess({
          scope: 'app',
          tenantId: 1,
          role: 'superadmin',
          moduleKey: 'billing_profile',
          activeModuleKeys: ['billing_profile'],
        }).allowed,
      ).toBe(false);
    });
  });

  describe('getAccessibleModuleRoutes', () => {
    it('returns empty array for non-interactive scopes', () => {
      expect(
        getAccessibleModuleRoutes({
          scope: 'platform',
          tenantId: 1,
          role: 'superadmin',
          activeModuleKeys: ['products'],
        }),
      ).toEqual([]);
      expect(
        getAccessibleModuleRoutes({
          scope: null,
          tenantId: 1,
          role: 'superadmin',
          activeModuleKeys: ['products'],
        }),
      ).toEqual([]);
    });

    it('returns accessible app routes in MODULE_REGISTRY order (including derived people route)', () => {
      const routes = getAccessibleModuleRoutes({
        scope: 'app',
        tenantId: 1,
        role: 'superadmin',
        activeModuleKeys: ['cashbook', 'products', 'global_invoice'],
      });
      expect(routes.map((r) => r.moduleKey)).toEqual([
        'products',
        'global_invoice',
        'people',
        'cashbook',
      ]);
    });

    it('requires customerGroupId for shop scope routes', () => {
      const withoutGroup = getAccessibleModuleRoutes({
        scope: 'shop',
        tenantId: 1,
        customerGroupId: null,
        role: 'customer_admin',
        activeModuleKeys: ['shop_storefront'],
        tenantSlug: 'acme',
        effectiveGrants: [{ module_key: 'shop_storefront', action: 'view' }],
      });
      expect(withoutGroup).toEqual([]);

      const withGroup = getAccessibleModuleRoutes({
        scope: 'shop',
        tenantId: 1,
        customerGroupId: 9,
        role: 'customer_admin',
        activeModuleKeys: ['shop_storefront'],
        tenantSlug: 'acme',
        effectiveGrants: [{ module_key: 'shop_storefront', action: 'view' }],
      });
      expect(withGroup).toHaveLength(1);
      expect(withGroup[0]?.to).toBe('/shop/acme/catalog/browse');
    });
  });

  describe('useModulePermissions composable', () => {
    it('delegates to authStore state for hasModuleAccess, getModuleAccess, and accessibleModuleRoutes', () => {
      mockState.authStore.activeModuleKeys = ['products', 'cashbook'];
      mockState.authStore.access = {
        effectiveGrants: [{ module_key: 'products', action: 'view' }],
        isAdmin: false,
      };

      const { accessibleModuleRoutes, hasModuleAccess, getModuleAccess } = useModulePermissions();

      expect(hasModuleAccess('products')).toBe(true);
      expect(hasModuleAccess('cashbook')).toBe(false);
      expect(getModuleAccess('products').allowed).toBe(true);
      expect(accessibleModuleRoutes.value.map((r) => r.moduleKey)).toEqual(['products']);
    });
  });
});
