import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppOrderLineHostLabel } from './ppOrderLineUrl';

export type PpSupplierBulkPlaceGate =
  | { ok: true; host: string }
  | { ok: false; reason: string };

export function gatePpSupplierBulkPlace(lines: PpOrderLine[]): PpSupplierBulkPlaceGate {
  if (lines.length === 0) {
    return { ok: false, reason: 'Select at least one line.' };
  }
  if (lines.some((l) => !['added_to_cart', 'order_placed'].includes(l.placement_status))) {
    return { ok: false, reason: 'All lines must be in cart before placing.' };
  }
  const host = ppOrderLineHostLabel(lines[0]?.url ?? '');
  if (!host) {
    return { ok: false, reason: 'Store URL host is missing.' };
  }
  if (lines.some((l) => ppOrderLineHostLabel(l.url) !== host)) {
    return { ok: false, reason: 'Select lines from one store only.' };
  }
  return { ok: true, host };
}