import type { PpOrderLine } from '../types/ppPurchaseRequest';

export type PpArBillSelectionGate =
  | { ok: true }
  | { ok: false; reason: string };

export type PpArBillSelectionOptions = {
  allowArBillId?: number | null;
};

export function gatePpArBillSelection(
  lines: PpOrderLine[],
  options?: PpArBillSelectionOptions,
): PpArBillSelectionGate {
  const allowArBillId = options?.allowArBillId ?? null;
  if (lines.length === 0) {
    return { ok: false, reason: 'Select at least one line.' };
  }
  if (
    lines.some(
      (l) => l.ar_bill_id != null && (allowArBillId == null || l.ar_bill_id !== allowArBillId),
    )
  ) {
    return { ok: false, reason: 'One or more lines already have an AR bill.' };
  }
  if (lines.some((l) => l.placement_status !== 'local_warehouse')) {
    return { ok: false, reason: 'All lines must be in local warehouse.' };
  }
  const customerId = lines[0]?.pp_customer_group_id;
  if (customerId == null) {
    return { ok: false, reason: 'Customer group is missing on a line.' };
  }
  if (lines.some((l) => l.pp_customer_group_id !== customerId)) {
    return { ok: false, reason: 'All lines must belong to the same customer group.' };
  }
  const currency = lines[0]?.currency_code?.trim().toUpperCase();
  if (!currency) {
    return { ok: false, reason: 'Every line needs a currency.' };
  }
  if (lines.some((l) => (l.currency_code?.trim().toUpperCase() ?? '') !== currency)) {
    return { ok: false, reason: 'All lines must share the same currency.' };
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