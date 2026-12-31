// @vitest-environment jsdom
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { describe, expect, it, vi } from 'vitest';
import PpArBillDetailPane from '../ar-bills/PpArBillDetailPane.vue';
import PpArBillsSidebar from '../ar-bills/PpArBillsSidebar.vue';
import PpArBundleDetailPane from '../ar-bills/PpArBundleDetailPane.vue';
import PpArStoreOrderPane from '../ar-bills/PpArStoreOrderPane.vue';

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

const sharedStubs = {
  TfSkeletonRows: { template: '<div data-test="skeleton" />' },
  TfEmptyState: {
    props: ['title', 'message'],
    template: '<div data-test="empty-state">{{ title }} {{ message }}</div>',
  },
  TfStatusBadge: {
    props: ['status', 'label'],
    template: '<span data-test="status-badge">{{ label }}</span>',
  },
  TfBtn: {
    props: ['label', 'disable', 'loading'],
    emits: ['click'],
    template: '<button :disabled="disable" @click="$emit(\'click\')"><slot />{{ label }}</button>',
  },
  PpBundlePackingCard: { template: '<div data-test="packing-card" />' },
  PpArStoreExtrasCard: { template: '<div data-test="extras-card" />' },
};

describe('PpArBillsSidebar.vue', () => {
  const baseProps = {
    workspaceTab: 'bundles',
    activeView: 'bundle' as const,
    canCreateBundle: true,
    bundles: [
      {
        id: 1,
        bundle_no: 'BND-001',
        title: 'April Batch',
        status: 'open',
        bill_count: 2,
        currency_code: 'BDT',
        total_amount: 5000,
        paid_amount: 1000,
        due_amount: 4000,
      },
    ],
    bundlesLoading: false,
    hasMoreBundles: false,
    fetchingMoreBundles: false,
    selectedBundleId: 1,
    totalStoreOrderCount: 1,
    storeOrderFilter: 'all' as const,
    storeOrderFilterOptions: [
      { value: 'all' as const, label: 'All' },
      { value: 'ready' as const, label: 'Ready' },
    ],
    storeOrdersLoading: false,
    ordersByStore: [],
    hasMoreStoreOrders: false,
    fetchingMoreStoreOrders: false,
    collapsedStores: {},
    collapsedOrders: {},
    selectedOrderKey: null,
    selectedBillId: null,
  };

  it('renders bundles list, emits create-bundle and select-bundle', async () => {
    const wrapper = mount(PpArBillsSidebar, {
      props: baseProps as never,
      global: { plugins: [Quasar], stubs: sharedStubs },
    });

    expect(wrapper.text()).toContain('BND-001');
    expect(wrapper.text()).toContain('Due 4000');

    const newBtn = wrapper.findAll('button').find((b) => b.text().includes('New bundle'));
    expect(newBtn).toBeDefined();
    await newBtn!.trigger('click');
    expect(wrapper.emitted('create-bundle')).toHaveLength(1);

    await wrapper.find('.tf-ar-bills__bundle-row').trigger('click');
    expect(wrapper.emitted('select-bundle')?.[0]).toEqual([1]);
  });

  it('switches to store orders tab and emits filter updates', async () => {
    const wrapper = mount(PpArBillsSidebar, {
      props: { ...baseProps, workspaceTab: 'orders' } as never,
      global: { plugins: [Quasar], stubs: sharedStubs },
    });

    expect(wrapper.text()).toContain('Store Orders');
    await wrapper.find('[data-test="store-order-filter-ready"]').trigger('click');
    expect(wrapper.emitted('update:storeOrderFilter')?.[0]).toEqual(['ready']);
  });
});

describe('PpArBundleDetailPane.vue', () => {
  it('renders bundle totals, emits create-cargo, update-status, and issue-bills', async () => {
    const bundleDetail = {
      bundle: { id: 10, bundle_no: 'BND-010', title: 'Dhaka Lot', status: 'open', currency_code: 'BDT' },
      summary: { bill_count: 2, total_amount: 3500, paid_amount: 1000, due_amount: 2500 },
      bills: [
        {
          bill_id: 101,
          invoice_no: 'AR-101',
          kind: 'proxy_purchase_ar',
          status: 'draft',
          total_amount: 1500,
          paid_amount: 0,
          due_amount: 1500,
        },
        {
          bill_id: 102,
          invoice_no: 'AR-102',
          kind: 'proxy_purchase_ar_cargo',
          status: 'issued',
          total_amount: 2000,
          paid_amount: 1000,
          due_amount: 1000,
        },
      ],
    };

    const wrapper = mount(PpArBundleDetailPane, {
      props: {
        loading: false,
        tenantId: 1,
        bundleDetail,
        sortedBundleBills: bundleDetail.bills,
        bundleDraftBillIds: [101],
        downloadingBundlePdf: false,
        updatingStatus: false,
        issuingBills: false,
        deletingDraft: false,
        removingBill: false,
      } as never,
      global: { plugins: [Quasar], stubs: sharedStubs },
    });

    expect(wrapper.text()).toContain('BND-010');
    expect(wrapper.text()).toContain('3500.00');
    expect(wrapper.text()).toContain('AR-101');

    await wrapper.find('[data-test="bundle-issue-all-btn"]').trigger('click');
    expect(wrapper.emitted('issue-bills')?.[0]?.[0]).toEqual([101]);

    const closeBtn = wrapper.findAll('button').find((b) => b.text().includes('Close bundle'));
    await closeBtn!.trigger('click');
    expect(wrapper.emitted('update-status')?.[0]).toEqual(['closed']);

    const cargoBtn = wrapper.findAll('button').find((b) => b.text().includes('Create AR Cargo Bill'));
    await cargoBtn!.trigger('click');
    expect(wrapper.emitted('create-cargo')).toHaveLength(1);
  });
});

describe('PpArBillDetailPane.vue', () => {
  const baseBillProps = {
    loading: false,
    workspaceTab: 'orders',
    selectedBundleId: null,
    orderContext: { key: 'zara.com::ORD-1', storeHost: 'zara.com', orderNo: 'ORD-1' },
    billHeader: {
      bill_id: 201,
      invoice_no: 'AR-201',
      status: 'draft',
      kind: 'proxy_purchase_ar',
      currency_code: 'BDT',
      total_amount: 1200,
      paid_amount: 0,
      due_amount: 1200,
    },
    isCargoBill: false,
    listRow: {
      bill_id: 201,
      invoice_no: 'AR-201',
      status: 'draft',
      total_amount: 1200,
      paid_amount: 0,
      due_amount: 1200,
      bundles: [],
    },
    actionRow: {
      bill_id: 201,
      invoice_no: 'AR-201',
      status: 'draft',
      total_amount: 1200,
      paid_amount: 0,
      due_amount: 1200,
      bundles: [],
    },
    workingLines: [],
    sourceCurrency: 'GBP',
    profitPct: 10,
    rate: 150,
    effectiveRate: 150,
    cargoWeightKg: 0,
    cargoRatePerKg: 0,
    shippingFee: 0,
    taxFee: 0,
    otherFee: 0,
    applyProfitOnFees: false,
    apExtrasSummary: [],
    note: '',
    sourceSubtotal: 8,
    afterProfitSubtotal: 8.8,
    bdtTotal: 1200,
    cargoBdtTotal: 0,
    openBundleOptions: [],
    inlineBundleTarget: null,
    deletingDraft: false,
    voiding: false,
    savingDraft: false,
    canSave: true,
    issuingBills: false,
    staplingBill: false,
    maxQtyForLine: () => 5,
  };

  it('renders draft actions and emits issue-bill, save-draft, and select-order breadcrumb', async () => {
    const wrapper = mount(PpArBillDetailPane, {
      props: baseBillProps as never,
      global: { plugins: [Quasar], stubs: sharedStubs },
    });

    expect(wrapper.text()).toContain('AR-201');
    await wrapper.find('[data-test="bill-back-to-order-btn"]').trigger('click');
    expect(wrapper.emitted('select-order')?.[0]).toEqual(['zara.com::ORD-1']);

    await wrapper.find('[data-test="edit-issue-bill-btn"]').trigger('click');
    expect(wrapper.emitted('issue-bill')?.[0]).toEqual([[201], 'AR-201']);

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save draft'));
    await saveBtn!.trigger('click');
    expect(wrapper.emitted('save-draft')).toHaveLength(1);
  });

  it('renders readonly summary for issued bills and hides draft-only buttons', () => {
    const wrapper = mount(PpArBillDetailPane, {
      props: {
        ...baseBillProps,
        billHeader: { ...baseBillProps.billHeader, status: 'issued' },
      } as never,
      global: { plugins: [Quasar], stubs: sharedStubs },
    });

    expect(wrapper.find('[data-test="ar-bill-readonly-summary"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="edit-issue-bill-btn"]').exists()).toBe(false);
  });
});

describe('PpArStoreOrderPane.vue', () => {
  it('renders store order header, existing bills table, and emits issue-bills and select-bill', async () => {
    const orderGroup = {
      key: 'zara.com::ORD-77',
      storeHost: 'zara.com',
      orderNo: 'ORD-77',
      orderLines: [],
      billableLines: [],
      bills: [
        {
          bill_id: 301,
          invoice_no: 'AR-301',
          status: 'draft',
          total_amount: 900,
          paid_amount: 0,
          due_amount: 900,
          pp_is_group_charges_bill: false,
          bundles: [{ bundle_id: 5, bundle_no: 'BND-5' }],
        },
      ],
    };

    const wrapper = mount(PpArStoreOrderPane, {
      props: {
        orderGroup,
        orderGroupDraftBillIds: [301],
        creditNotesByBillId: new Map(),
        openBundleOptions: [],
        inlineBundleTargetByBillId: {},
        issuingBills: false,
        voiding: false,
        staplingBill: false,
        displayOrderLines: [],
        allSelected: false,
        selectedIdSet: new Set<number>(),
        selectedLineCount: 0,
        bulkOrderNoInput: '',
        assigningOrderNo: false,
        createBillQty: {},
        profitPct: 10,
        rate: 150,
        sourceCurrency: 'GBP',
        effectiveRate: 150,
        existingGroupArBillCount: 1,
        apExtrasSummary: [],
        shippingFee: 0,
        taxFee: 0,
        otherFee: 0,
        applyProfitOnFees: false,
        targetBundleId: null,
        note: '',
        availableQtyForLine: () => 0,
        createLineBdt: () => 0,
      } as never,
      global: { plugins: [Quasar], stubs: sharedStubs },
    });

    expect(wrapper.text()).toContain('zara.com');
    expect(wrapper.text()).toContain('#ORD-77');
    expect(wrapper.text()).toContain('AR-301');

    await wrapper.find('[data-test="order-issue-all-btn"]').trigger('click');
    expect(wrapper.emitted('issue-bills')?.[0]?.[0]).toEqual([301]);

    await wrapper.find('a').trigger('click');
    expect(wrapper.emitted('select-bill')?.[0]).toEqual([301, 'zara.com::ORD-77']);
  });
});
