// @vitest-environment jsdom
import { ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar, Dialog, Notify } from 'quasar';
import { createPinia, setActivePinia } from 'pinia';

const {
  routerPushMock,
  routerReplaceMock,
  routeState,
  invalidateQueriesMock,
  requestConfirmationMock,
  showErrorMock,
  showSuccessMock,
  submitOrderMock,
  fetchDropshipStaffOrdersMock,
  markDropshipOrderDeliveredMock,
  markDropshipOrderReturnedMock,
  fetchDropshipManagementOrderMock,
  confirmCourierRemittanceMock,
  confirmDeliveredCostingMock,
  dispenseMiddlemanPayoutMock,
  deleteOrdersForStaffMock,
  addListingMutateMock,
  saveListingMutateMock,
  savePricingRuleMutateMock,
  bulkApplyMarkupMutateMock,
  deleteListingMutateMock,
  saveAccessOverrideMock,
  revokeAccessOverrideMock,
  setListingGroupVisibilityMock,
  cartRef,
  cartItemsRef,
  dropshipReturnOrderRef,
  financeHubOrdersRef,
  stockRowsRef,
  pricingListingsRef,
  accessBundleRef,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  routerReplaceMock: vi.fn(),
  routeState: {
    params: { tenantSlug: 'acme', shopId: '10', id: '77' } as Record<string, string>,
    query: { shopId: '10' } as Record<string, string>,
  },
  invalidateQueriesMock: vi.fn(),
  requestConfirmationMock: vi.fn(),
  showErrorMock: vi.fn(),
  showSuccessMock: vi.fn(),
  submitOrderMock: vi.fn(),
  fetchDropshipStaffOrdersMock: vi.fn(),
  markDropshipOrderDeliveredMock: vi.fn(),
  markDropshipOrderReturnedMock: vi.fn(),
  fetchDropshipManagementOrderMock: vi.fn(),
  confirmCourierRemittanceMock: vi.fn(),
  confirmDeliveredCostingMock: vi.fn(),
  dispenseMiddlemanPayoutMock: vi.fn(),
  deleteOrdersForStaffMock: vi.fn(),
  addListingMutateMock: vi.fn(),
  saveListingMutateMock: vi.fn(),
  savePricingRuleMutateMock: vi.fn(),
  bulkApplyMarkupMutateMock: vi.fn(),
  deleteListingMutateMock: vi.fn(),
  saveAccessOverrideMock: vi.fn(),
  revokeAccessOverrideMock: vi.fn(),
  setListingGroupVisibilityMock: vi.fn(),
  cartRef: { value: null as any },
  cartItemsRef: { value: [] as any[] },
  dropshipReturnOrderRef: { value: null as any },
  financeHubOrdersRef: { value: [] as any[] },
  stockRowsRef: { value: [] as any[] },
  pricingListingsRef: { value: [] as any[] },
  accessBundleRef: { value: null as any },
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ push: routerPushMock, replace: routerReplaceMock }),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: (k: string) => k }),
}));

vi.mock('@tanstack/vue-query', () => ({
  useQueryClient: () => ({ invalidateQueries: invalidateQueriesMock, setQueryData: vi.fn() }),
  useQuery: (opts: any) => {
    const key = typeof opts?.queryKey === 'function' ? opts.queryKey() : opts?.queryKey?.value;
    if (Array.isArray(key) && key.includes('dropshipManagementDetail')) {
      return {
        data: ref(dropshipReturnOrderRef.value),
        isLoading: ref(false),
        error: ref(null),
      };
    }
    return {
      data: ref(null),
      isLoading: ref(false),
      error: ref(null),
    };
  },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    from: () => ({
      select: () => ({
        eq: () => ({
          single: vi.fn().mockResolvedValue({ data: null, error: null }),
        }),
      }),
    }),
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  requestConfirmation: requestConfirmationMock,
  showErrorNotification: showErrorMock,
  showSuccessNotification: showSuccessMock,
  parseSupabaseError: (_e: unknown, fallback: string) => fallback,
}));

vi.mock('src/utils/bdAddressService', () => ({
  getBDDistricts: vi.fn().mockResolvedValue([{ id: 1, name: 'Dhaka', bnName: 'ঢাকা' }]),
  getBDUpazilas: vi.fn().mockResolvedValue([{ id: 10, name: 'Uttara', bnName: 'উত্তরা' }]),
  getBDPostcodes: vi.fn().mockResolvedValue([]),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => ({
    tenantId: 1,
    selectedTenant: { id: 1, parent_id: 1, slug: 'acme' },
  }),
}));

vi.mock('src/modules/tenant/stores/tenantStore', () => ({
  useTenantStore: () => ({
    selectedTenant: { id: 1, parent_id: 1, slug: 'acme' },
  }),
}));

vi.mock('src/modules/people/submodules/customer/stores/recipientProfileStore', () => ({
  useRecipientProfileStore: () => ({
    getByPhone: vi.fn().mockResolvedValue(null),
  }),
}));

vi.mock('src/modules/people/submodules/customer/composables/useCustomerProfiles', () => ({
  useCustomerProfiles: () => ({
    profiles: ref([]),
    isLoading: ref(false),
  }),
}));

vi.mock('src/modules/people/submodules/customer/composables/useCanAdministerCustomerGroup', () => ({
  useCanAdministerCustomerGroup: () => ref(true),
}));

vi.mock('src/modules/procurement_stock/composables/useProcurementStockQuery', () => ({
  useChildTenantsQuery: () => ({ data: ref([]), isLoading: ref(false) }),
}));

vi.mock('src/modules/procurement_stock/submodules/tag/stores/tagStore', () => ({
  useTagStore: () => ({
    ensureTagsForCategory: vi.fn().mockResolvedValue([
      { id: 100, slug: 'standard', name: 'Standard', metadata: {} },
      { id: 101, slug: 'damaged', name: 'Damaged', metadata: { maps_to_availability: 'unsellable' } },
    ]),
  }),
}));

vi.mock('src/modules/tenant/composables/useCustomerGroupMutations', () => ({
  useCustomerGroupMutations: () => ({
    createGroupMutation: { isPending: ref(false), mutateAsync: vi.fn() },
  }),
}));

vi.mock('src/modules/tenant/submodules/membership/composables/useMembershipColumnPreference', () => ({
  useMembershipColumnPreference: (opts: any) => ({
    visibleColumns: ref(opts.defaultVisibleColumns),
  }),
}));

vi.mock('../../composables/useShopCartQuery', () => ({
  useShopCartQuery: () => ({
    cart: ref(cartRef.value),
    items: ref(cartItemsRef.value),
    itemCount: ref(cartItemsRef.value.length),
    cartTotal: ref(1000),
    buyerCartTotal: ref(700),
    recipientGrandTotal: ref(1000),
    permissions: ref({ can_see_buy_price: true, can_see_sell_price: true }),
  }),
}));

vi.mock('../../stores/shopOrderStore', () => ({
  useShopOrderStore: () => ({
    submitOrder: submitOrderMock,
  }),
}));

vi.mock('../../services/courierChargeEstimate', () => ({
  fetchCourierChargeEstimate: vi.fn().mockResolvedValue({
    deliveryMin: 60,
    deliveryMax: 130,
    codPercentMin: 1,
    codPercentMax: 1,
    codFlatMin: null,
    codFlatMax: null,
  }),
}));

vi.mock('../../composables/useShopOrdersStaffPageQuery', () => ({
  useShopOrdersStaffPageQuery: () => ({
    shops: ref([{ id: 10, name: 'Shop A' }]),
    orders: ref([
      { id: 101, order_no: 'ORD-101', shop_type_snapshot: 'fixed_price' },
      { id: 102, order_no: 'ORD-102', shop_type_snapshot: 'dropship' },
    ]),
    isLoadingOrders: ref(false),
    isLoadingShops: ref(false),
    hasNextPage: ref(false),
    isFetchingNextPage: ref(false),
    fetchNextPage: vi.fn(),
    isRefreshing: ref(false),
    refresh: vi.fn(),
  }),
}));

vi.mock('../../composables/useShopOrderMutations', () => ({
  useDeleteShopOrdersForStaffMutation: () => ({
    mutateAsync: deleteOrdersForStaffMock,
    isPending: ref(false),
  }),
}));

vi.mock('../../services/shopOrderService', () => ({
  shopOrderService: {
    fetchDropshipStaffOrders: fetchDropshipStaffOrdersMock,
    markDropshipOrderDelivered: markDropshipOrderDeliveredMock,
    saveDropshipManagementListSettlement: vi.fn().mockResolvedValue({ success: true }),
    fetchDropshipManagementOrder: fetchDropshipManagementOrderMock,
    markDropshipOrderReturnedFromSettlement: markDropshipOrderReturnedMock,
  },
}));

vi.mock('../../repositories/dropshipFinanceRepository', () => ({
  dropshipFinanceRepository: {
    confirmCourierRemittance: confirmCourierRemittanceMock,
  },
}));

vi.mock('../../utils/resolveMainCashbookPointId', () => ({
  resolveMainCashbookPointId: vi.fn().mockResolvedValue(55),
}));

vi.mock('../../composables/useDropshipFinanceHubQuery', () => ({
  useDropshipFinanceHubQuery: () => ({
    kpis: ref({}),
    orders: ref(financeHubOrdersRef.value),
    merchants: ref([]),
    isLoading: ref(false),
  }),
}));

vi.mock('../../composables/useDropshipFinanceHubMutations', () => ({
  useDropshipFinanceHubMutations: () => ({
    confirmDeliveredCostingMutation: { mutateAsync: confirmDeliveredCostingMock, isPending: ref(false) },
    confirmCourierRemittanceMutation: { mutateAsync: confirmCourierRemittanceMock, isPending: ref(false) },
    dispenseMiddlemanPayoutMutation: { mutateAsync: dispenseMiddlemanPayoutMock, isPending: ref(false) },
  }),
}));

vi.mock('../../composables/useShopAllocatedStockQuery', () => ({
  useShopAllocatedStockQuery: () => ({
    data: ref({ data: stockRowsRef.value }),
    isLoading: ref(false),
    isError: ref(false),
    error: ref(null),
  }),
}));

vi.mock('../../composables/useShopPricingQuery', () => ({
  useShopPricingListingsQuery: () => ({
    data: ref(pricingListingsRef.value),
    isLoading: ref(false),
    error: ref(null),
  }),
  useShopPricingCandidatesQuery: () => ({ data: ref([]) }),
  useShopCurrenciesQuery: () => ({ data: ref([{ id: 1, code: 'BDT' }]) }),
  useShopPricingRuleQuery: () => ({
    data: ref({ markup_percentage: 20, dropship_markup_percentage: 40 }),
  }),
}));

vi.mock('../../composables/useShopStorefrontAdminMutations', () => ({
  useAddShopStorefrontListingMutation: () => ({
    mutate: addListingMutateMock,
  }),
}));

vi.mock('../../composables/useShopPricingMutations', () => ({
  useSaveShopListingMutation: () => ({ mutate: saveListingMutateMock, isPending: ref(false) }),
  useSaveShopPricingRuleMutation: () => ({ mutate: savePricingRuleMutateMock, isPending: ref(false) }),
  useBulkApplyShopMarkupMutation: () => ({ mutate: bulkApplyMarkupMutateMock, isPending: ref(false) }),
  useDeleteShopListingMutation: () => ({ mutate: deleteListingMutateMock }),
}));

vi.mock('../../composables/useShopCustomerAccessPageQuery', () => ({
  useShopCustomerAccessPageQuery: () => ({
    data: ref(accessBundleRef.value),
    isLoading: ref(false),
    isRefreshing: ref(false),
    refresh: vi.fn(),
  }),
}));

vi.mock('../../stores/shopPermissionsStore', () => ({
  useShopPermissionsStore: () => ({
    customerGroups: [],
    accessOverrides: [],
    loadingCurrencies: false,
    saving: false,
    currencies: [{ id: 1, code: 'BDT' }],
    saveAccessOverride: saveAccessOverrideMock,
    revokeAccessOverride: revokeAccessOverrideMock,
    fetchCurrencies: vi.fn().mockResolvedValue(undefined),
  }),
}));

vi.mock('../../repositories/shopPermissionsRepository', () => ({
  shopPermissionsRepository: {
    listListingGroupVisibility: vi.fn().mockResolvedValue([]),
    setListingGroupVisibility: setListingGroupVisibilityMock,
  },
}));

import ShopCheckoutPage from '../storefront/ShopCheckoutPage.vue';
import CancelledShopOrdersPage from '../orders/CancelledShopOrdersPage.vue';
import DropshipManagementPage from '../dropship/DropshipManagementPage.vue';
import DropshipReturnFinalizePage from '../dropship/DropshipReturnFinalizePage.vue';
import DropshipFinanceHubPage from '../dropship/DropshipFinanceHubPage.vue';
import ShopWarehouseStockPage from '../admin/ShopWarehouseStockPage.vue';
import ShopPricingPage from '../admin/ShopPricingPage.vue';
import ShopAccessMatrixPage from '../admin/ShopAccessMatrixPage.vue';

const globalStubs = {
  stubs: {
    ShopOrdersFilters: true,
    ShopOrdersList: true,
    ShopOrdersSkeleton: true,
    DropshipFinanceHubSkeleton: true,
    FinanceHubKpiStrip: true,
    FinanceHubOrderQueue: true,
    FinanceHubStepDelivered: true,
    FinanceHubStepRemittance: true,
    FinanceHubStepPayout: true,
    AllocationPickDialog: true,
    ShopPricingRuleCard: true,
    ShopPricingBulkActionBar: true,
    SmartImage: true,
    AppResizableOverlayPanel: true,
    CustomerGroupDetailsDrawer: true,
    ExcelTableScrollFooter: true,
    'app-page-header': true,
    'q-layout': { template: '<div><slot /></div>' },
    'q-page-container': { template: '<div><slot /></div>' },
    'q-page': { template: '<div><slot /></div>' },
  },
};

function mountPage(component: any, props: Record<string, any> = {}) {
  return mount(component, {
    props,
    global: {
      plugins: [createPinia(), [Quasar, { plugins: { Dialog, Notify } }]],
      mocks: {
        $t: (k: string) => k,
      },
      ...globalStubs,
    },
  });
}

describe('Group F2 Page Logic & Bug-Hunt Tests', () => {
  beforeEach(() => {
    if (!globalThis.ResizeObserver) {
      globalThis.ResizeObserver = class ResizeObserver {
        observe() {}
        unobserve() {}
        disconnect() {}
      } as any;
    }
    setActivePinia(createPinia());
    vi.clearAllMocks();
    routeState.params = { tenantSlug: 'acme', shopId: '10', id: '77' };
    routeState.query = { shopId: '10' };
    cartRef.value = null;
    cartItemsRef.value = [];
    dropshipReturnOrderRef.value = null;
    financeHubOrdersRef.value = [];
    stockRowsRef.value = [];
    pricingListingsRef.value = [];
    accessBundleRef.value = null;
  });

  describe('ShopCheckoutPage.vue', () => {
    it('blocks non-dropship submit when item quantity is below MOQ', async () => {
      cartRef.value = { id: 99, tenant_id: 1, shop_type: 'vendor_catalog', allow_delivery: false };
      cartItemsRef.value = [
        {
          id: 1,
          name: 'Bulk Shirt',
          quantity: 3,
          minimum_order_quantity: 6,
          unit_price: { amount: 200, code: 'BDT', symbol: '৳' },
          sell_price: { amount: 200, code: 'BDT', symbol: '৳' },
        },
      ];
      const wrapper = mountPage(ShopCheckoutPage);
      await flushPromises();

      await (wrapper.vm as any).submitOrder();
      expect(showErrorMock).toHaveBeenCalledWith(
        expect.stringContaining('Minimum order quantity for Bulk Shirt is 6'),
      );
      expect(submitOrderMock).not.toHaveBeenCalled();
    });

    it('prevents duplicate submitOrder calls while in flight', async () => {
      cartRef.value = { id: 99, tenant_id: 1, shop_type: 'fixed_price', allow_delivery: false };
      cartItemsRef.value = [
        {
          id: 1,
          name: 'Single Tee',
          quantity: 1,
          unit_price: { amount: 150, code: 'BDT', symbol: '৳' },
          sell_price: { amount: 250, code: 'BDT', symbol: '৳' },
        },
      ];
      let resolveSubmit!: (v: any) => void;
      submitOrderMock.mockImplementation(
        () =>
          new Promise((r) => {
            resolveSubmit = r;
          }),
      );

      const wrapper = mountPage(ShopCheckoutPage);
      await flushPromises();
      (wrapper.vm as any).requestDelivery = false;

      const p1 = (wrapper.vm as any).submitOrder();
      const p2 = (wrapper.vm as any).submitOrder();
      expect(submitOrderMock).toHaveBeenCalledTimes(1);

      resolveSubmit({ success: true, data: { order_id: 501 } });
      await Promise.all([p1, p2]);
    });

    // BUG-HUNT: ShopCheckoutPage line 798 checks `!formattedAddress.toLowerCase().includes(district.value.toLowerCase())`; when district is empty string '', str.includes('') is always true, dropping thana/postCode
    it('appends thana/postCode to formattedAddress even when district is empty', async () => {
      cartRef.value = { id: 99, tenant_id: 1, shop_type: 'dropship', allow_delivery: true };
      cartItemsRef.value = [
        {
          id: 1,
          name: 'Watch',
          quantity: 1,
          unit_price: { amount: 200, code: 'BDT', symbol: '৳' },
          sell_price: { amount: 500, code: 'BDT', symbol: '৳' },
          resell_minimum_price: { amount: 400, code: 'BDT', symbol: '৳' },
        },
      ];
      submitOrderMock.mockResolvedValue({ success: true, data: { order_id: 502 } });

      const wrapper = mountPage(ShopCheckoutPage);
      await flushPromises();
      (wrapper.vm as any).checkoutFormRef = { validate: vi.fn().mockResolvedValue(true) };
      (wrapper.vm as any).recipientName = 'Alice';
      (wrapper.vm as any).recipientPhone = '01711111111';
      (wrapper.vm as any).shippingAddress = 'House 12, Road 4';
      (wrapper.vm as any).district = '';
      (wrapper.vm as any).thana = 'Uttara';
      (wrapper.vm as any).postCode = '1230';

      await (wrapper.vm as any).submitOrder();
      expect(submitOrderMock).toHaveBeenCalledWith(
        99,
        'Alice',
        '01711111111',
        expect.stringContaining('Thana: Uttara'),
        null,
        false,
        '',
        0,
        0,
        0,
        0,
        0,
        null,
        null,
        'Uttara',
      );
    });
  });

  describe('CancelledShopOrdersPage.vue', () => {
    it('confirms and bulk deletes selected cancelled orders', async () => {
      requestConfirmationMock.mockResolvedValue(true);
      deleteOrdersForStaffMock.mockResolvedValue(undefined);
      const wrapper = mountPage(CancelledShopOrdersPage);
      await flushPromises();

      (wrapper.vm as any).selectedOrderIds = [101, 102];
      await (wrapper.vm as any).confirmBulkDeleteCancelled();

      expect(deleteOrdersForStaffMock).toHaveBeenCalledWith({
        tenantId: 1,
        orderIds: [101, 102],
      });
      expect((wrapper.vm as any).selectedOrderIds).toEqual([]);
    });

    // BUG-HUNT: CancelledShopOrdersPage does not clear selectedOrderIds when filters/search change, leaving hidden orders selected for bulk delete
    it('clears selectedOrderIds when shop filter or search changes', async () => {
      const wrapper = mountPage(CancelledShopOrdersPage);
      await flushPromises();

      (wrapper.vm as any).selectedOrderIds = [101];
      (wrapper.vm as any).selectedShopId = 10;
      await flushPromises();

      expect((wrapper.vm as any).selectedOrderIds).toEqual([]);
    });
  });

  describe('DropshipManagementPage.vue', () => {
    it('tracks dirty row edits and blocks payment received until saved or when net <= 0', async () => {
      fetchDropshipStaffOrdersMock.mockResolvedValue({
        success: true,
        data: [
          {
            id: 50,
            order_no: 'DS-50',
            status: 'delivered',
            collected_cod_amount: 1000,
            delivery_charge_amount: 100,
            cod_charge_amount: 10,
            courier_remittance_ref: null,
          },
        ],
      });
      const wrapper = mountPage(DropshipManagementPage);
      await flushPromises();

      const order = (wrapper.vm as any).orders[0];
      expect((wrapper.vm as any).canConfirmPaymentReceived(order)).toBe(true);

      (wrapper.vm as any).rowEdits[50].collectedCod = 1200;
      expect((wrapper.vm as any).isRowDirty(50)).toBe(true);
      expect((wrapper.vm as any).canConfirmPaymentReceived(order)).toBe(false);

      await (wrapper.vm as any).onPaymentReceived(order);
      expect(showErrorMock).toHaveBeenCalledWith('Save settlement changes before recording payment.');
    });
  });

  describe('DropshipReturnFinalizePage.vue', () => {
    beforeEach(() => {
      dropshipReturnOrderRef.value = {
        order: { id: 77, order_no: 'DS-77', status: 'shipped', recipient_name: 'Bob' },
        courier: { courier_awb_number: null, courier_name: null },
        items: [
          { id: 1, name: 'Shoes', quantity: 5, confirmed_quantity: 4, returned_quantity: 1, grade_tag_id: 100 },
        ],
        settlement: {
          collected_cod_amount: 0,
          discount_company_pay: 0,
          return_reason_note: '',
          charge_lines: [],
        },
      };
    });

    it('clamps return qty to [0, returnableQty] and maps unsellable grade tag', async () => {
      const wrapper = mountPage(DropshipReturnFinalizePage);
      await flushPromises();

      (wrapper.vm as any).returnInputs[1].quantity = 99;
      (wrapper.vm as any).onQtyChange(1);
      expect((wrapper.vm as any).returnInputs[1].quantity).toBe(3);
      expect((wrapper.vm as any).returnInputs[1].selected).toBe(true);

      (wrapper.vm as any).onGradeTagChange(1, 101);
      expect((wrapper.vm as any).returnInputs[1].to_availability).toBe('unsellable');
    });

    it('blocks finalize when returnCostAmount > 0 and returnReasonNote is blank', async () => {
      const wrapper = mountPage(DropshipReturnFinalizePage);
      await flushPromises();

      (wrapper.vm as any).onToggleSelectAll(true);
      (wrapper.vm as any).returnCostAmount = 120;
      (wrapper.vm as any).returnReasonNote = '   ';
      await (wrapper.vm as any).onFinalizeReturn();

      expect(showErrorMock).toHaveBeenCalledWith(
        'Return reason is required when return cost is greater than zero.',
      );
      expect(markDropshipOrderReturnedMock).not.toHaveBeenCalled();
    });

    // BUG-HUNT: onFinalizeReturn() does not check `if (isSubmitting.value) return;` before calling markDropshipOrderReturnedFromSettlement
    it('prevents duplicate markDropshipOrderReturnedFromSettlement calls while in flight', async () => {
      let resolveReturn!: (v: any) => void;
      markDropshipOrderReturnedMock.mockImplementation(
        () =>
          new Promise((r) => {
            resolveReturn = r;
          }),
      );
      const wrapper = mountPage(DropshipReturnFinalizePage);
      await flushPromises();

      (wrapper.vm as any).onToggleSelectAll(true);
      const p1 = (wrapper.vm as any).onFinalizeReturn();
      const p2 = (wrapper.vm as any).onFinalizeReturn();

      expect(markDropshipOrderReturnedMock).toHaveBeenCalledTimes(1);
      resolveReturn({ success: true });
      await Promise.all([p1, p2]);
    });
  });

  describe('DropshipFinanceHubPage.vue', () => {
    it('auto-selects query orderId and transitions delivered -> remittance -> payout on positive remainder', async () => {
      routeState.query = { orderId: '88', step: 'delivered_costing' };
      financeHubOrdersRef.value = [
        { id: 88, profileId: 5, nextStep: 'delivered_costing', status: 'delivered' },
      ];
      confirmDeliveredCostingMock.mockResolvedValue({});
      confirmCourierRemittanceMock.mockResolvedValue({ merchant_remainder: 250 });

      const wrapper = mountPage(DropshipFinanceHubPage);
      await flushPromises();

      expect((wrapper.vm as any).selectedOrder?.id).toBe(88);
      await (wrapper.vm as any).handleConfirmDelivered({
        orderId: 88,
        codAmount: 1000,
        deliveryCharge: 100,
      });
      expect((wrapper.vm as any).activeTab).toBe('courier_remittance');

      await (wrapper.vm as any).handleConfirmRemittance({
        orderId: 88,
        netAmount: 890,
        courierCharge: 110,
        deliveryCharge: 100,
        codCharge: 10,
        cashbookPointId: 55,
      });
      expect((wrapper.vm as any).selectedOrder.nextStep).toBe('middleman_payout');
      expect((wrapper.vm as any).activeTab).toBe('middleman_payout');
      expect((wrapper.vm as any).preselectedMerchantId).toBe(5);
    });
  });

  describe('ShopWarehouseStockPage.vue', () => {
    const shopProp = {
      id: 10,
      name: 'Main Shop',
      shop_type: 'dropship',
      sell_currency_id: 1,
      markup_percentage: 20,
    } as any;

    it('filters rows by shipment and listed status', async () => {
      stockRowsRef.value = [
        { global_stock_id: 1, shipment_id: 100, is_listed_on_shop: true, item_name: 'A', available_atp: 5, unit_cost_amount: 100 },
        { global_stock_id: 2, shipment_id: 200, is_listed_on_shop: false, item_name: 'B', available_atp: 8, unit_cost_amount: 200 },
      ];
      const wrapper = mountPage(ShopWarehouseStockPage, { shop: shopProp, tenantId: 1 });
      await flushPromises();

      (wrapper.vm as any).selectedShipment = 200;
      (wrapper.vm as any).listedFilter = 'unlisted';
      expect((wrapper.vm as any).filteredRows).toHaveLength(1);
      expect((wrapper.vm as any).filteredRows[0].global_stock_id).toBe(2);
    });

    // BUG-HUNT: addToStorefront does not guard `if (addingStockId.value !== null) return;`, allowing duplicate addListing mutations on rapid clicks
    it('prevents duplicate addToStorefront mutations while a stock item is being added', async () => {
      const row = {
        global_stock_id: 1,
        product_id: 11,
        item_name: 'Item 1',
        available_atp: 5,
        unit_cost_amount: 100,
        shipment_id: 100,
        is_listed_on_shop: false,
      } as any;
      stockRowsRef.value = [row];
      const wrapper = mountPage(ShopWarehouseStockPage, { shop: shopProp, tenantId: 1 });
      await flushPromises();

      (wrapper.vm as any).addToStorefront(row);
      (wrapper.vm as any).addToStorefront(row);
      expect(addListingMutateMock).toHaveBeenCalledTimes(1);
    });
  });

  describe('ShopPricingPage.vue', () => {
    it('skips quantity-locked items in onApplyBulkQtyDelta and clears floor price for non-dropship onSaveListing', async () => {
      const shopProp = {
        id: 10,
        name: 'Fixed Shop',
        shop_type: 'fixed_price',
        default_currency_id: 1,
        display_quantity_add: 6,
      } as any;
      pricingListingsRef.value = [
        {
          id: 1,
          global_stock_id: 11,
          product_name: 'P1',
          sell_price_amount: 200,
          sell_price_currency_id: 1,
          minimum_sell_price_amount: 150,
          minimum_sell_price_currency_id: 1,
          available_to_sell: 10,
          display_quantity_override: 12,
          is_quantity_locked: true,
          is_active: true,
        },
        {
          id: 2,
          global_stock_id: 12,
          product_name: 'P2',
          sell_price_amount: 300,
          sell_price_currency_id: 1,
          minimum_sell_price_amount: null,
          minimum_sell_price_currency_id: null,
          available_to_sell: 10,
          display_quantity_override: null,
          is_quantity_locked: false,
          is_active: true,
        },
      ];
      const wrapper = mountPage(ShopPricingPage, { embedded: true, shop: shopProp });
      await flushPromises();

      (wrapper.vm as any).selectedListings = [...pricingListingsRef.value];
      (wrapper.vm as any).onApplyBulkQtyDelta({ qtyDelta: 5, qtyOperation: 'subtract' });
      // Only P2 (unlocked) should be saved with 10 - 5 = 5
      expect(saveListingMutateMock).toHaveBeenCalledTimes(1);
      expect(saveListingMutateMock).toHaveBeenCalledWith(
        expect.objectContaining({ id: 2, display_quantity_override: 5 }),
      );

      saveListingMutateMock.mockClear();
      (wrapper.vm as any).openEditListing(pricingListingsRef.value[0]);
      (wrapper.vm as any).onSaveListing();
      expect(saveListingMutateMock).toHaveBeenCalledWith(
        expect.objectContaining({
          id: 1,
          minimum_sell_price_amount: null,
          minimum_sell_price_currency_id: null,
        }),
        expect.any(Object),
      );
    });
  });

  describe('ShopAccessMatrixPage.vue', () => {
    it('normalizes fixed_price permissions on drawer save and rolls back optimistic listing toggle on failure', async () => {
      const shopProp = { id: 10, name: 'Fixed Shop', shop_type: 'fixed_price' } as any;
      saveAccessOverrideMock.mockResolvedValue({ success: true, data: { customer_group_id: 5 } });
      setListingGroupVisibilityMock.mockRejectedValue(new Error('RPC failed'));

      const wrapper = mountPage(ShopAccessMatrixPage, { embedded: true, shop: shopProp });
      await flushPromises();

      (wrapper.vm as any).editForm = {
        shop_id: 10,
        customer_group_id: 5,
        status: true,
        can_browse: true,
        can_see_buy_price: true,
        can_see_sell_price: true,
        can_see_resell_minimum_price: true,
        can_set_dropship_price: true,
        can_add_to_cart: true,
        can_place_order: true,
        can_negotiate: false,
        can_view_quantity: true,
        price_tier_code: null,
        credit_limit_amount: '',
        credit_limit_currency_id: 1,
      };
      await (wrapper.vm as any).onDrawerSave();
      expect(saveAccessOverrideMock).toHaveBeenCalledWith(
        expect.objectContaining({
          can_see_buy_price: false,
          can_see_resell_minimum_price: false,
          can_set_dropship_price: false,
          credit_limit_amount: null,
          credit_limit_currency_id: null,
        }),
      );

      // Optimistic rollback on listing visibility toggle
      (wrapper.vm as any).productsGroupId = 5;
      const row = { listing_id: 99, product_name: 'Item', is_visible: true };
      await (wrapper.vm as any).onToggleListingVisible(row, false);
      expect(row.is_visible).toBe(true);
      expect(showErrorMock).toHaveBeenCalledWith('RPC failed');
    });
  });
});
