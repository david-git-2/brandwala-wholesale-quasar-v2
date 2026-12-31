import { describe, expect, it } from 'vitest';
import type { ProfileCashbookBundleRow } from 'src/modules/people/types/profileCashbookBundle';
import type { PpCustomerReportBill } from '../../repositories/ppBillsRepository';
import { buildCustomerBalancePayPlans } from '../arBalancePayPlan';

function makeBill(overrides: Partial<PpCustomerReportBill> & { bill_id: number }): PpCustomerReportBill {
  return {
    bill_id: overrides.bill_id,
    invoice_no: overrides.invoice_no ?? `INV-${overrides.bill_id}`,
    invoice_date: overrides.invoice_date !== undefined ? overrides.invoice_date : '2026-01-10',
    status: overrides.status ?? 'issued',
    currency_code: overrides.currency_code ?? 'BDT',
    total_amount: overrides.total_amount ?? 100,
    paid_amount: overrides.paid_amount ?? 0,
    due_amount: overrides.due_amount ?? 100,
    ...overrides,
  } as PpCustomerReportBill;
}

function makeBundle(
  overrides: Partial<ProfileCashbookBundleRow> & { bundleId: number },
): ProfileCashbookBundleRow {
  return {
    bundleId: overrides.bundleId,
    cashLocationId: overrides.cashLocationId ?? 1,
    locationCode: overrides.locationCode ?? 'main',
    locationName: overrides.locationName ?? 'Main',
    deskPointId: overrides.deskPointId ?? 1,
    currencyCode: overrides.currencyCode ?? 'BDT',
    amount: overrides.amount ?? 100,
    booksRate: overrides.booksRate ?? 1,
    ...overrides,
  };
}

describe('buildCustomerBalancePayPlans', () => {
  it('allocates oldest bills first, breaks date ties by bill_id, and places null dates last', () => {
    const bills = [
      makeBill({ bill_id: 30, invoice_date: null, due_amount: 100 }),
      makeBill({ bill_id: 20, invoice_date: '2026-01-05', due_amount: 100 }),
      makeBill({ bill_id: 10, invoice_date: '2026-01-05', due_amount: 100 }),
      makeBill({ bill_id: 5, invoice_date: '2026-01-01', due_amount: 100 }),
    ];
    const bundles = [makeBundle({ bundleId: 1, amount: 250 })];

    const plans = buildCustomerBalancePayPlans(bills, bundles);
    expect(plans).toHaveLength(1);
    const plan = plans[0]!;

    expect(plan.currencyCode).toBe('BDT');
    expect(plan.availableBalance).toBe(250);
    expect(plan.totalDue).toBe(400);
    expect(plan.applyAmount).toBe(250);
    expect(plan.remainingBalance).toBe(0);
    expect(plan.remainingDue).toBe(150);
    expect(plan.fullyPaidCount).toBe(2);
    expect(plan.partiallyPaidCount).toBe(1);
    expect(plan.fromPotId).toBe(1);
    expect(plan.bundleDebits).toBeNull();

    expect(plan.allocations.map((a) => ({ id: a.bill_id, amount: a.amount, full: a.willFullyPay }))).toEqual([
      { id: 5, amount: 100, full: true },
      { id: 10, amount: 100, full: true },
      { id: 20, amount: 50, full: false },
    ]);
  });

  it('ignores draft, voided, and zero/negative due bills and zero/negative bundles', () => {
    const bills = [
      makeBill({ bill_id: 1, status: 'draft', due_amount: 500 }),
      makeBill({ bill_id: 2, status: 'voided', due_amount: 500 }),
      makeBill({ bill_id: 3, status: 'issued', due_amount: 0 }),
      makeBill({ bill_id: 4, status: 'issued', due_amount: -50 }),
      makeBill({ bill_id: 5, status: 'partial', due_amount: 120 }),
    ];
    const bundles = [
      makeBundle({ bundleId: 1, amount: 0 }),
      makeBundle({ bundleId: 2, amount: -25 }),
      makeBundle({ bundleId: 3, amount: 200 }),
    ];

    const plans = buildCustomerBalancePayPlans(bills, bundles);
    expect(plans).toHaveLength(1);
    expect(plans[0]!.applyAmount).toBe(120);
    expect(plans[0]!.remainingBalance).toBe(80);
    expect(plans[0]!.remainingDue).toBe(0);
    expect(plans[0]!.fromPotId).toBe(3);
    expect(plans[0]!.allocations).toHaveLength(1);
    expect(plans[0]!.allocations[0]!.bill_id).toBe(5);
  });

  it('splits debits across multiple bundles in ascending bundleId order', () => {
    const bills = [makeBill({ bill_id: 1, due_amount: 350 })];
    const bundles = [
      makeBundle({ bundleId: 9, amount: 200 }),
      makeBundle({ bundleId: 3, amount: 100 }),
      makeBundle({ bundleId: 6, amount: 150 }),
    ];

    const [plan] = buildCustomerBalancePayPlans(bills, bundles);
    expect(plan).toBeDefined();
    expect(plan!.fromPotId).toBe(3);
    expect(plan!.bundleDebits).toEqual([
      { cash_bundle_id: 3, amount: 100 },
      { cash_bundle_id: 6, amount: 150 },
      { cash_bundle_id: 9, amount: 100 },
    ]);
    expect(plan!.remainingBalance).toBe(100);
    expect(plan!.remainingDue).toBe(0);
  });

  it('separates plans by normalized currency and sorts by applyAmount desc then currencyCode asc', () => {
    const bills = [
      makeBill({ bill_id: 1, currency_code: ' usd ', due_amount: 100 }),
      makeBill({ bill_id: 2, currency_code: 'eur', due_amount: 100 }),
      makeBill({ bill_id: 3, currency_code: '', due_amount: 500 }),
      makeBill({ bill_id: 4, currency_code: 'GBP', due_amount: 200 }), // no GBP bundle
    ];
    const bundles = [
      makeBundle({ bundleId: 1, currencyCode: 'USD', amount: 100 }),
      makeBundle({ bundleId: 2, currencyCode: ' EUR ', amount: 100 }),
      makeBundle({ bundleId: 3, currencyCode: '', amount: 250 }),
    ];

    const plans = buildCustomerBalancePayPlans(bills, bundles);
    expect(plans.map((p) => ({ ccy: p.currencyCode, apply: p.applyAmount }))).toEqual([
      { ccy: 'BDT', apply: 250 },
      { ccy: 'EUR', apply: 100 },
      { ccy: 'USD', apply: 100 },
    ]);
  });

  it('handles cent-level floating point arithmetic cleanly without drift', () => {
    const bills = [
      makeBill({ bill_id: 1, invoice_date: '2026-01-01', due_amount: 0.1 }),
      makeBill({ bill_id: 2, invoice_date: '2026-01-02', due_amount: 0.2 }),
    ];
    const bundles = [makeBundle({ bundleId: 1, amount: 0.3 })];

    const [plan] = buildCustomerBalancePayPlans(bills, bundles);
    expect(plan!.totalDue).toBe(0.3);
    expect(plan!.applyAmount).toBe(0.3);
    expect(plan!.remainingBalance).toBe(0);
    expect(plan!.remainingDue).toBe(0);
    expect(plan!.fullyPaidCount).toBe(2);
    expect(plan!.partiallyPaidCount).toBe(0);
  });

  it('returns empty array when no matching currency balances or open bills exist', () => {
    expect(buildCustomerBalancePayPlans([], [])).toEqual([]);
    expect(
      buildCustomerBalancePayPlans(
        [makeBill({ bill_id: 1, currency_code: 'USD', due_amount: 50 })],
        [makeBundle({ bundleId: 1, currencyCode: 'BDT', amount: 500 })],
      ),
    ).toEqual([]);
  });
});
