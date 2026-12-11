import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  getOrderOverviewMock,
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
    getOrderOverviewMock: vi.fn(),
    routerPushMock: vi.fn().mockResolvedValue(undefined),
    routerBackMock: vi.fn(),
    mockRoute: {
      path: '/acme/proxy-purchase/orders/ORD-100',
      fullPath: '/acme/proxy-purchase/orders/ORD-100',
      params: { tenantSlug: 'acme', orderNumber: 'ORD-100' } as Record<string, unknown>,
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
      push: routerPushMock,
      back: routerBackMock,
    }),
  };
});

vi.mock('../../repositories/ppPurchaseRequestRepository', () => ({
  ppPurchaseRequestRepository: {
    getOrderOverview: getOrderOverviewMock,
  },
}));

import { useAuthStore, type AuthAccessSnapshot } from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyPurchaseOrderDetailsPage from '../ProxyPurchaseOrderDetailsPage.vue';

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

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return {
    queryClient,
    wrapper: mount(ProxyPurchaseOrderDetailsPage, {
      global: {
        plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
        stubs: {
          QPage: { template: '<div data-test="q-page"><slot /></div>' },
          TfSkeletonRows: { template: '<div data-test="skeleton" />' },
        },
      },
    }),
  };
}

describe('ProxyPurchaseOrderDetailsPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    mockRoute.params = { tenantSlug: 'acme', orderNumber: 'ORD-100' };
  });

  it('renders items, totals, and partial AP billing status badges per line', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getOrderOverviewMock.mockResolvedValueOnce({
      order_number: 'ORD-100',
      order_url: 'https://www.cultbeauty.co.uk/orders/100',
      ap_bill_invoice_no: 'AP-001',
      has_issued_ap_bill: false,
      items: [
        {
          batch_id: 11,
          product_name: 'Serum A',
          needed_qty: 5,
          placed_qty: 5,
          web_purchase_price: 20,
          currency_code: 'GBP',
          uk_good_received: 5,
          has_issued_ap_bill: true,
        },
        {
          batch_id: 12,
          product_name: 'Cream B',
          needed_qty: 3,
          placed_qty: 3,
          web_purchase_price: 15,
          currency_code: 'GBP',
          uk_good_received: 2,
          has_issued_ap_bill: false,
        },
      ],
      parcels: [],
    });

    const { wrapper } = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Order #ORD-100');
    expect(wrapper.text()).toContain('AP Bill AP-001');
    expect(wrapper.text()).toContain('Total ordered: 8 · UK Good: 7');
    expect(wrapper.text()).toContain('Issued (Locked)');
    expect(wrapper.text()).toContain('Open');
  });

  it('updates UI badges when overview query is invalidated after partial billing', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());

    getOrderOverviewMock
      .mockResolvedValueOnce({
        order_number: 'ORD-100',
        order_url: null,
        ap_bill_invoice_no: null,
        has_issued_ap_bill: false,
        items: [
          {
            batch_id: 11,
            product_name: 'Serum A',
            needed_qty: 5,
            placed_qty: 5,
            web_purchase_price: 20,
            currency_code: 'GBP',
            uk_good_received: 5,
            has_issued_ap_bill: false,
          },
        ],
        parcels: [],
      })
      .mockResolvedValueOnce({
        order_number: 'ORD-100',
        order_url: null,
        ap_bill_invoice_no: 'AP-009',
        has_issued_ap_bill: true,
        items: [
          {
            batch_id: 11,
            product_name: 'Serum A',
            needed_qty: 5,
            placed_qty: 5,
            web_purchase_price: 20,
            currency_code: 'GBP',
            uk_good_received: 5,
            has_issued_ap_bill: true,
          },
        ],
        parcels: [],
      });

    const { wrapper, queryClient } = mountPage();
    await flushPromises();
    expect(wrapper.text()).toContain('Open');
    expect(wrapper.text()).not.toContain('AP Bill AP-009');

    await queryClient.invalidateQueries({ queryKey: ['pp-order-overview'] });
    await flushPromises();

    expect(wrapper.text()).toContain('AP Bill AP-009');
    expect(wrapper.text()).toContain('Issued (Locked)');
  });

  it('shows error state when getOrderOverview rejects', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());
    getOrderOverviewMock.mockRejectedValueOnce(new Error('RPC failed'));

    const { wrapper } = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Could not load order details');
    expect(wrapper.text()).toContain('RPC failed');
  });

  // BUG-HUNT: when orderNumber param is empty, overviewQuery has enabled: false so TanStack Query v5 keeps isPending=true forever, showing infinite skeleton instead of empty/not-found state
  it('BUG-HUNT: shows not-found/empty state instead of infinite skeleton when orderNumber is missing', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());
    mockRoute.params = { tenantSlug: 'acme', orderNumber: '' };

    const { wrapper } = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="skeleton"]').exists()).toBe(false);
    expect(wrapper.text()).toContain('Order not found');
  });
});
