import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { reactive } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  getArBillMock,
  updateArBillDraftMock,
  voidArBillMock,
  showSuccessMock,
  showErrorMock,
  routerReplaceMock,
  routerPushMock,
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
  const ls = createMemStorage();
  const ss = createMemStorage();
  vi.stubGlobal('localStorage', ls);
  vi.stubGlobal('sessionStorage', ss);
  if (typeof window !== 'undefined') {
    Object.defineProperty(window, 'localStorage', { configurable: true, value: ls });
    Object.defineProperty(window, 'sessionStorage', { configurable: true, value: ss });
  }
  return {
    getArBillMock: vi.fn(),
    updateArBillDraftMock: vi.fn(),
    voidArBillMock: vi.fn(),
    showSuccessMock: vi.fn(),
    showErrorMock: vi.fn(),
    routerReplaceMock: vi.fn().mockResolvedValue(undefined),
    routerPushMock: vi.fn().mockResolvedValue(undefined),
    mockRoute: {
      path: '/acme/proxy-purchase/ar-bills/91/edit',
      fullPath: '/acme/proxy-purchase/ar-bills/91/edit',
      params: { tenantSlug: 'acme', billId: '91' } as Record<string, unknown>,
      query: {} as Record<string, unknown>,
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
    useRouter: () => ({
      replace: routerReplaceMock,
      push: routerPushMock,
    }),
  };
});

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    getArBill: getArBillMock,
    updateArBillDraft: updateArBillDraftMock,
    voidArBill: voidArBillMock,
  },
}));

import { useAuthStore, type AuthAccessSnapshot } from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyPurchaseEditArBillPage from '../ProxyPurchaseEditArBillPage.vue';
import type { PpOrderLine } from '../../types/ppPurchaseRequest';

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

function makeArLine(overrides: Partial<PpOrderLine> = {}): PpOrderLine {
  return {
    id: 501,
    purchase_request_id: 42,
    pp_customer_group_id: 5,
    pp_supplier_group_id: 8,
    url: 'https://www.cultbeauty.co.uk/p/serum',
    tracking_urls: [],
    tracking_id: null,
    tracking_ids: [],
    is_added_to_cart: false,
    added_to_cart_at: null,
    placement_status: 'placed' as any,
    needed_qty: 10,
    placed_qty: 10,
    ar_billed_qty: 0,
    billed_qty: 5,
    unit_price: 20,
    currency_code: 'GBP',
    product_name: 'Serum',
    image_url: null,
    description: null,
    origin_order_number: 'ORD-100',
    tracking_url: null,
    shipment_id: null,
    bill_id: 77,
    ar_bill_id: 91,
    status: 'local_warehouse' as any,
    shipment_allocations: [
      {
        order_line_id: 501,
        shipment_id: 1,
        qty: 10,
        cargo_received_qty: 10,
        local_received_qty: 10,
        local_lost_qty: 0,
        local_damaged_qty: 0,
        status: 'local_warehouse' as any,
      } as any,
    ],
    created_at: '2026-01-01T00:00:00Z',
    ...overrides,
  };
}

function makeArBundle(overrides: Record<string, unknown> = {}) {
  return {
    bill: {
      bill_id: 91,
      invoice_no: 'AR-091',
      status: 'draft',
      currency_code: 'BDT',
      txn_currency_code: 'GBP',
      profit_pct: 10,
      books_exchange_rate: 150,
      shipping_fee: 0,
      tax_fee: 0,
      other_fee: 0,
      apply_profit_on_fees: false,
      note: 'First batch',
      invoice_date: '2026-01-20T00:00:00Z',
      total_amount: 16500,
      paid_amount: 0,
      due_amount: 16500,
    },
    lines: [makeArLine()],
    candidates: [],
    ap_extras_summary: [],
    bill_lines: [],
    credit_notes: [],
    ...overrides,
  };
}

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
  });
  return {
    queryClient,
    wrapper: mount(ProxyPurchaseEditArBillPage, {
      global: {
        plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
        stubs: {
          QPage: { template: '<div data-test="q-page"><slot /></div>' },
          PpArStoreExtrasCard: {
            template: '<div data-test="extras-card" />',
            props: ['summaries', 'sourceCurrency', 'profitPct', 'booksExchangeRate', 'shippingFee', 'taxFee', 'otherFee', 'applyProfitOnFees'],
          },
          PpArCreditNoteDialog: {
            template: '<div data-test="cn-dialog" />',
            props: ['modelValue', 'tenantId', 'billId', 'billInvoiceNo', 'currencyCode', 'totalAmount', 'dueAmount', 'billLines', 'alreadyCreditedAmount'],
          },
          TfStatusBadge: {
            template: '<span data-test="status-badge">{{ label }}</span>',
            props: ['status', 'label'],
          },
        },
      },
    }),
  };
}

describe('ProxyPurchaseEditArBillPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    getArBillMock.mockReset();
    updateArBillDraftMock.mockReset();
    voidArBillMock.mockReset();
    mockRoute.params = reactive({ tenantSlug: 'acme', billId: '91' });
  });

  it('hydrates draft AR bill, computes BDT total, saves partial qty, and patches cache without re-fetching', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getArBillMock.mockResolvedValueOnce(makeArBundle());
    updateArBillDraftMock.mockResolvedValueOnce({
      bill_id: 91,
      invoice_no: 'AR-091',
      status: 'draft',
      total_amount: 9900,
      due_amount: 9900,
    });

    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    // 5 * 20 * 1.10 * 150 = 16500.00
    expect(wrapper.text()).toContain('16500.00');

    const qtyInput = wrapper.find('input[aria-label="Bill quantity"]');
    await qtyInput.setValue('3');
    await flushPromises();
    // 3 * 20 * 1.10 * 150 = 9900.00
    expect(wrapper.text()).toContain('9900.00');

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save draft'));
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(updateArBillDraftMock).toHaveBeenCalledWith(
      10,
      91,
      [501],
      10,
      150,
      'First batch',
      '2026-01-20',
      { '501': 3 },
      expect.any(Object),
    );
    expect(getArBillMock).toHaveBeenCalledTimes(1);
    expect(showSuccessMock).toHaveBeenCalledWith('Draft AR bill AR-091 saved.');
    expect(wrapper.text()).toContain('9900.00');
    const cached = queryClient.getQueryData<{ bill: { total_amount: number } }>([
      'pp-purchase-edit-ar-bill',
      10,
      91,
    ]);
    expect(cached?.bill.total_amount).toBe(9900);
  });

  it('handles failed save, empty body, voidArBill cache patch, and double-click guard', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getArBillMock.mockResolvedValue(makeArBundle());
    updateArBillDraftMock.mockRejectedValueOnce(new Error('Save failed'));

    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save draft'));
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(showErrorMock).toHaveBeenCalledWith('Save failed');
    expect(
      queryClient.getQueryData<{ bill: { invoice_no: string } }>(['pp-purchase-edit-ar-bill', 10, 91])
        ?.bill.invoice_no,
    ).toBe('AR-091');

    // Empty body falls back to refetching editArBill
    updateArBillDraftMock.mockResolvedValueOnce(null);
    await saveBtn!.trigger('click');
    await flushPromises();
    expect(getArBillMock).toHaveBeenCalledTimes(2);

    // Double-click while pending
    let resolvePending!: (v: unknown) => void;
    updateArBillDraftMock.mockImplementationOnce(
      () => new Promise((resolve) => { resolvePending = resolve; }),
    );
    await saveBtn!.trigger('click');
    await saveBtn!.trigger('click');
    expect(updateArBillDraftMock).toHaveBeenCalledTimes(3);
    resolvePending({ bill_id: 91, invoice_no: 'AR-091', status: 'draft', total_amount: 16500, due_amount: 16500 });
    await flushPromises();

    // Void AR bill patches cache status to voided without refetching
    voidArBillMock.mockResolvedValueOnce({ bill_id: 91, status: 'voided' });
    const voidBtn = wrapper.findAll('button').find((b) => b.text().includes('Void AR Bill'));
    await voidBtn!.trigger('click');
    await flushPromises();
    const confirmVoidBtn = Array.from(document.body.querySelectorAll('button')).find((b) =>
      b.textContent?.includes('Confirm Void'),
    );
    expect(confirmVoidBtn).toBeDefined();
    confirmVoidBtn!.click();
    await flushPromises();

    expect(voidArBillMock).toHaveBeenCalledTimes(1);
    expect(getArBillMock).toHaveBeenCalledTimes(2);
    expect(
      queryClient.getQueryData<{ bill: { status: string; due_amount: number } }>([
        'pp-purchase-edit-ar-bill',
        10,
        91,
      ])?.bill,
    ).toMatchObject({ status: 'voided', due_amount: 0 });
  });

  // BUG-HUNT: Changing route.params.billId while mounted does not reset bundleHydrated, leaving stale AR bill data
  it('BUG-HUNT: re-hydrates when route billId changes without unmounting', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getArBillMock
      .mockResolvedValueOnce(makeArBundle())
      .mockResolvedValueOnce(
        makeArBundle({
          bill: {
            bill_id: 92,
            invoice_no: 'AR-092',
            status: 'draft',
            currency_code: 'BDT',
            txn_currency_code: 'GBP',
            profit_pct: 0,
            books_exchange_rate: 150,
            shipping_fee: 0,
            tax_fee: 0,
            other_fee: 0,
            apply_profit_on_fees: false,
            note: 'Second bill',
            invoice_date: '2026-02-01',
            total_amount: 6000,
            paid_amount: 0,
            due_amount: 6000,
          },
          lines: [makeArLine({ id: 502, ar_bill_id: 92, billed_qty: 2, product_name: 'Toner', unit_price: 20 })],
        }),
      );

    const { wrapper } = mountPage();
    await flushPromises();
    expect(wrapper.text()).toContain('AR-091');
    expect(wrapper.text()).toContain('Serum');

    mockRoute.params.billId = '92';
    await flushPromises();

    expect(wrapper.text()).toContain('AR-092');
    expect(wrapper.text()).toContain('Toner');
  });

  // BUG-HUNT: ProxyPurchaseEditArBillPage renders Void AR Bill, Issue AR Credit Note, and Linked AR Credit Notes
  // for issued/partial bills, yet the bundleQuery watcher immediately calls router.replace(billDetailRoute) whenever status !== 'draft'!
  it('BUG-HUNT: allows viewing issued/partial AR bill to access Void AR Bill & Credit Note controls without redirecting', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getArBillMock.mockResolvedValueOnce(
      makeArBundle({
        bill: {
          bill_id: 91,
          invoice_no: 'AR-091',
          status: 'partial',
          currency_code: 'BDT',
          txn_currency_code: 'GBP',
          profit_pct: 10,
          books_exchange_rate: 150,
          shipping_fee: 0,
          tax_fee: 0,
          other_fee: 0,
          apply_profit_on_fees: false,
          note: 'Partial paid',
          invoice_date: '2026-01-20',
          total_amount: 16500,
          paid_amount: 5000,
          due_amount: 11500,
        },
      }),
    );

    const { wrapper } = mountPage();
    await flushPromises();

    expect(routerReplaceMock).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('Issue AR Credit Note');
    expect(wrapper.text()).toContain('Void AR Bill');
  });
});
