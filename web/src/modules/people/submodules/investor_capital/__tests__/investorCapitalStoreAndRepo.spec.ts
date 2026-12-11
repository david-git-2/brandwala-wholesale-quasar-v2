import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, fromMock, handleApiFailureMock, showSuccessNotificationMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  fromMock: vi.fn(),
  handleApiFailureMock: vi.fn(),
  showSuccessNotificationMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    from: fromMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  handleApiFailure: handleApiFailureMock,
  showSuccessNotification: showSuccessNotificationMock,
}));

import { investorCapitalRepository } from '../repositories/investorCapitalRepository';
import { investorCapitalService } from '../services/investorCapitalService';
import { useInvestorCapitalStore } from '../stores/investorCapitalStore';

describe('investorCapitalRepository, service & store', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('lists investor profiles and maps numeric balance fields', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [
        {
          id: 7,
          name: 'Ayesha Capital',
          email: 'ayesha@example.com',
          phone: '01700000000',
          address: 'Dhaka',
          is_active: true,
          currency_code: 'BDT',
          notes: null,
          total_capital_in: '500000',
          total_withdrawn: '50000',
          deployed_capital: '200000',
          available_balance: '250000',
        },
      ],
      error: null,
    });

    const store = useInvestorCapitalStore();
    const res = await store.fetchInvestorsByTenant(10);

    expect(res.success).toBe(true);
    expect(rpcMock).toHaveBeenCalledWith('list_investor_profiles', {
      p_tenant_id: 10,
      p_limit: 1000,
    });
    expect(store.investors).toHaveLength(1);
    expect(store.investors[0]).toMatchObject({
      investor_id: 7,
      name: 'Ayesha Capital',
      total_capital_in: 500000,
      total_withdrawn: 50000,
      total_invested_active: 200000,
      available_balance: 250000,
    });
    expect(store.loadingInvestors).toBe(false);
  });

  it('sets error and calls handleApiFailure when fetchInvestorsByTenant fails', async () => {
    rpcMock.mockResolvedValueOnce({
      data: null,
      error: new Error('DB unavailable'),
    });

    const store = useInvestorCapitalStore();
    const res = await store.fetchInvestorsByTenant(10);

    expect(res.success).toBe(false);
    expect(store.error).toBe('DB unavailable');
    expect(handleApiFailureMock).toHaveBeenCalledTimes(1);
    expect(store.loadingInvestors).toBe(false);
  });

  it('routes createTransaction to the matching RPC by type', async () => {
    rpcMock.mockImplementation((fnName: string) => {
      if (fnName === 'record_investor_capital_in') {
        return Promise.resolve({
          data: {
            tenant_id: 10,
            investor_id: 7,
            amount: 10000,
            date: '2026-12-01',
            method: 'bank',
            transaction_type: 'capital_in',
            note: 'Deposit',
          },
          error: null,
        });
      }
      if (fnName === 'record_investor_withdrawal_paid') {
        return Promise.resolve({
          data: {
            tenant_id: 10,
            investor_id: 7,
            amount: 2500,
            date: '2026-12-02',
            method: 'cash',
            transaction_type: 'withdrawal_paid',
            note: null,
          },
          error: null,
        });
      }
      return Promise.resolve({
        data: {
          tenant_id: 10,
          investor_id: 7,
          amount: 500,
          date: '2026-12-03',
          method: 'other',
          transaction_type: 'capital_adjustment',
          note: 'Adj',
        },
        error: null,
      });
    });

    const r1 = await investorCapitalService.createTransaction({
      tenant_id: 10,
      investor_id: 7,
      amount: 10000,
      date: '2026-12-01',
      method: 'bank',
      type: 'capital_in',
    });
    const r2 = await investorCapitalService.createTransaction({
      tenant_id: 10,
      investor_id: 7,
      amount: 2500,
      date: '2026-12-02',
      method: 'cash',
      type: 'withdrawal_paid',
    });
    const r3 = await investorCapitalService.createTransaction({
      tenant_id: 10,
      investor_id: 7,
      amount: 500,
      date: '2026-12-03',
      method: 'other',
      type: 'capital_adjustment',
    });

    expect(r1.success && r1.data.type).toBe('capital_in');
    expect(r2.success && r2.data.type).toBe('withdrawal_paid');
    expect(r3.success && r3.data.type).toBe('capital_adjustment');
  });

  // BUG-HUNT: walletRowIdToNumericId strips non-digits, so UUID/alpha wallet IDs collapse to 0 (duplicate QTable row-key="id")
  it('assigns distinct numeric IDs to wallet activity rows even when raw IDs have no digits', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [
        {
          id: 'wallet-alpha',
          investor_id: 7,
          amount: 1000,
          activity_date: '2026-12-01',
          method: 'cash',
          transaction_type: 'capital_in',
          note: null,
          created_at: '2026-12-01T00:00:00Z',
        },
        {
          id: 'wallet-beta',
          investor_id: 7,
          amount: 2000,
          activity_date: '2026-12-02',
          method: 'bank',
          transaction_type: 'capital_in',
          note: null,
          created_at: '2026-12-02T00:00:00Z',
        },
      ],
      error: null,
    });

    const rows = await investorCapitalRepository.listTransactions(10);
    expect(rows).toHaveLength(2);
    expect(rows[0]!.id).not.toBe(rows[1]!.id);
  });

  // BUG-HUNT: createTransaction refetches transactions without active filters, overwriting filtered ledger/detail state
  it('preserves investor-filtered transactions after createTransaction', async () => {
    rpcMock.mockImplementation((fnName: string, params: Record<string, unknown>) => {
      if (fnName === 'record_investor_capital_in') {
        return Promise.resolve({
          data: {
            tenant_id: 10,
            investor_id: 7,
            amount: 5000,
            date: '2026-12-05',
            method: 'cash',
            transaction_type: 'capital_in',
            note: null,
          },
          error: null,
        });
      }
      if (fnName === 'list_investor_profiles') {
        return Promise.resolve({ data: [], error: null });
      }
      if (fnName === 'list_investor_wallet_activity') {
        // Return all-investor rows when p_investor_id is null, filtered when p_investor_id is 7
        const rows = [
          {
            id: '1',
            investor_id: 7,
            amount: 5000,
            activity_date: '2026-12-05',
            method: 'cash',
            transaction_type: 'capital_in',
            note: null,
            created_at: '2026-12-05T00:00:00Z',
          },
          {
            id: '2',
            investor_id: 99,
            amount: 9000,
            activity_date: '2026-12-05',
            method: 'bank',
            transaction_type: 'capital_in',
            note: null,
            created_at: '2026-12-05T00:00:00Z',
          },
        ];
        return Promise.resolve({
          data: params.p_investor_id ? rows.filter((r) => r.investor_id === params.p_investor_id) : rows,
          error: null,
        });
      }
      return Promise.resolve({ data: null, error: null });
    });

    const store = useInvestorCapitalStore();
    await store.fetchTransactionsByTenant(10, 200, 0, 7);
    expect(store.transactions.every((t) => t.investor_id === 7)).toBe(true);

    await store.createTransaction({
      tenant_id: 10,
      investor_id: 7,
      amount: 5000,
      date: '2026-12-05',
      method: 'cash',
      type: 'capital_in',
    });

    expect(store.transactions.every((t) => t.investor_id === 7)).toBe(true);
  });

  it('upserts, deletes, and refreshes shipment investment profits and resets saving flag on error', async () => {
    const deleteEq2 = vi.fn().mockResolvedValueOnce({ error: null });
    const deleteEq1 = vi.fn().mockReturnValueOnce({ eq: deleteEq2 });
    fromMock.mockImplementation((table: string) => {
      if (table === 'shipment_investments') {
        return {
          delete: () => ({ eq: deleteEq1 }),
          select: () => ({
            eq: () => ({
              eq: () => ({
                order: () =>
                  Promise.resolve({
                    data: [],
                    error: null,
                  }),
              }),
            }),
          }),
        };
      }
      return {};
    });

    rpcMock.mockImplementation((fnName: string) => {
      if (fnName === 'upsert_shipment_investment') {
        return Promise.resolve({
          data: {
            id: 42,
            tenant_id: 10,
            global_shipment_id: 100,
            investor_id: 7,
            cost_share_pct: 25,
            allocated_cost: 25000,
            computed_profit: 0,
            profit_status: 'pending',
          },
          error: null,
        });
      }
      if (fnName === 'refresh_shipment_investor_profits') {
        return Promise.resolve({ error: new Error('Profit calc failed') });
      }
      if (fnName === 'list_investor_profiles') {
        return Promise.resolve({ data: [], error: null });
      }
      return Promise.resolve({ data: [], error: null });
    });

    const store = useInvestorCapitalStore();
    const upsertRes = await store.upsertShipmentInvestment({
      tenant_id: 10,
      global_shipment_id: 100,
      investor_id: 7,
      cost_share_pct: 25,
    });
    expect(upsertRes.success).toBe(true);
    expect(store.saving).toBe(false);
    expect(showSuccessNotificationMock).toHaveBeenCalledWith('Shipment allocation cost share updated.');

    const refreshRes = await store.refreshProfits(10, 100);
    expect(refreshRes.success).toBe(false);
    expect(store.error).toBe('Profit calc failed');
    expect(store.saving).toBe(false);

    const deleteRes = await store.deleteShipmentInvestment({
      id: 42,
      tenant_id: 10,
      global_shipment_id: 100,
    });
    expect(deleteRes.success).toBe(true);
    expect(store.saving).toBe(false);
  });
});
