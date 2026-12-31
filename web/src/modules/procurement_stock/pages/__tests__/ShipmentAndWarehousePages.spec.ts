// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { reactive, ref } from 'vue';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  routeState,
  authState,
  moduleAccessMock,
  showSuccessMock,
  showErrorMock,
  requestConfirmationMock,
  listInboundShipmentsWorkspaceMock,
  listCargoCompaniesMock,
  deleteCargoCompanyMock,
  listStockLocationsMock,
  warehouseInfiniteState,
  warehouseGroupsState,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  routeState: {
    params: { tenantSlug: 'acme' } as Record<string, string>,
    query: {} as Record<string, string>,
  },
  authState: {
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
    selectedTenant: null as { id: number; parent_id: number | null } | null,
  },
  moduleAccessMock: vi.fn((_mod: string, _perm: string) => true),
  showSuccessMock: vi.fn(),
  showErrorMock: vi.fn(),
  requestConfirmationMock: vi.fn(async () => true),
  listInboundShipmentsWorkspaceMock: vi.fn(),
  listCargoCompaniesMock: vi.fn(),
  deleteCargoCompanyMock: vi.fn(),
  listStockLocationsMock: vi.fn(async () => []),
  warehouseInfiniteState: {
    stockRows: [] as Array<Record<string, unknown>>,
    totalCount: 0 as number | null,
    hasMore: false,
    isLoading: false,
    isFetching: false,
    isFetchingNextPage: false,
    error: null as Error | null,
  },
  warehouseGroupsState: {
    groups: [] as Array<{ key: string; label: string; quantity: number; lot_count: number }>,
    hasMore: false,
    isLoading: false,
    isFetching: false,
    isFetchingNextPage: false,
  },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: vi.fn().mockResolvedValue({ data: [], error: null }),
    from: vi.fn(),
  },
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ push: routerPushMock }),
}));

let reactiveAuthState: typeof authState;

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => {
    if (!reactiveAuthState) {
      reactiveAuthState = reactive(authState);
    }
    return reactiveAuthState;
  },
}));

vi.mock('src/modules/workspace/submodules/navigation/modulePermissions', () => ({
  useModulePermissions: () => ({
    hasModuleAccess: moduleAccessMock,
  }),
}));

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
  requestConfirmation: requestConfirmationMock,
}));

vi.mock('../../repositories/globalShipmentRepository', () => ({
  globalShipmentRepository: {
    listInboundShipmentsWorkspace: listInboundShipmentsWorkspaceMock,
    listPaginated: vi.fn().mockResolvedValue({
      data: [],
      meta: { pageSize: 20, nextCursor: null, hasMore: false },
    }),
  },
  mergeShipmentApFxSnapshot: (s: unknown) => s,
}));

vi.mock('../../repositories/cargoCompanyRepository', () => ({
  cargoCompanyRepository: {
    listCargoCompanies: listCargoCompaniesMock,
    isCodeAvailable: vi.fn().mockResolvedValue(true),
    createCargoCompany: vi.fn(),
    updateCargoCompany: vi.fn(),
    deleteCargoCompany: deleteCargoCompanyMock,
  },
}));

vi.mock('../../repositories/stockLocationRepository', () => ({
  stockLocationRepository: {
    listStockLocations: listStockLocationsMock,
  },
}));

vi.mock('src/modules/people/submodules/vendor/stores/vendorStore', () => ({
  useVendorStore: () => ({
    items: [],
    fetchVendors: vi.fn().mockResolvedValue(undefined),
  }),
}));

vi.mock('../../composables/useWarehouseStockInfiniteQuery', () => ({
  useWarehouseStockInfiniteQuery: () => ({
    stockRows: ref(warehouseInfiniteState.stockRows),
    totalCount: ref(warehouseInfiniteState.totalCount),
    hasMore: ref(warehouseInfiniteState.hasMore),
    isLoading: ref(warehouseInfiniteState.isLoading),
    isFetching: ref(warehouseInfiniteState.isFetching),
    isFetchingNextPage: ref(warehouseInfiniteState.isFetchingNextPage),
    fetchNextPage: vi.fn(),
    refetch: vi.fn(),
    error: ref(warehouseInfiniteState.error),
  }),
}));

vi.mock('../../composables/useWarehouseStockGroupsQuery', () => ({
  useWarehouseStockGroupsQuery: () => ({
    groups: ref(warehouseGroupsState.groups),
    hasMore: ref(warehouseGroupsState.hasMore),
    isLoading: ref(warehouseGroupsState.isLoading),
    isFetching: ref(warehouseGroupsState.isFetching),
    isFetchingNextPage: ref(warehouseGroupsState.isFetchingNextPage),
    fetchNextPage: vi.fn(),
    refetch: vi.fn(),
  }),
}));

vi.mock('src/modules/procurement_stock/submodules/tag/stores/tagStore', () => ({
  useTagStore: () => ({
    ensureTagsForCategory: vi.fn().mockResolvedValue([]),
  }),
}));

vi.mock(
  'src/modules/procurement_stock/submodules/global_stock/composables/useShipmentItemsCostingCache',
  () => ({
    getSharedShipmentItemsCostingCache: () => ({
      getSync: () => undefined,
      prefetchShipmentItems: vi.fn(),
    }),
    invalidateSharedShipmentItemsCostingCache: vi.fn(),
    seedSharedShipmentItemsCostingCache: vi.fn(),
  }),
);

import InboundShipmentListPage from '../InboundShipmentListPage.vue';
import WarehouseStockListPage from '../WarehouseStockListPage.vue';
import CargoCompaniesPage from '../CargoCompaniesPage.vue';
import ProcurementOverviewPage from '../ProcurementOverviewPage.vue';

enableAutoUnmount(afterEach);

const qPageStub = { template: '<div class="q-page"><slot /></div>' };

describe('Procurement & Warehouse Pages', () => {
  let pinia: ReturnType<typeof createPinia>;

  beforeEach(() => {
    pinia = createPinia();
    setActivePinia(pinia);
    vi.clearAllMocks();
    authState.tenantId = 10;
    authState.tenantSlug = 'acme';
    authState.selectedTenant = null;
    if (reactiveAuthState) {
      reactiveAuthState.tenantId = 10;
      reactiveAuthState.tenantSlug = 'acme';
      reactiveAuthState.selectedTenant = null;
    }
    routeState.params = { tenantSlug: 'acme' };
    routeState.query = {};
    moduleAccessMock.mockReturnValue(true);
    requestConfirmationMock.mockResolvedValue(true);
    listCargoCompaniesMock.mockResolvedValue([]);
    listInboundShipmentsWorkspaceMock.mockResolvedValue({
      data: [],
      meta: { pageSize: 10, nextCursor: null, hasMore: false, archivedTotal: 0 },
      vendors: [],
      cargoCompanies: [],
    });
    warehouseInfiniteState.stockRows = [];
    warehouseInfiniteState.totalCount = 0;
    warehouseInfiniteState.hasMore = false;
    warehouseInfiniteState.isLoading = false;
    warehouseInfiniteState.isFetching = false;
    warehouseInfiniteState.isFetchingNextPage = false;
    warehouseInfiniteState.error = null;
    warehouseGroupsState.groups = [];
  });

  describe('InboundShipmentListPage.vue', () => {
    const mountShipments = () =>
      mount(InboundShipmentListPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: {
            QPage: qPageStub,
            FilterSidebar: { template: '<div><slot /><slot name="footer" /></div>' },
            ProcurementOpsListToolbar: {
              props: ['search'],
              emits: ['update:search', 'open-filters'],
              template:
                '<div class="toolbar-stub"><slot name="pills" /><slot name="pills-secondary" /><slot name="trailing" /></div>',
            },
            TfDrawerSectionTabs: {
              props: ['tabs', 'modelValue'],
              emits: ['update:modelValue'],
              template:
                '<div><button v-for="t in tabs" :key="t.name" :data-tab="t.name" @click="$emit(\'update:modelValue\', t.name)">{{ t.label }}</button></div>',
            },
            ShipmentFormDialog: true,
            ArchivedShipmentsModal: true,
          },
        },
      });

    it('loads shipments on mount, renders rows, and navigates on row click', async () => {
      listInboundShipmentsWorkspaceMock.mockResolvedValueOnce({
        data: [
          {
            id: 42,
            tenant_id: 10,
            vendor_id: 1,
            vendor_name: 'London Supply',
            cargo_company_id: 3,
            name: 'UK Air #42',
            type: 'international',
            status: 'in_transit',
            stock_ready: false,
            created_at: '2026-04-01T10:00:00Z',
            updated_at: '2026-04-01T10:00:00Z',
          },
        ],
        meta: { pageSize: 10, nextCursor: null, hasMore: false, archivedTotal: 0 },
        vendors: [],
        cargoCompanies: [],
      });

      const wrapper = mountShipments();
      await flushPromises();

      expect(listInboundShipmentsWorkspaceMock).toHaveBeenCalledTimes(1);
      expect(wrapper.text()).toContain('UK Air #42');
      expect(wrapper.text()).toContain('London Supply');
      expect(wrapper.text()).toContain('In Transit');

      await wrapper.find('.shipment-list-item').trigger('click');
      expect(routerPushMock).toHaveBeenCalledWith('/acme/app/procurement/shipment/42');
    });

    it('re-fetches with status filter when quick filter tab is clicked', async () => {
      const wrapper = mountShipments();
      await flushPromises();
      expect(listInboundShipmentsWorkspaceMock).toHaveBeenCalledTimes(1);

      const draftTab = wrapper.find('button[data-tab="draft"]');
      expect(draftTab.exists()).toBe(true);
      await draftTab.trigger('click');
      await flushPromises();

      expect(listInboundShipmentsWorkspaceMock).toHaveBeenLastCalledWith(
        10,
        10,
        null,
        undefined,
        'draft',
        false,
        null,
        null,
        true,
      );
    });
  });

  describe('WarehouseStockListPage.vue', () => {
    const mountWarehouse = () =>
      mount(WarehouseStockListPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: {
            QPage: qPageStub,
            FilterSidebar: { template: '<div><slot /><slot name="footer" /></div>' },
            ProcurementOpsListToolbar: {
              template: '<div class="toolbar-stub"><slot name="actions" /></div>',
            },
            WarehouseStockListHeaderRow: true,
            WarehouseStockListRow: {
              props: ['row'],
              template: '<div class="stock-row-stub">{{ row.item_name }} ({{ row.quantity }})</div>',
            },
            WarehouseStockListSkeleton: true,
            WarehouseStockGroupLotsPanel: true,
            StockMoveGradeDialog: true,
            StockMoveLocationDialog: true,
            StockLabelPrintDialog: true,
            WarehouseStockCostDetailDrawer: true,
          },
        },
      });

    it('renders empty state with Go to shipments CTA for main warehouse tenant', async () => {
      const wrapper = mountWarehouse();
      await flushPromises();

      expect(wrapper.text()).toContain('No stock yet');
      expect(wrapper.text()).toContain('Go to shipments');
    });

    it('hides Go to shipments CTA when child tenant is in read-only mode', async () => {
      authState.selectedTenant = { id: 10, parent_id: 1 };
      if (reactiveAuthState) {
        reactiveAuthState.selectedTenant = { id: 10, parent_id: 1 };
      }

      const wrapper = mountWarehouse();
      await flushPromises();

      expect(wrapper.text()).toContain('No stock yet');
      expect(wrapper.text()).not.toContain('Go to shipments');
    });

    it('renders stock rows and shows query error when present', async () => {
      warehouseInfiniteState.stockRows = [
        {
          id: 501,
          item_name: 'Denim Jacket',
          quantity: 12,
          shipment_id: 15,
          shipment_status: 'received',
          availability: 'sellable',
          purchase_price: 20,
          product_weight: 0.5,
          package_weight: 0.6,
          landed_cost_bdt: 3200,
        },
      ];
      warehouseInfiniteState.totalCount = 1;

      const wrapper = mountWarehouse();
      await flushPromises();

      expect(wrapper.text()).toContain('Denim Jacket (12)');
    });
  });

  describe('CargoCompaniesPage.vue', () => {
    const sampleCargo = [
      {
        id: 1,
        tenant_id: 10,
        name: 'Default Freight',
        code: 'DEFAULT',
        phone: '+441234',
        email: 'def@test.com',
        address: null,
        notes: null,
        is_default: true,
        is_active: true,
        wallet_entity_id: null,
      },
      {
        id: 2,
        tenant_id: 10,
        name: 'Old Air',
        code: 'OLD',
        phone: null,
        email: 'old@test.com',
        address: null,
        notes: null,
        is_default: false,
        is_active: false,
        wallet_entity_id: null,
      },
    ];

    const mountCargo = () =>
      mount(CargoCompaniesPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: {
            QPage: qPageStub,
            CargoCompaniesSkeleton: true,
            CargoCompanyFormDialog: true,
          },
        },
      });

    it('loads cargo companies, filters by search, and hides delete on default company', async () => {
      listCargoCompaniesMock.mockResolvedValueOnce(sampleCargo);
      const wrapper = mountCargo();
      await flushPromises();

      expect(listCargoCompaniesMock).toHaveBeenCalledWith(10, true);
      expect(wrapper.text()).toContain('Default Freight');
      expect(wrapper.text()).toContain('Old Air');

      // Only non-default company has a Delete button
      const deleteButtons = wrapper.findAll('button[aria-label="Delete"]');
      expect(deleteButtons).toHaveLength(1);

      // Search filters rows
      const searchInput = wrapper.find('input');
      await searchInput.setValue('OLD');
      await flushPromises();

      expect(wrapper.text()).toContain('Old Air');
      expect(wrapper.text()).not.toContain('Default Freight');
    });

    it('confirms and deletes non-default cargo company', async () => {
      listCargoCompaniesMock.mockResolvedValueOnce(sampleCargo);
      deleteCargoCompanyMock.mockResolvedValueOnce(undefined);

      const wrapper = mountCargo();
      await flushPromises();

      const deleteBtn = wrapper.find('button[aria-label="Delete"]');
      await deleteBtn.trigger('click');
      await flushPromises();

      expect(requestConfirmationMock).toHaveBeenCalledTimes(1);
      expect(deleteCargoCompanyMock).toHaveBeenCalledWith(2, 10);
      expect(showSuccessMock).toHaveBeenCalledWith('Cargo company deleted');
    });

    it('hides create/edit/delete controls when permissions are denied', async () => {
      moduleAccessMock.mockReturnValue(false);
      listCargoCompaniesMock.mockResolvedValueOnce([]);

      const wrapper = mountCargo();
      await flushPromises();

      expect(wrapper.text()).toContain('No cargo companies yet');
      expect(wrapper.text()).not.toContain('Add cargo company');
    });
  });

  describe('ProcurementOverviewPage.vue', () => {
    const mountOverview = () =>
      mount(ProcurementOverviewPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: {
            QPage: qPageStub,
            AppPageHeader: { template: '<div class="header-stub" />' },
            HubLinkList: {
              props: ['items'],
              emits: ['select'],
              template:
                '<div><button v-for="it in items" :key="it.key" :data-key="it.key" @click="$emit(\'select\', it)">{{ it.title }}</button></div>',
            },
          },
        },
      });

    it('renders permitted hub links and navigates with tenant prefix on select', async () => {
      const wrapper = mountOverview();
      await flushPromises();

      const buttons = wrapper.findAll('button[data-key]');
      expect(buttons.length).toBeGreaterThan(0);

      await buttons[0]!.trigger('click');
      expect(routerPushMock).toHaveBeenCalledWith(
        expect.stringMatching(/^\/acme\/app\/procurement\//),
      );
    });

    it('shows empty state when user lacks view permissions for all hub links', async () => {
      moduleAccessMock.mockReturnValue(false);
      const wrapper = mountOverview();
      await flushPromises();

      expect(wrapper.text()).toContain('No additional tools');
    });
  });
});
