import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ref } from 'vue';

const {
  useQueryMock,
  getMetricsMock,
  routerPushMock,
  routeState,
  authState,
  rpcMock,
} = vi.hoisted(() => ({
  useQueryMock: vi.fn((options: any) => ({ options })),
  getMetricsMock: vi.fn(),
  routerPushMock: vi.fn(),
  routeState: { params: { id: '42' } as Record<string, string> },
  authState: {
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
  },
  rpcMock: vi.fn(),
}));

vi.mock('@tanstack/vue-query', () => ({
  useQuery: useQueryMock,
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ push: routerPushMock }),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
  },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('../repositories/investorCapitalDashboardRepository', () => ({
  investorCapitalDashboardRepository: {
    getMetrics: getMetricsMock,
  },
}));

import {
  investorCapitalDashboardQueryKeys,
  useInvestorCapitalDashboardQuery,
} from '../composables/useInvestorCapitalDashboardQuery';
import { useInvestorDetailContext } from '../composables/useInvestorDetailContext';
import { useInvestorCapitalStore } from '../stores/investorCapitalStore';

describe('useInvestorCapitalDashboardQuery', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('builds queryKey, guards enabled on truthy tenantId, and delegates queryFn to dashboard repository', async () => {
    const tid = ref<number | null>(null);
    useInvestorCapitalDashboardQuery(tid);

    const opts = useQueryMock.mock.calls[0]?.[0];
    expect(opts.enabled.value).toBe(false);
    expect(opts.queryKey.value).toEqual(investorCapitalDashboardQueryKeys.metrics(0));

    tid.value = 15;
    expect(opts.enabled.value).toBe(true);
    expect(opts.queryKey.value).toEqual(['investorCapital', 'dashboard', 15]);

    getMetricsMock.mockResolvedValueOnce({ totalCapitalIn: 100000 });
    expect(await opts.queryFn()).toEqual({ totalCapitalIn: 100000 });
    expect(getMetricsMock).toHaveBeenCalledWith(15);
  });
});

describe('useInvestorDetailContext', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    routeState.params = { id: '42' };
    authState.tenantId = 10;
    authState.tenantSlug = 'acme';
    rpcMock.mockResolvedValue({ data: [], error: null });
  });

  it('resolves investor and investorAsProfile from store and navigates back to list', () => {
    const store = useInvestorCapitalStore();
    store.investors = [
      {
        investor_id: 42,
        name: 'Alice Investor',
        phone: '+8801700000042',
        email: 'alice@example.com',
        address: 'Dhaka',
        is_active: true,
        currency_code: '',
        notes: 'VIP',
      } as any,
    ];

    const ctx = useInvestorDetailContext();
    expect(ctx.investorId.value).toBe(42);
    expect(ctx.tenantId.value).toBe(10);
    expect(ctx.investor.value?.name).toBe('Alice Investor');
    expect(ctx.investorAsProfile.value).toMatchObject({
      id: 42,
      tenant_id: 10,
      name: 'Alice Investor',
      currency_code: 'BDT',
    });

    ctx.goBackToList();
    expect(routerPushMock).toHaveBeenCalledWith({
      name: 'app-capital-investors-page',
      params: { tenantSlug: 'acme' },
    });
  });

  it('returns null investor for invalid route id and fetches investors when store is empty', async () => {
    routeState.params = { id: 'not-a-number' };
    const ctx = useInvestorDetailContext();
    expect(ctx.investor.value).toBeNull();
    expect(ctx.investorAsProfile.value).toBeNull();

    await ctx.ensureInvestorLoaded();
    expect(rpcMock).toHaveBeenCalled();
  });
});
