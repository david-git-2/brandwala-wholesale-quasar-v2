import type { PpOrderLine, PpOrderLineShipmentAllocation } from '../types/ppPurchaseRequest';

export function ppOrderLineShippableCap(line: PpOrderLine): number {
  return line.placed_qty ?? line.needed_qty ?? 0;
}

export function ppOrderLineShippedQty(line: PpOrderLine): number {
  if (line.shipped_qty != null && Number.isFinite(line.shipped_qty)) {
    return line.shipped_qty;
  }
  return (line.shipment_allocations ?? []).reduce((sum, row) => sum + row.qty, 0);
}

export function ppOrderLineRemainingShipQty(line: PpOrderLine): number {
  return Math.max(0, ppOrderLineShippableCap(line) - ppOrderLineShippedQty(line));
}

export function ppShipmentAllocationLabel(row: PpOrderLineShipmentAllocation): string {
  const code = row.shipment_code?.trim() || row.name?.trim() || `#${row.shipment_id}`;
  return `${code} ×${row.qty}`;
}