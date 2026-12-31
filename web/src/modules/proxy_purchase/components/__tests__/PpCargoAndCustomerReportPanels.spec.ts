// @vitest-environment jsdom
import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  getCargoReportListMock,
  getCustomerReportListMock,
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
    getCargoReportListMock: vi.fn(),
    getCustomerReportListMock: vi.fn(),
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

vi.mock('src/composables/useNotify', () => ({
  useNotify: () => ({ success: vi.fn(), error: vi.fn(), info: vi.fn() }),
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    getCargoReportList: getCargoReportListMock,
    getCustomerReportList: getCustomerReportListMock,
  },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => ({
    selectedTenant: { id: 10, name: 'Acme', slug: 'acme', isActive: true },
  }),
}));

import PpCargoDuePaidReportPanel from '../reports/PpCargoDuePaidReportPanel.vue';
import PpCustomerDuePaidReportPanel from '../reports/PpCustomerDuePaidReportPanel.vue';

function mountPanel(Component: unknown) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return mount(Component as never, {
    global: {
      plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
      stubs: {
        TfSkeletonRows: { template: '<div data-test="skeleton" />' },
        TfEmptyState: {
          props: ['title', 'message'],
          template: '<div data-test="empty-state">{{ title }} {{ message }}</div>',
        },
        PpCargoReportBillsBranch: {
          props: ['cargoPartnerName'],
          template: '<div data-test="cargo-branch">Branch: {{ cargoPartnerName }}</div>',
        },
        PpCustomerReportBillsBranch: {
          props: ['customerName'],
          template: '<div data-test="customer-branch">Branch: {{ customerName }}</div>',
        },
      },
    },
  });
}

describe('PpCargoDuePaidReportPanel.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('renders cargo partner rows, currency summary, switches period mode, and expands branch', async () => {
    getCargoReportListMock.mockResolvedValue([
      {
        row_key: '1-BDT',
        pp_cargo_group_id: 1,
        cargo_partner_name: 'SkyCargo Express',
        currency_code: 'BDT',
        bill_count: 2,
        open_bill_count: 1,
        draft_bill_count: 0,
        total_billed: 8000,
        total_paid: 5000,
        total_due: 3000,
        paid_in_period: 2000,
        claim_debit_balance: 500,
        shipped_weight_kg: 15,
        billed_weight_kg: 14,
        ap_cargo_bdt: 8000,
        ar_cargo_bdt: 11000,
      },
    ]);

    const wrapper = mountPanel(PpCargoDuePaidReportPanel);
    await flushPromises();

    expect(wrapper.text()).toContain('Cargo Due & Paid');
    expect(wrapper.text()).toContain('SkyCargo Express');
    expect(wrapper.text()).toContain('BDT');

    // Switch to Year period mode triggers a new query
    const yearBtn = wrapper.findAll('button').find((b) => b.text().trim() === 'Year');
    expect(yearBtn).toBeDefined();
    await yearBtn!.trigger('click');
    await flushPromises();
    expect(getCargoReportListMock).toHaveBeenCalledTimes(2);

    // Expand all shows PpCargoReportBillsBranch
    const expandBtn = wrapper.findAll('button').find((b) => b.text().includes('Expand all'));
    expect(expandBtn).toBeDefined();
    await expandBtn!.trigger('click');
    expect(wrapper.find('[data-test="cargo-branch"]').text()).toContain('SkyCargo Express');
  });
});

describe('PpCustomerDuePaidReportPanel.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('renders customer rows, filters by status (Due/Draft), and expands customer bills branch', async () => {
    getCustomerReportListMock.mockResolvedValue([
      {
        row_key: '5-BDT',
        pp_customer_group_id: 5,
        customer_name: 'VIP Boutique',
        currency_code: 'BDT',
        bill_count: 3,
        open_bill_count: 1,
        draft_bill_count: 1,
        items_total: 10000,
        store_charges_total: 500,
        cargo_total: 1500,
        total_billed: 12000,
        total_paid: 7000,
        total_due: 3000,
        draft_amount: 2000,
        paid_in_period: 4000,
      },
      {
        row_key: '6-BDT',
        pp_customer_group_id: 6,
        customer_name: 'Settled Client',
        currency_code: 'BDT',
        bill_count: 1,
        open_bill_count: 0,
        draft_bill_count: 0,
        items_total: 5000,
        store_charges_total: 0,
        cargo_total: 0,
        total_billed: 5000,
        total_paid: 5000,
        total_due: 0,
        draft_amount: 0,
        paid_in_period: 5000,
      },
    ]);

    const wrapper = mountPanel(PpCustomerDuePaidReportPanel);
    await flushPromises();

    expect(wrapper.text()).toContain('VIP Boutique');
    expect(wrapper.text()).toContain('Settled Client');

    // Filter to Due -> hides Settled Client
    const dueBtn = wrapper.findAll('button').find((b) => b.text().trim() === 'Due');
    await dueBtn!.trigger('click');
    expect(wrapper.text()).toContain('VIP Boutique');
    expect(wrapper.text()).not.toContain('Settled Client');

    // Expand all shows PpCustomerReportBillsBranch
    const expandBtn = wrapper.findAll('button').find((b) => b.text().includes('Expand all'));
    await expandBtn!.trigger('click');
    expect(wrapper.find('[data-test="customer-branch"]').text()).toContain('VIP Boutique');
  });
});
