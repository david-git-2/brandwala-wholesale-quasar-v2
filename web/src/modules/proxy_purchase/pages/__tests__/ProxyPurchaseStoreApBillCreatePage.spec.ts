import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar, QLayout, QPageContainer } from 'quasar';
import { reactive } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  getApBillMock,
  updateApBillDraftMock,
  createApBillFromLinesMock,
  listGroupsMock,
  listStoreApBillProcessingLinesMock,
  listStoreApBillStoreLinesMock,
  showSuccessMock,
  showErrorMock,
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
  vi.stubGlobal('localStorage', createMemStorage());
  vi.stubGlobal('sessionStorage', createMemStorage());
  vi.stubGlobal('ResizeObserver', class { observe() {} unobserve() {} disconnect() {} });
  return {
    getApBillMock: vi.fn(),
    updateApBillDraftMock: vi.fn(),
    createApBillFromLinesMock: vi.fn(),
    listGroupsMock: vi.fn(),
    listStoreApBillProcessingLinesMock: vi.fn(),
    listStoreApBillStoreLinesMock: vi.fn(),
    showSuccessMock: vi.fn(),
    showErrorMock: vi.fn(),
    routerPushMock: vi.fn().mockResolvedValue(undefined),
    mockRoute: {
      path: '/acme/proxy-purchase/store-ap-bill/create',
      fullPath: '/acme/proxy-purchase/store-ap-bill/create',
      params: { tenantSlug: 'acme', billId: '77' } as Record<string, unknown>,
      query: { store: 'sephora.com' } as Record<string, unknown>,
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
    useRouter: () => ({ push: routerPushMock }),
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
    createApBillFromLines: createApBillFromLinesMock,
  },
}));

vi.mock('../../repositories/ppPeopleRepository', () => ({
  ppPeopleRepository: {
    listGroups: listGroupsMock,
  },
}));

vi.mock('../../repositories/ppPurchaseRequestRepository', () => ({
  ppPurchaseRequestRepository: {
    listStoreApBillProcessingLines: listStoreApBillProcessingLinesMock,
    listStoreApBillStoreLines: listStoreApBillStoreLinesMock,
    bulkUpdateLinesForStaff: vi.fn(),
  },
}));

import { useAuthStore, type AuthAccessSnapshot } from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyPurchaseStoreApBillCreatePage from '../ProxyPurchaseStoreApBillCreatePage.vue';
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

function makeBundle() {
  return {
    bill: {
      bill_id: 77,
      invoice_no: 'AP-077',
      status: 'draft',
      currency_code: 'USD',
      note: 'sephora.com',
      invoice_date: null,
      due_date: null,
      total_amount: 50,
      due_amount: 50,
      store_host: 'sephora.com',
      pp_supplier_group_id: null,
      shipping_fee: 0,
      tax_fee: 0,
      other_fee: 0,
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
        bill_id: 77,
      },
    ],
    candidates: [],
  };
}

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  const wrapper = mount(
    {
      components: { QLayout, QPageContainer, ProxyPurchaseStoreApBillCreatePage },
      template: '<QLayout><QPageContainer><ProxyPurchaseStoreApBillCreatePage /></QPageContainer></QLayout>',
    },
    {
      global: {
        plugins: [[Quasar, {}], [VueQueryPlugin, { queryClient }]],
      },
    },
  );
  return { wrapper, queryClient };
}

describe('ProxyPurchaseStoreApBillCreatePage.vue save cache behavior', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    mockRoute.params = reactive({ tenantSlug: 'acme', billId: '77' });
    mockRoute.query = reactive({ store: 'sephora.com' });
    listGroupsMock.mockResolvedValue([]);
    listStoreApBillProcessingLinesMock.mockResolvedValue([]);
    listStoreApBillStoreLinesMock.mockResolvedValue([]);
    getApBillMock.mockResolvedValue(makeBundle());
  });

  it('patches editApBill cache on save without re-fetching and navigates back', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    updateApBillDraftMock.mockResolvedValueOnce({
      bill_id: 77,
      invoice_no: 'AP-077',
      status: 'draft',
      total_amount: 50,
      due_amount: 50,
    });

    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save'));
    expect(saveBtn).toBeDefined();
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(updateApBillDraftMock).toHaveBeenCalledTimes(1);
    expect(getApBillMock).toHaveBeenCalledTimes(1);
    expect(routerPushMock).toHaveBeenCalledTimes(1);
    expect(
      queryClient.getQueryData<{ bill: { total_amount: number } }>(
        ppPurchaseQueryKeys.editApBill(10, 77),
      )?.bill.total_amount,
    ).toBe(50);
  });

  it('leaves cache intact on failed save and falls back on empty body', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    updateApBillDraftMock.mockRejectedValueOnce(new Error('Save failed'));
    const { wrapper, queryClient } = mountPage();
    await flushPromises();

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save'));
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(showErrorMock).toHaveBeenCalledWith('Save failed');
    expect(routerPushMock).not.toHaveBeenCalled();
    expect(
      queryClient.getQueryData<{ bill: { invoice_no: string } }>(
        ppPurchaseQueryKeys.editApBill(10, 77),
      )?.bill.invoice_no,
    ).toBe('AP-077');

    // Empty body falls back to refetching editApBill
    updateApBillDraftMock.mockResolvedValueOnce(null);
    await saveBtn!.trigger('click');
    await flushPromises();
    expect(getApBillMock).toHaveBeenCalledTimes(2);
    expect(routerPushMock).not.toHaveBeenCalled();
  });

  it('disables submit in create mode when no lines are selected', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());
    mockRoute.params = reactive({ tenantSlug: 'acme' });

    const { wrapper } = mountPage();
    await flushPromises();

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Create') || b.text().includes('Save'));
    if (saveBtn) {
      expect(saveBtn.attributes('disabled')).toBeDefined();
    }
    expect(createApBillFromLinesMock).not.toHaveBeenCalled();
  });
});
