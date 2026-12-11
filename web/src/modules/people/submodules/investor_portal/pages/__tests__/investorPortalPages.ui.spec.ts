// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, authState } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  authState: {
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
    member: { id: 12 } as { id: number } | null,
  },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
  },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

import InvestorPortfolioPage from '../InvestorPortfolioPage.vue';
import InvestorProfitReportPage from '../InvestorProfitReportPage.vue';
import InvestorActivityPage from '../InvestorActivityPage.vue';
import { useInvestorPortalStore } from '../../stores/investorPortalStore';

const qPageStub = { template: '<div class="q-page"><slot /></div>' };
const routerLinkStub = {
  props: ['to'],
  template: '<a :href="typeof to === \'string\' ? to : \'\'"><slot /></a>',
};

describe('Investor Portal Pages', () => {
  let pinia: ReturnType<typeof createPinia>;

  beforeEach(() => {
    pinia = createPinia();
    setActivePinia(pinia);
    vi.clearAllMocks();
    authState.tenantId = 10;
    authState.tenantSlug = 'acme';
    authState.member = { id: 12 };
  });

  describe('InvestorPortfolioPage.vue', () => {
    it('shows error when member.id is missing', async () => {
      authState.member = null;
      const wrapper = mount(InvestorPortfolioPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, RouterLink: routerLinkStub },
        } as any,
      });
      await flushPromises();

      expect(wrapper.text()).toContain('Investor account not linked.');
      expect(rpcMock).not.toHaveBeenCalled();
    });

    it('renders all 7 balance cards and active shipment summary', async () => {
      rpcMock.mockResolvedValueOnce({
        data: {
          investor: { id: 12, name: 'Ayesha' },
          balances: {
            deposits: 100000,
            withdrawals: 5000,
            deployed: 60000,
            available: 35000,
            realized_profit: 8000,
            unrealized_profit: 2000,
            withdrawable_balance: 43000,
          } as any,
          active_investments: [{ id: 1 }],
        } as any,
        error: null,
      });

      const wrapper = mount(InvestorPortfolioPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, RouterLink: routerLinkStub },
        } as any,
      });
      await flushPromises();

      expect(wrapper.text()).toContain('Total Invested');
      expect(wrapper.text()).toContain('Deployed in Shipments');
      expect(wrapper.text()).toContain('Unallocated Cash');
      expect(wrapper.text()).toContain('Realized Profit');
      expect(wrapper.text()).toContain('Unrealized Profit');
      expect(wrapper.text()).toContain('Withdrawable Balance');
      expect(wrapper.text()).toContain('Total Withdrawn');
      expect(wrapper.text()).toContain('1 active shipment allocation.');
    });

    // BUG-HUNT: stale portfolio from previous investor remains in store if loadPortfolio fails
    it('clears stale portfolio when loadPortfolio fails', async () => {
      const store = useInvestorPortalStore();
      store.portfolio = {
        investor: { id: 99, name: 'Old Investor' } as any,
        balances: {
          deposits: 999,
          withdrawals: 0,
          deployed: 0,
          available: 999,
          realized_profit: 0,
          unrealized_profit: 0,
          withdrawable_balance: 999,
        } as any,
        active_investments: [],
      };

      rpcMock.mockResolvedValueOnce({
        data: null,
        error: new Error('Forbidden'),
      });

      mount(InvestorPortfolioPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, RouterLink: routerLinkStub },
        } as any,
      });
      await flushPromises();

      expect(store.portfolio).toBeNull();
    });
  });

  describe('InvestorProfitReportPage.vue', () => {
    it('generates report and renders summary cards', async () => {
      rpcMock.mockResolvedValueOnce({
        data: {
          starting_balance: 50000,
          deposits_sum: 20000,
          profit_earned_sum: 4500,
          withdrawals_sum: 5000,
          ending_balance: 69500,
        } as any,
        error: null,
      });

      const wrapper = mount(InvestorProfitReportPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub },
        } as any,
      });

      const genBtn = wrapper.findAll('button').find((b) => b.text().includes('Generate Report'))!;
      await genBtn.trigger('click');
      await flushPromises();

      expect(wrapper.text()).toContain('Report Summary');
      expect(wrapper.text()).toContain('Starting Balance');
      expect(wrapper.text()).toContain('Ending Balance');
    });

    // BUG-HUNT: InvestorProfitReportPage does not validate startDate <= endDate before calling RPC
    it('rejects report generation when startDate is after endDate', async () => {
      const wrapper = mount(InvestorProfitReportPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub },
        } as any,
      });

      const vm = wrapper.vm as unknown as {
        startDate: string;
        endDate: string;
        generateReport: () => Promise<void>;
      };
      vm.startDate = '2026-12-30';
      vm.endDate = '2026-12-01';
      await vm.generateReport();

      expect(rpcMock).not.toHaveBeenCalled();
      expect(wrapper.text()).toContain('Start');
    });
  });

  describe('InvestorActivityPage.vue', () => {
    it('loads transactions and renders table rows', async () => {
      rpcMock.mockResolvedValueOnce({
        data: [
          {
            id: 'tx-1',
            activity_date: '2026-12-01',
            transaction_type: 'capital_in',
            method: 'bank',
            amount: 50000,
            note: 'Wire deposit',
            total_count: 1,
          } as any,
        ],
        error: null,
      });

      const wrapper = mount(InvestorActivityPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub },
        } as any,
      });
      await flushPromises();

      expect(wrapper.text()).toContain('Capital In');
      expect(wrapper.text()).toContain('Bank');
      expect(wrapper.text()).toContain('Wire deposit');
    });

    // BUG-HUNT: total_count is dropped in repository, keeping totalPages stuck at 1 and disabling nextPage
    it('enables nextPage when total_count exceeds page limit (20)', async () => {
      rpcMock.mockResolvedValueOnce({
        data: Array.from({ length: 20 }, (_, i) => ({
          id: `tx-${i + 1}`,
          activity_date: '2026-12-01',
          transaction_type: 'capital_in',
          method: 'cash',
          amount: 1000,
          note: null,
          total_count: 35,
        })),
        error: null,
      });

      const wrapper = mount(InvestorActivityPage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub },
        } as any,
      });
      await flushPromises();

      expect(wrapper.text()).toContain('Page 1 of 2');
    });
  });
});
