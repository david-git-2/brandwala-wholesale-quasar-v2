import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppOrderLineHostLabel } from './ppOrderLineUrl';

export type PpApBillSelectionGate =
  | { ok: true }
  | { ok: false; reason: string };

export type PpApBillSelectionOptions = {
  allowBillId?: number | null;
};

export function gatePpApBillSelection(
  lines: PpOrderLine[],
  options?: PpApBillSelectionOptions,
): PpApBillSelectionGate {
  const allowBillId = options?.allowBillId ?? null;
  if (lines.length === 0) {
    return { ok: false, reason: 'Select at least one line.' };
  }
  if (
    lines.some((l) => l.bill_id != null && (allowBillId == null || l.bill_id !== allowBillId))
  ) {
    return { ok: false, reason: 'One or more lines are already on a bill.' };
  }
  const supplierId = lines[0]?.pp_supplier_group_id;
  if (supplierId == null) {
    return { ok: false, reason: 'Every line needs a supplier.' };
  }
  if (lines.some((l) => l.pp_supplier_group_id !== supplierId)) {
    return { ok: false, reason: 'All lines must share the same supplier.' };
  }
  const host = ppOrderLineHostLabel(lines[0]?.url ?? '');
  if (!host) {
    return { ok: false, reason: 'Store URL host is missing.' };
  }
  if (lines.some((l) => ppOrderLineHostLabel(l.url) !== host)) {
    return { ok: false, reason: 'All lines must be from the same store.' };
  }
  if (lines.some((l) => (l.unit_price ?? 0) <= 0)) {
    return { ok: false, reason: 'Every line needs a unit price.' };
  }
  const billableQty = (l: PpOrderLine) => (l.placed_qty ?? l.needed_qty) ?? 0;
  if (lines.some((l) => billableQty(l) <= 0)) {
    return { ok: false, reason: 'Every line needs a billable quantity.' };
  }
  return { ok: true };
}