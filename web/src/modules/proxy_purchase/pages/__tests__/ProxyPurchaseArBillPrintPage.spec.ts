import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  getArBillMock,
  getArBillForCustomerPrintMock,
  routerPushMock,
  routerBackMock,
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
    getArBillForCustomerPrintMock: vi.fn(),
    routerPushMock: vi.fn().mockResolvedValue(undefined),
    routerBackMock: vi.fn(),
    mockRoute: {
      name: 'proxy-portal-ar-bill-print-page',
      params: { tenantSlug: 'acme', billId: '77' } as Record<string, unknown>,
      query: {} as Record<string, unknown>,
    },
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

vi.mock('vue-router', () => ({
  useRoute: () => mockRoute,
  useRouter: () => ({
    push: routerPushMock,
    back: routerBackMock,
  }),
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    getArBill: getArBillMock,
    getArBillForCustomerPrint: getArBillForCustomerPrintMock,
  },
}));

import {
  useAuthStore,
  type AuthAccessSnapshot,
} from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyPurchaseArBillPrintPage from '../ProxyPurchaseArBillPrintPage.vue';

function buildSnapshot(role: AuthAccessSnapshot['matchedRole']): AuthAccessSnapshot {
  return {
    scope: role.startsWith('proxy_customer') ? 'proxy' : 'app',
    matchedRole: role,
    savedAt: new Date().toISOString(),
    user: {
      id: 'u-1',
      email: 'user@acme.test',
      fullName: 'Test User',
      avatarUrl: null,
      provider: 'google',
    },
    member: {
      id: 101,
      email: 'user@acme.test',
      role,
      actorType: 'pp_people_group_member',
      name: 'Test User',
      tenantId: 10,
      customerGroupId: role.startsWith('proxy_customer') ? 5 : null,
      isActive: true,
      createdAt: null,
      updatedAt: null,
    },
    tenant: { id: 10, name: 'Acme', slug: 'acme', isActive: true },
    customerGroup: role.startsWith('proxy_customer')
      ? { id: 5, name: 'VIP', isActive: true, accentColor: null }
      : null,
    activeModuleKeys: [],
    effectiveGrants: [],
    tenantRoleId: null,
    isAdmin: role === 'admin',
    permissionVersion: 1,
  };
}

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return mount(ProxyPurchaseArBillPrintPage, {
    global: {
      plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
      stubs: {
        QPage: { template: '<div><slot /></div>' },
        TfBtn: {
          props: ['label', 'icon'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
        TfEmptyState: {
          props: ['title', 'message'],
          template: '<div data-testid="empty">{{ title }}</div>',
        },
      },
    },
  });
}

describe('ProxyPurchaseArBillPrintPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    const pinia = createPinia();
    setActivePinia(pinia);
  });

  it('uses customer-safe print RPC in portal mode and renders customer-facing bill without internal supplier/cost details', async () => {
    mockRoute.name = 'proxy-portal-ar-bill-print-page';
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot('proxy_customer_admin'));

    getArBillForCustomerPrintMock.mockResolvedValue({
      bill: {
        bill_id: 77,
        invoice_no: 'AR-77',
        status: 'issued',
        currency_code: 'BDT',
        note: 'Customer note',
        invoice_date: '2026-12-01',
        due_date: null,
        total_amount: 18000,
        due_amount: 18000,
        profit_pct: 20,
        books_exchange_rate: 150,
        txn_currency_code: 'GBP',
        apply_profit_on_fees: false,
        shipping_fee: 10,
        tax_fee: 0,
        other_fee: 0,
        pp_store_host: 'zara.com',
        pp_origin_order_number: 'ORD-900',
      },
      lines: [
        {
          id: 50,
          purchase_request_id: 1,
          pp_customer_group_id: 5,
          url: 'https://zara.com/coat',
          product_name: 'Wool Coat',
          needed_qty: 2,
          billed_qty: 2,
          unit_price: 50,
          currency_code: 'GBP',
          status: 'done',
          placement_status: 'delivered',
          created_at: '2026-12-01T10:00:00Z',
          updated_at: '2026-12-01T10:00:00Z',
        },
      ],
    });

    const printSpy = vi.spyOn(window, 'print').mockImplementation(() => undefined);

    const wrapper = mountPage();
    await flushPromises();

    expect(getArBillForCustomerPrintMock).toHaveBeenCalledWith(10, 77);
    expect(getArBillMock).not.toHaveBeenCalled();

    expect(wrapper.text()).toContain('AR-77');
    expect(wrapper.text()).toContain('Wool Coat');
    expect(wrapper.text()).toContain('zara.com');
    expect(wrapper.text()).toContain('ORD-900');
    // Customer print must not expose internal supplier/cost fields
    expect(wrapper.text()).not.toContain('Supplier');
    expect(wrapper.text()).not.toContain('web_purchase_price');

    const printBtn = wrapper.findAll('button').find((b) => b.text().includes('Print'));
    expect(printBtn).toBeDefined();
    await printBtn!.trigger('click');
    expect(printSpy).toHaveBeenCalledTimes(1);
    printSpy.mockRestore();
  });

  it('uses admin getArBill RPC on staff print route', async () => {
    mockRoute.name = 'proxy-purchase-ar-bill-print-page';
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot('admin'));

    getArBillMock.mockResolvedValue({
      bill: {
        bill_id: 77,
        invoice_no: 'AR-77',
        status: 'issued',
        currency_code: 'BDT',
        note: null,
        invoice_date: '2026-12-01',
        due_date: null,
        total_amount: 1000,
        due_amount: 1000,
      },
      lines: [],
      candidates: [],
      ap_extras_summary: [],
      bill_lines: [],
      credit_notes: [],
    });

    mountPage();
    await flushPromises();

    expect(getArBillMock).toHaveBeenCalledWith(10, 77);
    expect(getArBillForCustomerPrintMock).not.toHaveBeenCalled();
  });
});
