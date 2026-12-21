import { nextTick, reactive, ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  supabaseRpcMock,
  createCatalogOrderMock,
  resolveCatalogShopMock,
  browseShopCatalogForAdminMock,
  listProductsMock,
  browseDropshipListingsMock,
  createDropshipOrderMock,
  showErrorNotificationMock,
  showSuccessNotificationMock,
} = vi.hoisted(() => ({
  supabaseRpcMock: vi.fn(),
  createCatalogOrderMock: vi.fn(),
  resolveCatalogShopMock: vi.fn(),
  browseShopCatalogForAdminMock: vi.fn(),
  listProductsMock: vi.fn(),
  browseDropshipListingsMock: vi.fn(),
  createDropshipOrderMock: vi.fn(),
  showErrorNotificationMock: vi.fn(),
  showSuccessNotificationMock: vi.fn(),
}));

vi.mock('@tanstack/vue-query', () => ({
  useQuery: (opts: { queryFn?: () => unknown; enabled?: { value: boolean } }) => ({
    data: ref(undefined),
    isLoading: ref(false),
    isPending: ref(false),
    refetch: vi.fn(() => opts.queryFn?.()),
  }),
  useMutation: (opts: { mutationFn: (...args: any[]) => Promise<any> }) => {
    const isPending = ref(false);
    return {
      isPending,
      mutateAsync: async (...args: any[]) => {
        isPending.value = true;
        try {
          return await opts.mutationFn(...args);
        } finally {
          isPending.value = false;
        }
      },
    };
  },
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));

vi.mock('../stores/shopOrderStore', () => ({
  useShopOrderStore: () => ({}),
}));

vi.mock('../composables/useDropshipReturnMutations', () => ({
  useDropshipReturnMutations: () => ({
    finalizeReturnMutation: { mutateAsync: vi.fn(), isPending: ref(false) },
  }),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: supabaseRpcMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  showErrorNotification: showErrorNotificationMock,
  showSuccessNotification: showSuccessNotificationMock,
  parseSupabaseError: (err: unknown, fallback: string) =>
    err instanceof Error ? err.message : fallback,
}));

vi.mock('../composables/useBooksCustomerGroupsQuery', () => ({
  useBooksCustomerGroupsQuery: () => ({
    data: ref([
      { id: 11, name: 'VIP Resellers', is_active: true },
      { id: 12, name: 'Inactive Group', is_active: false },
    ]),
    isLoading: ref(false),
  }),
}));

vi.mock('../repositories/staffManualCatalogOrderRepository', () => ({
  staffManualCatalogOrderRepository: {
    resolveVendorCatalogShopForCreate: resolveCatalogShopMock,
    createOrder: createCatalogOrderMock,
  },
}));

vi.mock('../repositories/staffManualDropshipOrderRepository', () => ({
  staffManualDropshipOrderRepository: {
    browseListings: browseDropshipListingsMock,
    createOrder: createDropshipOrderMock,
  },
}));

vi.mock('../repositories/shopOrderRepository', () => ({
  shopOrderRepository: {
    browseShopCatalogForAdmin: browseShopCatalogForAdminMock,
  },
}));

vi.mock('src/modules/shop_order/submodules/products/repositories/productRepository', () => ({
  productRepository: {
    listProducts: listProductsMock,
  },
}));

import { useManualCatalogOrder } from '../composables/useManualCatalogOrder';
import { useManualDropshipOrder } from '../composables/useManualDropshipOrder';
import { useDropshipOrderActions } from '../composables/useDropshipOrderActions';
import { buildShopOrderKernelDraftBillPayload } from '../utils/buildShopOrderKernelDraftBillPayload';
import { qtyOnBillForOrderItem, type CatalogBillLineSourceRow } from '../utils/catalogBillKernelLines';
import {
  isCatalogStaffQuantityEditable,
  mapStatusToProgressKey,
  normalizeCatalogOrderStatus,
} from '../utils/catalogOrderStatus';
import type { ShopCatalogItem, ShopOrder } from '../types';
import type { StaffDropshipListingRow } from '../repositories/staffManualDropshipOrderRepository';

const makeCatalogItem = (overrides: Partial<ShopCatalogItem> = {}): ShopCatalogItem =>
  ({
    product_id: 101,
    product_name: 'Catalog Perfume',
    product_image_url: null,
    product_barcode: 'BAR-101',
    product_code: 'SKU-101',
    product_brand: 'BrandX',
    product_category: 'Fragrance',
    vendor_code: 'PC',
    is_available: true,
    unit_price: null,
    sell_price: null,
    resell_minimum_price: null,
    available_units: 12,
    minimum_order_quantity: 1,
    unit_price_amount: 45,
    global_stock_allocation_id: null,
    global_stock_id: null,
    ...overrides,
  }) as ShopCatalogItem;

const makeDropshipListing = (
  overrides: Partial<StaffDropshipListingRow> = {},
): StaffDropshipListingRow => ({
  listing_id: 501,
  product_id: 201,
  grade_tag_id: 1,
  global_stock_id: 901,
  product_name: 'Dropship Serum',
  product_image_url: null,
  product_barcode: 'DS-201',
  sell_price_amount: 250,
  sell_price_currency_id: 1,
  minimum_sell_price_amount: 300,
  minimum_sell_price_currency_id: 1,
  available_to_sell: 5,
  ...overrides,
});

describe('ManualCatalogOrderPage logic (useManualCatalogOrder)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    resolveCatalogShopMock.mockResolvedValue(77);
    createCatalogOrderMock.mockResolvedValue({
      order_id: 9001,
      order_no: 'ORD-9001',
      status: 'submitted',
    });
  });

  it('enforces submitBlocker progression in standard mode and submits standard payload', async () => {
    const tenantId = ref(15);
    const vendorCatalogShopIds = ref([77]);
    const api = useManualCatalogOrder({ tenantId, vendorCatalogShopIds });

    expect(api.customerGroupOptions.value.map((g) => g.id)).toEqual([11]);
    expect(api.submitBlocker.value).toBe('customer_group');
    expect(api.canSubmit.value).toBe(false);

    api.selectedCustomerGroupId.value = 11;
    await nextTick();
    expect(api.submitBlocker.value).toBe('order_date');

    api.recordedAtDate.value = '2026-12-09';
    expect(api.submitBlocker.value).toBe('no_lines');

    api.addProduct(makeCatalogItem(), 2);
    api.addProduct(makeCatalogItem(), 3);
    expect(api.items.value).toHaveLength(1);
    expect(api.items.value[0]?.quantity).toBe(5);
    expect(api.submitBlocker.value).toBeNull();
    expect(api.canSubmit.value).toBe(true);

    const res = await api.submitMutation.mutateAsync();
    expect(res.order_id).toBe(9001);
    expect(createCatalogOrderMock).toHaveBeenCalledWith(
      77,
      11,
      [{ product_id: 101, quantity: 5 }],
      {
        recordedAt: '2026-12-09T12:00:00.000Z',
        hiddenFromCustomer: true,
        createMode: 'standard',
        initialStatus: undefined,
        rates: undefined,
      },
    );
  });

  it('validates old_order sell prices and rates and submits old_order payload', async () => {
    const tenantId = ref(15);
    const vendorCatalogShopIds = ref([77]);
    const api = useManualCatalogOrder({ tenantId, vendorCatalogShopIds });

    api.createTab.value = 'old_order';
    await nextTick();

    api.selectedCustomerGroupId.value = 11;
    await nextTick();
    api.recordedAtDate.value = '2026-11-20';
    api.oldOrderInitialStatus.value = 'delivered';
    api.oldOrderRates.value = {
      conversion_rate: 155,
      cargo_rate: 1200,
      profit_rate: 15,
      profit_basis: 'total_cost',
    };

    api.addProduct(makeCatalogItem(), 2);
    expect(api.submitBlocker.value).toBe('line_sell_required');

    const lineId = api.items.value[0]!.localId;
    api.setLineCostPrice(lineId, 48);
    api.setLineSellPrice(lineId, 850);
    expect(api.submitBlocker.value).toBeNull();

    await api.submitMutation.mutateAsync();
    expect(createCatalogOrderMock).toHaveBeenCalledWith(
      77,
      11,
      [{ product_id: 101, quantity: 2, sell_price_amount: 850, cost_price_amount: 48 }],
      {
        recordedAt: '2026-11-20T12:00:00.000Z',
        hiddenFromCustomer: true,
        createMode: 'old_order',
        initialStatus: 'delivered',
        rates: {
          conversion_rate: 155,
          cargo_rate: 1200,
          profit_rate: 15,
          profit_basis: 'total_cost',
        },
      },
    );
  });

  it('applyBulkKeys preserves both sell_price_amount and cost_price_amount in old_order mode', async () => {
    const tenantId = ref(15);
    const vendorCatalogShopIds = ref([77]);
    browseShopCatalogForAdminMock.mockResolvedValue({
      data: [makeCatalogItem({ product_code: 'SKU-101', unit_price_amount: 45 })],
    });

    const api = useManualCatalogOrder({ tenantId, vendorCatalogShopIds });
    api.createTab.value = 'old_order';
    await nextTick();

    const result = await api.applyBulkKeys([
      { key: 'SKU-101', quantity: 3, cost_price_amount: 120, sell_price_amount: 350 },
    ]);

    expect(result).toEqual({ added: 1, missing: [] });
    expect(api.items.value[0]?.sell_price_amount).toBe(350);
    expect(api.items.value[0]?.cost_price_amount).toBe(120);
  });
});

describe('ManualDropshipOrderPage logic (useManualDropshipOrder)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    createDropshipOrderMock.mockResolvedValue({
      order_id: 8001,
      order_no: 'DS-8001',
      status: 'confirmed',
    });
  });

  it('defaults customer sell price to max(sell, min), blocks oversell, and enforces price floor', async () => {
    const tenantId = ref(15);
    const api = useManualDropshipOrder({ tenantId });

    api.selectedShopId.value = 30;
    await nextTick();
    api.selectedCustomerGroupId.value = 11;
    await nextTick();

    const listing = makeDropshipListing({ available_to_sell: 2 });
    api.addListing(listing);
    expect(api.items.value[0]?.customer_sell_price_amount).toBe(300);

    api.addListing(listing);
    expect(api.items.value[0]?.quantity).toBe(2);

    expect(() => api.addListing(listing)).toThrow('Only 2 available');
    expect(() => api.setLineQuantity(api.items.value[0]!.localId, 3)).toThrow('Only 2 available');

    api.recipientName.value = 'Ayesha';
    api.recipientPhone.value = '01711000111';
    api.shippingAddress.value = 'Banani, Dhaka';
    expect(api.canSubmit.value).toBeTruthy();

    api.setLineSellPrice(api.items.value[0]!.localId, 280);
    expect(api.canSubmit.value).toBe(false);

    api.setLineSellPrice(api.items.value[0]!.localId, 350);
    expect(api.canSubmit.value).toBeTruthy();

    const res = await api.submitMutation.mutateAsync();
    expect(res.order_id).toBe(8001);
    expect(createDropshipOrderMock).toHaveBeenCalledWith(
      30,
      11,
      [
        {
          product_id: 201,
          listing_id: 501,
          grade_tag_id: 1,
          global_stock_id: 901,
          quantity: 2,
          customer_sell_price_amount: 350,
          customer_sell_price_currency_id: 1,
        },
      ],
      expect.objectContaining({
        recipientName: 'Ayesha',
        recipientPhone: '01711000111',
        shippingAddress: 'Banani, Dhaka',
      }),
    );
  });

  it('clears selectedCustomerGroupId and lineItems when selectedShopId changes', async () => {
    const tenantId = ref(15);
    const api = useManualDropshipOrder({ tenantId });

    api.selectedShopId.value = 30;
    await nextTick();
    api.selectedCustomerGroupId.value = 11;
    await nextTick();
    api.addListing(makeDropshipListing());
    expect(api.items.value).toHaveLength(1);

    api.selectedShopId.value = 31;
    await nextTick();
    expect(api.selectedCustomerGroupId.value).toBeNull();
    expect(api.items.value).toHaveLength(0);
  });
});

describe('Order-to-AR-Bill payload & line aggregation (CatalogOrderCreateBillPage)', () => {
  it('builds draft wholesale AR bill payload linked to shop_order', () => {
    const payload = buildShopOrderKernelDraftBillPayload({
      booksTenantId: 15,
      orderId: 9001,
      customerProfileId: 400,
      tenantMirrorProfileId: 500,
      sourceKey: 'catalog_wholesale:test-key',
      recipientName: '  Rahim  ',
      recipientPhone: ' 01711000999 ',
      recipientAddress: ' ',
    }) as Record<string, any>;

    expect(payload.tenant_id).toBe(15);
    expect(payload.kind).toBe('sales_invoice_wholesale');
    expect(payload.auto_issue).toBe(false);
    expect(payload.source_type).toBe('shop_order');
    expect(payload.source_id).toBe('9001');
    expect(payload.meta.shop_order_id).toBe(9001);
    expect(payload.meta.delivery_kind).toBe('take');
    expect(payload.meta.recipient_name).toBe('Rahim');
    expect(payload.meta.recipient_phone).toBe('01711000999');
    expect(payload.meta.recipient_address).toBeUndefined();
  });

  it('aggregates picked qty on bill for a given order item id', () => {
    const lines = [
      {
        id: 1,
        quantity: 2,
        unit_price: 500,
        global_stock_id: 901,
        line_meta: { shop_order_item_id: 55 },
      },
      {
        id: 2,
        quantity: 3,
        unit_price: 500,
        global_stock_id: 902,
        line_meta: { shop_order_item_id: 55 },
      },
      {
        id: 3,
        quantity: 1,
        unit_price: 100,
        global_stock_id: null,
        line_meta: { line_type: 'charge' },
      },
    ] as unknown as CatalogBillLineSourceRow[];

    expect(qtyOnBillForOrderItem(lines, 55)).toBe(5);
    expect(qtyOnBillForOrderItem(lines, 99)).toBe(0);
  });
});

describe('Status Transitions (useDropshipOrderActions & catalogOrderStatus)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('routes processing -> ready_for_pickup through confirmB2bInvoiceDialogOpen and calls RPC for other transitions', async () => {
    const order = ref<ShopOrder>({
      id: 8001,
      status: 'processing',
      global_invoice_id: null,
      order_no: 'DS-8001',
    } as ShopOrder);
    const refetchOrderDetail = vi.fn().mockResolvedValue(undefined);
    const form = reactive({
      shipping_address: 'Dhaka',
      thana: '',
      district: 'Dhaka',
      post_code: '',
      cod_collect_amount: 500,
      package_weight_band: 'under_1kg',
      sender_name: 'Shop',
      pickup_phone: '01700000000',
      pickup_address: 'Mirpur',
      allow_open_box: false,
      delivery_instruction_notes: '',
      courier_service_id: null,
      courier_awb_number: '',
      courier_consignment_id: '',
      courier_tracking_url: '',
      courier_cost_amount: 60,
    });

    const actions = useDropshipOrderActions(
      ref('acme'),
      order,
      form,
      ref(undefined),
      refetchOrderDetail,
      ref([]),
    );

    await actions.onUpdateStatus('ready_for_pickup');
    expect(actions.confirmB2bInvoiceDialogOpen.value).toBe(true);
    expect(supabaseRpcMock).not.toHaveBeenCalled();

    supabaseRpcMock.mockResolvedValue({ data: { success: true }, error: null });
    await actions.onUpdateStatus('cancelled');
    expect(supabaseRpcMock).toHaveBeenCalledWith('advance_dropship_order_status', {
      p_order_id: 8001,
      p_target_status: 'cancelled',
    });
    expect(refetchOrderDetail).toHaveBeenCalled();
  });

  it('normalizes catalog statuses and maps progress keys consistently', () => {
    expect(normalizeCatalogOrderStatus('costing_pending')).toBe('submitted');
    expect(normalizeCatalogOrderStatus('negotiating')).toBe('priced');
    expect(normalizeCatalogOrderStatus('ordered')).toBe('dispatch');
    expect(normalizeCatalogOrderStatus('packed')).toBe('dispatch');

    expect(mapStatusToProgressKey('procuring', true)).toBe('fulfillment');
    expect(mapStatusToProgressKey('delivered', true)).toBe('fulfillment');
    expect(mapStatusToProgressKey('closed', true)).toBe('fulfillment');
    expect(mapStatusToProgressKey('countered', false)).toBe('priced');
    expect(mapStatusToProgressKey('cancelled', true)).toBe('submitted');
  });

  it('allows staff (app scope) to edit catalog line quantity through procuring', () => {
    expect(isCatalogStaffQuantityEditable('submitted')).toBe(true);
    expect(isCatalogStaffQuantityEditable('countered')).toBe(true);
    expect(isCatalogStaffQuantityEditable('confirmed')).toBe(true);
    expect(isCatalogStaffQuantityEditable('procuring')).toBe(true);

    expect(isCatalogStaffQuantityEditable('priced')).toBe(false);
    expect(isCatalogStaffQuantityEditable('final_offered')).toBe(false);
    expect(isCatalogStaffQuantityEditable('dispatch')).toBe(false);
    expect(isCatalogStaffQuantityEditable('delivered')).toBe(false);
    expect(isCatalogStaffQuantityEditable('closed')).toBe(false);
    expect(isCatalogStaffQuantityEditable('cancelled')).toBe(false);
  });
});
