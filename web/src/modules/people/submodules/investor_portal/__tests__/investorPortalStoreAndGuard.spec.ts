import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, authStateMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  authStateMock: {
    scope: 'investor' as string,
    isAuthenticated: true,
    hasAccess: true,
    activeModuleKeys: ['investor_portal'] as string[],
    matchedRole: 'investor_portal' as string | null,
  },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
  },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authStateMock,
}));

import { createInvestorAccessGuard } from '../guards/investorAccessGuard';
import { investorPortalRepository } from '../repositories/investorPortalRepository';
import { useInvestorPortalStore } from '../stores/investorPortalStore';

describe('investorAccessGuard', () => {
  const guard = createInvestorAccessGuard({ loginRoute: 'investor-login-page' });

  beforeEach(() => {
    authStateMock.scope = 'investor';
    authStateMock.isAuthenticated = true;
    authStateMock.hasAccess = true;
    authStateMock.activeModuleKeys = ['investor_portal'];
    authStateMock.matchedRole = 'investor_portal';
  });

  it('allows access when all investor portal auth conditions are satisfied', () => {
    expect(guard({ fullPath: '/investor/shipments' })).toBe(true);
  });

  it.each([
    ['wrong scope', { scope: 'tenant' }],
    ['unauthenticated', { isAuthenticated: false }],
    ['no access', { hasAccess: false }],
    ['missing module key', { activeModuleKeys: ['wholesale'] }],
    ['wrong matchedRole', { matchedRole: 'admin' }],
  ])('redirects to login with redirect query when %s', (_label, patch) => {
    Object.assign(authStateMock, patch);
    expect(guard({ fullPath: '/investor/shipments' })).toEqual({
      name: 'investor-login-page',
      query: { redirect: '/investor/shipments' },
    });
  });
});

describe('investorPortalRepository & useInvestorPortalStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('loads portfolio summary and updates investorId', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        investor: { id: 12, name: 'Test Investor' },
        balances: {
          deposits: 100000,
          withdrawals: 10000,
          deployed: 50000,
          available: 40000,
          realized_profit: 12000,
          unrealized_profit: 3000,
          withdrawable_balance: 52000,
        },
        active_investments: [],
      },
      error: null,
    });

    const store = useInvestorPortalStore();
    const res = await store.loadPortfolio(12);

    expect(res.success).toBe(true);
    expect(store.investorId).toBe(12);
    expect(store.portfolio?.balances.withdrawable_balance).toBe(52000);
    expect(store.loading).toBe(false);
    expect(store.error).toBeNull();
  });

  // BUG-HUNT: investorPortalRepository.listInvestorTransactions drops total_count from RPC rows,
  // so store.totalTransactionsCount is always 0 and Activity pagination is stuck at 1 page.
  it('preserves total_count on mapped transactions so store pagination works', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [
        {
          id: 'tx-1',
          activity_date: '2026-12-01',
          transaction_type: 'capital_in',
          method: 'bank',
          amount: 50000,
          note: 'Initial',
          total_count: 45,
        },
      ],
      error: null,
    });

    const rows = await investorPortalRepository.listInvestorTransactions(1, 12, 20, 0);
    expect((rows[0] as { total_count?: number })?.total_count).toBe(45);

    rpcMock.mockResolvedValueOnce({
      data: [
        {
          id: 'tx-1',
          activity_date: '2026-12-01',
          transaction_type: 'capital_in',
          method: 'bank',
          amount: 50000,
          note: 'Initial',
          total_count: 45,
        },
      ],
      error: null,
    });

    const store = useInvestorPortalStore();
    await store.fetchTransactions(1, 12, 20, 0);
    expect(store.totalTransactionsCount).toBe(45);
  });

  // BUG-HUNT: fetchAllocationDetail does not record result.error into store.error on failure
  it('sets store.error when fetchAllocationDetail fails', async () => {
    rpcMock.mockResolvedValueOnce({
      data: null,
      error: new Error('Allocation not found'),
    });

    const store = useInvestorPortalStore();
    const res = await store.fetchAllocationDetail(1, 12, 999);

    expect(res.success).toBe(false);
    expect(store.loading).toBe(false);
    expect(store.error).toBe('Allocation not found');
  });

  it('clears all store state on clear()', async () => {
    const store = useInvestorPortalStore();
    store.investorId = 12;
    store.error = 'Some error';
    store.transactions = [{ id: '1' }];
    store.totalTransactionsCount = 10;

    store.clear();

    expect(store.investorId).toBeNull();
    expect(store.error).toBeNull();
    expect(store.transactions).toEqual([]);
    expect(store.totalTransactionsCount).toBe(0);
    expect(store.portfolio).toBeNull();
  });
});
