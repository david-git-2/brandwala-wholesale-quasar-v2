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

export function buildPpArBillQuantities(lines: PpOrderLine[]): PpBillQuantitiesMap {
  const out: PpBillQuantitiesMap = {};
  for (const line of lines) {
    out[String(line.id)] = ppArBillableQty(line);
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

export function normalizePpArBillWorkingLine(line: PpOrderLine): PpOrderLine {
  return {
    ...line,
    received_qty: line.received_qty ?? line.placed_qty ?? line.needed_qty ?? 0,
  };
}