import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { reactive } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  getApBillMock,
  updateApBillDraftMock,
  listCargoClaimsForBillMock,
  showSuccessMock,
  showErrorMock,
  routerReplaceMock,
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
    getApBillMock: vi.fn(),
    updateApBillDraftMock: vi.fn(),
    listCargoClaimsForBillMock: vi.fn(),
    showSuccessMock: vi.fn(),
    showErrorMock: vi.fn(),
    routerReplaceMock: vi.fn().mockResolvedValue(undefined),
    mockRoute: {
      path: '/acme/proxy-purchase/ap-bills/77/edit',
      fullPath: '/acme/proxy-purchase/ap-bills/77/edit',
      params: { tenantSlug: 'acme', billId: '77' } as Record<string, unknown>,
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
    }),
  };
});

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    getApBill: getApBillMock,
    updateApBillDraft: updateApBillDraftMock,
  },
}));

vi.mock('../../repositories/ppShipmentRepository', () => ({
  ppShipmentRepository: {
    listCargoClaimsForBill: listCargoClaimsForBillMock,
  },
}));

import { useAuthStore, type AuthAccessSnapshot } from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyPurchaseEditApBillPage from '../ProxyPurchaseEditApBillPage.vue';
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

function makeLine(overrides: Partial<PpOrderLine> = {}): PpOrderLine {
  return {
    id: 1001,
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
    ap_billed_qty: 0,
    unit_price: 25,
    purchase_batches: [{ id: 1, order_line_id: 1001, batch_no: 1, placed_qty: 10, web_purchase_price: 25, uk_refund_qty: 0 }] as unknown as PpOrderLine['purchase_batches'],
    currency_code: 'GBP',
    product_name: 'Serum',
    image_url: null,
    description: null,
    origin_order_number: 'ORD-100',
    tracking_url: null,
    shipment_id: null,
    bill_id: 77,
    ar_bill_id: null,
    status: 'placed' as any,
    created_at: '2026-01-01T00:00:00Z',
    ...overrides,
  };
}

function makeBundle(overrides: Record<string, unknown> = {}) {
  return {
    bill: {
      bill_id: 77,
      invoice_no: 'AP-077',
      status: 'draft',
      currency_code: 'GBP',
      shipping_fee: 10,
      tax_fee: 5,
      other_fee: 0,
      note: 'cultbeauty.co.uk',
      invoice_date: '2026-01-15T00:00:00Z',
    },
    lines: [makeLine()],
    candidates: [],
    ...overrides,
  };
}

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
  });
  return {
    queryClient,
    wrapper: mount(ProxyPurchaseEditApBillPage, {
      global: {
        plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
        stubs: {
          QPage: { template: '<div data-test="q-page"><slot /></div>' },
        },
      },
    }),
  };
}

describe('ProxyPurchaseEditApBillPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    getApBillMock.mockReset();
    updateApBillDraftMock.mockReset();
    mockRoute.params = reactive({ tenantSlug: 'acme', billId: '77' });
    listCargoClaimsForBillMock.mockResolvedValue([]);
  });

  it('hydrates draft bill, calculates total with fees, saves draft, and patches cache without re-fetching', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getApBillMock.mockResolvedValueOnce(makeBundle());

    updateApBillDraftMock.mockResolvedValueOnce({
      bill_id: 77,
      invoice_no: 'AP-077',
      status: 'draft',
      kind: 'proxy_purchase_ap',
      total_amount: 265,
      due_amount: 265,
      shipping_fee: 10,
    });

    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    // 10 * 25 + 10 + 5 = 265.00
    expect(wrapper.text()).toContain('265.00');

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save draft'));
    expect(saveBtn?.attributes('disabled')).toBeUndefined();
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(updateApBillDraftMock).toHaveBeenCalledTimes(1);
    expect(getApBillMock).toHaveBeenCalledTimes(1);
    expect(showSuccessMock).toHaveBeenCalledWith('Draft bill AP-077 saved.');
    const cached = queryClient.getQueryData<{ bill: { total_amount: number; invoice_no: string } }>([
      'pp-purchase-edit-ap-bill',
      10,
      77,
    ]);
    expect(cached?.bill.total_amount).toBe(265);
    expect(cached?.bill.invoice_no).toBe('AP-077');
  });

  it('leaves cache intact on failed save, handles empty body, and ignores double-click while pending', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getApBillMock.mockResolvedValue(makeBundle());
    updateApBillDraftMock.mockRejectedValueOnce(new Error('Network error'));

    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save draft'));
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(showErrorMock).toHaveBeenCalledWith('Network error');
    expect(
      queryClient.getQueryData<{ bill: { invoice_no: string } }>(['pp-purchase-edit-ap-bill', 10, 77])
        ?.bill.invoice_no,
    ).toBe('AP-077');

    // Empty body falls back to refetching editApBill without blanking cache
    updateApBillDraftMock.mockResolvedValueOnce(null);
    await saveBtn!.trigger('click');
    await flushPromises();
    expect(getApBillMock).toHaveBeenCalledTimes(2);
    expect(
      queryClient.getQueryData<{ bill: { invoice_no: string } }>(['pp-purchase-edit-ap-bill', 10, 77])
        ?.bill.invoice_no,
    ).toBe('AP-077');

    // Double-click while pending only fires once
    let resolvePending!: (v: unknown) => void;
    updateApBillDraftMock.mockImplementationOnce(
      () => new Promise((resolve) => { resolvePending = resolve; }),
    );
    await saveBtn!.trigger('click');
    await saveBtn!.trigger('click');
    expect(updateApBillDraftMock).toHaveBeenCalledTimes(3);
    resolvePending({ bill_id: 77, invoice_no: 'AP-077', status: 'draft', total_amount: 265, due_amount: 265 });
    await flushPromises();
  });

  it('redirects non-draft AP bill to billDetailRoute', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getApBillMock.mockResolvedValueOnce(
      makeBundle({
        bill: {
          bill_id: 77,
          invoice_no: 'AP-077',
          status: 'issued',
          currency_code: 'GBP',
          shipping_fee: 0,
          tax_fee: 0,
          other_fee: 0,
          note: '',
          invoice_date: '2026-01-15',
        },
      }),
    );

    mountPage();
    await flushPromises();

    expect(routerReplaceMock).toHaveBeenCalled();
  });

  // BUG-HUNT: Editing the Qty input on a partially-billed line (ap_billed_qty > 0) mutates `line.placed_qty` directly,
  // so entering qty=3 when ap_billed_qty=4 causes ppApBillableQty(line) = max(0, 3 - 4) = 0 and disables Save!
  it('BUG-HUNT: editing bill qty on a partially-billed line (ap_billed_qty=4) to 3 should yield billable qty 3, not 0', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getApBillMock.mockResolvedValueOnce(
      makeBundle({
        bill: {
          bill_id: 77,
          invoice_no: 'AP-077',
          status: 'draft',
          currency_code: 'GBP',
          shipping_fee: 0,
          tax_fee: 0,
          other_fee: 0,
          note: '',
          invoice_date: '2026-01-15',
        },
        lines: [
          makeLine({
            placed_qty: 10,
            ap_billed_qty: 4,
            unit_price: 20,
            purchase_batches: [{ id: 1, order_line_id: 1001, batch_no: 1, placed_qty: 10, web_purchase_price: 20, uk_refund_qty: 0 }] as unknown as PpOrderLine['purchase_batches'],
          }),
        ],
      }),
    );

    const { wrapper } = mountPage();
    await flushPromises();

    const qtyInput = wrapper.find('input[aria-label="Bill quantity"]');
    await qtyInput.setValue('3');
    await flushPromises();

    // Expected: 3 * 20 = 60.00 and Save draft enabled
    expect(wrapper.text()).toContain('60.00');
    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save draft'));
    expect(saveBtn?.attributes('disabled')).toBeUndefined();
  });

  // BUG-HUNT: Changing route.params.billId while component stays mounted does not reset bundleHydrated, leaving stale bill data
  it('BUG-HUNT: re-hydrates when route billId changes without unmounting', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getApBillMock
      .mockResolvedValueOnce(makeBundle())
      .mockResolvedValueOnce(
        makeBundle({
          bill: {
            bill_id: 88,
            invoice_no: 'AP-088',
            status: 'draft',
            currency_code: 'USD',
            shipping_fee: 0,
            tax_fee: 0,
            other_fee: 0,
            note: 'sephora.com',
            invoice_date: '2026-02-01',
          },
          lines: [
            makeLine({
              id: 2002,
              bill_id: 88,
              product_name: 'Lipstick',
              placed_qty: 2,
              unit_price: 30,
              purchase_batches: [{ id: 2, order_line_id: 2002, batch_no: 1, placed_qty: 2, web_purchase_price: 30, uk_refund_qty: 0 }] as unknown as PpOrderLine['purchase_batches'],
            }),
          ],
        }),
      );

    const { wrapper } = mountPage();
    await flushPromises();
    expect(wrapper.text()).toContain('AP-077');
    expect(wrapper.text()).toContain('Serum');

    mockRoute.params.billId = '88';
    await flushPromises();

    expect(wrapper.text()).toContain('AP-088');
    expect(wrapper.text()).toContain('Lipstick');
  });
});
