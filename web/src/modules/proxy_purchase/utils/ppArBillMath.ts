import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppOrderLineLocalReceivedSum } from './ppShipmentAllocations';

/** AR bills: remaining local received (good in hand) after prior AR bills. */
export function ppArBillableQty(line: PpOrderLine): number {
  const cap = ppOrderLineLocalReceivedSum(line);
  const billed = line.ar_billed_qty ?? 0;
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
  const source = Number(line.unit_price ?? 0);
  const billedSrc = ppArBilledUnitSource(source, profitPct);
  const unitBdt = billedSrc * booksExchangeRate;
  return Math.round(unitBdt * qty * 100) / 100;
}

export function ppArSourceSubtotal(
  lines: PpOrderLine[],
  qtyOf: (l: PpOrderLine) => number = ppArBillableQty,
): number {
  return lines.reduce((sum, l) => sum + qtyOf(l) * Number(l.unit_price ?? 0), 0);
}

export function ppArBdtGrandTotal(
  lines: PpOrderLine[],
  profitPct: number,
  booksExchangeRate: number,
  qtyOf: (l: PpOrderLine) => number = ppArBillableQty,
): number {
  return lines.reduce(
    (sum, l) => sum + ppArLineTotalBdt(l, profitPct, booksExchangeRate, qtyOf(l)),
    0,
  );
}