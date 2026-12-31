import { nextTick, ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { ProfileCashbookBundleRow } from 'src/modules/people/types/profileCashbookBundle';
import type { OpenBillAllocRow } from '../composables/useOpenBillAllocations';
import type { WholesaleMethodOption } from '../composables/useWholesalePaymentMethodMeta';
import type { MoneyPayDialogFieldFlags, MoneyPayDialogPrefill, MoneyPayKind } from '../types/moneyPayDialog';

const {
  mockRouteQuery,
  mockMethodOptions,
  mockBdBankOptions,
  mockBundles,
  mockBundlesPending,
  mockLoadError,
  mockPoints,
} = vi.hoisted(() => ({
  mockRouteQuery: { value: {} as Record<string, string | undefined> },
  mockMethodOptions: {
    value: [
      { value: 'cash', label: 'Cash', code: 'CASH', category: 'cash' },
      { value: 'bank_transfer', label: 'Bank Transfer', code: 'BANK_TRANSFER', category: 'bank' },
      { value: 'cheque', label: 'Cheque', code: 'CHEQUE', category: 'bank' },
      { value: 'bkash', label: 'bKash', code: 'BKASH', category: 'bd_mobile_wallet' },
    ] as WholesaleMethodOption[],
  },
  mockBdBankOptions: {
    value: [{ value: 1, label: 'City Bank' }],
  },
  mockBundles: { value: [] as ProfileCashbookBundleRow[] },
  mockBundlesPending: { value: false },
  mockLoadError: { value: null as string | null },
  mockPoints: { value: [{ id: 10, code: 'main', name: 'Main Desk' }] as Array<{ id: number; code: string; name: string }> },
}));

vi.mock('vue-router', () => ({
  useRoute: () => ({
    get query() {
      return mockRouteQuery.value;
    },
  }),
}));

vi.mock('../composables/useWholesalePaymentMethodMeta', () => ({
  useWholesalePaymentMethodMeta: () => ({
    loadingPaymentMeta: ref(false),
    methodOptions: ref(mockMethodOptions.value),
    bdBankOptions: ref(mockBdBankOptions.value),
  }),
}));

vi.mock('src/modules/people/composables/useProfileCashMovementLegData', () => ({
  useProfileCashMovementLegData: () => ({
    bundles: ref(mockBundles.value),
    bundlesPending: ref(mockBundlesPending.value),
    loadError: ref(mockLoadError.value),
    pointById: (id: number | null) => mockPoints.value.find((p) => p.id === id) ?? null,
  }),
}));

import { useMoneyPayDialogForm } from '../composables/useMoneyPayDialogForm';
import { useProfileCashDepositPageForm } from '../composables/useProfileCashDepositPageForm';
import { useProfileCashWithdrawPageForm } from '../composables/useProfileCashWithdrawPageForm';

function makeAllocRow(overrides: Partial<OpenBillAllocRow> & { id: number }): OpenBillAllocRow {
  return {
    id: overrides.id,
    invoice_no: overrides.invoice_no ?? `INV-${overrides.id}`,
    invoice_date: overrides.invoice_date ?? '2026-01-10',
    total_amount: overrides.total_amount ?? 500,
    due_amount: overrides.due_amount ?? 500,
    selected: overrides.selected ?? false,
    allocAmount: overrides.allocAmount ?? 0,
  };
}

function makeBundle(overrides: Partial<ProfileCashbookBundleRow> & { bundleId: number }): ProfileCashbookBundleRow {
  return {
    bundleId: overrides.bundleId,
    cashLocationId: overrides.cashLocationId ?? 10,
    locationCode: overrides.locationCode ?? 'main',
    locationName: overrides.locationName ?? 'Main Desk',
    deskPointId: overrides.deskPointId ?? 10,
    currencyCode: overrides.currencyCode ?? 'BDT',
    amount: overrides.amount ?? 1000,
    booksRate: overrides.booksRate ?? 1,
  };
}

describe('useMoneyPayDialogForm', () => {
  it('validates amount, legs, same-pot transfer guard, allocations, and instrument fields', () => {
    const kind = ref<MoneyPayKind>('payment');
    const dialogOpen = ref(true);
    const fieldFlags = ref<MoneyPayDialogFieldFlags>({});
    const prefill = ref<MoneyPayDialogPrefill | null>(null);
    const initialRows = ref<OpenBillAllocRow[]>([
      makeAllocRow({ id: 101, invoice_no: 'INV-101', due_amount: 300 }),
      makeAllocRow({ id: 102, invoice_no: 'INV-102', due_amount: 200 }),
    ]);
    const methodOptions = ref(mockMethodOptions.value);
    const lockBillId = ref<number | null>(null);

    const form = useMoneyPayDialogForm({
      kind,
      dialogOpen,
      fieldFlags,
      prefill,
      initialAllocationRows: initialRows,
      methodOptions,
      defaultMethodCode: 'cash',
      lockBillId,
    });

    expect(form.showFromLeg.value).toBe(true);
    expect(form.showToLeg.value).toBe(true);
    expect(form.showAllocations.value).toBe(true);
    expect(form.submitDisabledReason.value).toBe('Next: enter an amount greater than zero.');

    form.amount.value = 350;
    expect(form.submitDisabledReason.value).toBe('Next: choose which bundle cash leaves from.');

    form.fromPotId.value = 10;
    expect(form.submitDisabledReason.value).toBe('Next: choose which bundle receives cash.');

    form.toPotId.value = 10;
    expect(form.submitDisabledReason.value).toBe('From and to pot must differ.');

    form.toPotId.value = 20;
    expect(form.submitDisabledReason.value).toBeNull();

    // FIFO fill oldest allocations: 350 -> 300 on INV-101, 50 on INV-102
    form.fillOldestAllocations();
    expect(form.allocationRows.value.map((r) => ({ id: r.id, selected: r.selected, amt: r.allocAmount }))).toEqual([
      { id: 101, selected: true, amt: 300 },
      { id: 102, selected: true, amt: 50 },
    ]);
    expect(form.paymentOverAlloc.value).toBe(false);
    expect(form.unallocatedAmount.value).toBe(0);

    // Over-allocate a single bill
    form.allocationRows.value[1]!.allocAmount = 250;
    expect(form.submitDisabledReason.value).toBe('Allocation exceeds due on INV-102.');

    // Sum of allocations exceeds payment amount
    form.allocationRows.value[1]!.allocAmount = 100; // 300 + 100 = 400 > 350
    expect(form.submitDisabledReason.value).toBe('Sum of bill allocations exceeds payment amount.');

    // Valid partial allocation leaves unallocatedAmount
    form.allocationRows.value[1]!.allocAmount = 20; // 300 + 20 = 320 < 350
    expect(form.paymentOverAlloc.value).toBe(true);
    expect(form.unallocatedAmount.value).toBe(30);
    expect(form.submitDisabledReason.value).toBeNull();

    // Switch to cheque -> requires bank, cheque number, and cheque date
    form.methodCode.value = 'cheque';
    expect(form.submitDisabledReason.value).toBe('Next: choose a bank');
    form.bdBankId.value = 1;
    expect(form.submitDisabledReason.value).toBe('Next: enter cheque number');
    form.chequeNumber.value = 'CHQ-123';
    expect(form.submitDisabledReason.value).toBe('Next: enter cheque date');
    form.instrumentDate.value = '2026-04-05';
    expect(form.submitDisabledReason.value).toBeNull();

    // Empty payment date blocked
    form.paymentDate.value = '   ';
    expect(form.submitDisabledReason.value).toBe('Next: enter payment date.');
    form.paymentDate.value = '2026-04-01';
    expect(form.submitDisabledReason.value).toBeNull();

    const payload = form.buildPayload();
    expect(payload).toMatchObject({
      kind: 'payment',
      amount: 350,
      paymentDate: '2026-04-01',
      fromPotId: 10,
      toPotId: 20,
      methodCode: 'cheque',
      allocations: [
        { bill_id: 101, amount: 300 },
        { bill_id: 102, amount: 20 },
      ],
      instrumentFields: {
        bdBankId: 1,
        chequeNumber: 'CHQ-123',
        instrumentDate: '2026-04-05',
        instrumentReference: '',
      },
    });
  });

  it('enforces locked bill ceiling and falls back to locked bill allocation in buildPayload', () => {
    const form = useMoneyPayDialogForm({
      kind: ref<MoneyPayKind>('payment'),
      dialogOpen: ref(true),
      fieldFlags: ref<MoneyPayDialogFieldFlags>({ showAllocations: false }),
      prefill: ref({ fromPotId: 10, toPotId: 20 }),
      initialAllocationRows: ref([makeAllocRow({ id: 55, due_amount: 250 })]),
      methodOptions: ref(mockMethodOptions.value),
      defaultMethodCode: 'cash',
      lockBillId: ref(55),
    });

    // Payment exceeding locked bill due is rejected
    form.amount.value = 300;
    expect(form.submitDisabledReason.value).toBe('Payment cannot exceed bill due.');

    form.amount.value = 200;
    expect(form.submitDisabledReason.value).toBeNull();
    expect(form.buildPayload().allocations).toEqual([{ bill_id: 55, amount: 200 }]);
  });

  it('syncs prefill fromPotId/toPotId reactively when dialog is open for payment', async () => {
    const prefill = ref<MoneyPayDialogPrefill | null>({ fromPotId: 10, toPotId: 20 });
    const form = useMoneyPayDialogForm({
      kind: ref<MoneyPayKind>('payment'),
      dialogOpen: ref(true),
      fieldFlags: ref<MoneyPayDialogFieldFlags>({}),
      prefill,
      initialAllocationRows: ref([]),
      methodOptions: ref(mockMethodOptions.value),
      defaultMethodCode: 'cash',
      lockBillId: ref(null),
    });

    prefill.value = { fromPotId: 33, toPotId: 44 };
    await nextTick();
    expect(form.fromPotId.value).toBe(33);
    expect(form.toPotId.value).toBe(44);
  });
});

describe('useProfileCashDepositPageForm', () => {
  beforeEach(() => {
    mockRouteQuery.value = {};
    mockBundles.value = [makeBundle({ bundleId: 77, locationName: 'Main Desk', currencyCode: 'USD', amount: 500 })];
    mockBundlesPending.value = false;
    mockLoadError.value = null;
  });

  it('prefills currency and amount from route query and enforces location, books rate, and date validation', async () => {
    mockRouteQuery.value = { prefillCurrency: ' usd ', prefillAmount: '125.5' };
    const pageReady = ref(false);
    const form = useProfileCashDepositPageForm({
      pageReady,
      profileId: ref(5),
      booksTenantId: ref(1),
    });

    pageReady.value = true;
    await nextTick();

    expect(form.lockProfileCurrency.value).toBe(true);
    expect(form.profileLegCurrency.value).toBe('USD');
    expect(form.depositLines.value[0]?.amount).toBe(125.5);

    // Location missing
    expect(form.submitDisabledReason.value).toBe('Choose a deposit location.');
    form.profileLegLocationPointId.value = 10;

    // Non-BDT without bundle pick requires positive books rate
    form.profileLegBooksRate.value = 0;
    expect(form.submitDisabledReason.value).toBe('Next: enter a books rate for a new bundle.');
    form.profileLegBooksRate.value = 122;

    // Date is empty by default (emptyDefaultDate: true)
    expect(form.submitDisabledReason.value).toBe('Next: select a posting date.');
    form.paymentDate.value = '04/01/2026';
    expect(form.submitDisabledReason.value).toBe('Next: enter a valid posting date (YYYY-MM-DD).');

    form.paymentDate.value = '2026-04-01';
    expect(form.submitDisabledReason.value).toBeNull();
    expect(form.locationLabel.value).toBe('Main Desk');

    // Add second line and verify total & payload
    form.addDepositLine('cash');
    form.depositLines.value[1]!.amount = 74.5;
    expect(form.depositLinesTotal.value).toBe(200);

    const payload = form.buildSubmitPayload();
    expect(payload.amount).toBe(200);
    expect(payload.legCurrencyCode).toBe('USD');
    expect(payload.legLocationCode).toBe('main');
    expect(payload.legBooksRate).toBe(122);
    expect(payload.toPotId).toBeNull();
    expect(payload.depositLines).toHaveLength(2);

    // Require bundle pick mode
    form.profileLegDepositRequiresBundlePick.value = true;
    expect(form.submitDisabledReason.value).toBe('Next: choose a bundle.');
    form.profileLegBundleId.value = 77;
    expect(form.submitDisabledReason.value).toBeNull();
    expect(form.bundleLabel.value).toBe('Main Desk · USD');
    expect(form.buildSubmitPayload().toPotId).toBe(77);
  });
});

describe('useProfileCashWithdrawPageForm', () => {
  beforeEach(() => {
    mockRouteQuery.value = {};
    mockBundlesPending.value = false;
    mockLoadError.value = null;
  });

  it('auto-picks available currency, blocks over-balance withdrawals, and builds withdraw payload', async () => {
    mockBundles.value = [
      makeBundle({ bundleId: 50, currencyCode: 'USD', amount: 250, locationName: 'Dhaka Vault' }),
      makeBundle({ bundleId: 51, currencyCode: 'EUR', amount: 0, locationName: 'Empty' }),
    ];

    const form = useProfileCashWithdrawPageForm({
      pageReady: ref(true),
      profileId: ref(9),
      booksTenantId: ref(1),
    });
    await nextTick();

    expect(form.hasWithdrawableBalance.value).toBe(true);
    expect(form.withdrawableBundles.value).toHaveLength(1);
    expect(form.profileLegCurrency.value).toBe('USD');

    expect(form.submitDisabledReason.value).toBe('Choose a withdraw location.');
    form.profileLegLocationPointId.value = 10;
    expect(form.submitDisabledReason.value).toBe('No available balance at this location.');

    form.profileLegBundleId.value = 50;
    expect(form.submitDisabledReason.value).toBe('Enter an amount greater than zero.');

    form.amount.value = 300;
    expect(form.submitDisabledReason.value).toContain('Exceeds available balance');

    form.amount.value = 250;
    expect(form.submitDisabledReason.value).toBeNull();

    const payload = form.buildSubmitPayload();
    expect(payload).toMatchObject({
      kind: 'withdrawal',
      amount: 250,
      sourceCurrencyCode: 'USD',
      legCurrencyCode: 'USD',
      legLocationPointId: 10,
      fromPotId: 50,
    });
  });

  it('blocks withdrawal when no positive bundle balance exists', () => {
    mockBundles.value = [makeBundle({ bundleId: 60, amount: 0 })];
    const form = useProfileCashWithdrawPageForm({
      pageReady: ref(true),
      profileId: ref(9),
      booksTenantId: ref(1),
    });
    expect(form.hasWithdrawableBalance.value).toBe(false);
    expect(form.submitDisabledReason.value).toBe('This account has no available balance to withdraw.');
  });
});
