// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  routeState,
  authState,
  showSuccessMock,
  showErrorMock,
  requestConfirmationMock,
  requestUnsavedLeaveChoiceMock,
  buyDocsDataRef,
  buyDocsLoadingRef,
  detailItemsRef,
  documentHeaderRef,
  hasMoreItemsRef,
  isFetchingNextPageRef,
  refetchDetailMock,
  fetchAllPagesMock,
  bulkSaveMutateAsyncMock,
  vendorsDataRef,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  routeState: {
    params: { documentType: 'shop_order', documentId: '100', tenantSlug: 'acme' } as Record<string, string>,
    query: {} as Record<string, string>,
  },
  authState: {
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
    selectedTenant: null as { id: number; parent_id?: number | null } | null,
  },
  showSuccessMock: vi.fn(),
  showErrorMock: vi.fn(),
  requestConfirmationMock: vi.fn(async () => true),
  requestUnsavedLeaveChoiceMock: vi.fn(async () => 'discard' as 'save' | 'discard' | 'stay'),
  buyDocsDataRef: { value: { documents: [] as any[] } },
  buyDocsLoadingRef: { value: false },
  detailItemsRef: { value: [] as any[] },
  documentHeaderRef: { value: null as any },
  hasMoreItemsRef: { value: false },
  isFetchingNextPageRef: { value: false },
  refetchDetailMock: vi.fn(async () => undefined),
  fetchAllPagesMock: vi.fn(async () => undefined),
  bulkSaveMutateAsyncMock: vi.fn(async () => undefined),
  vendorsDataRef: {
    value: [
      { id: 1, code: 'V1', name: 'Vendor One' },
      { id: 2, code: 'V2', name: 'Vendor Two' },
    ],
  },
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
  onBeforeRouteLeave: vi.fn(),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('src/modules/tenant/stores/tenantStore', () => ({
  useTenantStore: () => ({ currentTenant: { id: 10 } }),
}));

vi.mock('src/composables/useBreadcrumbs', () => ({
  useBreadcrumbs: () => ({
    setCustomBreadcrumbs: vi.fn(),
    clearCustomBreadcrumbs: vi.fn(),
  }),
}));

vi.mock('src/utils/appFeedback', () => ({
  parseSupabaseError: (_e: unknown, fallback: string) => fallback,
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
  requestConfirmation: requestConfirmationMock,
  requestUnsavedLeaveChoice: requestUnsavedLeaveChoiceMock,
}));

vi.mock('@tanstack/vue-query', () => ({
  useQuery: () => ({
    data: ref(vendorsDataRef.value),
  }),
  useQueryClient: () => ({
    invalidateQueries: vi.fn(),
  }),
}));

vi.mock('../../composables/useProcurementDemandBuyDocumentsQuery', () => ({
  useProcurementDemandBuyDocumentsQuery: () => ({
    data: ref(buyDocsDataRef.value),
    isLoading: ref(buyDocsLoadingRef.value),
  }),
}));

vi.mock('../../composables/useProcurementDemandBuyDocumentInfiniteQuery', () => ({
  useProcurementDemandBuyDocumentInfiniteQuery: () => ({
    demandItems: ref(detailItemsRef.value),
    documentHeader: ref(documentHeaderRef.value),
    hasMoreItems: ref(hasMoreItemsRef.value),
    isFetchingNextPage: ref(isFetchingNextPageRef.value),
    isLoading: ref(false),
    isError: ref(false),
    error: ref(null),
    refetch: refetchDetailMock,
    fetchNextPage: vi.fn(),
    fetchAllPages: fetchAllPagesMock,
  }),
}));

vi.mock('../../composables/useProcurementPlacementMutations', () => ({
  useBulkUpsertPreorderDemandVendorPlacementsMutation: () => ({
    mutateAsync: bulkSaveMutateAsyncMock,
  }),
}));

import ProcurementDemandPage from '../ProcurementDemandPage.vue';
import ProcurementDemandBuyDocumentPage from '../ProcurementDemandBuyDocumentPage.vue';

const qPageStub = { template: '<div class="q-page"><slot /></div>' };

describe('Procurement Demand Pages', () => {
  let pinia: ReturnType<typeof createPinia>;

  beforeEach(() => {
    pinia = createPinia();
    setActivePinia(pinia);
    vi.clearAllMocks();
    authState.tenantId = 10;
    authState.tenantSlug = 'acme';
    authState.selectedTenant = null;
    routeState.params = { documentType: 'shop_order', documentId: '100', tenantSlug: 'acme' };
    routeState.query = {};
    buyDocsDataRef.value = { documents: [] };
    buyDocsLoadingRef.value = false;
    detailItemsRef.value = [];
    documentHeaderRef.value = null;
    hasMoreItemsRef.value = false;
    isFetchingNextPageRef.value = false;
  });

  describe('ProcurementDemandPage.vue', () => {
    it('renders empty state when no procuring documents exist', async () => {
      const wrapper = mount(ProcurementDemandPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub },
        },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('No procuring documents');
    });

    it('renders documents and navigates to demand document or source order', async () => {
      buyDocsDataRef.value = {
        documents: [
          {
            document_type: 'shop_order',
            document_id: 100,
            shop_order_no: 'SO-100',
            document_name: 'Order 100',
            profile_name: 'Customer A',
            customer_group_name: 'VIP',
            has_under_ordered_lines: true,
            under_ordered_line_count: 2,
            line_count: 5,
          },
          {
            document_type: 'pbc_costing_file',
            document_id: 200,
            shop_order_no: null,
            document_name: 'Costing 200',
            profile_name: null,
            customer_group_name: null,
            has_under_ordered_lines: false,
            under_ordered_line_count: 0,
            line_count: 3,
          },
        ],
      };

      const wrapper = mount(ProcurementDemandPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub },
        },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('SO-100');
      expect(wrapper.text()).toContain('Vendor order incomplete');
      expect(wrapper.text()).toContain('2/5 lines short');
      expect(wrapper.text()).toContain('Costing 200');

      const heads = wrapper.findAll('.demand-buy-doc__head');
      await heads[0]!.trigger('click');
      expect(routerPushMock).toHaveBeenCalledWith({
        name: 'app-procurement-demand-document',
        params: { tenantSlug: 'acme', documentType: 'shop_order', documentId: '100' },
        query: { documentName: 'SO-100' },
      });

      const orderBtns = wrapper.findAll('button').filter((b) => b.text().includes('Order'));
      await orderBtns[1]!.trigger('click');
      expect(routerPushMock).toHaveBeenCalledWith({
        name: 'product-based-costing-file-details-page',
        params: { tenantSlug: 'acme', id: '200' },
      });
    });
  });

  describe('ProcurementDemandBuyDocumentPage.vue', () => {
    const sampleItems = [
      {
        source_type: 'shop_order_item',
        source_id: 1,
        name: 'Classic Tee',
        barcode: 'BC-101',
        product_code: 'TEE-01',
        quantity: 10,
        need_quantity: 10,
        placed_quantity: 0,
        unit_demand_buy_price_amount: 5.5,
        unit_sell_price_amount: 10,
        vendor_code: null,
        vendor_placements: [],
      },
      {
        source_type: 'shop_order_item',
        source_id: 2,
        name: 'Denim Jacket',
        barcode: 'BC-202',
        product_code: 'JKT-02',
        quantity: 4,
        need_quantity: 4,
        placed_quantity: 0,
        unit_demand_buy_price_amount: 20,
        unit_sell_price_amount: 35,
        vendor_code: null,
        vendor_placements: [],
      },
    ];

    const mountBuyDoc = () =>
      mount(ProcurementDemandBuyDocumentPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: {
            QPage: qPageStub,
            ProcurementDemandBuyLines: {
              props: ['items', 'lineDrafts', 'selectedLineKeys'],
              emits: ['toggle-select', 'update-draft'],
              template: '<div class="stub-lines">{{ items.length }} lines</div>',
            },
            ProcurementDemandBuyBulkPasteDialog: {
              props: ['modelValue', 'saving'],
              emits: ['apply'],
              template: '<div class="stub-bulk-paste" />',
            },
          },
        },
      });

    it('selects lines, applies bulk vendor, and saves placements', async () => {
      detailItemsRef.value = sampleItems;
      documentHeaderRef.value = {
        document_type: 'shop_order',
        document_id: 100,
        shop_order_no: 'SO-100',
        profile_name: 'Customer A',
      };

      const wrapper = mountBuyDoc();
      await flushPromises();

      expect(wrapper.text()).toContain('SO-100');
      expect(wrapper.text()).toContain('2 lines');

      // Toggle select all lines via QCheckbox
      const selectAllCheckbox = wrapper.findComponent({ name: 'QCheckbox' });
      await selectAllCheckbox.vm.$emit('update:modelValue', true);
      await flushPromises();
      expect(wrapper.text()).toContain('2 selected');

      // Choose vendor V1 on bulk bar
      const vendorSelect = wrapper.findComponent({ name: 'QSelect' });
      await vendorSelect.vm.$emit('update:modelValue', 'V1');
      await flushPromises();

      // Click Bulk update
      const bulkBtn = wrapper.findAll('button').find((b) => b.text().includes('Bulk update'));
      await bulkBtn!.trigger('click');
      await flushPromises();

      expect(showSuccessMock).toHaveBeenCalledWith('Vendor set on 2 line(s). Save to persist.');
      // Totals bar should reflect 14 placed qty (10 + 4)
      expect(wrapper.text()).toContain('14');

      // Click Save
      const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save'));
      expect(saveBtn).toBeDefined();
      await saveBtn!.trigger('click');
      await flushPromises();

      expect(bulkSaveMutateAsyncMock).toHaveBeenCalledTimes(1);
      expect(showSuccessMock).toHaveBeenCalledWith('Vendor orders saved.');
    });

    // BUG-HUNT: In onBulkPasteApply, if validatePlacementDraftsForPersist fails on a later row,
    // it returns early after already mutating lineDrafts for earlier rows, leaving documentDirty=true with partial edits.
    it('does not leave partial dirty lineDrafts when bulk paste validation fails on a later row', async () => {
      detailItemsRef.value = sampleItems;
      const wrapper = mountBuyDoc();
      await flushPromises();

      const vendorSelect = wrapper.findComponent({ name: 'QSelect' });
      await vendorSelect.vm.$emit('update:modelValue', 'V1');
      await flushPromises();

      const bulkPasteStub = wrapper.findComponent('.stub-bulk-paste');
      // Row 1 valid, Row 2 invalid (unit_price only with no quantity -> fails validatePlacementDraftsForPersist)
      await (bulkPasteStub as any).vm.$emit('apply', [
        { barcode: 'BC-101', product_code: 'TEE-01', quantity: '5', unit_price: '6' },
        { barcode: 'BC-202', product_code: 'JKT-02', quantity: '', unit_price: '20' },
      ]);
      await flushPromises();

      expect(showErrorMock).toHaveBeenCalled();
      expect(bulkSaveMutateAsyncMock).not.toHaveBeenCalled();
      // Save/Cancel dirty bar should NOT appear if bulk paste aborted due to validation failure
      const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save'));
      expect(saveBtn).toBeUndefined();
    });
  });
});
