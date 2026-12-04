import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppOrderLineCheckoutWebPrice } from './ppOrderLineWebPrice';
import { ppOrderLineLocalLostSum, ppOrderLineLocalReceivedSum } from './ppShipmentAllocations';

/** AR bills: remaining packed qty (or local received) after prior AR bills. */
export function ppArBillableQty(
  line: PpOrderLine & { ar_billable_qty?: number | null; packed_qty?: number | null },
): number {
  if (line.ar_billable_qty != null && Number.isFinite(Number(line.ar_billable_qty))) {
    return Math.max(0, Number(line.ar_billable_qty));
  }
  const billed = line.ar_billed_qty ?? 0;
  if (line.packed_qty != null && Number.isFinite(Number(line.packed_qty))) {
    return Math.max(0, Number(line.packed_qty) - billed);
  }
  const hasAllocations = (line.shipment_allocations?.length ?? 0) > 0;
  const localReceived = hasAllocations
    ? Math.max(0, ppOrderLineLocalReceivedSum(line) - ppOrderLineLocalLostSum(line))
    : (line.received_qty ?? 0);
  const cap = Math.max(localReceived, line.local_warehouse_qty ?? 0);
  return Math.max(0, cap - billed);
}

export function ppArBilledUnitSource(sourceUnit: number, profitPct: number): number {
  return Math.round(sourceUnit * (1 + profitPct / 100) * 10000) / 10000;
}

export function ppArLineTotalBdt(
  line: PpOrderLine,
  profitPct: number,
  booksExchangeRate: number,
  qtyOverride?: number,
): number {
  const qty = qtyOverride ?? ppArBillableQty(line);
  const source = Number(ppOrderLineCheckoutWebPrice(line) ?? 0);
  const billedSrc = ppArBilledUnitSource(source, profitPct);
  const unitBdt = billedSrc * booksExchangeRate;
  return Math.round(unitBdt * qty);
}

export function ppArSourceSubtotal(
  lines: PpOrderLine[],
  qtyOf: (l: PpOrderLine) => number = ppArBillableQty,
): number {
  return lines.reduce((sum, l) => sum + qtyOf(l) * Number(ppOrderLineCheckoutWebPrice(l) ?? 0), 0);
}

export function ppArProfitAmount(sourceSubtotal: number, profitPct: number): number {
  return Math.round(sourceSubtotal * (profitPct / 100) * 100) / 100;
}

export function ppArAfterProfitSubtotal(sourceSubtotal: number, profitPct: number): number {
  return Math.round((sourceSubtotal + ppArProfitAmount(sourceSubtotal, profitPct)) * 100) / 100;
}

export function ppArFeeTotalBdt(
  amountSource: number,
  profitPct: number,
  applyProfitOnFees: boolean,
  booksExchangeRate: number,
): number {
  const src = Math.max(0, Number(amountSource || 0));
  if (src <= 0) return 0;
  const effProfit = applyProfitOnFees ? Number(profitPct || 0) : 0;
  const billedSrc = ppArBilledUnitSource(src, effProfit);
  return Math.round(billedSrc * booksExchangeRate);
}

export function ppArExtrasBdtTotal(
  shippingFee: number,
  taxFee: number,
  otherFee: number,
  profitPct: number,
  applyProfitOnFees: boolean,
  booksExchangeRate: number,
): number {
  return (
    ppArFeeTotalBdt(shippingFee, profitPct, applyProfitOnFees, booksExchangeRate) +
    ppArFeeTotalBdt(taxFee, profitPct, applyProfitOnFees, booksExchangeRate) +
    ppArFeeTotalBdt(otherFee, profitPct, applyProfitOnFees, booksExchangeRate)
  );
}

export function ppArBdtGrandTotal(
  lines: PpOrderLine[],
  profitPct: number,
  booksExchangeRate: number,
  qtyOf: (l: PpOrderLine) => number = ppArBillableQty,
): number {
  return Math.round(
    lines.reduce(
      (sum, l) => sum + ppArLineTotalBdt(l, profitPct, booksExchangeRate, qtyOf(l)),
      0,
    ),
  );
}