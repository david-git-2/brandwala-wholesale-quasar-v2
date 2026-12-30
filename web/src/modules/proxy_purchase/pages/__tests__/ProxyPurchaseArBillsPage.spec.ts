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
    listGroups: vi.fn().mockResolvedValue([]),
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

  it('displays the selected customer total due excluding draft bills', async () => {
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
        items_amount: 500,
        extras_amount: 0,
        total_amount: 500,
        paid_amount: 100,
        due_amount: 400,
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
        total_amount: 300,
        paid_amount: 50,
        due_amount: 250,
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

    const { wrapper } = mountPage();
    await flushPromises();

    expect(getCustomerReportDetailMock).toHaveBeenCalledWith(10, 5);
    const dueEl = wrapper.find('[data-test="selected-customer-total-due"]');
    expect(dueEl.exists()).toBe(true);
    expect(dueEl.text()).toContain('Total Due BDT 650.00');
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
