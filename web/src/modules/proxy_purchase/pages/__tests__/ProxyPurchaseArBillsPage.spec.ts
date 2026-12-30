import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar, QLayout, QPageContainer } from 'quasar';
import { reactive } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { sumBundleBoxWeightKg } from '../../utils/bundleWeight';

const {
  listCustomerGroupsMock,
  listArBundlesPageMock,
  listArStoreOrderGroupsPageMock,
  listArCreditNotesMock,
  getCustomerReportDetailMock,
  getArBillMock,
  updateArBillDraftMock,
  voidArBillMock,
  createArBillFromLinesMock,
  deleteDraftBillMock,
  issueBillMock,
  listProfileCashbookBundlesMock,
  payBillsMock,
  addBillsToBundleMock,
  createBundleMock,
  updateBundleMock,
  removeBillFromBundleMock,
  getBundleMock,
  showSuccessMock,
  showErrorMock,
  mockRoute,
} = vi.hoisted(() => {
  const createMemStorage = (): Storage => {
    const store = new Map<string, string>();
    return {
      get length() { return store.size; },
      clear() { store.clear(); },
      getItem(key: string) { return store.has(key) ? store.get(key)! : null; },
      key(index: number) { return Array.from(store.keys())[index] ?? null; },
      removeItem(key: string) { store.delete(key); },
      setItem(key: string, value: string) { store.set(key, String(value)); },
    };
  };
  vi.stubGlobal('localStorage', createMemStorage());
  vi.stubGlobal('sessionStorage', createMemStorage());
  vi.stubGlobal('ResizeObserver', class { observe() {} unobserve() {} disconnect() {} });
  return {
    listCustomerGroupsMock: vi.fn(),
    listArBundlesPageMock: vi.fn(),
    listArStoreOrderGroupsPageMock: vi.fn(),
    listArCreditNotesMock: vi.fn(),
    getCustomerReportDetailMock: vi.fn(),
    getArBillMock: vi.fn(),
    updateArBillDraftMock: vi.fn(),
    voidArBillMock: vi.fn(),
    createArBillFromLinesMock: vi.fn(),
    deleteDraftBillMock: vi.fn(),
    issueBillMock: vi.fn(),
    listProfileCashbookBundlesMock: vi.fn(),
    payBillsMock: vi.fn(),
    addBillsToBundleMock: vi.fn(),
    createBundleMock: vi.fn(),
    updateBundleMock: vi.fn(),
    removeBillFromBundleMock: vi.fn(),
    getBundleMock: vi.fn(),
    showSuccessMock: vi.fn(),
    showErrorMock: vi.fn(),
    mockRoute: {
      path: '/acme/proxy-purchase/ar-bills',
      fullPath: '/acme/proxy-purchase/ar-bills',
      params: { tenantSlug: 'acme' } as Record<string, unknown>,
      query: { customer: '5', view: 'bundle', bundle: '1' } as Record<string, unknown>,
    },
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

vi.mock('vue-router', async (importOriginal) => {
  const actual = await importOriginal<typeof import('vue-router')>();
  return {
    ...actual,
    useRoute: () => mockRoute,
    useRouter: () => ({ push: vi.fn(), replace: vi.fn(), resolve: () => ({ href: '#' }) }),
  };
});

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
}));

vi.mock('../../repositories/ppPeopleRepository', () => ({
  ppPeopleRepository: {
    listCustomerGroups: listCustomerGroupsMock,
    listGroups: listCustomerGroupsMock,
  },
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    listArBundlesPage: listArBundlesPageMock,
    listArStoreOrderGroupsPage: listArStoreOrderGroupsPageMock,
    listArCreditNotes: listArCreditNotesMock,
    getCustomerReportDetail: getCustomerReportDetailMock,
    getArBill: getArBillMock,
    updateArBillDraft: updateArBillDraftMock,
    voidArBill: voidArBillMock,
    createArBillFromLines: createArBillFromLinesMock,
    listBundleBoxes: vi.fn().mockResolvedValue([]),
  },
}));

vi.mock('src/modules/finance/submodules/bills_pays/repositories/billsRepository', () => ({
  billsRepository: {
    deleteDraftBill: deleteDraftBillMock,
    issueBill: issueBillMock,
  },
}));

vi.mock('src/modules/finance/submodules/bills_pays/repositories/moneyKernelRepository', () => ({
  moneyKernelRepository: {
    listProfileCashbookBundles: listProfileCashbookBundlesMock,
    payBills: payBillsMock,
  },
}));

vi.mock('src/modules/finance/submodules/bills_pays/repositories/billBundleRepository', () => ({
  billBundleRepository: {
    addBillsToBundle: addBillsToBundleMock,
    createBundle: createBundleMock,
    updateBundle: updateBundleMock,
    removeBillFromBundle: removeBillFromBundleMock,
    getBundle: getBundleMock,
  },
}));

vi.mock('../../repositories/ppPurchaseRequestRepository', () => ({
  ppPurchaseRequestRepository: {
    updateLineForStaff: vi.fn(),
  },
}));

import { useAuthStore, type AuthAccessSnapshot } from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyPurchaseArBillsPage from '../ProxyPurchaseArBillsPage.vue';

function buildSnapshot(): AuthAccessSnapshot {
  return {
    scope: 'workspace' as any,
    matchedRole: 'tenant_admin' as any,
    savedAt: new Date().toISOString(),
    user: { id: 'u-1', email: 'admin@acme.test', fullName: 'Admin', avatarUrl: null, provider: 'google' },
    member: {
      id: 1,
      email: 'admin@acme.test',
      role: 'admin',
      actorType: 'tenant_member' as any,
      name: 'Admin',
      tenantId: 10,
      customerGroupId: null,
      isActive: true,
      createdAt: null,
      updatedAt: null,
    },
    tenant: { id: 10, name: 'Acme', slug: 'acme', isActive: true },
    customerGroup: null,
    activeModuleKeys: ['proxy_purchase'],
    effectiveGrants: [],
    tenantRoleId: null,
    isAdmin: true,
    permissionVersion: 1,
  };
}

function makeBundleDetail(status: 'open' | 'closed' = 'open', billIds: number[] = [101]) {
  return {
    bundle: {
      id: 1,
      tenant_id: 10,
      bundle_no: 'BND-001',
      bundle_kind: 'proxy_purchase_ar',
      title: 'Acme Bundle',
      counterparty_profile_id: 55,
      currency_code: 'BDT',
      status,
      note: null,
      meta: {},
      created_at: '2026-01-01T00:00:00Z',
      updated_at: '2026-01-01T00:00:00Z',
    },
    bills: billIds.map((bid) => ({
      bill_id: bid,
      invoice_no: `AR-${bid}`,
      kind: 'proxy_purchase_ar',
      status: 'issued',
      total_amount: 500,
      paid_amount: 0,
      due_amount: 500,
      written_off_amount: 0,
      store_host: 'sephora.com',
      origin_order_number: 'ORD-1',
    })),
    summary: {
      total_amount: billIds.length * 500,
      paid_amount: 0,
      due_amount: billIds.length * 500,
      written_off_amount: 0,
    },
  };
}

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  const wrapper = mount(
    {
      components: { QLayout, QPageContainer, ProxyPurchaseArBillsPage },
      template: '<QLayout><QPageContainer><ProxyPurchaseArBillsPage /></QPageContainer></QLayout>',
    },
    {
      global: {
        plugins: [[Quasar, {}], [VueQueryPlugin, { queryClient }]],
      },
    },
  );
  return { wrapper, queryClient };
}

describe('ProxyPurchaseArBillsPage.vue save cache behavior', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    mockRoute.query = reactive({ customer: '5', view: 'bundle', bundle: '1' });
    listCustomerGroupsMock.mockResolvedValue([
      { id: 5, name: 'Acme Customer', profile_id: 55, currency_code: 'BDT' },
    ]);
    listArBundlesPageMock.mockResolvedValue({
      data: [
        {
          ...makeBundleDetail().bundle,
          bill_count: 1,
          total_amount: 500,
          paid_amount: 0,
          due_amount: 500,
          written_off_amount: 0,
        },
      ],
      meta: { has_more: false, next_cursor: null },
    });
    listArStoreOrderGroupsPageMock.mockResolvedValue({
      data: [],
      meta: { has_more: false, next_cursor: null },
    });
    listArCreditNotesMock.mockResolvedValue([]);
    getCustomerReportDetailMock.mockResolvedValue([]);
    listProfileCashbookBundlesMock.mockResolvedValue({ bundles: [] });
    getBundleMock.mockResolvedValue(makeBundleDetail('open', [101]));
  });

  it('updateBundleStatusMutation patches bundle detail and bundles list cache without re-fetching', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    updateBundleMock.mockResolvedValueOnce(makeBundleDetail('closed', [101]));
    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    expect(getBundleMock).toHaveBeenCalledTimes(1);

    const closeBtn = wrapper.findAll('button').find((b) => b.text().includes('Close bundle'));
    expect(closeBtn).toBeDefined();
    await closeBtn!.trigger('click');
    await flushPromises();

    expect(updateBundleMock).toHaveBeenCalledTimes(1);
    expect(getBundleMock).toHaveBeenCalledTimes(1);
    expect(
      queryClient.getQueryData<{ bundle: { status: string } }>(['pp-bundle-detail', 10, 1])?.bundle
        .status,
    ).toBe('closed');
  });

  it('leaves cache intact on failed bundle save and falls back on empty body', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    updateBundleMock.mockRejectedValueOnce(new Error('Bundle update failed'));
    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    const closeBtn = wrapper.findAll('button').find((b) => b.text().includes('Close bundle'));
    await closeBtn!.trigger('click');
    await flushPromises();

    expect(showErrorMock).toHaveBeenCalledWith('Bundle update failed');
    expect(
      queryClient.getQueryData<{ bundle: { status: string } }>(['pp-bundle-detail', 10, 1])?.bundle
        .status,
    ).toBe('open');

    // Empty body falls back to refetching bundle detail
    updateBundleMock.mockResolvedValueOnce(null);
    await closeBtn!.trigger('click');
    await flushPromises();
    expect(getBundleMock).toHaveBeenCalledTimes(2);
  });

  it('sorts AR Cargo bills to the top, shows Delete for draft bills, and opens bill details in a new tab', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getBundleMock.mockResolvedValueOnce({
      ...makeBundleDetail('open', [101]),
      bills: [
        {
          bill_id: 101,
          invoice_no: 'AR-101',
          kind: 'proxy_purchase_ar',
          status: 'issued',
          currency_code: 'BDT',
          total_amount: 500,
          paid_amount: 0,
          due_amount: 500,
          written_off_amount: 0,
          store_host: 'sephora.com',
          origin_order_number: 'ORD-1',
        },
        {
          bill_id: 202,
          invoice_no: 'CARGO-202',
          kind: 'proxy_purchase_ar_cargo',
          status: 'draft',
          currency_code: 'BDT',
          total_amount: 900,
          paid_amount: 0,
          due_amount: 900,
          written_off_amount: 0,
          store_host: null,
          origin_order_number: null,
        },
      ],
    });

    const openSpy = vi.spyOn(window, 'open').mockReturnValue({} as Window);

    const { wrapper } = mountPage();
    await flushPromises();

    // Tabs separate Store Orders & Billing from Bundles & Cargo
    expect(wrapper.text()).toContain('Store Orders & Billing');
    expect(wrapper.text()).toContain('Bundles & Cargo');

    // AR Cargo bill appears before AR Product bill
    const rowsText = wrapper.findAll('tbody tr').map((tr) => tr.text());
    expect(rowsText[0]).toContain('CARGO-202');
    expect(rowsText[1]).toContain('AR-101');

    // Draft bill has icon-only Edit, Delete, and Details buttons; issued bill has Details only (no Edit/Delete)
    const rows = wrapper.findAll('tbody tr');
    const draftButtons = rows[0]!.findAll('button');
    const draftLabels = draftButtons.map((b) => b.attributes('aria-label'));
    expect(draftLabels).toContain('Edit');
    expect(draftLabels).toContain('Delete');
    expect(draftLabels).toContain('Details');
    expect(draftButtons.every((b) => !b.find('.block').exists())).toBe(true);

    const issuedLabels = rows[1]!.findAll('button').map((b) => b.attributes('aria-label'));
    expect(issuedLabels).not.toContain('Edit');
    expect(issuedLabels).not.toContain('Delete');
    expect(issuedLabels).toContain('Details');

    // Clicking invoice link in Bundle Detail opens bill details in a new tab
    const invLink = wrapper.findAll('a').find((a) => a.text().includes('AR-101'));
    expect(invLink).toBeDefined();
    await invLink!.trigger('click');
    await flushPromises();

    expect(openSpy).toHaveBeenCalledWith('#', '_blank', 'noopener,noreferrer');
    openSpy.mockRestore();
  });

  it('shows a clickable bundle chip on store-order bills and navigates to that bundle on click', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());
    mockRoute.query = reactive({ customer: '5' });
    listArStoreOrderGroupsPageMock.mockResolvedValue({
      data: [
        {
          key: 'adidas.co.uk::AUK9CR63549',
          store_host: 'adidas.co.uk',
          order_no: 'AUK9CR63549',
          order_lines: [],
          billable_lines: [],
          has_charges_bill: false,
          bills: [
            {
              bill_id: 501,
              invoice_no: 'AR-PP-20261227-00001',
              status: 'draft',
              total_amount: 7530,
              paid_amount: 0,
              due_amount: 7530,
              pp_is_group_charges_bill: false,
              bundles: [{ bundle_id: 77, bundle_no: 'BND-077', status: 'open' }],
            },
          ],
        },
      ],
      meta: { has_more: false, next_cursor: null },
    });
    listArBundlesPageMock.mockResolvedValue({
      data: [
        {
          ...makeBundleDetail().bundle,
          id: 77,
          bundle_no: 'BND-077',
          title: 'UK Parcel',
          status: 'open',
          bill_count: 1,
          total_amount: 7530,
          paid_amount: 0,
          due_amount: 7530,
          written_off_amount: 0,
        },
      ],
      meta: { has_more: false, next_cursor: null },
    });
    getBundleMock.mockImplementation((_tenantId: number, id: number) =>
      Promise.resolve({
        ...makeBundleDetail('open', [501]),
        bundle: {
          ...makeBundleDetail().bundle,
          id,
          bundle_no: 'BND-077',
          title: 'UK Parcel',
          status: 'open',
        },
      }),
    );

    const { wrapper } = mountPage();
    await flushPromises();

    const chip = wrapper.find('[data-test="store-order-bill-bundle-chip"]');
    expect(chip.exists()).toBe(true);
    expect(chip.text()).toContain('BND-077');

    await chip.trigger('click');
    await flushPromises();

    expect(getBundleMock).toHaveBeenCalledWith(10, 77);
    expect(getArBillMock).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('BND-077');
    expect(wrapper.text()).toContain('UK Parcel');
  });

  it('applies Store Orders group-by/filter chips via the store-order groups RPC query', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());
    mockRoute.query = reactive({ customer: '5' });

    const { wrapper } = mountPage();
    await flushPromises();

    expect(listArStoreOrderGroupsPageMock).toHaveBeenLastCalledWith(10, {
      customerGroupId: 5,
      limit: 25,
      cursor: null,
    });

    await wrapper.find('[data-test="store-order-filter-ready"]').trigger('click');
    await flushPromises();
    expect(listArStoreOrderGroupsPageMock).toHaveBeenLastCalledWith(10, {
      customerGroupId: 5,
      limit: 25,
      cursor: null,
      filter: 'ready',
    });

    await wrapper.find('[data-test="store-order-filter-billed"]').trigger('click');
    await flushPromises();
    expect(listArStoreOrderGroupsPageMock).toHaveBeenLastCalledWith(10, {
      customerGroupId: 5,
      limit: 25,
      cursor: null,
      filter: 'billed',
    });

    await wrapper.find('[data-test="store-order-filter-not_billed_not_ready"]').trigger('click');
    await flushPromises();
    expect(listArStoreOrderGroupsPageMock).toHaveBeenLastCalledWith(10, {
      customerGroupId: 5,
      limit: 25,
      cursor: null,
      filter: 'not_billed_not_ready',
    });

    await wrapper.find('[data-test="store-order-filter-store"]').trigger('click');
    await flushPromises();
    expect(listArStoreOrderGroupsPageMock).toHaveBeenLastCalledWith(10, {
      customerGroupId: 5,
      limit: 25,
      cursor: null,
    });
  });

  it('displays the selected customer total due and balance with BDT commas excluding draft bills', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getCustomerReportDetailMock.mockResolvedValue([
      {
        bill_id: 101,
        invoice_no: 'AR-101',
        invoice_date: '2026-01-10',
        kind: 'proxy_purchase_ar',
        status: 'issued',
        store_host: 'sephora.com',
        currency_code: 'BDT',
        items_amount: 100500,
        extras_amount: 0,
        total_amount: 100500,
        paid_amount: 100,
        due_amount: 100400,
        note: null,
        line_count: 1,
      },
      {
        bill_id: 102,
        invoice_no: 'AR-102',
        invoice_date: '2026-01-11',
        kind: 'proxy_purchase_ar_cargo',
        status: 'partially_paid',
        store_host: null,
        currency_code: 'BDT',
        items_amount: 0,
        extras_amount: 0,
        total_amount: 24850,
        paid_amount: 50,
        due_amount: 24800,
        note: null,
        line_count: 1,
      },
      {
        bill_id: 103,
        invoice_no: 'AR-103',
        invoice_date: '2026-01-12',
        kind: 'proxy_purchase_ar',
        status: 'draft',
        store_host: 'zara.com',
        currency_code: 'BDT',
        items_amount: 999,
        extras_amount: 0,
        total_amount: 999,
        paid_amount: 0,
        due_amount: 999,
        note: null,
        line_count: 1,
      },
    ]);
    listProfileCashbookBundlesMock.mockResolvedValue({
      bundles: [
        { bundle_id: 1, currency_code: 'BDT', amount: 150000 },
        { bundle_id: 2, currency_code: 'BDT', amount: 25500 },
      ],
    });

    const { wrapper } = mountPage();
    await flushPromises();

    expect(getCustomerReportDetailMock).toHaveBeenCalledWith(10, 5);
    expect(listProfileCashbookBundlesMock).toHaveBeenCalledWith(10, 55);
    const dueEl = wrapper.find('[data-test="selected-customer-total-due"]');
    expect(dueEl.exists()).toBe(true);
    expect(dueEl.text()).toContain('Total Due BDT 1,25,200.00');
    const balEl = wrapper.find('[data-test="selected-customer-balance"]');
    expect(balEl.exists()).toBe(true);
    expect(balEl.text()).toContain('Balance BDT 1,75,500.00');
  });

  it('supports issuing individual draft bills and issuing all draft bills at once', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    issueBillMock.mockResolvedValue(undefined);
    getBundleMock.mockResolvedValue({
      ...makeBundleDetail('open', [201, 202]),
      bills: [
        {
          bill_id: 201,
          invoice_no: 'AR-201',
          kind: 'proxy_purchase_ar',
          status: 'draft',
          total_amount: 500,
          paid_amount: 0,
          due_amount: 500,
          written_off_amount: 0,
          store_host: 'sephora.com',
          origin_order_number: 'ORD-1',
        },
        {
          bill_id: 202,
          invoice_no: 'AR-202',
          kind: 'proxy_purchase_ar_cargo',
          status: 'draft',
          total_amount: 300,
          paid_amount: 0,
          due_amount: 300,
          written_off_amount: 0,
          store_host: null,
          origin_order_number: null,
        },
      ],
    });
    getCustomerReportDetailMock.mockResolvedValue([
      {
        bill_id: 201,
        invoice_no: 'AR-201',
        invoice_date: '2026-01-10',
        kind: 'proxy_purchase_ar',
        status: 'draft',
        store_host: 'sephora.com',
        currency_code: 'BDT',
        items_amount: 500,
        extras_amount: 0,
        total_amount: 500,
        paid_amount: 0,
        due_amount: 500,
        note: null,
        line_count: 1,
      },
      {
        bill_id: 202,
        invoice_no: 'AR-202',
        invoice_date: '2026-01-11',
        kind: 'proxy_purchase_ar_cargo',
        status: 'draft',
        store_host: null,
        currency_code: 'BDT',
        items_amount: 0,
        extras_amount: 0,
        total_amount: 300,
        paid_amount: 0,
        due_amount: 300,
        note: null,
        line_count: 1,
      },
    ]);

    const { wrapper } = mountPage();
    await flushPromises();

    // Individual issue from bundle row opens confirmation dialog first
    const individualBtns = wrapper.findAll('[data-test="bundle-issue-bill-btn"]');
    expect(individualBtns.length).toBe(2);
    await individualBtns[0]!.trigger('click');
    await flushPromises();
    expect(issueBillMock).not.toHaveBeenCalled();

    const confirmBtn = document.body.querySelector('[data-test="issue-ar-confirm-btn"]') as HTMLElement | null;
    expect(confirmBtn).not.toBeNull();
    confirmBtn!.click();
    await flushPromises();
    expect(issueBillMock).toHaveBeenCalledWith(202, { tenantId: 10 });

    issueBillMock.mockClear();

    // Issue all drafts at once from customer header opens confirmation dialog
    const issueAllBtn = wrapper.find('[data-test="customer-issue-all-drafts-btn"]');
    expect(issueAllBtn.exists()).toBe(true);
    await issueAllBtn.trigger('click');
    await flushPromises();
    expect(issueBillMock).not.toHaveBeenCalled();

    const confirmAllBtn = document.body.querySelector('[data-test="issue-ar-confirm-btn"]') as HTMLElement | null;
    expect(confirmAllBtn).not.toBeNull();
    confirmAllBtn!.click();
    await flushPromises();
    expect(issueBillMock).toHaveBeenCalledWith(201, { tenantId: 10 });
    expect(issueBillMock).toHaveBeenCalledWith(202, { tenantId: 10 });
  });

  it('pays open AR bills from available customer balance into tenant Main bundle after confirmation', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    payBillsMock.mockResolvedValue({ pays_id: 901 });
    getCustomerReportDetailMock.mockResolvedValue([
      {
        bill_id: 301,
        invoice_no: 'AR-301',
        invoice_date: '2026-12-27',
        kind: 'proxy_purchase_ar',
        status: 'issued',
        store_host: 'sephora.com',
        currency_code: 'BDT',
        items_amount: 100000,
        extras_amount: 0,
        total_amount: 100000,
        paid_amount: 0,
        due_amount: 100000,
        note: null,
        line_count: 1,
      },
      {
        bill_id: 302,
        invoice_no: 'AR-302',
        invoice_date: '2026-12-27',
        kind: 'proxy_purchase_ar_cargo',
        status: 'issued',
        store_host: null,
        currency_code: 'BDT',
        items_amount: 0,
        extras_amount: 0,
        total_amount: 43614.81,
        paid_amount: 0,
        due_amount: 43614.81,
        note: null,
        line_count: 1,
      },
    ]);
    listProfileCashbookBundlesMock.mockResolvedValue({
      bundles: [{ bundle_id: 58, currency_code: 'BDT', amount: 143565 }],
    });

    const { wrapper } = mountPage();
    await flushPromises();

    const payBtn = wrapper.find('[data-test="customer-pay-from-balance-btn"]');
    expect(payBtn.exists()).toBe(true);
    await payBtn.trigger('click');
    await flushPromises();
    expect(payBillsMock).not.toHaveBeenCalled();

    const confirmBtn = document.body.querySelector(
      '[data-test="apply-balance-confirm-btn"]',
    ) as HTMLElement | null;
    expect(confirmBtn).not.toBeNull();
    confirmBtn!.click();
    await flushPromises();

    expect(payBillsMock).toHaveBeenCalledTimes(1);
    expect(payBillsMock).toHaveBeenCalledWith(
      expect.objectContaining({
        tenantId: 10,
        payerProfileId: 55,
        fromPotId: 58,
        amount: 143565,
        toPotId: undefined,
        bundleDebits: null,
        allocations: [
          { bill_id: 301, amount: 100000 },
          { bill_id: 302, amount: 43565 },
        ],
      }),
    );
  });

  it('renders a read-only summary, hides Void on paid bills, and shows the Store/Order breadcrumb', async () => {
    mockRoute.query = { customer: '5', view: 'bill', bill: '201' };
    listArStoreOrderGroupsPageMock.mockResolvedValue({
      data: [
        {
          key: 'adidas.co.uk::AUK9CR63549',
          store_host: 'adidas.co.uk',
          order_no: 'AUK9CR63549',
          order_lines: [],
          billable_lines: [],
          bills: [
            {
              bill_id: 201,
              kind: 'proxy_purchase_ar',
              invoice_no: 'AR-PP-20261227-00001',
              status: 'paid',
              currency_code: 'BDT',
              invoice_date: '2026-12-27',
              note: null,
              total_amount: 7530,
              paid_amount: 7530,
              due_amount: 0,
              written_off_amount: 0,
              created_at: '2026-12-27T00:00:00Z',
              updated_at: '2026-12-27T00:00:00Z',
              meta: {},
              counterparty_profile_id: 55,
              pp_customer_group_id: 5,
              customer_group_name: 'Akash',
              pp_store_host: 'adidas.co.uk',
              pp_origin_order_number: 'AUK9CR63549',
              pp_ar_bill_group_key: 'adidas.co.uk::AUK9CR63549',
              pp_is_group_charges_bill: false,
              bundles: [{ bundle_id: 1, bundle_no: 'BND-000001', title: null, status: 'open' }],
            },
          ],
          has_charges_bill: false,
        },
      ],
      meta: { has_more: false, next_cursor: null },
    });
    getArBillMock.mockResolvedValue({
      bill: {
        bill_id: 201,
        kind: 'proxy_purchase_ar',
        invoice_no: 'AR-PP-20261227-00001',
        status: 'paid',
        currency_code: 'BDT',
        txn_currency_code: 'GBP',
        profit_pct: 8,
        books_exchange_rate: 166,
        total_amount: 7530,
        due_amount: 0,
        shipping_fee: 0,
        tax_fee: 0,
        other_fee: 0,
        apply_profit_on_fees: false,
        note: null,
      },
      lines: [],
    });

    const { wrapper } = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="ar-bill-readonly-summary"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="ar-bill-draft-editor"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="edit-void-bill-btn"]').exists()).toBe(false);

    const breadcrumb = wrapper.find('[data-test="bill-back-to-order-btn"]');
    expect(breadcrumb.exists()).toBe(true);
    expect(breadcrumb.text()).toContain('adidas.co.uk');
    expect(breadcrumb.text()).toContain('#AUK9CR63549');
  });

  it('renders the draft editor and shows Void on unpaid draft bills', async () => {
    mockRoute.query = { customer: '5', view: 'bill', bill: '202' };
    getArBillMock.mockResolvedValue({
      bill: {
        bill_id: 202,
        kind: 'proxy_purchase_ar',
        invoice_no: 'AR-PP-20261227-00002',
        status: 'draft',
        currency_code: 'BDT',
        txn_currency_code: 'GBP',
        profit_pct: 8,
        books_exchange_rate: 166,
        total_amount: 1000,
        due_amount: 1000,
        shipping_fee: 0,
        tax_fee: 0,
        other_fee: 0,
        apply_profit_on_fees: false,
        note: null,
      },
      lines: [],
    });

    const { wrapper } = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="ar-bill-draft-editor"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="ar-bill-readonly-summary"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="edit-void-bill-btn"]').exists()).toBe(true);
  });
});

describe('ProxyPurchaseArBillsPage cargo weight prefill', () => {
  it('sums weight_kg across all boxes in the bundle', () => {
    expect(
      sumBundleBoxWeightKg([
        { weight_kg: 10 },
        { weight_kg: 12.345 },
        { weight_kg: 0.655 },
      ]),
    ).toBe(23);
  });

  it('rounds to 3 decimal places and ignores null/undefined weights', () => {
    expect(
      sumBundleBoxWeightKg([
        { weight_kg: 1.1114 },
        { weight_kg: null },
        { weight_kg: undefined },
        { weight_kg: 2.2222 },
      ]),
    ).toBe(3.334);
  });

  it('returns 0 when there are no boxes or total weight is 0', () => {
    expect(sumBundleBoxWeightKg([])).toBe(0);
    expect(sumBundleBoxWeightKg([{ weight_kg: 0 }, { weight_kg: null }])).toBe(0);
  });
});
