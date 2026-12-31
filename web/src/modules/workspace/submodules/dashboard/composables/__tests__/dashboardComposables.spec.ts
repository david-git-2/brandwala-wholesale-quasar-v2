import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ref, unref } from 'vue';
import type { ShopType } from 'src/modules/shop_order/types';
import type { DashboardSlot, ResolvedDashboardSlots } from '../../types/dashboardSlot';

const {
  mockRoute,
  mockUseQuery,
  mockGetCustomerDashboardSummary,
  mockListCustomerShopOrders,
  mockFetchAllCustomerShopOrdersPages,
  mockAuthStore,
  mockTenantStore,
  mockHasModuleAccess,
  mockResolveDashboardSlots,
} = vi.hoisted(() => ({
  mockRoute: {
    params: { tenantSlug: 'brand-a' } as Record<string, unknown>,
  },
  mockUseQuery: vi.fn((options) => options),
  mockGetCustomerDashboardSummary: vi.fn(),
  mockListCustomerShopOrders: vi.fn(),
  mockFetchAllCustomerShopOrdersPages: vi.fn(),
  mockAuthStore: {
    scope: 'app' as string | null,
    tenantSlug: 'brand-a' as string | null,
  },
  mockTenantStore: {
    selectedTenant: { id: 1, parent_id: null } as { id: number; parent_id: number | null } | null,
  },
  mockHasModuleAccess: vi.fn(() => true),
  mockResolveDashboardSlots: vi.fn<() => ResolvedDashboardSlots>(),
}));

vi.mock('vue-router', () => ({
  useRoute: () => mockRoute,
}));

vi.mock('@tanstack/vue-query', () => ({
  useQuery: mockUseQuery,
}));

vi.mock('../../repositories/customerDashboardRepository', () => ({
  customerDashboardRepository: {
    getCustomerDashboardSummary: mockGetCustomerDashboardSummary,
  },
}));

vi.mock('src/modules/shop_order/repositories/shopOrderRepository', () => ({
  shopOrderRepository: {
    listCustomerShopOrders: mockListCustomerShopOrders,
  },
}));

vi.mock('src/modules/shop_order/utils/customerOrdersPagination', () => ({
  fetchAllCustomerShopOrdersPages: mockFetchAllCustomerShopOrdersPages,
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => mockAuthStore,
}));

vi.mock('src/modules/tenant/stores/tenantStore', () => ({
  useTenantStore: () => mockTenantStore,
}));

vi.mock('src/modules/workspace/submodules/navigation/modulePermissions', () => ({
  useModulePermissions: () => ({
    hasModuleAccess: mockHasModuleAccess,
  }),
}));

vi.mock('../../registry/dashboardSlotRegistry', () => ({
  resolveDashboardSlots: mockResolveDashboardSlots,
}));

import { useAppDashboardRoutes } from '../useAppDashboardRoutes';
import {
  customerDashboardQueryKeys,
  useCustomerDashboardQuery,
} from '../useCustomerDashboardQuery';
import { useCustomerShopPortalStatsQuery } from '../useCustomerShopPortalStatsQuery';
import { useDashboardSlots } from '../useDashboardSlots';

describe('useAppDashboardRoutes', () => {
  beforeEach(() => {
    mockRoute.params = { tenantSlug: 'brand-a' };
  });

  it('uses route tenantSlug by default and builds app-scoped route locations', () => {
    const routes = useAppDashboardRoutes();

    expect(routes.tenantSlug.value).toBe('brand-a');
    expect(routes.procurementStockList()).toEqual({
      name: 'app-procurement-stock-list',
      params: { tenantSlug: 'brand-a' },
    });
    expect(routes.procurementShipmentDetails(42)).toEqual({
      name: 'app-procurement-shipment-details',
      params: { tenantSlug: 'brand-a', id: 42 },
    });
    expect(routes.shopOrders({ status: 'pending' })).toEqual({
      name: 'app-shop-orders-page',
      params: { tenantSlug: 'brand-a' },
      query: { status: 'pending' },
    });
    expect(routes.shopOrdersDropship()).toEqual({
      name: 'app-shop-orders-page',
      params: { tenantSlug: 'brand-a' },
      query: { shopType: 'dropship' },
    });
    expect(routes.billDetail(99)).toEqual({
      name: 'app-bill-detail-page',
      params: { tenantSlug: 'brand-a', billId: '99' },
    });
    expect(routes.bills()).toEqual({
      name: 'app-bills-page',
      params: { tenantSlug: 'brand-a' },
    });
    expect(routes.tasks()).toEqual({
      name: 'app-tasks',
      params: { tenantSlug: 'brand-a' },
    });
  });

  it('supports tenantSlugOverride and omits tenantSlug param when empty', () => {
    const overridden = useAppDashboardRoutes('custom-slug');
    expect(overridden.tenantSlug.value).toBe('custom-slug');
    expect(overridden.financeReports()).toEqual({
      name: 'app-finance-reports-page',
      params: { tenantSlug: 'custom-slug' },
    });

    mockRoute.params = {};
    const noSlug = useAppDashboardRoutes();
    expect(noSlug.tenantSlug.value).toBe('');
    expect(noSlug.capitalLedger()).toEqual({
      name: 'app-capital-ledger-page',
      params: {},
    });
  });
});

describe('useCustomerDashboardQuery', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('builds deterministic query keys', () => {
    expect(customerDashboardQueryKeys.summary(10, 'catalog')).toEqual([
      'customer',
      'dashboard',
      { tenantId: 10, shopType: 'catalog' },
    ]);
  });

  it('disables query and returns null from queryFn when tenantId or shopType is missing', async () => {
    const tenantId = ref<number | null>(null);
    const shopType = ref<ShopType | null>('catalog');

    const opts = useCustomerDashboardQuery(tenantId, shopType) as unknown as {
      queryKey: { value: unknown };
      enabled: { value: boolean };
      staleTime: number;
      queryFn: () => Promise<unknown>;
    };

    expect(opts.enabled.value).toBe(false);
    expect(opts.staleTime).toBe(60_000);
    expect(opts.queryKey.value).toEqual([
      'customer',
      'dashboard',
      { tenantId: 0, shopType: 'catalog' },
    ]);
    await expect(opts.queryFn()).resolves.toBeNull();
    expect(mockGetCustomerDashboardSummary).not.toHaveBeenCalled();

    tenantId.value = 5;
    shopType.value = null;
    expect(opts.enabled.value).toBe(false);
    await expect(opts.queryFn()).resolves.toBeNull();
  });

  it('enables query and delegates to customerDashboardRepository when inputs are valid', async () => {
    const tenantId = ref<number | null>(5);
    const shopType = ref<ShopType | null>('stock');
    const summary = { tenant_id: 5 };
    mockGetCustomerDashboardSummary.mockResolvedValue(summary);

    const opts = useCustomerDashboardQuery(tenantId, shopType) as unknown as {
      enabled: { value: boolean };
      queryFn: () => Promise<unknown>;
    };

    expect(opts.enabled.value).toBe(true);
    await expect(opts.queryFn()).resolves.toEqual(summary);
    expect(mockGetCustomerDashboardSummary).toHaveBeenCalledWith(5, 'stock');
  });
});

describe('useCustomerShopPortalStatsQuery', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('disables query and returns empty array when tenantId or shopType is missing', async () => {
    const tenantId = ref<number | null>(null);
    const shopType = ref<ShopType | null>('catalog');

    const opts = useCustomerShopPortalStatsQuery(tenantId, shopType) as unknown as {
      queryKey: { value: unknown[] };
      enabled: { value: boolean };
      queryFn: () => Promise<unknown>;
    };

    expect(opts.enabled.value).toBe(false);
    expect(opts.queryKey.value.at(-1)).toBe('portalStats');
    await expect(opts.queryFn()).resolves.toEqual([]);
    expect(mockFetchAllCustomerShopOrdersPages).not.toHaveBeenCalled();
  });

  it('fetches paginated customer shop orders when enabled', async () => {
    const tenantId = ref<number | null>(15);
    const shopType = ref<ShopType | null>('dropship');
    mockListCustomerShopOrders.mockResolvedValue([{ id: 1, shop_id: 3, status: 'priced' }]);
    mockFetchAllCustomerShopOrdersPages.mockImplementation(
      async (fetchPage: (offset: number) => Promise<unknown>) => fetchPage(0),
    );

    const opts = useCustomerShopPortalStatsQuery(tenantId, shopType) as unknown as {
      enabled: { value: boolean };
      queryFn: () => Promise<unknown>;
    };

    expect(opts.enabled.value).toBe(true);
    const res = await opts.queryFn();
    expect(res).toEqual([{ id: 1, shop_id: 3, status: 'priced' }]);
    expect(mockListCustomerShopOrders).toHaveBeenCalledWith(15, {
      shopType: 'dropship',
      offset: 0,
    });
  });
});

describe('useDashboardSlots', () => {
  const makeSlot = (overrides: Partial<DashboardSlot>): DashboardSlot => ({
    id: 'mod.slot',
    scopes: ['app'],
    moduleKey: 'global_stock',
    parentGroupKey: 'global_stock',
    kind: 'section',
    title: 'Slot',
    icon: 'ph ph-cube',
    order: 1,
    ...overrides,
  });

  beforeEach(() => {
    vi.clearAllMocks();
    mockAuthStore.scope = 'app';
    mockAuthStore.tenantSlug = 'brand-a';
    mockTenantStore.selectedTenant = { id: 1, parent_id: null };
  });

  it('passes parent/child/null workspaceKind to resolveDashboardSlots and splits actionSlots vs stories', () => {
    const actionSlot = makeSlot({ id: 'stock.actions', kind: 'section', order: 2 });
    const earlierAction = makeSlot({ id: 'shop.actions', kind: 'attention', order: 1 });
    const storyHighWeight = makeSlot({ id: 'thrift.story', kind: 'stat', order: 1 });
    const storyLowWeight = makeSlot({ id: 'stock.story', kind: 'section', order: 5 });
    const tileSlot = makeSlot({ id: 'stock.shortcut', kind: 'shortcut', order: 0 });

    mockResolveDashboardSlots.mockReturnValue({
      primaries: [tileSlot],
      groups: [
        {
          parentGroupKey: 'thrift',
          title: 'Thrift',
          icon: 'ph ph-tag',
          weight: 50,
          slots: [storyHighWeight],
        },
        {
          parentGroupKey: 'global_stock',
          title: 'Stock',
          icon: 'ph ph-cube',
          weight: 1,
          slots: [actionSlot, earlierAction, storyLowWeight, tileSlot],
        },
      ],
    });

    const result = useDashboardSlots();

    expect(unref(result.isEmpty)).toBe(false);
    expect(unref(result.tenantSlug)).toBe('brand-a');
    expect(mockResolveDashboardSlots).toHaveBeenCalledWith(
      expect.objectContaining({
        scope: 'app',
        workspaceKind: 'parent',
      }),
    );

    expect(result.actionSlots.value.map((s) => s.id)).toEqual(['shop.actions', 'stock.actions']);
    expect(result.stories.value.map((s) => s.id)).toEqual(['stock.story', 'thrift.story']);
  });

  it('reports child workspaceKind when parent_id is set and empty state when no slots resolve', () => {
    mockTenantStore.selectedTenant = { id: 2, parent_id: 1 };
    mockAuthStore.tenantSlug = null;
    mockResolveDashboardSlots.mockReturnValue({ primaries: [], groups: [] });

    const result = useDashboardSlots();

    expect(result.isEmpty.value).toBe(true);
    expect(result.tenantSlug.value).toBeUndefined();
    expect(mockResolveDashboardSlots).toHaveBeenCalledWith(
      expect.objectContaining({
        workspaceKind: 'child',
      }),
    );
  });

  it('passes null workspaceKind when no tenant is selected', () => {
    mockTenantStore.selectedTenant = null;
    mockResolveDashboardSlots.mockReturnValue({ primaries: [], groups: [] });

    const result = useDashboardSlots();
    expect(result.isEmpty.value).toBe(true);
    expect(mockResolveDashboardSlots).toHaveBeenCalledWith(
      expect.objectContaining({
        workspaceKind: null,
      }),
    );
  });
});
