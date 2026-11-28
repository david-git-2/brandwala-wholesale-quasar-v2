import type { PpOrderLine } from '../types/ppPurchaseRequest';

export function ppArBillableQty(line: PpOrderLine): number {
  return line.placed_qty ?? line.needed_qty ?? 0;
}

export function ppArBilledUnitSource(sourceUnit: number, profitPct: number): number {
  return Math.round(sourceUnit * (1 + profitPct / 100) * 10000) / 10000;
}

export function ppArLineTotalBdt(
  line: PpOrderLine,
  profitPct: number,
  booksExchangeRate: number,
): number {
  const qty = ppArBillableQty(line);
  const source = Number(line.unit_price ?? 0);
  const billedSrc = ppArBilledUnitSource(source, profitPct);
  const unitBdt = billedSrc * booksExchangeRate;
  return Math.round(unitBdt * qty * 100) / 100;
}

export function ppArSourceSubtotal(lines: PpOrderLine[]): number {
  return lines.reduce((sum, l) => {
    const qty = ppArBillableQty(l);
    return sum + qty * Number(l.unit_price ?? 0);
  }, 0);
}

export function ppArBdtGrandTotal(
  lines: PpOrderLine[],
  profitPct: number,
  booksExchangeRate: number,
): number {
  return lines.reduce(
    (sum, l) => sum + ppArLineTotalBdt(l, profitPct, booksExchangeRate),
    0,
  );
}