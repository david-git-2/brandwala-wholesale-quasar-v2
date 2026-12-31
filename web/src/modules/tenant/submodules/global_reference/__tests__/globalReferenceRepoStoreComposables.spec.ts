import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ref } from 'vue';

const { fromMock, rpcMock, useQueryMock } = vi.hoisted(() => ({
  fromMock: vi.fn(),
  rpcMock: vi.fn(),
  useQueryMock: vi.fn((options: any) => ({
    options,
    data: ref(undefined),
    isLoading: ref(false),
  })),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    from: fromMock,
    rpc: rpcMock,
  },
}));

vi.mock('@tanstack/vue-query', () => ({
  useQuery: useQueryMock,
}));

import { globalReferenceRepository } from '../repositories/globalReferenceRepository';
import { useGlobalReferenceStore } from '../stores/globalReferenceStore';
import { useGlobalCurrencies } from '../composables/useGlobalCurrencies';
import {
  useBdBanksQuery,
  useCurrencyByCodeQuery,
  useCurrencyByIdQuery,
  useGlobalCurrenciesQuery,
  useGlobalMarketsQuery,
  useGlobalPaymentMethodsQuery,
  useGlobalUnitsOfMeasureQuery,
  useMarketByCodeQuery,
  useMarketByIdQuery,
  usePaymentMethodByIdQuery,
  useUnitOfMeasureByIdQuery,
} from '../composables/useGlobalReferenceQuery';

function createChain(result: { data?: unknown; error?: unknown }) {
  const chain: Record<string, any> = {};
  const resolve = () => Promise.resolve(result);
  for (const method of ['select', 'eq', 'order', 'maybeSingle']) {
    chain[method] = vi.fn(() => chain);
  }
  chain.then = (onFulfilled: any, onRejected: any) => resolve().then(onFulfilled, onRejected);
  return chain;
}

describe('useGlobalReferenceStore & globalReferenceRepository', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('loads currencies once, deduplicates concurrent calls, and supports lookup getters', async () => {
    const store = useGlobalReferenceStore();
    fromMock.mockReturnValue(
      createChain({
        data: [
          { id: 1, code: 'BDT', name: 'Bangladeshi Taka', symbol: '৳' },
          { id: 2, code: 'USD', name: 'US Dollar', symbol: '$' },
        ],
        error: null,
      }),
    );

    const [a, b] = await Promise.all([
      store.ensureCurrenciesLoaded(),
      store.ensureCurrenciesLoaded(),
    ]);
    expect(a).toHaveLength(2);
    expect(b).toHaveLength(2);
    expect(fromMock).toHaveBeenCalledTimes(1);

    // Subsequent ensureCurrenciesLoaded uses Pinia cache
    await store.ensureCurrenciesLoaded();
    expect(fromMock).toHaveBeenCalledTimes(1);

    expect(store.currencyById(1)?.code).toBe('BDT');
    expect(store.currencyById(999)).toBeNull();
    expect(store.currencyByCode('  usd  ')?.id).toBe(2);
  });

  it('records currenciesError on load failure', async () => {
    const store = useGlobalReferenceStore();
    fromMock.mockReturnValue(createChain({ data: null, error: new Error('currency load failed') }));

    await expect(store.loadCurrencies()).rejects.toThrow('currency load failed');
    expect(store.currenciesError).toBe('currency load failed');
    expect(store.loadingCurrencies).toBe(false);
  });

  it('repository fetches markets, payment methods, units, and BD banks', async () => {
    fromMock.mockReturnValueOnce(
      createChain({ data: [{ id: 1, code: 'BD', name: 'Bangladesh' }], error: null }),
    );
    expect(await globalReferenceRepository.listMarkets()).toHaveLength(1);

    // Blank market code returns null without hitting DB
    expect(await globalReferenceRepository.getMarketByCode('   ')).toBeNull();

    fromMock.mockReturnValueOnce(
      createChain({ data: { id: 1, code: 'GB', name: 'United Kingdom' }, error: null }),
    );
    const uk = await globalReferenceRepository.getMarketByCode(' gb ');
    expect(uk?.code).toBe('GB');

    rpcMock.mockResolvedValueOnce({
      data: [{ code: 'cash', name: 'Cash', category: 'cash', scope: 'all', sort_order: 1 }],
      error: null,
    });
    const methods = await globalReferenceRepository.listPaymentMethods();
    expect(methods[0]).toMatchObject({ code: 'cash', is_active: true, is_system: true });

    rpcMock.mockResolvedValueOnce({
      data: [{ id: '5', code: 'DBBL', name: 'Dutch-Bangla Bank', swift_code: 'DBBLBDDH', sort_order: '2' }],
      error: null,
    });
    const banks = await globalReferenceRepository.listBdBanks();
    expect(banks[0]).toEqual({
      id: 5,
      code: 'DBBL',
      name: 'Dutch-Bangla Bank',
      swift_code: 'DBBLBDDH',
      sort_order: 2,
    });

    fromMock.mockReturnValueOnce(
      createChain({ data: [{ id: 1, code: 'pcs', name: 'Pieces' }], error: null }),
    );
    expect(await globalReferenceRepository.listUnitsOfMeasure()).toHaveLength(1);
  });
});

describe('useGlobalCurrencies & useGlobalReferenceQuery', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('useGlobalCurrencies formats options from Pinia store', () => {
    const store = useGlobalReferenceStore();
    store.currencies = [
      { id: 1, code: 'BDT', name: 'Taka' } as any,
      { id: 2, code: 'GBP', name: 'British Pound' } as any,
    ];

    const composable = useGlobalCurrencies();
    expect(composable.currencyOptions.value).toEqual([
      { label: 'Taka (BDT)', value: 1 },
      { label: 'British Pound (GBP)', value: 2 },
    ]);
    expect(composable.currencyByCode('gbp')?.id).toBe(2);
  });

  it('useGlobalCurrenciesQuery disables network fetch when Pinia already has currencies', () => {
    const store = useGlobalReferenceStore();
    store.currencies = [{ id: 1, code: 'BDT', name: 'Taka' } as any];

    const result = useGlobalCurrenciesQuery();
    expect(result.data.value).toHaveLength(1);
    const passedOptions = useQueryMock.mock.calls[0]?.[0];
    expect(passedOptions.enabled.value).toBe(false);
  });

  it('query hooks configure enabled guards for id and code lookups', () => {
    const nullId = ref<number | null>(null);
    const validId = ref<number | null>(7);
    const blankCode = ref<string | null>('   ');
    const validCode = ref<string | null>('BD');

    useGlobalMarketsQuery();
    useMarketByIdQuery(nullId);
    useMarketByIdQuery(validId);
    useMarketByCodeQuery(blankCode);
    useMarketByCodeQuery(validCode);
    useCurrencyByIdQuery(validId);
    useCurrencyByCodeQuery(validCode);
    useGlobalPaymentMethodsQuery();
    usePaymentMethodByIdQuery(validId);
    useGlobalUnitsOfMeasureQuery();
    useUnitOfMeasureByIdQuery(validId);
    useBdBanksQuery();

    const calls = useQueryMock.mock.calls.map((c) => c[0]);
    // Market by nullId is disabled, validId is enabled
    expect(calls[1].enabled.value).toBe(false);
    expect(calls[2].enabled.value).toBe(true);
    // Market by blankCode is disabled, validCode is enabled
    expect(calls[3].enabled.value).toBe(false);
    expect(calls[4].enabled.value).toBe(true);
  });
});
