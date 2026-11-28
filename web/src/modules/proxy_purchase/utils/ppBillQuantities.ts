import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppApBillableQty } from './ppApBillMath';
import { ppArBillableQty } from './ppArBillMath';

export type PpBillQuantitiesMap = Record<string, number>;

export function buildPpApBillQuantities(lines: PpOrderLine[]): PpBillQuantitiesMap {
  const out: PpBillQuantitiesMap = {};
  for (const line of lines) {
    out[String(line.id)] = ppApBillableQty(line);
  }
  return out;
}

export function buildPpArBillQuantities(lines: PpArBillWorkingLine[]): PpBillQuantitiesMap {
  const out: PpBillQuantitiesMap = {};
  for (const line of lines) {
    out[String(line.id)] = line.ar_bill_qty;
  }
  return out;
}

export function ppBillQuantitiesAllPositive(lines: PpOrderLine[], qtyOf: (l: PpOrderLine) => number): boolean {
  return lines.every((l) => qtyOf(l) > 0);
}

export function normalizePpApBillWorkingLine(line: PpOrderLine): PpOrderLine {
  return {
    ...line,
    placed_qty: line.placed_qty ?? line.needed_qty ?? 0,
  };
}

/** Draft AR bill row qty — remaining local good, not line `received_qty`. */
export type PpArBillWorkingLine = PpOrderLine & { ar_bill_qty: number };

export function normalizePpArBillWorkingLine(line: PpOrderLine): PpArBillWorkingLine {
  return {
    ...line,
    ar_bill_qty: ppArBillableQty(line),
  };
}

export function ppArBillWorkingQty(line: PpArBillWorkingLine): number {
  return line.ar_bill_qty;
}