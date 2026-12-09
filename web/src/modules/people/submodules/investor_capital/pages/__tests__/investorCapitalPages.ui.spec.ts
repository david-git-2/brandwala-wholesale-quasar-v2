// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { reactive } from 'vue';

if (typeof globalThis.ResizeObserver === 'undefined') {
  globalThis.ResizeObserver = class ResizeObserver {
    observe() {}
    unobserve() {}
    disconnect() {}
  };
}

const {
  routerPushMock,
  routeState,
  authState,
  showErrorNotificationMock,
  handleApiFailureMock,
  showSuccessNotificationMock,
  rpcMock,
  fromMock,
  fetchShipmentsMock,
  fetchShipmentDetailsMock,
  shipmentStoreState,
  inboundTotals,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  routeState: {
    params: { tenantSlug: 'acme', id: '100' } as Record<string, string>,
    query: {} as Record<string, string>,
  },
  authState: {
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
    selectedTenant: { name: 'Acme Wholesale' },
  },
  showErrorNotificationMock: vi.fn(),
  handleApiFailureMock: vi.fn(),
  showSuccessNotificationMock: vi.fn(),
  rpcMock: vi.fn(),
  fromMock: vi.fn(),
  fetchShipmentsMock: vi.fn(),
  fetchShipmentDetailsMock: vi.fn(),
  shipmentStoreState: {
    rows: [] as any[],
    loading: false,
    currentShipment: null as any,
    currentShipmentItems: [] as any[],
    currentCostEntries: [] as any[],
    settingsFinanceCachedApFx: null as any,
  },
  inboundTotals: {
    totalPurchase: 1000,
    totalCost: 100000,
  },
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ push: routerPushMock }),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    from: fromMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  showErrorNotification: showErrorNotificationMock,
  handleApiFailure: handleApiFailureMock,
  showSuccessNotification: showSuccessNotificationMock,
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('src/composables/useBreadcrumbs', () => ({
  usePageBreadcrumbs: vi.fn(),
}));

vi.mock('src/modules/procurement_stock/stores/globalShipmentStore', () => ({
  useGlobalShipmentStore: () => ({
    ...shipmentStoreState,
    fetchShipments: fetchShipmentsMock,
    fetchShipmentDetails: fetchShipmentDetailsMock,
  }),
}));

vi.mock('src/modules/procurement_stock/composables/useInboundShipmentCalculations', () => ({
  useInboundShipmentCalculations: () => ({
    totals: { value: inboundTotals },
    currentPurchaseCurrencySymbol: { value: '£' },
  }),
}));

vi.mock('src/shared/shipment-engine', () => ({
  calculateLineLandedCostBdt: () => 500,
  costingShipmentForPreview: (s: any) => s,
}));

vi.mock('src/modules/procurement_stock/utils/costEntriesCosting', () => ({
  isShipmentCostsLocked: () => false,
}));

import CapitalLedgerPage from '../admin/CapitalLedgerPage.vue';
import InvestorDetailInvestmentPage from '../admin/InvestorDetailInvestmentPage.vue';
import ShipmentAllocationsPage from '../admin/ShipmentAllocationsPage.vue';
import ShipmentAllocationDetailsPage from '../admin/ShipmentAllocationDetailsPage.vue';
import InvestorTransactionDialog from '../../components/InvestorTransactionDialog.vue';
import ShipmentShareEditor from '../../components/ShipmentShareEditor.vue';
import ShipmentInvestorInvestmentPage from 'src/modules/procurement_stock/pages/ShipmentInvestorInvestmentPage.vue';
import { useInvestorCapitalStore } from '../../stores/investorCapitalStore';

const qPageStub = { template: '<div class="q-page"><slot /></div>' };
const qDialogStub = {
  props: ['modelValue'],
  template: '<div v-if="modelValue" class="q-dialog-stub"><slot /></div>',
};

describe('Investor Capital & Shipment Allocation Pages', () => {
  let pinia: ReturnType<typeof createPinia>;

  beforeEach(() => {
    pinia = createPinia();
    setActivePinia(pinia);
    vi.clearAllMocks();
    authState.tenantId = 10;
    authState.tenantSlug = 'acme';
    routeState.params = { tenantSlug: 'acme', id: '100' };
    shipmentStoreState.rows = [];
    shipmentStoreState.currentShipment = null;
    shipmentStoreState.currentShipmentItems = [];
    inboundTotals.totalCost = 100000;
  });

  describe('CapitalLedgerPage.vue', () => {
    it('loads investors and transactions on mount and resets filters', async () => {
      rpcMock.mockImplementation((fn: string) => {
        if (fn === 'list_investor_profiles') {
          return Promise.resolve({
            data: [{ id: 7, name: 'Ayesha', available_balance: 50000 }],
            error: null,
          });
        }
        if (fn === 'list_investor_wallet_activity') {
          return Promise.resolve({
            data: [
              {
                id: '101',
                investor_id: 7,
                amount: 25000,
                activity_date: '2026-12-01',
                method: 'bank',
                transaction_type: 'capital_in',
                note: 'Seed',
                created_at: '2026-12-01T00:00:00Z',
              },
            ],
            error: null,
          });
        }
        return Promise.resolve({ data: [], error: null });
      });

      const wrapper = mount(CapitalLedgerPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, QDialog: qDialogStub },
        },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('Capital Ledger');
      expect(wrapper.text()).toContain('Ayesha');
      expect(wrapper.text()).toContain('Capital In');

      const resetBtn = wrapper.findAll('button').find((b) => b.text().includes('Reset Filters'));
      expect(resetBtn).toBeTruthy();
      await resetBtn!.trigger('click');
      await flushPromises();

      expect(rpcMock).toHaveBeenCalledWith('list_investor_wallet_activity', {
        p_tenant_id: 10,
        p_investor_id: null,
        p_limit: 200,
        p_offset: 0,
      });
    });

    // BUG-HUNT: CapitalLedgerPage allows setting startDate > endDate without warning or preventing invalid query
    it('prevents or warns when startDate is after endDate', async () => {
      rpcMock.mockResolvedValue({ data: [], error: null });

      const wrapper = mount(CapitalLedgerPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, QDialog: qDialogStub },
        },
      });
      await flushPromises();
      rpcMock.mockClear();

      const dateInputs = wrapper.findAll('input[type="date"]');
      expect(dateInputs).toHaveLength(2);
      await dateInputs[0]!.setValue('2026-12-20');
      await dateInputs[1]!.setValue('2026-12-01');
      await flushPromises();

      expect(showErrorNotificationMock).toHaveBeenCalled();
    });
  });

  describe('InvestorTransactionDialog.vue', () => {
    it('disables Save for zero/negative/NaN amounts and emits valid payload', async () => {
      const wrapper = mount(InvestorTransactionDialog, {
        props: {
          modelValue: true,
          tenantId: 10,
          investors: [
            {
              id: 7,
              tenant_id: 10,
              name: 'Ayesha',
              phone: null,
              email: null,
              address: null,
              is_active: true,
              currency_code: 'BDT',
              notes: null,
              created_at: '',
              updated_at: '',
            },
          ],
        },
        global: {
          plugins: [Quasar],
          stubs: { QDialog: qDialogStub },
        },
      });

      const saveBtn = () => wrapper.findAll('button').find((b) => b.text().includes('Save'))!;
      expect(saveBtn().attributes('disabled')).toBeDefined();

      const amountInput = wrapper.find('input[type="number"]');
      await amountInput.setValue('0');
      expect(saveBtn().attributes('disabled')).toBeDefined();

      await amountInput.setValue('-500');
      expect(saveBtn().attributes('disabled')).toBeDefined();

      await amountInput.setValue('15000');
      expect(saveBtn().attributes('disabled')).toBeUndefined();

      await saveBtn().trigger('click');
      expect(wrapper.emitted('save')).toBeTruthy();
      expect(wrapper.emitted('save')![0]![0]).toMatchObject({
        tenant_id: 10,
        investor_id: 7,
        amount: 15000,
        type: 'capital_in',
      });
    });

    // BUG-HUNT: Infinity passes Number(form.amount ?? 0) > 0 in InvestorTransactionDialog
    it('rejects non-finite amount (Infinity)', async () => {
      const wrapper = mount(InvestorTransactionDialog, {
        props: {
          modelValue: true,
          tenantId: 10,
          investors: [
            {
              id: 7,
              tenant_id: 10,
              name: 'Ayesha',
              phone: null,
              email: null,
              address: null,
              is_active: true,
              currency_code: 'BDT',
              notes: null,
              created_at: '',
              updated_at: '',
            },
          ],
        },
        global: {
          plugins: [Quasar],
          stubs: { QDialog: qDialogStub },
        },
      });

      const vm = wrapper.vm as unknown as { form: { amount: number | null } };
      vm.form.amount = Infinity;
      await flushPromises();

      const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save'))!;
      expect(saveBtn.attributes('disabled')).toBeDefined();
    });
  });

  describe('InvestorDetailInvestmentPage.vue', () => {
    it('fetches investor-scoped transactions on mount', async () => {
      routeState.params = { tenantSlug: 'acme', id: '7' };
      rpcMock.mockImplementation((fn: string) => {
        if (fn === 'list_investor_profiles') {
          return Promise.resolve({
            data: [{ id: 7, name: 'Ayesha', available_balance: 50000 }],
            error: null,
          });
        }
        return Promise.resolve({
          data: [
            {
              id: '1',
              investor_id: 7,
              amount: 12000,
              activity_date: '2026-12-01',
              method: 'cash',
              transaction_type: 'capital_in',
              note: 'Topup',
              created_at: '2026-12-01T00:00:00Z',
            },
          ],
          error: null,
        });
      });

      const wrapper = mount(InvestorDetailInvestmentPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, QDialog: qDialogStub },
        },
      });
      await flushPromises();

      expect(rpcMock).toHaveBeenCalledWith('list_investor_wallet_activity', {
        p_tenant_id: 10,
        p_investor_id: 7,
        p_limit: 200,
        p_offset: 0,
      });
      expect(wrapper.text()).toContain('Topup');
    });

    // BUG-HUNT: handleSaveTransaction calls refresh() even when createTransaction fails
    it('does not refresh and overwrite error state when createTransaction fails', async () => {
      routeState.params = { tenantSlug: 'acme', id: '7' };
      rpcMock.mockResolvedValue({ data: [], error: null });

      const wrapper = mount(InvestorDetailInvestmentPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, QDialog: qDialogStub },
        },
      });
      await flushPromises();

      const store = useInvestorCapitalStore();
      const createSpy = vi
        .spyOn(store, 'createTransaction')
        .mockResolvedValue({ success: false, error: 'Insufficient balance' });
      const fetchTxSpy = vi.spyOn(store, 'fetchTransactionsByTenant');

      const vm = wrapper.vm as unknown as {
        handleSaveTransaction: (p: any) => Promise<void>;
      };
      await vm.handleSaveTransaction({
        tenant_id: 10,
        investor_id: 7,
        amount: 999999,
        date: '2026-12-01',
        method: 'cash',
        type: 'withdrawal_paid',
      });

      expect(createSpy).toHaveBeenCalledTimes(1);
      expect(fetchTxSpy).not.toHaveBeenCalled();
    });
  });

  describe('ShipmentAllocationsPage.vue', () => {
    it('computes investor coverage and parent remainder percentages and navigates on row click', async () => {
      shipmentStoreState.rows = [
        { id: 100, tenant_shipment_id: 501, name: 'UK Batch 1', status: 'ordered', created_at: '2026-12-01' },
      ];
      fromMock.mockReturnValue({
        select: () => ({
          eq: () => ({
            eq: () =>
              Promise.resolve({
                data: [
                  { global_shipment_id: 100, cost_share_pct: 35 },
                  { global_shipment_id: 100, cost_share_pct: 25 },
                ],
                error: null,
              }),
          }),
        }),
      });

      const wrapper = mount(ShipmentAllocationsPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub },
        },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('60.00%');
      expect(wrapper.text()).toContain('40.00%');

      await wrapper.find('tbody tr').trigger('click');
      expect(routerPushMock).toHaveBeenCalledWith({
        name: 'app-capital-shipment-details-page',
        params: { tenantSlug: 'acme', id: 100 },
      });
    });

    // BUG-HUNT: fetchShares silently ignores Supabase error, showing 0.00% coverage / 100.00% remainder with no error feedback
    it('surfaces an error notification when fetchShares fails', async () => {
      shipmentStoreState.rows = [
        { id: 100, tenant_shipment_id: 501, name: 'UK Batch 1', status: 'ordered', created_at: '2026-12-01' },
      ];
      fromMock.mockReturnValue({
        select: () => ({
          eq: () => ({
            eq: () =>
              Promise.resolve({
                data: null,
                error: new Error('RLS denied'),
              }),
          }),
        }),
      });

      mount(ShipmentAllocationsPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub },
        },
      });
      await flushPromises();

      expect(showErrorNotificationMock).toHaveBeenCalled();
    });
  });

  describe('ShipmentAllocationDetailsPage.vue & ShipmentShareEditor.vue', () => {
    it('calculates parentRemainderPct and disables Allocate when 100% allocated', async () => {
      shipmentStoreState.currentShipment = { id: 100, tenant_shipment_id: 501, name: 'UK Batch', status: 'ordered' };
      rpcMock.mockResolvedValue({
        data: [{ id: 7, name: 'Ayesha', available_balance: 50000 }],
        error: null,
      });
      fromMock.mockReturnValue({
        select: () => ({
          eq: () => ({
            eq: () => ({
              order: () =>
                Promise.resolve({
                  data: [
                    {
                      id: 1,
                      tenant_id: 10,
                      global_shipment_id: 100,
                      investor_id: 7,
                      cost_share_pct: 100,
                      allocated_cost: 100000,
                      computed_profit: 5000,
                      profit_status: 'distributed',
                    },
                  ],
                  error: null,
                }),
            }),
          }),
        }),
      });

      const wrapper = mount(ShipmentAllocationDetailsPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, QDialog: qDialogStub },
        },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('Ayesha');
      expect(wrapper.text()).toContain('100%');
      expect(wrapper.text()).not.toContain('remainder cost');
    });

    it('ShipmentShareEditor enforces maxAllowedPct and emits save payload', async () => {
      const wrapper = mount(ShipmentShareEditor, {
        props: {
          modelValue: true,
          initialData: null,
          investors: [
            {
              investor_id: 7,
              name: 'Ayesha',
              email: null,
              phone: null,
              address: null,
              is_active: true,
              currency_code: 'BDT',
              notes: null,
              total_capital_in: 100000,
              total_withdrawn: 0,
              total_invested_active: 0,
              available_balance: 100000,
              total_profit_realized: 0,
              total_profit_unrealized: 0,
            },
          ],
          remainingPct: 30,
          tenantId: 10,
          globalShipmentId: 100,
        },
        global: {
          plugins: [Quasar],
          stubs: { QDialog: qDialogStub },
        },
      });

      const saveBtn = () => wrapper.findAll('button').find((b) => b.text().includes('Save'))!;
      const pctInput = wrapper.find('input[type="number"]');

      await pctInput.setValue('35');
      expect(saveBtn().attributes('disabled')).toBeDefined();

      await pctInput.setValue('25');
      expect(saveBtn().attributes('disabled')).toBeUndefined();

      await saveBtn().trigger('click');
      expect(wrapper.emitted('save')?.[0]?.[0]).toEqual({
        id: null,
        investor_id: 7,
        cost_share_pct: 25,
      });
    });
  });

  describe('ShipmentInvestorInvestmentPage.vue', () => {
    it('computes costSharePct from BDT amount and rejects amounts exceeding remaining shipment share', async () => {
      rpcMock.mockImplementation((fn: string) => {
        if (fn === 'list_investor_profiles') {
          return Promise.resolve({
            data: [{ id: 7, name: 'Ayesha', available_balance: 50000 }],
            error: null,
          });
        }
        return Promise.resolve({ data: [], error: null });
      });
      fromMock.mockReturnValue({
        select: () => ({
          eq: () => ({
            eq: () => ({
              order: () =>
                Promise.resolve({
                  data: [
                    {
                      id: 1,
                      tenant_id: 10,
                      global_shipment_id: 100,
                      investor_id: 99,
                      cost_share_pct: 80,
                      invested_amount: 80000,
                      allocated_cost: 80000,
                    },
                  ],
                  error: null,
                }),
            }),
          }),
        }),
      });

      const wrapper = mount(ShipmentInvestorInvestmentPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, QDialog: qDialogStub },
        },
      });
      await flushPromises();

      const addBtn = wrapper.findAll('button').find((b) => b.text().includes('Add investment'))!;
      await addBtn.trigger('click');
      await flushPromises();

      // Select investor 7 and enter 30000 (30% of 100000, exceeds 20% remaining)
      const vm = wrapper.vm as unknown as {
        selectedInvestorId: number | null;
        amount: number | null;
        onAdd: () => Promise<void>;
      };
      vm.selectedInvestorId = 7;
      vm.amount = 30000;
      await flushPromises();
      await vm.onAdd();

      expect(showErrorNotificationMock).toHaveBeenCalledWith(
        expect.stringContaining('exceeds remaining share'),
      );
    });

    // BUG-HUNT: ShipmentInvestorInvestmentPage does not validate amount against selectedInvestor.available_balance
    it('rejects allocating more BDT than the investor available_balance', async () => {
      rpcMock.mockImplementation((fn: string) => {
        if (fn === 'list_investor_profiles') {
          return Promise.resolve({
            data: [{ id: 7, name: 'Ayesha', available_balance: 10000 }],
            error: null,
          });
        }
        return Promise.resolve({ data: [], error: null });
      });
      fromMock.mockReturnValue({
        select: () => ({
          eq: () => ({
            eq: () => ({
              order: () => Promise.resolve({ data: [], error: null }),
            }),
          }),
        }),
      });

      const wrapper = mount(ShipmentInvestorInvestmentPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, QDialog: qDialogStub },
        },
      });
      await flushPromises();

      const vm = wrapper.vm as unknown as {
        selectedInvestorId: number | null;
        amount: number | null;
        onAdd: () => Promise<void>;
      };
      vm.selectedInvestorId = 7;
      vm.amount = 25000; // > 10000 available_balance, though <= 100% of 100000 shipment
      await flushPromises();
      await vm.onAdd();

      expect(showErrorNotificationMock).toHaveBeenCalled();
    });
  });
});
