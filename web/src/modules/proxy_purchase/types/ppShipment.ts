/** Cargo flight only. Ends at local warehouse. Line `delivered` is packing/handoff, not a shipment status. */
export type PpShipmentStatus =
  | 'draft'
  | 'cargo_warehouse'
  | 'in_flight'
  | 'local_warehouse'
  | 'cancelled';

export type PpShipmentStatusFilter = 'all' | PpShipmentStatus;

export type PpShipmentCursor = {
  created_at: string;
  id: number;
} | null;

export type PpShipmentPageParams = {
  search?: string | null;
  status?: PpShipmentStatusFilter | null;
  limit?: number;
  cursor?: PpShipmentCursor;
};

export type PpShipmentPageResult = {
  data: PpShipment[];
  meta: {
    has_more: boolean;
    next_cursor: PpShipmentCursor;
  };
};

export type PpShipment = {
  id: number;
  tenant_id: number;
  name: string;
  shipment_code: string;
  status: PpShipmentStatus;
  pp_cargo_group_id?: number | null;
  cargo_bill_id?: number | null;
  total_weight_kg?: number | null;
  cargo_bill_invoice_no?: string | null;
  cargo_bill_status?: string | null;
  cargo_bill_currency_code?: string | null;
  cargo_bill_total_amount?: number | null;
  cargo_bill_note?: string | null;
  cargo_bill_date?: string | null;
  cargo_bill_cargo_invoice_no?: string | null;
  created_at: string;
};

export const PP_SHIPMENT_STATUS_LABELS: Record<PpShipmentStatus, string> = {
  draft: 'Draft',
  cargo_warehouse: 'Cargo warehouse',
  in_flight: 'In flight',
  local_warehouse: 'Local warehouse',
  cancelled: 'Cancelled',
};

/** Order-line badge when status follows an active shipment allocation (draft flight → added, not flight draft). */
export const PP_LINE_SHIPMENT_STATUS_LABELS: Record<
  Exclude<PpShipmentStatus, 'cancelled'>,
  string
> = {
  draft: 'Added to shipment',
  cargo_warehouse: 'Cargo warehouse',
  in_flight: 'In flight',
  local_warehouse: 'Local warehouse',
};

export type PpShipmentSelectOption = {
  value: number | null;
  label: string;
  name: string;
  shipmentCode: string;
};

export const PP_SHIPMENT_NONE_SELECT_OPTION: PpShipmentSelectOption = {
  value: null,
  label: 'None',
  name: 'None',
  shipmentCode: '',
};

export function toPpShipmentSelectOption(shipment: PpShipment): PpShipmentSelectOption {
  const name = shipment.name?.trim() ?? '';
  const shipmentCode = shipment.shipment_code?.trim() ?? '';
  return {
    value: shipment.id,
    label: name || shipmentCode || `#${shipment.id}`,
    name: name || shipmentCode || `#${shipment.id}`,
    shipmentCode,
  };
}

export function buildPpShipmentSelectOptions(shipments: PpShipment[]): PpShipmentSelectOption[] {
  return [
    PP_SHIPMENT_NONE_SELECT_OPTION,
    ...shipments.map(toPpShipmentSelectOption),
  ];
}

export function ppShipmentStatusSlug(status: PpShipmentStatus): string {
  if (status === 'in_flight') return 'transit';
  if (status === 'cargo_warehouse') return 'cargo';
  if (status === 'local_warehouse') return 'local';
  return status;
}

const PP_SHIPMENT_STATUS_RANK: Record<PpShipmentStatus, number> = {
  draft: 0,
  cargo_warehouse: 1,
  in_flight: 2,
  local_warehouse: 3,
  cancelled: -1,
};

export function ppShipmentStatusAtLeast(
  status: PpShipmentStatus,
  min: PpShipmentStatus,
): boolean {
  if (status === 'cancelled' || min === 'cancelled') return false;
  return PP_SHIPMENT_STATUS_RANK[status] >= PP_SHIPMENT_STATUS_RANK[min];
}

export function ppFurthestShipmentAllocationStatus(
  allocations: ReadonlyArray<{ status: string | null | undefined }>,
): PpShipmentStatus | null {
  let best: PpShipmentStatus | null = null;
  let bestRank = -1;
  for (const a of allocations) {
    if (!a.status || a.status === 'cancelled') continue;
    const st = (a.status === 'delivered' ? 'local_warehouse' : a.status) as PpShipmentStatus;
    const rank = PP_SHIPMENT_STATUS_RANK[st];
    if (rank == null || rank < 0) continue;
    if (rank > bestRank) {
      bestRank = rank;
      best = st;
    }
  }
  return best;
}

export function ppLineLabelFromShipmentStatus(status: PpShipmentStatus): string {
  if (status === 'cancelled') return PP_SHIPMENT_STATUS_LABELS.cancelled;
  return PP_LINE_SHIPMENT_STATUS_LABELS[status];
}

export type PpShipmentPnlOrderLineRow = {
  id: number;
  order_line_id: number;
  customer: string;
  item: string;
  qty_split: string;
  ship_qty: number;
  received_qty: number;
  damaged_lost_qty: number;
  ap_cost_bdt: number;
  ar_billed_bdt: number;
  net_bdt: number;
};

export type PpShipmentPnlRelatedBill = {
  id: number;
  invoice_no: string;
  status: string;
  store_host?: string | null;
  bdt_amount: number;
};

export type PpShipmentPnlBillAllocationItem = {
  order_line_id: number | null;
  sku: string | null;
  image_url: string | null;
  description: string;
  in_shipment: boolean;
  qty: number;
  bill_qty: number;
  source_amount: number;
  bdt_amount: number;
  status: string;
};

export type PpShipmentPnlBillRow = {
  id: number;
  kind: string;
  invoice_no: string;
  status: string;
  counterparty: string;
  store_host?: string | null;
  currency_code: string;
  total_amount: number;
  bdt_amount: number;
  allocated_source_amount: number;
  allocated_bdt_amount: number;
  is_partial_shipment: boolean;
  allocation_items: PpShipmentPnlBillAllocationItem[];
  fx_rate?: number | null;
  weight_kg?: number | null;
  cargo_rate_per_kg?: number | null;
  txn_currency_code?: string | null;
  paid_amount: number;
  due_amount: number;
  related_bills?: PpShipmentPnlRelatedBill[];
};

export type PpShipmentPnlFxBreakdown = {
  weighted_ap_fx: number;
  store_ap_fx: number | null;
  store_ap_source: number;
  store_ap_bdt: number;
  cargo_ap_fx: number | null;
  cargo_ap_source: number;
  cargo_ap_bdt: number;
  total_ap_source: number;
  total_ap_bdt: number;
  ar_fx: number | null;
};

export type PpShipmentPnlStoreExtraRow = {
  bill_id: number;
  kind: string;
  invoice_no: string;
  store_host: string;
  description: string;
  currency_code: string;
  source_amount: number;
  fx_rate: number;
  bdt_amount: number;
};

export type PpShipmentPnlReport = {
  tenant_id: number;
  shipment_id: number;
  shipment_code: string;
  shipment_name: string;
  status: PpShipmentStatus;
  cargo_partner_name: string | null;
  source_currency: string;
  settlement_fx_rate: number;
  fx_breakdown: PpShipmentPnlFxBreakdown | null;
  actual_weight_kg: number;
  boxed_weight_kg: number;
  billed_weight_kg: number;
  total_units: number;
  local_received_units: number;
  billed_units: number;
  unbilled_units: number;
  loss_units: number;
  ar_items_bdt: number;
  ar_extras_bdt: number;
  ar_cargo_bdt: number;
  total_revenue_bdt: number;
  collected_bdt: number;
  ap_items_bdt: number;
  ap_extras_bdt: number;
  ap_cargo_bdt: number;
  total_cost_bdt: number;
  loss_damage_cost_bdt: number;
  net_profit_bdt: number;
  margin_pct: number;
  unbilled_potential_bdt: number;
  lines_json: PpShipmentPnlOrderLineRow[];
  bills_json: PpShipmentPnlBillRow[];
  store_extras_json: PpShipmentPnlStoreExtraRow[];
  is_stale: boolean;
  refreshed_at: string | null;
};