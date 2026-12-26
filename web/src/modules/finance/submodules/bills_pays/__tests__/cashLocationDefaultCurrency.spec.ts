import { computed, ref } from 'vue';
import { describe, expect, it, vi } from 'vitest';
import { useCashbookLegPots } from '../composables/useCashbookLegPots';
import type { BillPayCashbookLeg } from '../types/billPayCashbookLegs';

vi.mock('@tanstack/vue-query', () => ({
  useQuery: () => ({
    data: ref(null),
    isLoading: ref(false),
    isPending: ref(false),
    isFetching: ref(false),
    error: ref(null),
  }),
}));

vi.mock('../repositories/moneyKernelRepository', () => ({
  moneyKernelRepository: {
    provisionCashbookCurrency: vi.fn(),
    getPotBalances: vi.fn(),
  },
}));

describe('cash location default_currency_code — useCashbookLegPots', () => {
  const buildLeg = (): BillPayCashbookLeg =>
    ({
      profile_id: 10,
      cashbook_account_id: 1,
      default_pot_id: null,
      points: [
        {
          id: 1,
          code: 'main',
          name: 'Main',
          is_active: true,
          default_currency_code: 'BDT',
        },
        {
          id: 2,
          code: 'courier_bdt',
          name: 'Courier BDT',
          is_active: true,
          default_currency_code: 'BDT',
        },
        {
          id: 3,
          code: 'china_bank',
          name: 'China Bank',
          is_active: true,
          default_currency_code: 'CNY',
        },
        {
          id: 4,
          code: 'usd_vault',
          name: 'USD Vault',
          is_active: true,
          default_currency_code: 'USD',
        },
      ],
      pots: [
        {
          id: 101,
          cashbook_point_id: 1,
          currency_code: 'BDT',
          amount: 5000,
          books_rate: 1,
          drawer_group: null,
          point_code: 'main',
          point_name: 'Main',
        },
        {
          id: 102,
          cashbook_point_id: 1,
          currency_code: 'CNY',
          amount: 200,
          books_rate: 17,
          drawer_group: null,
          point_code: 'main',
          point_name: 'Main',
        },
        {
          id: 103,
          cashbook_point_id: 1,
          currency_code: 'EUR',
          amount: 50,
          books_rate: 130,
          drawer_group: null,
          point_code: 'main',
          point_name: 'Main',
        },
        {
          id: 201,
          cashbook_point_id: 2,
          currency_code: 'BDT',
          amount: 1000,
          books_rate: 1,
          drawer_group: null,
          point_code: 'courier_bdt',
          point_name: 'Courier BDT',
        },
        {
          id: 301,
          cashbook_point_id: 3,
          currency_code: 'CNY',
          amount: 800,
          books_rate: 17,
          drawer_group: null,
          point_code: 'china_bank',
          point_name: 'China Bank',
        },
        {
          id: 401,
          cashbook_point_id: 4,
          currency_code: 'USD',
          amount: 300,
          books_rate: 120,
          drawer_group: null,
          point_code: 'usd_vault',
          point_name: 'USD Vault',
        },
      ],
    }) as BillPayCashbookLeg;

  it('prefers the location whose default_currency_code matches the bill currency (CNY -> China Bank over Main)', () => {
    const leg = computed(() => buildLeg());
    const currency = ref('CNY');

    const { selectedPotId } = useCashbookLegPots(
      ref(10),
      ref(1),
      ref(true),
      currency,
      leg,
    );

    expect(selectedPotId.value).toBe(301);
  });

  it('prefers main over courier_bdt when bill currency is BDT', () => {
    const leg = computed(() => buildLeg());
    const currency = ref('BDT');

    const { selectedPotId } = useCashbookLegPots(
      ref(10),
      ref(1),
      ref(true),
      currency,
      leg,
    );

    expect(selectedPotId.value).toBe(101);
  });

  it('falls back to main when no location has default_currency_code matching the bill currency (EUR)', () => {
    const leg = computed(() => buildLeg());
    const currency = ref('EUR');

    const { selectedPotId } = useCashbookLegPots(
      ref(10),
      ref(1),
      ref(true),
      currency,
      leg,
    );

    expect(selectedPotId.value).toBe(103);
  });
});
