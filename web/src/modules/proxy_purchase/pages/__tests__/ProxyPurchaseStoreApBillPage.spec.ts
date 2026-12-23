import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar, QLayout, QPageContainer, Notify } from 'quasar';
import { reactive } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  listStoreApStoresMock,
  listStoreApOrderGroupsPageMock,
  getApBillMock,
  updateApBillDraftMock,
  updateLineForStaffMock,
  upsertOrderLinePurchaseBatchMock,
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
    listStoreApStoresMock: vi.fn(),
    listStoreApOrderGroupsPageMock: vi.fn(),
    getApBillMock: vi.fn(),
    updateApBillDraftMock: vi.fn(),
    updateLineForStaffMock: vi.fn(),
    upsertOrderLinePurchaseBatchMock: vi.fn(),
    mockRoute: {
      path: '/acme/proxy-purchase/store-ap-bill',
      fullPath: '/acme/proxy-purchase/store-ap-bill',
      params: { tenantSlug: 'acme' } as Record<string, unknown>,
      query: { store: 'sephora.com', order: 'ORD-1' } as Record<string, unknown>,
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

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    listStoreApStores: listStoreApStoresMock,
    listStoreApOrderGroupsPage: listStoreApOrderGroupsPageMock,
    getApBill: getApBillMock,
    updateApBillDraft: updateApBillDraftMock,
    deleteApBillDraft: vi.fn(),
  },
}));

vi.mock('../../repositories/ppPurchaseRequestRepository', () => ({
  ppPurchaseRequestRepository: {
    updateLineForStaff: updateLineForStaffMock,
    upsertOrderLinePurchaseBatch: upsertOrderLinePurchaseBatchMock,
  },
}));

import { useAuthStore, type AuthAccessSnapshot } from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyPurchaseStoreApBillPage from '../ProxyPurchaseStoreApBillPage.vue';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';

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

function makeOrderGroupRow() {
  return {
    order_no: 'ORD-1',
    bill: {
      bill_id: 77,
      invoice_no: 'AP-077',
      status: 'draft',
      currency_code: 'USD',
      total_amount: 50,
      due_amount: 50,
      invoice_date: null,
      due_date: null,
      note: null,
    },
    lines: [
      {
        id: 1001,
        purchase_request_id: 42,
        tenant_id: 10,
        product_name: 'Serum',
        description: null,
        url: 'https://sephora.com/item/1',
        needed_qty: 2,
        placed_qty: 2,
        cart_qty: 0,
        unit_price: 25,
        web_purchase_price: 25,
        currency_code: 'USD',
        is_added_to_cart: true,
        placement_status: 'placed',
        status: 'ordered',
        origin_order_number: 'ORD-1',
        bill_id: 77,
        purchase_batches: [
          {
            id: 501,
            order_line_id: 1001,
            batch_no: 1,
            origin_order_number: 'ORD-1',
            placed_qty: 2,
            web_purchase_price: 25,
            order_url: 'https://sephora.com/orders/1',
          },
        ],
      },
    ],
  };
}

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  const wrapper = mount(
    {
      components: { QLayout, QPageContainer, ProxyPurchaseStoreApBillPage },
      template: '<QLayout><QPageContainer><ProxyPurchaseStoreApBillPage /></QPageContainer></QLayout>',
    },
    {
      global: {
        plugins: [[Quasar, { plugins: { Notify } }], [VueQueryPlugin, { queryClient }]],
      },
    },
  );
  return { wrapper, queryClient };
}

describe('ProxyPurchaseStoreApBillPage.vue save cache behavior', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    mockRoute.query = reactive({ store: 'sephora.com', order: 'ORD-1' });
    listStoreApStoresMock.mockResolvedValue([
      { store_host: 'sephora.com', line_count: 1, unbilled_count: 0, bill_count: 1 },
    ]);
    listStoreApOrderGroupsPageMock.mockResolvedValue({
      data: [makeOrderGroupRow()],
      meta: { has_more: false, next_cursor: null },
    });
    getApBillMock.mockResolvedValue({
      bill: {
        bill_id: 77,
        invoice_no: 'AP-077',
        status: 'draft',
        currency_code: 'USD',
        note: null,
        invoice_date: null,
        due_date: null,
        total_amount: 50,
        due_amount: 50,
        shipping_fee: 0,
        tax_fee: 0,
        other_fee: 0,
      },
      lines: makeOrderGroupRow().lines,
      candidates: [],
    });
  });

  it('saveDraftBillMutation patches storeApOrderGroupsPage and editApBill caches without re-fetching', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    updateApBillDraftMock.mockResolvedValueOnce({
      bill_id: 77,
      invoice_no: 'AP-077',
      status: 'draft',
      total_amount: 65,
      due_amount: 65,
      shipping_fee: 15,
    });

    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    expect(listStoreApOrderGroupsPageMock).toHaveBeenCalledTimes(1);
    expect(getApBillMock).toHaveBeenCalledTimes(1);

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save'));
    expect(saveBtn).toBeDefined();
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(updateApBillDraftMock).toHaveBeenCalledTimes(1);
    expect(listStoreApOrderGroupsPageMock).toHaveBeenCalledTimes(1);
    expect(getApBillMock).toHaveBeenCalledTimes(1);
    expect(
      queryClient.getQueryData<{ bill: { total_amount: number } }>(
        ppPurchaseQueryKeys.editApBill(10, 77),
      )?.bill.total_amount,
    ).toBe(65);
  });

  it('leaves cache intact on failed save and falls back on empty body', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    updateApBillDraftMock.mockRejectedValueOnce(new Error('Draft save failed'));
    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save'));
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(
      queryClient.getQueryData<{ bill: { total_amount: number } }>(
        ppPurchaseQueryKeys.editApBill(10, 77),
      )?.bill.total_amount,
    ).toBe(50);

    // Empty body falls back to refetching
    updateApBillDraftMock.mockResolvedValueOnce(null);
    await saveBtn!.trigger('click');
    await flushPromises();
    expect(getApBillMock).toHaveBeenCalledTimes(2);
    expect(listStoreApOrderGroupsPageMock).toHaveBeenCalledTimes(2);
  });

  it('saveOrderUrlMutation patches storeApOrderGroupsPage purchase_batches without re-fetching', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    upsertOrderLinePurchaseBatchMock.mockResolvedValueOnce([
      {
        id: 501,
        order_line_id: 1001,
        batch_no: 1,
        origin_order_number: 'ORD-1',
        placed_qty: 2,
        web_purchase_price: 25,
        order_url: 'https://sephora.com/orders/999',
      },
    ]);

    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    const urlInput = wrapper.find('input[aria-label="Bill URL"]');
    expect(urlInput.exists()).toBe(true);
    await urlInput.setValue('https://sephora.com/orders/999');
    const qInput = wrapper
      .findAllComponents({ name: 'QInput' })
      .find((c) => c.props('label') === 'Bill URL');
    expect(qInput).toBeDefined();
    qInput!.vm.$emit('blur');
    await flushPromises();
    expect(upsertOrderLinePurchaseBatchMock).toHaveBeenCalledTimes(1);
    expect(listStoreApOrderGroupsPageMock).toHaveBeenCalledTimes(1);
    const cached = queryClient.getQueriesData<{
      pages: Array<{ data: Array<{ lines: Array<{ purchase_batches: Array<{ order_url: string }> }> }> }>;
    }>({
      queryKey: ppPurchaseQueryKeys.storeApOrderGroupsPage(10, 'sephora.com'),
    });
    expect(cached[0]?.[1]?.pages[0]?.data[0]?.lines[0]?.purchase_batches[0]?.order_url).toBe(
      'https://sephora.com/orders/999',
    );
  });
});
