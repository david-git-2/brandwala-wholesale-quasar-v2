// @vitest-environment jsdom
import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar, QLayout, QPageContainer } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  getShipmentPnlReportMock,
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
    getShipmentPnlReportMock: vi.fn(),
    showSuccessMock: vi.fn(),
    showErrorMock: vi.fn(),
    mockRoute: {
      params: { tenantSlug: 'acme', shipmentId: '77' },
      query: {},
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
    useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  };
});

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
}));

vi.mock('src/composables/usePageBreadcrumbs', () => ({
  usePageBreadcrumbs: vi.fn(),
}));

vi.mock('../../repositories/ppShipmentRepository', () => ({
  ppShipmentRepository: {
    getShipmentPnlReport: getShipmentPnlReportMock,
  },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => ({
    selectedTenant: { id: 10, name: 'Acme', slug: 'acme', isActive: true },
  }),
}));

import ProxyPurchaseShipmentPnlReportPage from '../ProxyPurchaseShipmentPnlReportPage.vue';

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return mount(
    {
      components: { QLayout, QPageContainer, ProxyPurchaseShipmentPnlReportPage },
      template: '<q-layout><q-page-container><ProxyPurchaseShipmentPnlReportPage /></q-page-container></q-layout>',
    },
    {
      global: {
        plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
        stubs: {
          TfSkeletonRows: { template: '<div data-test="skeleton" />' },
          TfEmptyState: {
            props: ['title', 'message'],
            template: '<div data-test="empty-state">{{ title }} {{ message }}</div>',
          },
          TfStatusBadge: {
            props: ['status', 'label'],
            template: '<span data-test="status-badge">{{ label }}</span>',
          },
        },
      },
    },
  );
}

describe('ProxyPurchaseShipmentPnlReportPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('renders shipment P&L header, profit pill, and financial totals', async () => {
    getShipmentPnlReportMock.mockResolvedValue({
      shipment_id: 77,
      shipment_code: 'SHP-077',
      shipment_name: 'UK Flight 77',
      status: 'local_warehouse',
      cargo_partner_name: 'SkyCargo',
      source_currency: 'GBP',
      settlement_fx_rate: 150,
      actual_weight_kg: 12.5,
      boxed_weight_kg: 12.5,
      billed_weight_kg: 12.0,
      total_units: 10,
      local_received_units: 10,
      billed_units: 10,
      unbilled_units: 0,
      loss_units: 0,
      ar_items_bdt: 50000,
      ar_extras_bdt: 3000,
      ar_cargo_bdt: 12000,
      total_revenue_bdt: 65000,
      collected_bdt: 40000,
      ap_items_bdt: 40000,
      ap_extras_bdt: 2000,
      ap_cargo_bdt: 8000,
      total_cost_bdt: 50000,
      loss_damage_cost_bdt: 0,
      net_profit_bdt: 15000,
      margin_pct: 23.08,
      unbilled_potential_bdt: 0,
      lines: [],
      bills: [],
      is_stale: false,
      refreshed_at: '2026-04-01T00:00:00Z',
    });

    const wrapper = mountPage();
    await flushPromises();

    expect(getShipmentPnlReportMock).toHaveBeenCalledWith(10, 77);
    expect(wrapper.text()).toContain('UK Flight 77');
    expect(wrapper.text()).toContain('SHP-077');
    expect(wrapper.text()).toContain('SkyCargo');
    expect(wrapper.text()).toContain('Net Profit');
    expect(wrapper.text()).toContain('12.50 kg');
  });

  it('renders error empty state when report query fails', async () => {
    getShipmentPnlReportMock.mockRejectedValue(new Error('Shipment report unavailable'));

    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="empty-state"]').text()).toContain('Shipment report unavailable');
  });
});
