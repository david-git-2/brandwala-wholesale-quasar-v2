import type { PpOrderLine, PpOrderLineBillRef } from '../types/ppPurchaseRequest';
import type { PpShipment } from '../types/ppShipment';

export type PpOrderLineBillState =
  | 'not_applicable'
  | 'unbilled'
  | 'partial_billed'
  | 'draft'
  | 'issued'
  | 'partial_paid'
  | 'paid';

export type PpOrderLineBillKind = 'ap_product' | 'ap_cargo' | 'ar_customer';

export type PpOrderLineBillBadgeItem = {
  kind: PpOrderLineBillKind;
  kindLabel: 'AP' | 'Cargo' | 'AR';
  state: PpOrderLineBillState;
  stateLabel: string;
  chipColor: string;
  chipTextColor: string;
  billId: number | null;
  tooltip: string;
};

const BILL_STATE_META: Record<
  PpOrderLineBillState,
  { label: string; color: string; textColor: string }
> = {
  not_applicable: { label: 'N/A', color: 'grey-3', textColor: 'grey-7' },
  unbilled: { label: 'Unbilled', color: 'grey-4', textColor: 'grey-9' },
  partial_billed: { label: 'Partial', color: 'orange-2', textColor: 'orange-10' },
  draft: { label: 'Draft', color: 'blue-grey-2', textColor: 'blue-grey-9' },
  issued: { label: 'Issued', color: 'blue-2', textColor: 'blue-10' },
  partial_paid: { label: 'Part paid', color: 'amber-2', textColor: 'amber-10' },
  paid: { label: 'Paid', color: 'positive', textColor: 'white' },
};

export function parsePpOrderLineBillRefs(raw: unknown): PpOrderLineBillRef[] {
  if (!Array.isArray(raw)) return [];
  const out: PpOrderLineBillRef[] = [];
  for (const item of raw) {
    if (item == null || typeof item !== 'object') continue;
    const row = item as Record<string, unknown>;
    const billId = typeof row.bill_id === 'number' ? row.bill_id : Number(row.bill_id);
    if (!Number.isFinite(billId)) continue;
    out.push({
      bill_id: billId,
      invoice_no: typeof row.invoice_no === 'string' ? row.invoice_no : null,
      status: typeof row.status === 'string' ? row.status : null,
    });
  }
  return out;
}

export function ppOrderLineApBills(line: PpOrderLine): PpOrderLineBillRef[] {
  return line.ap_bills ?? [];
}

export function ppOrderLineArBills(line: PpOrderLine): PpOrderLineBillRef[] {
  return line.ar_bills ?? [];
}

export function ppOrderLineBillLabel(ref: PpOrderLineBillRef): string {
  return ref.invoice_no?.trim() || `#${ref.bill_id}`;
}

export function mapRawBillStatusToEnum(status: string | null | undefined): PpOrderLineBillState {
  const s = (status ?? '').trim().toLowerCase();
  if (s === 'paid' || s === 'written_off') return 'paid';
  if (s === 'partial' || s === 'partial_paid') return 'partial_paid';
  if (s === 'draft') return 'draft';
  if (s === 'issued' || s === 'posted') return 'issued';
  return 'issued';
}

function buildBadgeItem(
  kind: PpOrderLineBillKind,
  kindLabel: 'AP' | 'Cargo' | 'AR',
  state: PpOrderLineBillState,
  billId: number | null,
  tooltip: string,
): PpOrderLineBillBadgeItem {
  const meta = BILL_STATE_META[state];
  return {
    kind,
    kindLabel,
    state,
    stateLabel: meta.label,
    chipColor: meta.color,
    chipTextColor: meta.textColor,
    billId,
    tooltip,
  };
}

export function resolvePpOrderLineBillItems(
  line: PpOrderLine,
  shipmentsById?: Map<number, PpShipment>,
): PpOrderLineBillBadgeItem[] {
  const items: PpOrderLineBillBadgeItem[] = [];

  // 1. AP Product
  const placedQty = Math.max(0, Number(line.placed_qty ?? 0));
  const apBilledQty = Math.max(0, Number(line.ap_billed_qty ?? 0));
  const apBills = ppOrderLineApBills(line);
  const batchIssued = (line.purchase_batches ?? []).find((b) => b.has_issued_ap_bill);
  const primaryApBill = apBills[0] ?? null;

  if (placedQty > 0 || apBills.length > 0 || apBilledQty > 0 || batchIssued != null) {
    let apState: PpOrderLineBillState;
    if (apBilledQty === 0 && apBills.length === 0 && batchIssued == null) {
      apState = 'unbilled';
    } else if (placedQty > 0 && apBilledQty > 0 && apBilledQty < placedQty) {
      apState = 'partial_billed';
    } else if (primaryApBill) {
      apState = mapRawBillStatusToEnum(primaryApBill.status);
    } else {
      apState = 'issued';
    }
    const apTooltip = primaryApBill
      ? `AP Product: ${ppOrderLineBillLabel(primaryApBill)} (${BILL_STATE_META[apState].label})`
      : batchIssued?.ap_bill_invoice_no
        ? `AP Product: ${batchIssued.ap_bill_invoice_no} (${BILL_STATE_META[apState].label})`
        : `AP Product: ${BILL_STATE_META[apState].label}`;
    items.push(
      buildBadgeItem('ap_product', 'AP', apState, primaryApBill?.bill_id ?? null, apTooltip),
    );
  }

  // 2. AP Cargo (shipment-level)
  const allocs = line.shipment_allocations ?? [];
  if (allocs.length > 0) {
    const matchedShipments = allocs
      .map((a) => shipmentsById?.get(a.shipment_id))
      .filter((s): s is PpShipment => s != null);
    const billedShipments = matchedShipments.filter((s) => s.cargo_bill_id != null);

    let cargoState: PpOrderLineBillState;
    let cargoBillId: number | null = null;
    if (billedShipments.length === 0) {
      cargoState = 'unbilled';
    } else if (billedShipments.length < allocs.length) {
      cargoState = 'partial_billed';
      cargoBillId = billedShipments[0]?.cargo_bill_id ?? null;
    } else {
      const first = billedShipments[0]!;
      cargoBillId = first.cargo_bill_id ?? null;
      cargoState = first.cargo_bill_status
        ? mapRawBillStatusToEnum(first.cargo_bill_status)
        : 'issued';
    }
    const cargoTooltip =
      cargoBillId != null
        ? `AP Cargo: #${cargoBillId} (${BILL_STATE_META[cargoState].label})`
        : `AP Cargo: ${BILL_STATE_META[cargoState].label}`;
    items.push(buildBadgeItem('ap_cargo', 'Cargo', cargoState, cargoBillId, cargoTooltip));
  }

  // 3. AR Customer
  const arBills = ppOrderLineArBills(line);
  const arBilledQty = Math.max(0, Number(line.ar_billed_qty ?? 0));
  const shippedQty = Math.max(0, Number(line.shipped_qty ?? 0));
  const primaryArBill = arBills[0] ?? null;

  if (shippedQty > 0 || arBills.length > 0 || arBilledQty > 0) {
    let arState: PpOrderLineBillState;
    if (arBilledQty === 0 && arBills.length === 0) {
      arState = 'unbilled';
    } else if (shippedQty > 0 && arBilledQty > 0 && arBilledQty < shippedQty) {
      arState = 'partial_billed';
    } else if (primaryArBill) {
      arState = mapRawBillStatusToEnum(primaryArBill.status);
    } else {
      arState = 'issued';
    }
    const arTooltip = primaryArBill
      ? `AR Customer: ${ppOrderLineBillLabel(primaryArBill)} (${BILL_STATE_META[arState].label})`
      : `AR Customer: ${BILL_STATE_META[arState].label}`;
    items.push(
      buildBadgeItem('ar_customer', 'AR', arState, primaryArBill?.bill_id ?? null, arTooltip),
    );
  }

  return items;
}
