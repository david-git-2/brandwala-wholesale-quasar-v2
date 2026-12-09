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
    placed_qty: line.placed_qty ?? 0,
  };
}

/** Draft AR bill row qty — remaining local good, not line `received_qty`. */
export type PpArBillWorkingLine = PpOrderLine & { ar_bill_qty: number };

function ppArQtyOnThisBill(line: PpOrderLine): number | null {
  const raw = line.billed_qty;
  if (raw == null || !Number.isFinite(Number(raw))) return null;
  const qty = Number(raw);
  return qty > 0 ? qty : null;
}

export function ppArThisBillLineQty(line: PpOrderLine): number {
  return ppArQtyOnThisBill(line) ?? ppArBillableQty(line);
}

export function normalizePpArBillWorkingLine(line: PpOrderLine): PpArBillWorkingLine {
  return {
    ...line,
    ar_bill_qty: ppArThisBillLineQty(line),
  };
}

export function ppArBillWorkingQty(line: PpArBillWorkingLine): number {
  return line.ar_bill_qty;
}