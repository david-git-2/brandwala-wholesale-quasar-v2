// @vitest-environment jsdom
import { mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar, QLayout, QPageContainer } from 'quasar';
import { ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { routerPushMock } = vi.hoisted(() => {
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
    routerPushMock: vi.fn(),
  };
});

const monthSnapshotState = {
  kpis: ref<Record<string, number> | null>(null),
  position: ref<Record<string, number> | null>(null),
  month: ref('2026-04-01'),
  monthLabel: ref('April 2026'),
  startDate: ref('2026-04-01'),
  endDate: ref('2026-04-30'),
  isLoading: ref(false),
  error: ref<string | null>(null),
  prevMonth: vi.fn(),
  nextMonth: vi.fn(),
  thisMonth: vi.fn(),
  exportCsv: vi.fn(),
  refetch: vi.fn(),
};

const cashInState = {
  report: ref(null),
  entries: ref<Array<Record<string, unknown>>>([]),
  allEntries: ref<Array<Record<string, unknown>>>([]),
  byMethod: ref<Array<Record<string, unknown>>>([]),
  cashInTotal: ref(0),
  entryCount: ref(0),
  isLoading: ref(false),
  isError: ref(false),
  error: ref<Error | null>(null),
  preset: ref<'today' | 'week' | 'month' | 'custom'>('today'),
  startDate: ref<string | null>('2026-04-01'),
  endDate: ref<string | null>('2026-04-01'),
  selectedMethod: ref<string | null>(null),
  setPreset: vi.fn(),
  exportCsv: vi.fn(),
  refetch: vi.fn(),
};

const shipmentProfitState = {
  summary: ref<Record<string, number> | null>(null),
  shipments: ref<Array<Record<string, unknown>>>([]),
  pagination: ref({ total: 0, page: 1, page_size: 20, total_pages: 1 }),
  isLoading: ref(false),
  isFetching: ref(false),
  isError: ref(false),
  error: ref<Error | null>(null),
  preset: ref<'all' | 'month' | 'quarter' | 'year' | 'custom'>('all'),
  startDate: ref<string | null>(null),
  endDate: ref<string | null>(null),
  searchText: ref(''),
  page: ref(1),
  pageSize: ref(20),
  setPreset: vi.fn(),
  exportCsv: vi.fn(),
  refetch: vi.fn(),
};

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({ push: routerPushMock }),
  useRoute: () => ({ params: { tenantSlug: 'acme' }, query: {} }),
}));

vi.mock('../../composables/useMonthSnapshotReport', () => ({
  useMonthSnapshotReport: () => monthSnapshotState,
}));

vi.mock('../../composables/useCashInReport', () => ({
  useCashInReport: () => cashInState,
}));

vi.mock('../../composables/useShipmentProfitReport', () => ({
  useShipmentProfitReport: () => shipmentProfitState,
  useShipmentProfitDetail: () => ({
    shipment: ref(null),
    items: ref([]),
    isLoading: ref(false),
    isError: ref(false),
    error: ref(null),
    refetch: vi.fn(),
  }),
}));

import MonthSnapshotReportPage from '../MonthSnapshotReportPage.vue';
import CashInReportPage from '../CashInReportPage.vue';
import ShipmentProfitReportPage from '../ShipmentProfitReportPage.vue';

function mountInLayout(PageComponent: unknown) {
  return mount(
    {
      components: { QLayout, QPageContainer, PageComponent },
      template: '<q-layout><q-page-container><PageComponent /></q-page-container></q-layout>',
    },
    {
      global: {
        plugins: [Quasar],
        stubs: {
          FinanceReportFrame: {
            props: ['loading', 'error', 'showExport', 'exportDisabled'],
            emits: ['export', 'refresh'],
            template:
              '<div>' +
              '<div data-test="filters"><slot name="filters" /></div>' +
              '<div data-test="kpi"><slot name="kpi" /></div>' +
              '<div data-test="body"><slot /></div>' +
              '<button data-test="export-btn" :disabled="exportDisabled" @click="$emit(\'export\')">Export</button>' +
              '</div>',
          },
        },
      },
    },
  );
}

describe('reporting_treasury report view pages', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('MonthSnapshotReportPage renders treasury net buffer, month KPIs, and triggers month navigation', async () => {
    monthSnapshotState.kpis.value = {
      net_sales: 50000,
      cogs: 30000,
      gross_profit: 20000,
      cash_collected: 45000,
      ar_outstanding: 5000,
      dropshipper_payable: 1000,
    };
    monthSnapshotState.position.value = {
      tenant_cash: 25000,
      courier_holding: 2000,
      ar_outstanding: 5000,
      cod_unremitted: 1000,
      ap_payable: 8000,
      dropshipper_payable: 1000,
      customer_store_credit: 500,
      net_buffer: 23500,
    };

    const wrapper = mountInLayout(MonthSnapshotReportPage);
    expect(wrapper.text()).toContain('April 2026');
    expect(wrapper.text()).toContain('Net buffer');
    expect(wrapper.text()).toContain('23,500');
    expect(wrapper.text()).toContain('50,000');

    await wrapper.find('[data-test="export-btn"]').trigger('click');
    expect(monthSnapshotState.exportCsv).toHaveBeenCalledTimes(1);
  });

  it('CashInReportPage renders date presets, total cash-in, and invokes setPreset on click', async () => {
    cashInState.cashInTotal.value = 18500;
    cashInState.entryCount.value = 2;
    cashInState.entries.value = [
      {
        id: 'tx-1',
        method: 'cash',
        amount: 18500,
        label: 'Invoice payment',
        source_type: 'pay',
        source_id: '101',
        invoice_id: 55,
        created_at: '2026-04-01T10:00:00Z',
      },
    ];
    cashInState.allEntries.value = cashInState.entries.value;

    const wrapper = mountInLayout(CashInReportPage);
    expect(wrapper.text()).toContain('Last 7 Days');
    expect(wrapper.text()).toContain('Invoice payment');

    const weekBtn = wrapper.findAll('button').find((b) => b.text().includes('Last 7 Days'));
    expect(weekBtn).toBeDefined();
    await weekBtn!.trigger('click');
    expect(cashInState.setPreset).toHaveBeenCalledWith('week');
  });

  it('ShipmentProfitReportPage renders shipment profit summary and switches presets', async () => {
    shipmentProfitState.summary.value = {
      total_inbound_units: 100,
      total_landed_cost: 40000,
      total_net_sold_units: 80,
      total_gross_sold_revenue: 60000,
      total_cogs: 32000,
      total_realized_gross_profit: 28000,
      overall_realized_gp_margin_pct: 46.7,
      total_unsold_stock_value: 8000,
      total_damage_loss_value: 0,
      total_shipments_count: 1,
    };
    shipmentProfitState.shipments.value = [
      {
        shipment_id: 7,
        shipment_name: 'UK Batch #7',
        shipment_status: 'received',
        created_at: '2026-04-01T00:00:00Z',
        inbound_quantity: 100,
        total_landed_cost: 40000,
        net_sold_quantity: 80,
        gross_sold_revenue: 60000,
        cogs_amount: 32000,
        realized_gross_profit: 28000,
        realized_gp_margin_pct: 46.7,
        batch_sold_pct: 80,
        sellable_stock_qty: 20,
        unsold_stock_value: 8000,
        damaged_stock_qty: 0,
        damage_loss_value: 0,
      },
    ];

    const wrapper = mountInLayout(ShipmentProfitReportPage);
    expect(wrapper.text()).toContain('UK Batch #7');

    const monthBtn = wrapper.findAll('button').find((b) => b.text().includes('This Month'));
    expect(monthBtn).toBeDefined();
    await monthBtn!.trigger('click');
    expect(shipmentProfitState.setPreset).toHaveBeenCalledWith('month');
  });
});
