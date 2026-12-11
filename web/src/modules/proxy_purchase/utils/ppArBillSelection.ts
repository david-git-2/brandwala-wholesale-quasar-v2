import type { PpOrderLine, PpOrderLineBillRef } from '../types/ppPurchaseRequest';
import { ppArBillableQty } from './ppArBillMath';
import { ppOrderLineArBills } from './ppOrderLineBills';
import { ppOrderLineHostLabel } from './ppOrderLineUrl';

function isActivePpArBillRef(ref: PpOrderLineBillRef): boolean {
  const status = ref.status?.trim().toLowerCase() ?? '';
  return status !== 'void' && status !== 'voided' && status !== 'cancelled';
}

function ppLineLockedToOtherArBill(line: PpOrderLine, allowArBillId: number | null): boolean {
  const active = ppOrderLineArBills(line).filter(isActivePpArBillRef);
  if (!active.length) return false;
  if (allowArBillId == null) return true;
  return active.some((b) => b.bill_id !== allowArBillId);
}

export type PpArBillSelectionGate =
  | { ok: true }
  | { ok: false; reason: string };

export type PpArBillSelectionOptions = {
  allowArBillId?: number | null;
};

export function normalizePpOrderNumber(orderNo: string | null | undefined): string {
  const trimmed = orderNo?.trim();
  return trimmed && trimmed.length > 0 ? trimmed : 'NO_ORDER';
}

export function gatePpArBillSelection(
  lines: PpOrderLine[],
  options?: PpArBillSelectionOptions,
): PpArBillSelectionGate {
  const allowArBillId = options?.allowArBillId ?? null;
  if (lines.length === 0) {
    return { ok: false, reason: 'Select at least one line.' };
  }
  if (lines.some((l) => ppLineLockedToOtherArBill(l, allowArBillId))) {
    return { ok: false, reason: 'One or more lines belong to a different AR bill.' };
  }
  if (lines.some((l) => ppArBillableQty(l) <= 0)) {
    return { ok: false, reason: 'All lines need local received quantity to bill.' };
  }
  const customerId = lines[0]?.pp_customer_group_id;
  if (customerId == null) {
    return { ok: false, reason: 'Customer group is missing on a line.' };
  }
  if (lines.some((l) => l.pp_customer_group_id !== customerId)) {
    return { ok: false, reason: 'All lines must belong to the same customer group.' };
  }
  const storeHost = ppOrderLineHostLabel(lines[0]?.url) || 'unknown';
  if (lines.some((l) => (ppOrderLineHostLabel(l.url) || 'unknown') !== storeHost)) {
    return { ok: false, reason: 'All lines must belong to the same store.' };
  }
  const orderNo = normalizePpOrderNumber(lines[0]?.origin_order_number);
  if (lines.some((l) => normalizePpOrderNumber(l.origin_order_number) !== orderNo)) {
    return { ok: false, reason: 'All lines must belong to the same store order number.' };
  }
  const currency = lines[0]?.currency_code?.trim().toUpperCase();
  if (!currency) {
    return { ok: false, reason: 'Every line needs a currency.' };
  }
  if (lines.some((l) => (l.currency_code?.trim().toUpperCase() ?? '') !== currency)) {
    return { ok: false, reason: 'All lines must share the same currency.' };
  }
  if (lines.some((l) => (l.unit_price ?? 0) <= 0)) {
    return { ok: false, reason: 'Every line needs a customer price.' };
  }
  return { ok: true };
}

export function hasLinkedFinanceProfile(
  customer: { profile_id?: number | null } | null | undefined,
): boolean {
  return customer?.profile_id != null;
}

export function getMissingFinanceProfileMessage(customerName?: string | null): string {
  const name = customerName?.trim();
  const label = name ? `Customer group "${name}"` : 'This customer group';
  return `${label} has no linked finance profile. Link a finance profile in People & Profiles before creating bundles or Customer AR Bills.`;
}