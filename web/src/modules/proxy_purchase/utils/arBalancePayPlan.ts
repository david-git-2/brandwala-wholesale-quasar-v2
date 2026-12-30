import type { ProfileCashbookBundleRow } from 'src/modules/people/types/profileCashbookBundle';
import type { PpCustomerReportBill } from '../repositories/ppBillsRepository';

export type ArBalanceBillAllocation = {
  bill_id: number;
  invoice_no: string | null;
  invoice_date: string | null;
  due_amount: number;
  amount: number;
  willFullyPay: boolean;
};

export type ArBalanceBundleDebit = {
  cash_bundle_id: number;
  amount: number;
};

export type CurrencyBalancePayPlan = {
  currencyCode: string;
  availableBalance: number;
  totalDue: number;
  applyAmount: number;
  remainingBalance: number;
  remainingDue: number;
  fromPotId: number;
  bundleDebits: ArBalanceBundleDebit[] | null;
  allocations: ArBalanceBillAllocation[];
  fullyPaidCount: number;
  partiallyPaidCount: number;
};

const toCents = (value: number): number => Math.max(0, Math.round((Number(value) || 0) * 100));
const fromCents = (cents: number): number => Math.round(cents) / 100;

function compareBillsOldestFirst(a: PpCustomerReportBill, b: PpCustomerReportBill): number {
  const dateA = a.invoice_date ?? '';
  const dateB = b.invoice_date ?? '';
  if (dateA && dateB && dateA !== dateB) return dateA.localeCompare(dateB);
  if (dateA && !dateB) return -1;
  if (!dateA && dateB) return 1;
  return a.bill_id - b.bill_id;
}

export function buildCustomerBalancePayPlans(
  bills: ReadonlyArray<PpCustomerReportBill>,
  bundles: ReadonlyArray<ProfileCashbookBundleRow>,
): CurrencyBalancePayPlan[] {
  const billsByCurrency = new Map<string, PpCustomerReportBill[]>();
  for (const bill of bills) {
    if (bill.status === 'draft' || bill.status === 'voided') continue;
    if (toCents(bill.due_amount) <= 0) continue;
    const ccy = bill.currency_code?.trim().toUpperCase() || 'BDT';
    const list = billsByCurrency.get(ccy) ?? [];
    list.push(bill);
    billsByCurrency.set(ccy, list);
  }

  const bundlesByCurrency = new Map<string, ProfileCashbookBundleRow[]>();
  for (const bundle of bundles) {
    if (toCents(bundle.amount) <= 0) continue;
    const ccy = bundle.currencyCode?.trim().toUpperCase() || 'BDT';
    const list = bundlesByCurrency.get(ccy) ?? [];
    list.push(bundle);
    bundlesByCurrency.set(ccy, list);
  }

  const plans: CurrencyBalancePayPlan[] = [];

  for (const [currencyCode, openBills] of billsByCurrency.entries()) {
    const positiveBundles = bundlesByCurrency.get(currencyCode);
    if (!positiveBundles?.length) continue;

    const sortedBills = [...openBills].sort(compareBillsOldestFirst);
    const sortedBundles = [...positiveBundles].sort((a, b) => a.bundleId - b.bundleId);

    const availableCents = sortedBundles.reduce((sum, b) => sum + toCents(b.amount), 0);
    const totalDueCents = sortedBills.reduce((sum, b) => sum + toCents(b.due_amount), 0);
    const applyCents = Math.min(availableCents, totalDueCents);
    if (applyCents <= 0) continue;

    let remainingToAllocate = applyCents;
    const allocations: ArBalanceBillAllocation[] = [];
    let fullyPaidCount = 0;
    let partiallyPaidCount = 0;

    for (const bill of sortedBills) {
      if (remainingToAllocate <= 0) break;
      const dueCents = toCents(bill.due_amount);
      if (dueCents <= 0) continue;
      const takeCents = Math.min(dueCents, remainingToAllocate);
      if (takeCents <= 0) continue;
      const willFullyPay = takeCents >= dueCents;
      if (willFullyPay) fullyPaidCount += 1;
      else partiallyPaidCount += 1;
      allocations.push({
        bill_id: bill.bill_id,
        invoice_no: bill.invoice_no,
        invoice_date: bill.invoice_date,
        due_amount: fromCents(dueCents),
        amount: fromCents(takeCents),
        willFullyPay,
      });
      remainingToAllocate -= takeCents;
    }

    if (allocations.length === 0) continue;

    let remainingToDebit = applyCents;
    const debits: ArBalanceBundleDebit[] = [];
    for (const bundle of sortedBundles) {
      if (remainingToDebit <= 0) break;
      const bundleCents = toCents(bundle.amount);
      if (bundleCents <= 0) continue;
      const takeCents = Math.min(bundleCents, remainingToDebit);
      if (takeCents <= 0) continue;
      debits.push({
        cash_bundle_id: bundle.bundleId,
        amount: fromCents(takeCents),
      });
      remainingToDebit -= takeCents;
    }

    const firstDebit = debits[0];
    if (!firstDebit) continue;

    plans.push({
      currencyCode,
      availableBalance: fromCents(availableCents),
      totalDue: fromCents(totalDueCents),
      applyAmount: fromCents(applyCents),
      remainingBalance: fromCents(Math.max(0, availableCents - applyCents)),
      remainingDue: fromCents(Math.max(0, totalDueCents - applyCents)),
      fromPotId: firstDebit.cash_bundle_id,
      bundleDebits: debits.length > 1 ? debits : null,
      allocations,
      fullyPaidCount,
      partiallyPaidCount,
    });
  }

  return plans.sort((a, b) => b.applyAmount - a.applyAmount || a.currencyCode.localeCompare(b.currencyCode));
}
