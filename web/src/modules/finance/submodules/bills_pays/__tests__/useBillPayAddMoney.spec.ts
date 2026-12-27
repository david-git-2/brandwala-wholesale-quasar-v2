import { computed, ref } from 'vue';
import { describe, expect, it, vi } from 'vitest';

vi.mock('src/modules/people/composables/useProfileCashMovementLegData', () => ({
  useProfileCashMovementLegData: () => ({
    loading: ref(false),
    points: ref([{ id: 58, code: 'uk-exchange', name: 'UK Exchange' }]),
    bundles: ref([]),
    locationOptions: ref([]),
    pointById: (id: number) => (id === 58 ? { id: 58, code: 'uk-exchange', name: 'UK Exchange' } : null),
    refetch: vi.fn(),
  }),
}));

import { useBillPayAddMoney } from '../composables/useBillPayAddMoney';

describe('useBillPayAddMoney', () => {
  it('defaults booksRate to null for foreign-currency bills and requires a valid rate', () => {
    const addMoney = useBillPayAddMoney({
      booksTenantId: computed(() => 15),
      payerProfileId: computed(() => 73),
      billDue: computed(() => 35.99),
      billCurrency: computed(() => 'GBP'),
      methodOptions: computed(() => [{ value: 'cash', label: 'Cash', code: 'cash' }] as never),
    });

    expect(addMoney.booksRate.value).toBeNull();

    addMoney.open(35.99);
    addMoney.locationPointId.value = 58;
    expect(addMoney.booksRate.value).toBeNull();
    expect(addMoney.submitDisabledReason.value).toBe('Enter a valid books rate.');

    addMoney.booksRate.value = 166;
    expect(addMoney.submitDisabledReason.value).toBeNull();

    const input = addMoney.buildDepositInput({
      paidOn: '2026-12-27',
      reference: null,
      note: null,
    });
    expect(input.booksRate).toBe(166);
    expect(input.locationCode).toBe('uk-exchange');
    expect(input.depositAmount).toBe(35.99);
  });

  it('defaults booksRate to 1 for BDT bills', () => {
    const addMoney = useBillPayAddMoney({
      booksTenantId: computed(() => 15),
      payerProfileId: computed(() => 73),
      billDue: computed(() => 500),
      billCurrency: computed(() => 'BDT'),
      methodOptions: computed(() => [{ value: 'cash', label: 'Cash', code: 'cash' }] as never),
    });

    expect(addMoney.booksRate.value).toBe(1);
    addMoney.open(500);
    addMoney.locationPointId.value = 58;
    expect(addMoney.submitDisabledReason.value).toBeNull();
  });
});
