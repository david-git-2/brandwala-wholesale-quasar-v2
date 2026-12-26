import { computed, nextTick, ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { CashbookLegPotChipOption } from '../composables/useCashbookLegPots';
import { useBillPayBundleLines } from '../composables/useBillPayBundleLines';
import { useApPayoutFxFields } from '../composables/useApPayoutFxFields';
import { computePayoutBooksAmount, computePayoutBooksTotal } from '../utils/apPayoutFx';
import { buildPreApplySettlementLines, fifoFillByOldest } from '../utils/fifoBillAlloc';

const mockExchangeRateData = vi.hoisted(() => ({ value: null as number | null }));

vi.mock('../composables/useBooksExchangeRateQuery', () => ({
  useBooksExchangeRateQuery: () => ({
    data: mockExchangeRateData,
    isLoading: ref(false),
  }),
}));

function makePotOption(
  value: number,
  amount: number,
  currencyCode = 'BDT',
): CashbookLegPotChipOption {
  return {
    value,
    label: `Bundle #${value} (${currencyCode})`,
    amount,
    currencyCode,
  } as CashbookLegPotChipOption;
}

describe('useBillPayBundleLines — multi-bundle splitting & partial payments', () => {
  it('supports splitting payment across multiple bundles up to bill due', () => {
    const enabled = ref(true);
    const bundleOptions = computed(() => [
      makePotOption(10, 400, 'BDT'),
      makePotOption(20, 300, 'BDT'),
    ]);
    const billDue = computed(() => 600);
    const billCurrency = computed(() => 'BDT');

    const {
      lines,
      addLine,
      updateLine,
      totalAmount,
      buildBundleDebits,
      submitDisabledReason,
    } = useBillPayBundleLines({
      enabled,
      bundleOptions,
      billDue,
      billCurrency,
      seedBundleId: computed(() => 10),
      seedAmount: computed(() => 400),
    });

    expect(lines.value).toHaveLength(1);
    expect(totalAmount.value).toBe(400);
    expect(submitDisabledReason.value).toBeNull(); // Partial payment (400 < 600) is valid

    addLine();
    expect(lines.value).toHaveLength(2);
    expect(lines.value[1]?.bundleId).toBe(20);
    updateLine(lines.value[1]!.id, { amount: 200 });

    expect(totalAmount.value).toBe(600);
    expect(submitDisabledReason.value).toBeNull();
    expect(buildBundleDebits()).toEqual([
      { cash_bundle_id: 10, amount: 400 },
      { cash_bundle_id: 20, amount: 200 },
    ]);
  });

  // BUG-HUNT: totalAmount sums line.amount without rounding, producing 0.1 + 0.2 = 0.30000000000000004
  it('rounds totalAmount cleanly across split bundle lines', () => {
    const enabled = ref(true);
    const bundleOptions = computed(() => [
      makePotOption(10, 100, 'BDT'),
      makePotOption(20, 100, 'BDT'),
    ]);

    const { lines, addLine, updateLine, totalAmount } = useBillPayBundleLines({
      enabled,
      bundleOptions,
      billDue: computed(() => 1),
      billCurrency: computed(() => 'BDT'),
      seedBundleId: computed(() => 10),
      seedAmount: computed(() => 0.1),
    });

    addLine();
    updateLine(lines.value[1]!.id, { amount: 0.2 });

    expect(totalAmount.value).toBe(0.3);
  });

  it('blocks over-payment above bill due, over-balance, duplicate bundles, and currency mismatch', () => {
    const enabled = ref(true);
    const bundleOptions = computed(() => [
      makePotOption(10, 500, 'BDT'),
      makePotOption(20, 100, 'BDT'),
      makePotOption(30, 500, 'USD'),
    ]);

    const { lines, addLine, updateLine, submitDisabledReason } = useBillPayBundleLines({
      enabled,
      bundleOptions,
      billDue: computed(() => 300),
      billCurrency: computed(() => 'BDT'),
      seedBundleId: computed(() => 10),
      seedAmount: computed(() => 350),
    });

    // Exceeds bill due (350 > 300)
    expect(submitDisabledReason.value).toBe('Total cannot exceed bill due.');

    // Exceeds bundle balance (150 > 100 on bundle 20)
    updateLine(lines.value[0]!.id, { bundleId: 20, amount: 150 });
    expect(submitDisabledReason.value).toContain('exceeds bundle balance');

    // Currency mismatch (bundle 30 is USD, bill is BDT)
    updateLine(lines.value[0]!.id, { bundleId: 30, amount: 100 });
    expect(submitDisabledReason.value).toBe('All bundles must match the bill currency.');

    // Duplicate bundle across two lines
    updateLine(lines.value[0]!.id, { bundleId: 10, amount: 100 });
    addLine();
    updateLine(lines.value[1]!.id, { bundleId: 10, amount: 100 });
    expect(submitDisabledReason.value).toBe('Each bundle can appear once.');
  });
});

describe('apPayoutFx & useApPayoutFxFields — money_kernel_v2 FX preview', () => {
  beforeEach(() => {
    mockExchangeRateData.value = null;
  });

  // BUG-HUNT: computePayoutBooksAmount does not check Number.isFinite(foreignAmount), so NaN returns NaN instead of null
  it('returns null instead of NaN when foreignAmount or rate is NaN', () => {
    expect(computePayoutBooksAmount('USD', Number.NaN, 120, 'BDT')).toBeNull();
    expect(computePayoutBooksAmount('USD', 100, Number.NaN, 'BDT')).toBeNull();
  });

  it('computes 2-currency and 3-currency FX preview and payloads in useApPayoutFxFields', async () => {
    const sourceCurrency = ref('USD');
    const booksAmount = ref<number | null>(null);
    const booksCurrency = ref('BDT');

    const fx = useApPayoutFxFields(sourceCurrency, booksAmount, booksCurrency, {
      booksTenantId: ref(1),
      active: ref(true),
    });

    // 3-currency: GBP payment, USD pot (source), BDT books
    fx.paymentCurrency.value = 'GBP';
    fx.paymentAmount.value = 200;
    fx.paymentToSourceRate.value = 1.25; // 1.25 USD per 1 GBP
    fx.paymentToBooksRate.value = 150; // 150 BDT per 1 GBP
    await nextTick();

    expect(fx.needsPaymentToSourceRate.value).toBe(true);
    expect(fx.needsSeparateBooksRate.value).toBe(true);
    expect(fx.computedBooksAmount.value).toBe(30000);
    expect(booksAmount.value).toBe(30000);
    expect(fx.validateFxFields()).toBeNull();

    expect(fx.settlementFxPayload()).toEqual({
      settlement_currency_code: 'GBP',
      foreign_amount: 200,
      exchange_rate: 150,
    });
    expect(fx.sourceFxPayload(77)).toEqual({
      source_currency_code: 'USD',
      transaction_rate: 1.25,
      cashbook_point_pot_id: 77,
    });
  });

  it('rejects mismatched manual booksAmount in validateFxFields', async () => {
    const sourceCurrency = ref('BDT');
    const booksAmount = ref<number | null>(null);
    const booksCurrency = ref('BDT');

    const fx = useApPayoutFxFields(sourceCurrency, booksAmount, booksCurrency);
    fx.paymentCurrency.value = 'USD';
    fx.paymentAmount.value = 100;
    fx.paymentToSourceRate.value = 120;
    await nextTick();

    expect(booksAmount.value).toBe(12000);
    booksAmount.value = 11999; // manual mismatch > 1 cent
    expect(fx.validateFxFields()).toContain('must match');
  });

  it('matches computePayoutBooksTotal for 1-, 2-, and 3-currency cases', () => {
    expect(
      computePayoutBooksTotal({
        paymentCurrency: 'BDT',
        sourceCurrency: 'BDT',
        booksCurrency: 'BDT',
        paymentAmount: 500,
        paymentToSourceRate: 1,
        paymentToBooksRate: null,
      }),
    ).toBeNull();

    expect(
      computePayoutBooksTotal({
        paymentCurrency: 'USD',
        sourceCurrency: 'BDT',
        booksCurrency: 'BDT',
        paymentAmount: 50,
        paymentToSourceRate: 121.5,
        paymentToBooksRate: null,
      }),
    ).toBe(6075);
  });
});

describe('fifoBillAlloc — multi-bill splitting & partial pre-apply', () => {
  it('allocates oldest bills first by invoice_date then id', () => {
    const bills = [
      { id: 3, due_amount: 200, invoice_date: '2026-12-05' },
      { id: 1, due_amount: 100, invoice_date: '2026-12-01' },
      { id: 2, due_amount: 150, invoice_date: '2026-12-01' },
    ];
    const filled = fifoFillByOldest(bills, 280);
    expect(filled.get(1)).toBe(100);
    expect(filled.get(2)).toBe(150);
    expect(filled.get(3)).toBe(30);
  });

  // BUG-HUNT: fifoFillByOldest subtracts `remaining -= take` without cent rounding, leaving float dust for next bill
  it('does not leak floating-point dust into a subsequent bill', () => {
    const bills = [
      { id: 1, due_amount: 0.1, invoice_date: '2026-12-01' },
      { id: 2, due_amount: 0.2, invoice_date: '2026-12-02' },
      { id: 3, due_amount: 100, invoice_date: '2026-12-03' },
    ];
    const filled = fifoFillByOldest(bills, 0.3);
    expect(filled.get(1)).toBe(0.1);
    expect(filled.get(2)).toBe(0.2);
    expect(filled.get(3)).toBeUndefined();
  });

  it('reduces working due across multiple pre-apply pools (credit note + pay leftover)', () => {
    const bills = [
      { id: 10, due_amount: 100, invoice_date: '2026-12-01' },
      { id: 11, due_amount: 150, invoice_date: '2026-12-02' },
    ];
    const lines = buildPreApplySettlementLines(bills, [
      { kind: 'credit_note', allocator_id: 501, pool: 60 },
      { kind: 'pay', allocator_id: 601, pool: 100 },
    ]);
    expect(lines).toEqual([
      { bill_id: 10, amount: 60, allocator_kind: 'credit_note', allocator_id: 501 },
      { bill_id: 10, amount: 40, allocator_kind: 'pay', allocator_id: 601 },
      { bill_id: 11, amount: 60, allocator_kind: 'pay', allocator_id: 601 },
    ]);
  });
});

const {
  collectAndPayBillsMock,
  payBillsMock,
  depositMock,
  provisionMock,
} = vi.hoisted(() => ({
  collectAndPayBillsMock: vi.fn(),
  payBillsMock: vi.fn(),
  depositMock: vi.fn(),
  provisionMock: vi.fn(),
}));

vi.mock('@tanstack/vue-query', () => ({
  useQueryClient: () => ({ invalidateQueries: vi.fn() }),
  useMutation: (opts: { mutationFn: (p: unknown) => Promise<unknown> }) => ({
    mutateAsync: (p: unknown) => opts.mutationFn(p),
  }),
}));

vi.mock('../repositories/paysRepository', () => ({
  createPayIdempotencyKey: () => 'idem-test-1',
}));

vi.mock('../repositories/moneyKernelRepository', () => ({
  moneyKernelRepository: {
    collectAndPayBills: collectAndPayBillsMock,
    payBills: payBillsMock,
    deposit: depositMock,
    provisionCashbookCurrency: provisionMock,
    transferSameProfile: vi.fn(),
  },
}));

vi.mock('src/modules/procurement_stock/composables/useShipmentApFinance', () => ({
  useShipmentApFinanceInvalidation: () => ({ invalidateAfterApPay: vi.fn() }),
}));

vi.mock('src/utils/appFeedback', () => ({
  showErrorNotification: vi.fn(),
  showSuccessNotification: vi.fn(),
}));

describe('useRecordBillPaymentMutation — AR collect is one RPC', () => {
  beforeEach(() => {
    collectAndPayBillsMock.mockReset().mockResolvedValue({ pays_id: 9 });
    payBillsMock.mockReset().mockResolvedValue({ pays_id: 9 });
    depositMock.mockReset();
    provisionMock.mockReset();
  });

  it('collects and pays a customer bill in one call (no deposit-then-pay)', async () => {
    const { useRecordBillPaymentMutation } = await import(
      '../composables/useRecordBillPaymentMutation'
    );
    const { mutateAsync } = useRecordBillPaymentMutation(() => 40);
    await mutateAsync({
      tenantId: 1,
      billId: 40,
      isAp: false,
      payerProfileId: 7,
      paidOn: '2026-12-13',
      paymentAmount: 50,
      billDueAmount: 80,
      settlementCurrencyCode: 'BDT',
      fromPotId: 11,
      methodCode: 'cash',
      reference: null,
      note: null,
    });

    expect(collectAndPayBillsMock).toHaveBeenCalledTimes(1);
    expect(depositMock).not.toHaveBeenCalled();
    expect(payBillsMock).not.toHaveBeenCalled();
    expect(provisionMock).not.toHaveBeenCalled();
    expect(collectAndPayBillsMock.mock.calls[0]?.[0]).toMatchObject({
      tenantId: 1,
      payerProfileId: 7,
      fromPotId: 11,
      amount: 50,
      currencyCode: 'BDT',
      allocations: [{ bill_id: 40, amount: 50 }],
    });
  });

  // BUG-HUNT: skipCustomerAutoDeposit used to still deposit if collect RPC is skipped incorrectly
  it('pays without collect when the customer already has cash in the selected bundle', async () => {
    const { useRecordBillPaymentMutation } = await import(
      '../composables/useRecordBillPaymentMutation'
    );
    const { mutateAsync } = useRecordBillPaymentMutation(() => 40);
    await mutateAsync({
      tenantId: 1,
      billId: 40,
      isAp: false,
      skipCustomerAutoDeposit: true,
      payerProfileId: 7,
      paidOn: '2026-12-13',
      paymentAmount: 50,
      billDueAmount: 50,
      settlementCurrencyCode: 'BDT',
      fromPotId: 11,
      fromPotAvailableBalance: 50,
      methodCode: 'cash',
      reference: null,
      note: null,
    });

    expect(collectAndPayBillsMock).not.toHaveBeenCalled();
    expect(depositMock).not.toHaveBeenCalled();
    expect(payBillsMock).toHaveBeenCalledTimes(1);
  });

  it('deposits and pays an AP bill in one call when addMoneyDeposit is provided (top-up)', async () => {
    const { useRecordBillPaymentMutation } = await import(
      '../composables/useRecordBillPaymentMutation'
    );
    const { mutateAsync } = useRecordBillPaymentMutation(() => 55);
    await mutateAsync({
      tenantId: 1,
      billId: 55,
      isAp: true,
      payerProfileId: 3,
      paidOn: '2026-12-26',
      paymentAmount: 1000,
      billDueAmount: 1000,
      settlementCurrencyCode: 'BDT',
      fromPotId: 21,
      methodCode: 'bank_transfer',
      reference: 'TRX-1',
      note: 'Top up and pay',
      addMoneyDeposit: {
        depositAmount: 600,
        fromPotId: 21,
        locationCode: null,
        booksRate: null,
        paidOn: '2026-12-26',
        methodCode: 'bank_transfer',
        reference: 'TRX-1',
        note: 'Top up and pay',
      },
    });

    expect(collectAndPayBillsMock).toHaveBeenCalledTimes(1);
    expect(payBillsMock).not.toHaveBeenCalled();
    expect(depositMock).not.toHaveBeenCalled();
    expect(collectAndPayBillsMock.mock.calls[0]?.[0]).toMatchObject({
      tenantId: 1,
      payerProfileId: 3,
      fromPotId: 21,
      depositAmount: 600,
      amount: 1000,
      currencyCode: 'BDT',
      allocations: [{ bill_id: 55, amount: 1000 }],
    });
  });

  it('deposits into a new location bundle and pays AR dual-cashbook bill in one call', async () => {
    const { useRecordBillPaymentMutation } = await import(
      '../composables/useRecordBillPaymentMutation'
    );
    const { mutateAsync } = useRecordBillPaymentMutation(() => 56);
    await mutateAsync({
      tenantId: 1,
      billId: 56,
      isAp: false,
      skipCustomerAutoDeposit: false,
      payerProfileId: 7,
      paidOn: '2026-12-26',
      paymentAmount: 500,
      billDueAmount: 500,
      settlementCurrencyCode: 'BDT',
      fromPotId: 0,
      toPotId: 99,
      methodCode: 'cash',
      reference: null,
      note: null,
      addMoneyDeposit: {
        depositAmount: 500,
        fromPotId: null,
        locationCode: 'main',
        booksRate: 1,
        paidOn: '2026-12-26',
        methodCode: 'cash',
        reference: null,
        note: null,
      },
    });

    expect(collectAndPayBillsMock).toHaveBeenCalledTimes(1);
    expect(payBillsMock).not.toHaveBeenCalled();
    expect(collectAndPayBillsMock.mock.calls[0]?.[0]).toMatchObject({
      tenantId: 1,
      payerProfileId: 7,
      fromPotId: undefined,
      locationCode: 'main',
      booksRate: 1,
      depositAmount: 500,
      amount: 500,
      toPotId: 99,
      allocations: [{ bill_id: 56, amount: 500 }],
    });
  });
});
