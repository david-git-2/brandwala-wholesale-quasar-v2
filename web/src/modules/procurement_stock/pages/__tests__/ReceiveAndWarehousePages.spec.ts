// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { reactive } from 'vue';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  routeState,
  authState,
  moduleAccessMock,
  showSuccessMock,
  showErrorMock,
  requestConfirmationMock,
  fetchShipmentDetailsMock,
  postOutcomeStockMock,
  shipmentStoreState,
  listOutcomesMock,
  listVendorCreditsMock,
  listMovementsMock,
  listStockLocationsMock,
  upsertStockLocationMock,
  setDefaultStockLocationMock,
  deleteStockLocationMock,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  routeState: {
    params: { id: '15', tenantSlug: 'acme' } as Record<string, string>,
  },
  authState: {
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
  },
  moduleAccessMock: vi.fn((_mod: string, _perm: string) => true),
  showSuccessMock: vi.fn(),
  showErrorMock: vi.fn(),
  requestConfirmationMock: vi.fn(async () => true),
  fetchShipmentDetailsMock: vi.fn(),
  postOutcomeStockMock: vi.fn(),
  shipmentStoreState: {
    currentShipment: null as { id: number; name: string; status: string } | null,
    currentShipmentItems: [] as Array<{
      id: number;
      name: string;
      product_code: string | null;
      image_url: string | null;
      ordered_quantity: number;
    }>,
  },
  listOutcomesMock: vi.fn(),
  listVendorCreditsMock: vi.fn(),
  listMovementsMock: vi.fn(),
  listStockLocationsMock: vi.fn(),
  upsertStockLocationMock: vi.fn(),
  setDefaultStockLocationMock: vi.fn(),
  deleteStockLocationMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: vi.fn(),
    from: vi.fn(),
  },
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ push: routerPushMock }),
}));

let reactiveAuthState: { tenantId: number | null; tenantSlug: string | null };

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

vi.mock('../../stores/globalShipmentStore', () => ({
  useGlobalShipmentStore: () => ({
    get currentShipment() {
      return shipmentStoreState.currentShipment;
    },
    get currentShipmentItems() {
      return shipmentStoreState.currentShipmentItems;
    },
    fetchShipmentDetails: fetchShipmentDetailsMock,
    postOutcomeStock: postOutcomeStockMock,
  }),
}));

vi.mock('../../composables/useInboundShipmentCalculations', () => ({
  useInboundShipmentCalculations: () => ({
    currentPurchaseCurrencySymbol: '£',
  }),
}));

vi.mock('../../repositories/globalShipmentRepository', () => ({
  globalShipmentRepository: {
    listShipmentItemOutcomes: listOutcomesMock,
    listShipmentOutcomeVendorCredits: listVendorCreditsMock,
  },
}));

vi.mock('../../repositories/stockMovementRepository', () => ({
  stockMovementRepository: {
    listMovements: listMovementsMock,
  },
}));

vi.mock('../../repositories/stockLocationRepository', () => ({
  stockLocationRepository: {
    listStockLocations: listStockLocationsMock,
    upsertStockLocation: upsertStockLocationMock,
    setDefaultStockLocation: setDefaultStockLocationMock,
    deleteStockLocation: deleteStockLocationMock,
  },
}));

import ReceiveShipmentPage from '../ReceiveShipmentPage.vue';
import StockMovementsPage from '../StockMovementsPage.vue';
import StockLocationsPage from '../StockLocationsPage.vue';
import { useStockLocationStore } from '../../stores/stockLocationStore';

enableAutoUnmount(afterEach);

const qPageStub = { template: '<div class="q-page"><slot /></div>' };

describe('Receiving & Warehouse Pages', () => {
  let pinia: ReturnType<typeof createPinia>;

  beforeEach(() => {
    pinia = createPinia();
    setActivePinia(pinia);
    vi.clearAllMocks();
    authState.tenantId = 10;
    authState.tenantSlug = 'acme';
    if (reactiveAuthState) {
      reactiveAuthState.tenantId = 10;
      reactiveAuthState.tenantSlug = 'acme';
    }
    routeState.params = { id: '15', tenantSlug: 'acme' };
    moduleAccessMock.mockReturnValue(true);
    requestConfirmationMock.mockResolvedValue(true);
    shipmentStoreState.currentShipment = null;
    shipmentStoreState.currentShipmentItems = [];
  });

  describe('ReceiveShipmentPage.vue', () => {
    const mountReceive = () =>
      mount(ReceiveShipmentPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: {
            QPage: qPageStub,
            SmartImage: true,
          },
        },
      });

    it('shows invalid shipment ID error without fetching when route id is invalid', async () => {
      routeState.params = { id: 'abc', tenantSlug: 'acme' };
      const wrapper = mountReceive();
      await flushPromises();

      expect(fetchShipmentDetailsMock).not.toHaveBeenCalled();
      expect(wrapper.text()).toContain('Invalid shipment ID');
    });

    it('blocks cancelled shipments and navigates back', async () => {
      shipmentStoreState.currentShipment = { id: 15, name: 'Ship #15', status: 'cancelled' };
      const wrapper = mountReceive();
      await flushPromises();

      expect(showErrorMock).toHaveBeenCalledWith('Cancelled shipments cannot post stock.');
      expect(routerPushMock).toHaveBeenCalledWith({
        name: 'app-procurement-shipment-details',
        params: { tenantSlug: 'acme', id: 15 },
      });
      expect(wrapper.text()).toContain('Cancelled shipments cannot post stock.');
    });

    it('blocks posting when land split quantities do not match ordered quantities', async () => {
      shipmentStoreState.currentShipment = { id: 15, name: 'Ship #15', status: 'in_transit' };
      shipmentStoreState.currentShipmentItems = [
        { id: 101, name: 'Hoodie', product_code: 'HD-1', image_url: null, ordered_quantity: 10 },
      ];
      listOutcomesMock.mockResolvedValueOnce([
        { id: 1, shipment_item_id: 101, reason: 'received_extra', kind: 'sellable', quantity: 6 },
      ]);

      const wrapper = mountReceive();
      await flushPromises();

      expect(wrapper.text()).toContain('HD-1 — Hoodie: 6 of 10');
      const postBtn = wrapper.findAll('button').find((b) => b.text().includes('Post to stock'));
      expect(postBtn?.attributes('disabled')).toBeDefined();
    });

    it('renders sellable extras + vendor credits and posts stock after confirmation', async () => {
      shipmentStoreState.currentShipment = { id: 15, name: 'Ship #15', status: 'in_transit' };
      shipmentStoreState.currentShipmentItems = [
        { id: 101, name: 'Hoodie', product_code: 'HD-1', image_url: null, ordered_quantity: 10 },
      ];
      listOutcomesMock.mockResolvedValueOnce([
        { id: 1, shipment_item_id: 101, reason: 'ordered', kind: 'sellable', quantity: 8 },
        { id: 2, shipment_item_id: 101, reason: 'extra', kind: 'sellable', quantity: 10 },
      ]);
      listVendorCreditsMock.mockResolvedValueOnce([
        {
          id: 9,
          shipment_item_id: 101,
          item_name: 'Hoodie',
          quantity: 2,
          previous_purchase_price: 12,
          new_purchase_price: 10,
          credit_amount: 4,
        },
      ]);
      postOutcomeStockMock.mockResolvedValueOnce({ stock_rows_posted: 1, items_stamped: 1 });

      const wrapper = mountReceive();
      await flushPromises();

      expect(wrapper.text()).toContain('Hoodie');
      expect(wrapper.text()).toContain('Goes to stock');
      expect(wrapper.text()).toContain('Vendor credit');

      const postBtn = wrapper.findAll('button').find((b) => b.text().includes('Post to stock'));
      expect(postBtn).toBeDefined();
      await postBtn!.trigger('click');
      await flushPromises();

      expect(requestConfirmationMock).toHaveBeenCalledTimes(1);
      expect(postOutcomeStockMock).toHaveBeenCalledWith(15, [{ outcome_id: 2, location_id: null }]);
      expect(showSuccessMock).toHaveBeenCalledWith(
        'Posted 1 lot row(s). Shipment is Received. Stamped 1 line cost(s).',
      );
      expect(routerPushMock).toHaveBeenCalledWith({
        name: 'app-procurement-shipment-details',
        params: { tenantSlug: 'acme', id: 15 },
      });
    });

    it('shows error notification and stays on page if stock_rows_posted is 0', async () => {
      shipmentStoreState.currentShipment = { id: 15, name: 'Ship #15', status: 'in_transit' };
      shipmentStoreState.currentShipmentItems = [
        { id: 101, name: 'Hoodie', product_code: 'HD-1', image_url: null, ordered_quantity: 5 },
      ];
      listOutcomesMock.mockResolvedValueOnce([
        { id: 2, shipment_item_id: 101, reason: 'extra', kind: 'sellable', quantity: 5 },
      ]);
      listVendorCreditsMock.mockResolvedValueOnce([]);
      postOutcomeStockMock.mockResolvedValueOnce({ stock_rows_posted: 0, items_stamped: 0 });

      const wrapper = mountReceive();
      await flushPromises();

      const postBtn = wrapper.findAll('button').find((b) => b.text().includes('Post to stock'));
      await postBtn!.trigger('click');
      await flushPromises();

      expect(showErrorMock).toHaveBeenCalledWith(
        'Nothing new to post. Extras may already be on the shelf.',
      );
      expect(routerPushMock).not.toHaveBeenCalled();
    });
  });

  describe('StockMovementsPage.vue', () => {
    const mountMovements = () =>
      mount(StockMovementsPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: {
            QPage: qPageStub,
            AppPageHeader: { template: '<div><slot name="action" /></div>' },
            PageInitialLoader: true,
            StockMovementFormDialog: true,
            StockMovementDetailDialog: true,
          },
        },
      });

    it('loads movements on mount and filters by search text', async () => {
      listMovementsMock.mockResolvedValueOnce([
        {
          id: 1,
          movement_no: 'MOV-001',
          movement_type: 'bin_transfer',
          is_posted: true,
          created_at: '2026-12-01T10:00:00Z',
          posted_at: '2026-12-01T10:05:00Z',
          notes: 'Shelf A to B',
        },
        {
          id: 2,
          movement_no: 'MOV-002',
          movement_type: 'grade_change',
          is_posted: false,
          created_at: '2026-12-02T10:00:00Z',
          posted_at: null,
          notes: null,
        },
      ]);

      const wrapper = mountMovements();
      await flushPromises();

      expect(listMovementsMock).toHaveBeenCalledWith(10);
      expect(wrapper.text()).toContain('MOV-001');
      expect(wrapper.text()).toContain('MOV-002');

      const input = wrapper.find('input');
      await input.setValue('MOV-002');
      await flushPromises();

      expect(wrapper.text()).toContain('MOV-002');
      expect(wrapper.text()).not.toContain('MOV-001');
    });

    it('displays error banner when loading movements fails', async () => {
      listMovementsMock.mockRejectedValueOnce(new Error('Network timeout'));
      const wrapper = mountMovements();
      await flushPromises();

      expect(wrapper.text()).toContain('Network timeout');
    });

    // BUG-HUNT: StockMovementsPage.vue only loads movements in onMounted and does not watch authStore.tenantId,
    // so switching tenants leaves stale movements from the previous tenant visible.
    it('reloads movements when authStore.tenantId changes', async () => {
      listMovementsMock
        .mockResolvedValueOnce([
          {
            id: 1,
            movement_no: 'MOV-TENANT-10',
            movement_type: 'bin_transfer',
            is_posted: true,
            created_at: '2026-12-01T10:00:00Z',
            posted_at: null,
            notes: null,
          },
        ])
        .mockResolvedValueOnce([
          {
            id: 2,
            movement_no: 'MOV-TENANT-20',
            movement_type: 'bin_transfer',
            is_posted: false,
            created_at: '2026-12-02T10:00:00Z',
            posted_at: null,
            notes: null,
          },
        ]);

      const wrapper = mountMovements();
      await flushPromises();
      expect(wrapper.text()).toContain('MOV-TENANT-10');

      reactiveAuthState.tenantId = 20;
      await flushPromises();

      expect(listMovementsMock).toHaveBeenCalledWith(20);
      expect(wrapper.text()).toContain('MOV-TENANT-20');
      expect(wrapper.text()).not.toContain('MOV-TENANT-10');
    });
  });

  describe('StockLocationsPage.vue & useStockLocationStore', () => {
    const sampleLocations = [
      {
        id: 1,
        tenant_id: 10,
        parent_location_id: null,
        kind: 'warehouse',
        code: 'WH-MAIN',
        name: 'Main Warehouse',
        sort_order: 1,
        is_default: false,
        is_pickable: false,
        is_active: true,
      },
      {
        id: 2,
        tenant_id: 10,
        parent_location_id: 1,
        kind: 'bin',
        code: 'BIN-A1',
        name: 'Default Bin A1',
        sort_order: 1,
        is_default: true,
        is_pickable: true,
        is_active: true,
      },
      {
        id: 3,
        tenant_id: 10,
        parent_location_id: 999,
        kind: 'bin',
        code: 'BIN-ORPHAN',
        name: 'Orphan Bin',
        sort_order: 2,
        is_default: false,
        is_pickable: true,
        is_active: true,
      },
    ];

    const mountLocations = () =>
      mount(StockLocationsPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: {
            QPage: qPageStub,
            StockLocationFormDialog: true,
            StockLocationsSkeleton: true,
          },
        },
      });

    it('renders hierarchy and orphan locations without losing orphan nodes', async () => {
      listStockLocationsMock.mockResolvedValueOnce(sampleLocations);

      const wrapper = mountLocations();
      await flushPromises();

      expect(listStockLocationsMock).toHaveBeenCalledWith(10, true);
      expect(wrapper.text()).toContain('Main Warehouse');
      expect(wrapper.text()).toContain('Default Bin A1');
      expect(wrapper.text()).toContain('Orphan Bin');
    });

    it('hides create/edit/delete controls when module permissions are false', async () => {
      moduleAccessMock.mockReturnValue(false);
      listStockLocationsMock.mockResolvedValueOnce([]);

      const wrapper = mountLocations();
      await flushPromises();

      expect(wrapper.text()).toContain('No locations yet');
      expect(wrapper.text()).not.toContain('Add warehouse');
    });

    it('setDefault updates store state and clears previous default', async () => {
      listStockLocationsMock.mockResolvedValueOnce(sampleLocations);
      const store = useStockLocationStore();
      await store.fetchLocations(10, true);

      setDefaultStockLocationMock.mockResolvedValueOnce({
        ...sampleLocations[2],
        is_default: true,
      });

      await store.setDefault(3);

      expect(store.items.find((i) => i.id === 3)?.is_default).toBe(true);
      expect(store.items.find((i) => i.id === 2)?.is_default).toBe(false);
    });
  });
});
