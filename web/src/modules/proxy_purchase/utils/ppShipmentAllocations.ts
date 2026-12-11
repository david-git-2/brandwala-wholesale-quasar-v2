import type { PpOrderLine, PpOrderLineShipmentAllocation } from '../types/ppPurchaseRequest';
import { PP_SHIPMENT_STATUS_LABELS, type PpShipmentStatus } from '../types/ppShipment';
import { computePpOrderLineStageQuantities } from './ppOrderLineStageQuantities';

export function ppOrderLineAllocatableCap(line: PpOrderLine): number {
  const batches = line.purchase_batches ?? [];
  const refund = batches.reduce((s, b) => s + (b.uk_refund_qty ?? 0), 0);
  const lost = batches.reduce((s, b) => s + (b.uk_lost_qty ?? 0), 0);
  return Math.max(0, line.needed_qty - refund - lost);
}

/** @deprecated use ppOrderLineAllocatableCap */
export function ppOrderLineShippableCap(line: PpOrderLine): number {
  return ppOrderLineAllocatableCap(line);
}

export function ppOrderLineShippedQty(line: PpOrderLine): number {
  if (line.shipped_qty != null && Number.isFinite(line.shipped_qty)) {
    return line.shipped_qty;
  }
  return (line.shipment_allocations ?? []).reduce((sum, row) => sum + row.qty, 0);
}

function sumAllocationField(
  line: PpOrderLine,
  field: 'cargo_received_qty' | 'local_received_qty' | 'local_damaged_qty' | 'local_lost_qty',
): number {
  return (line.shipment_allocations ?? []).reduce((sum, row) => sum + (row[field] ?? 0), 0);
}

export function ppOrderLineCargoReceivedSum(line: PpOrderLine): number {
  return sumAllocationField(line, 'cargo_received_qty');
}

export function ppOrderLineLocalReceivedSum(line: PpOrderLine): number {
  return sumAllocationField(line, 'local_received_qty');
}

export function ppOrderLineLocalDamagedSum(line: PpOrderLine): number {
  return sumAllocationField(line, 'local_damaged_qty');
}

export function ppOrderLineLocalLostSum(line: PpOrderLine): number {
  return sumAllocationField(line, 'local_lost_qty');
}

export function ppOrderLineRemainingUkReadyQty(line: PpOrderLine): number {
  if (line.uk_ready_qty != null) {
    const fromRpc = Number(line.uk_ready_qty);
    if (Number.isFinite(fromRpc)) return Math.max(0, fromRpc);
  }
  return computePpOrderLineStageQuantities(line).uk_ready;
}

function shipmentStatusLabel(status: string | null | undefined): string {
  if (status && status in PP_SHIPMENT_STATUS_LABELS) {
    return PP_SHIPMENT_STATUS_LABELS[status as PpShipmentStatus];
  }
  return status?.trim() || '—';
}

export function ppShipmentAllocationParts(row: PpOrderLineShipmentAllocation): {
  codeQty: string;
  status: string;
  extras: string;
} {
  const code = row.shipment_code?.trim() || row.name?.trim() || `#${row.shipment_id}`;
  const status = shipmentStatusLabel(row.status);
  const cargo = row.cargo_received_qty ?? 0;
  const local = row.local_received_qty ?? 0;
  const dmg = row.local_damaged_qty ?? 0;
  const extras: string[] = [];
  if (cargo > 0 || local > 0 || dmg > 0) {
    extras.push(`cr${cargo}·lo${local}${dmg > 0 ? `·dm${dmg}` : ''}`);
  }
  return {
    codeQty: `${code}×${row.qty}`,
    status,
    extras: extras.join(' '),
  };
}

export function ppShipmentAllocationLabel(row: PpOrderLineShipmentAllocation): string {
  const { codeQty, status, extras } = ppShipmentAllocationParts(row);
  return `${codeQty} · ${status}${extras ? ` · ${extras}` : ''}`;
}

export function ppOrderLineQtyOnShipment(line: PpOrderLine, shipmentId: number): number {
  const row = (line.shipment_allocations ?? []).find((a) => a.shipment_id === shipmentId);
  return row?.qty ?? 0;
}

export function ppOrderLineShipmentAllocation(
  line: PpOrderLine,
  shipmentId: number,
): PpOrderLineShipmentAllocation | undefined {
  return (line.shipment_allocations ?? []).find((a) => a.shipment_id === shipmentId);
}

export function ppShipmentAllocationDerivedLoss(
  row: PpOrderLineShipmentAllocation,
): number {
  const cargo = row.cargo_received_qty ?? 0;
  const local = row.local_received_qty ?? 0;
  const dmg = row.local_damaged_qty ?? 0;
  return Math.max(0, cargo - local - dmg);
}