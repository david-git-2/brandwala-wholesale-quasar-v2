import { supabase } from 'src/boot/supabase';
import type {
  PpShipment,
  PpShipmentCursor,
  PpShipmentPageParams,
  PpShipmentPageResult,
  PpShipmentPnlBillRow,
  PpShipmentPnlOrderLineRow,
  PpShipmentPnlReport,
  PpShipmentPnlStoreExtraRow,
  PpShipmentStatus,
} from '../types/ppShipment';

const VALID_STATUSES = new Set<string>([
  'draft',
  'cargo_warehouse',
  'in_flight',
  'local_warehouse',
  'cancelled',
]);

function normalizeShipmentStatus(value: string): PpShipmentStatus {
  if (value === 'in_transit') return 'in_flight';
  if (value === 'received' || value === 'delivered') return 'local_warehouse';
  if (VALID_STATUSES.has(value)) return value as PpShipmentStatus;
  return 'draft';
}

function asJsonArray(data: unknown): unknown[] {
  if (Array.isArray(data)) return data;
  if (typeof data === 'string') {
    try {
      const parsed: unknown = JSON.parse(data);
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }
  return [];
}

function parseStatus(value: unknown): PpShipmentStatus {
  if (typeof value === 'string') return normalizeShipmentStatus(value);
  return 'draft';
}

function parseShipment(row: unknown): PpShipment | null {
  if (row == null || typeof row !== 'object') return null;
  const r = row as Record<string, unknown>;
  if (typeof r.id !== 'number' || typeof r.name !== 'string' || typeof r.shipment_code !== 'string') {
    return null;
  }
  return {
    id: r.id,
    tenant_id: typeof r.tenant_id === 'number' ? r.tenant_id : 0,
    name: r.name,
    shipment_code: r.shipment_code,
    status: parseStatus(r.status),
    pp_cargo_group_id: r.pp_cargo_group_id == null ? null : Number(r.pp_cargo_group_id),
    cargo_bill_id: r.cargo_bill_id == null ? null : Number(r.cargo_bill_id),
    total_weight_kg: r.total_weight_kg == null ? null : Number(r.total_weight_kg),
    cargo_bill_invoice_no:
      typeof r.cargo_bill_invoice_no === 'string' ? r.cargo_bill_invoice_no : null,
    cargo_bill_status: typeof r.cargo_bill_status === 'string' ? r.cargo_bill_status : null,
    cargo_bill_currency_code:
      typeof r.cargo_bill_currency_code === 'string' ? r.cargo_bill_currency_code : null,
    cargo_bill_total_amount:
      r.cargo_bill_total_amount == null ? null : Number(r.cargo_bill_total_amount),
    cargo_bill_note: typeof r.cargo_bill_note === 'string' ? r.cargo_bill_note : null,
    cargo_bill_date: typeof r.cargo_bill_date === 'string' ? r.cargo_bill_date : null,
    cargo_bill_cargo_invoice_no:
      typeof r.cargo_bill_cargo_invoice_no === 'string' ? r.cargo_bill_cargo_invoice_no : null,
    created_at: typeof r.created_at === 'string' ? r.created_at : '',
  };
}

function parseShipments(data: unknown): PpShipment[] {
  return asJsonArray(data)
    .map(parseShipment)
    .filter((row): row is PpShipment => row != null);
}

function parseShipmentOne(data: unknown): PpShipment {
  const row = parseShipment(data);
  if (!row) throw new Error('Invalid shipment response.');
  return row;
}

const getShipment = async (tenantId: number, shipmentId: number): Promise<PpShipment> => {
  const { data, error } = await supabase.rpc('get_pp_shipment', {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
  return parseShipmentOne(data);
};

const listShipments = async (tenantId: number): Promise<PpShipment[]> => {
  const { data, error } = await supabase.rpc('list_pp_shipments', {
    p_tenant_id: tenantId,
  });
  if (error) throw error;
  return parseShipments(data);
};

function parseShipmentCursor(raw: unknown): PpShipmentCursor {
  if (raw == null || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  if (typeof r.created_at !== 'string' || typeof r.id !== 'number') return null;
  return { created_at: r.created_at, id: r.id };
}

const listShipmentsPage = async (
  tenantId: number,
  params: PpShipmentPageParams = {},
): Promise<PpShipmentPageResult> => {
  const { data, error } = await supabase.rpc(
    'list_pp_shipments_page' as never,
    {
      p_tenant_id: tenantId,
      p_search: params.search?.trim() || null,
      p_status: params.status && params.status !== 'all' ? params.status : null,
      p_limit: params.limit ?? 25,
      p_cursor_created_at: params.cursor?.created_at ?? null,
      p_cursor_id: params.cursor?.id ?? null,
    } as never,
  );
  if (error) throw error;
  const obj = (data ?? {}) as Record<string, unknown>;
  const meta = (obj.meta ?? {}) as Record<string, unknown>;
  return {
    data: parseShipments(obj.data),
    meta: {
      has_more: Boolean(meta.has_more),
      next_cursor: parseShipmentCursor(meta.next_cursor),
    },
  };
};

const createShipment = async (
  tenantId: number,
  name: string,
  ppCargoGroupId?: number | null,
): Promise<PpShipment> => {
  const { data, error } = await supabase.rpc('create_pp_shipment', {
    p_tenant_id: tenantId,
    p_name: name,
    p_pp_cargo_group_id: ppCargoGroupId ?? undefined,
  });
  if (error) throw error;
  return parseShipmentOne(data);
};

const updateShipment = async (
  tenantId: number,
  shipmentId: number,
  patch: {
    name?: string;
    status?: PpShipmentStatus;
    pp_cargo_group_id?: number | null;
    clear_cargo_group?: boolean;
    total_weight_kg?: number | null;
  },
): Promise<PpShipment> => {
  const { data, error } = await supabase.rpc('update_pp_shipment', {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
    p_name: patch.name,
    p_status: patch.status,
    p_pp_cargo_group_id: patch.pp_cargo_group_id ?? undefined,
    p_clear_cargo_group: patch.clear_cargo_group ?? false,
    p_total_weight_kg: patch.total_weight_kg ?? undefined,
  });
  if (error) throw error;
  return parseShipmentOne(data);
};

export type PpShipmentLineAllocation = { order_line_id: number; qty: number };

const addShipmentLines = async (
  tenantId: number,
  shipmentId: number,
  allocations: PpShipmentLineAllocation[],
): Promise<void> => {
  const { error } = await supabase.rpc('add_pp_shipment_lines', {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
    p_allocations: allocations,
  });
  if (error) throw error;
};

const setShipmentLineQty = async (
  tenantId: number,
  shipmentId: number,
  orderLineId: number,
  qty: number,
): Promise<void> => {
  const { error } = await supabase.rpc('set_pp_shipment_line_qty', {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
    p_order_line_id: orderLineId,
    p_qty: qty,
  });
  if (error) throw error;
};

export type PpShipmentLineReceivePatch = {
  cargo_received_qty?: number | null;
  local_received_qty?: number | null;
  local_damaged_qty?: number | null;
  returned_to_uk_qty?: number | null;
  cargo_handoff_lost_qty?: number | null;
  liability_party?: string | null;
  claim_amount?: number | null;
  flight_lost_qty?: number | null;
};

const setShipmentLineReceive = async (
  tenantId: number,
  shipmentId: number,
  orderLineId: number,
  patch: PpShipmentLineReceivePatch,
): Promise<void> => {
  const { error } = await supabase.rpc('set_pp_shipment_line_receive', {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
    p_order_line_id: orderLineId,
    p_cargo_received_qty: patch.cargo_received_qty ?? undefined,
    p_local_received_qty: patch.local_received_qty ?? undefined,
    p_local_damaged_qty: patch.local_damaged_qty ?? undefined,
    p_returned_to_uk_qty: patch.returned_to_uk_qty ?? undefined,
    p_cargo_handoff_lost_qty: patch.cargo_handoff_lost_qty ?? undefined,
    p_liability_party: patch.liability_party ?? undefined,
    p_claim_amount: patch.claim_amount ?? undefined,
    p_flight_lost_qty: patch.flight_lost_qty ?? undefined,
  });
  if (error) throw error;
};

const cancelShipment = async (tenantId: number, shipmentId: number): Promise<void> => {
  const { error } = await supabase.rpc('cancel_pp_shipment', {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
};

const recordBdWarehouseLoss = async (
  tenantId: number,
  shipmentLineId: number,
  deltaQty: number,
): Promise<void> => {
  const { error } = await supabase.rpc('record_pp_bd_warehouse_loss', {
    p_tenant_id: tenantId,
    p_shipment_line_id: shipmentLineId,
    p_delta_qty: deltaQty,
  });
  if (error) throw error;
};

const listCargoClaimsForShipment = async (tenantId: number, shipmentId: number) => {
  const { data, error } = await supabase
    .from('pp_cargo_claims')
    .select('*')
    .eq('tenant_id', tenantId)
    .eq('pp_shipment_id', shipmentId)
    .is('deleted_at', null)
    .order('created_at', { ascending: false });
  if (error) throw error;
  return data ?? [];
};

const getCargoCompanyDebitBalance = async (
  tenantId: number,
  cargoGroupId: number,
): Promise<number> => {
  const { data, error } = await supabase.rpc('get_pp_cargo_company_debit_balance', {
    p_tenant_id: tenantId,
    p_pp_cargo_group_id: cargoGroupId,
  });
  if (error) throw error;
  return Number(data ?? 0);
};

const applyCargoClaimDeduction = async (
  tenantId: number,
  claimId: number,
  cargoBillId?: number | null,
) => {
  const { data, error } = await supabase.rpc('apply_pp_cargo_claim_deduction', {
    p_tenant_id: tenantId,
    p_claim_id: claimId,
    p_cargo_bill_id: cargoBillId ?? undefined,
  });
  if (error) throw error;
  return data;
};

const settleCargoClaimDebit = async (tenantId: number, claimId: number) => {
  const { data, error } = await supabase.rpc('settle_pp_cargo_claim_debit', {
    p_tenant_id: tenantId,
    p_claim_id: claimId,
  });
  if (error) throw error;
  return data;
};

const createCargoClaim = async (
  tenantId: number,
  shipmentLineId: number,
  claimType: 'airport_handoff_lost' | 'flight_lost' | 'local_damaged',
  qty: number,
  claimAmount: number,
  currencyCode = 'BDT',
  notes?: string | null,
) => {
  const { data, error } = await supabase.rpc('create_pp_cargo_claim', {
    p_tenant_id: tenantId,
    p_shipment_line_id: shipmentLineId,
    p_claim_type: claimType,
    p_qty: qty,
    p_claim_amount: claimAmount,
    p_currency_code: currencyCode,
    p_notes: notes ?? undefined,
  });
  if (error) throw error;
  return data;
};

const listOpenCargoClaimsForCargoGroup = async (tenantId: number, cargoGroupId: number) => {
  const { data, error } = await supabase
    .from('pp_cargo_claims')
    .select('*')
    .eq('tenant_id', tenantId)
    .eq('pp_cargo_group_id', cargoGroupId)
    .in('status', ['open', 'partially_applied'])
    .gt('excess_debit_amount', 0)
    .is('deleted_at', null)
    .order('created_at', { ascending: true });
  if (error) throw error;
  return data ?? [];
};

const listCargoClaimsForBill = async (tenantId: number, cargoBillId: number) => {
  const { data, error } = await supabase
    .from('pp_cargo_claims')
    .select('*')
    .eq('tenant_id', tenantId)
    .eq('cargo_bill_id', cargoBillId)
    .is('deleted_at', null)
    .order('created_at', { ascending: false });
  if (error) throw error;
  return data ?? [];
};

const deleteShipment = async (tenantId: number, shipmentId: number): Promise<void> => {
  const { error } = await supabase.rpc('delete_pp_shipment', {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
};

const removeShipmentLine = async (
  tenantId: number,
  shipmentId: number,
  orderLineId: number,
  qty?: number | null,
): Promise<void> => {
  const { error } = await supabase.rpc('remove_pp_shipment_line', {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
    p_order_line_id: orderLineId,
    p_qty: qty ?? undefined,
  });
  if (error) throw error;
};

const getShipmentPnlReport = async (
  tenantId: number,
  shipmentId: number,
  forceRefresh = false,
): Promise<PpShipmentPnlReport> => {
  const { data, error } = await supabase.rpc('get_pp_shipment_pnl_report' as never, {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
    p_force_refresh: forceRefresh,
  } as never);
  if (error) throw error;
  if (data == null || typeof data !== 'object') {
    throw new Error('Invalid shipment P&L report response.');
  }
  const r = data as Record<string, unknown>;
  const linesRaw = asJsonArray(r.lines_json);
  const billsRaw = asJsonArray(r.bills_json);
  const lines_json: PpShipmentPnlOrderLineRow[] = linesRaw
    .filter((x): x is Record<string, unknown> => x != null && typeof x === 'object')
    .map((x) => ({
      id: Number(x.id ?? 0),
      order_line_id: Number(x.order_line_id ?? 0),
      customer: typeof x.customer === 'string' ? x.customer : '',
      item: typeof x.item === 'string' ? x.item : '',
      qty_split: typeof x.qty_split === 'string' ? x.qty_split : '',
      ship_qty: Number(x.ship_qty ?? 0),
      received_qty: Number(x.received_qty ?? 0),
      damaged_lost_qty: Number(x.damaged_lost_qty ?? 0),
      ap_cost_bdt: Number(x.ap_cost_bdt ?? 0),
      ar_billed_bdt: Number(x.ar_billed_bdt ?? 0),
      net_bdt: Number(x.net_bdt ?? 0),
    }));
  const bills_json: PpShipmentPnlBillRow[] = billsRaw
    .filter((x): x is Record<string, unknown> => x != null && typeof x === 'object')
    .map((x) => ({
      id: Number(x.id ?? 0),
      kind: typeof x.kind === 'string' ? x.kind : '',
      invoice_no: typeof x.invoice_no === 'string' ? x.invoice_no : '',
      status: typeof x.status === 'string' ? x.status : '',
      counterparty: typeof x.counterparty === 'string' ? x.counterparty : '',
      store_host: typeof x.store_host === 'string' ? x.store_host : null,
      currency_code: typeof x.currency_code === 'string' ? x.currency_code : 'BDT',
      total_amount: Number(x.total_amount ?? 0),
      bdt_amount: Number(x.bdt_amount ?? 0),
      allocated_source_amount: Number(x.allocated_source_amount ?? x.total_amount ?? 0),
      allocated_bdt_amount: Number(x.allocated_bdt_amount ?? x.bdt_amount ?? 0),
      is_partial_shipment: Boolean(x.is_partial_shipment),
      allocation_items: Array.isArray(x.allocation_items)
        ? x.allocation_items
            .filter((it): it is Record<string, unknown> => it != null && typeof it === 'object')
            .map((it) => ({
              order_line_id: it.order_line_id == null ? null : Number(it.order_line_id),
              sku: typeof it.sku === 'string' ? it.sku : null,
              image_url: typeof it.image_url === 'string' ? it.image_url : null,
              description: typeof it.description === 'string' ? it.description : 'Item',
              in_shipment: Boolean(it.in_shipment),
              qty: Number(it.qty ?? 0),
              bill_qty: Number(it.bill_qty ?? 0),
              source_amount: Number(it.source_amount ?? 0),
              bdt_amount: Number(it.bdt_amount ?? 0),
              status: typeof it.status === 'string' ? it.status : '',
            }))
        : [],
      fx_rate: x.fx_rate == null ? null : Number(x.fx_rate),
      weight_kg: x.weight_kg == null ? null : Number(x.weight_kg),
      cargo_rate_per_kg: x.cargo_rate_per_kg == null ? null : Number(x.cargo_rate_per_kg),
      txn_currency_code: typeof x.txn_currency_code === 'string' ? x.txn_currency_code : null,
      paid_amount: Number(x.paid_amount ?? 0),
      due_amount: Number(x.due_amount ?? 0),
      related_bills: Array.isArray(x.related_bills)
        ? x.related_bills
            .filter((rb): rb is Record<string, unknown> => rb != null && typeof rb === 'object')
            .map((rb) => ({
              id: Number(rb.id ?? 0),
              invoice_no: typeof rb.invoice_no === 'string' ? rb.invoice_no : '',
              status: typeof rb.status === 'string' ? rb.status : '',
              store_host: typeof rb.store_host === 'string' ? rb.store_host : null,
              bdt_amount: Number(rb.bdt_amount ?? 0),
            }))
        : [],
    }));
  const storeExtrasRaw = Array.isArray(r.store_extras_json) ? r.store_extras_json : [];
  const store_extras_json: PpShipmentPnlStoreExtraRow[] = storeExtrasRaw
    .filter((x): x is Record<string, unknown> => x != null && typeof x === 'object')
    .map((x) => ({
      bill_id: Number(x.bill_id ?? 0),
      kind: typeof x.kind === 'string' ? x.kind : '',
      invoice_no: typeof x.invoice_no === 'string' ? x.invoice_no : '',
      store_host: typeof x.store_host === 'string' ? x.store_host : '',
      description: typeof x.description === 'string' ? x.description : '',
      currency_code: typeof x.currency_code === 'string' ? x.currency_code : 'BDT',
      source_amount: Number(x.source_amount ?? 0),
      fx_rate: Number(x.fx_rate ?? 1),
      bdt_amount: Number(x.bdt_amount ?? 0),
    }));

  const fxRaw =
    r.fx_breakdown != null && typeof r.fx_breakdown === 'object'
      ? (r.fx_breakdown as Record<string, unknown>)
      : null;
  const fx_breakdown = fxRaw
    ? {
        weighted_ap_fx: Number(fxRaw.weighted_ap_fx ?? r.settlement_fx_rate ?? 0),
        store_ap_fx: fxRaw.store_ap_fx == null ? null : Number(fxRaw.store_ap_fx),
        store_ap_source: Number(fxRaw.store_ap_source ?? 0),
        store_ap_bdt: Number(fxRaw.store_ap_bdt ?? 0),
        cargo_ap_fx: fxRaw.cargo_ap_fx == null ? null : Number(fxRaw.cargo_ap_fx),
        cargo_ap_source: Number(fxRaw.cargo_ap_source ?? 0),
        cargo_ap_bdt: Number(fxRaw.cargo_ap_bdt ?? 0),
        total_ap_source: Number(fxRaw.total_ap_source ?? 0),
        total_ap_bdt: Number(fxRaw.total_ap_bdt ?? 0),
        ar_fx: fxRaw.ar_fx == null ? null : Number(fxRaw.ar_fx),
      }
    : null;

  return {
    tenant_id: Number(r.tenant_id ?? tenantId),
    shipment_id: Number(r.shipment_id ?? shipmentId),
    shipment_code: typeof r.shipment_code === 'string' ? r.shipment_code : '',
    shipment_name: typeof r.shipment_name === 'string' ? r.shipment_name : '',
    status: parseStatus(r.status),
    cargo_partner_name: typeof r.cargo_partner_name === 'string' ? r.cargo_partner_name : null,
    source_currency: typeof r.source_currency === 'string' ? r.source_currency : 'GBP',
    settlement_fx_rate: Number(r.settlement_fx_rate ?? 0),
    fx_breakdown,
    actual_weight_kg: Number(r.actual_weight_kg ?? 0),
    boxed_weight_kg: Number(r.boxed_weight_kg ?? 0),
    billed_weight_kg: Number(r.billed_weight_kg ?? 0),
    total_units: Number(r.total_units ?? 0),
    local_received_units: Number(r.local_received_units ?? 0),
    billed_units: Number(r.billed_units ?? 0),
    unbilled_units: Number(r.unbilled_units ?? 0),
    loss_units: Number(r.loss_units ?? 0),
    ar_items_bdt: Number(r.ar_items_bdt ?? 0),
    ar_extras_bdt: Number(r.ar_extras_bdt ?? 0),
    ar_cargo_bdt: Number(r.ar_cargo_bdt ?? 0),
    total_revenue_bdt: Number(r.total_revenue_bdt ?? 0),
    collected_bdt: Number(r.collected_bdt ?? 0),
    ap_items_bdt: Number(r.ap_items_bdt ?? 0),
    ap_extras_bdt: Number(r.ap_extras_bdt ?? 0),
    ap_cargo_bdt: Number(r.ap_cargo_bdt ?? 0),
    total_cost_bdt: Number(r.total_cost_bdt ?? 0),
    loss_damage_cost_bdt: Number(r.loss_damage_cost_bdt ?? 0),
    net_profit_bdt: Number(r.net_profit_bdt ?? 0),
    margin_pct: Number(r.margin_pct ?? 0),
    unbilled_potential_bdt: Number(r.unbilled_potential_bdt ?? 0),
    lines_json,
    bills_json,
    store_extras_json,
    is_stale: Boolean(r.is_stale),
    refreshed_at: typeof r.refreshed_at === 'string' ? r.refreshed_at : null,
  };
};

export const ppShipmentRepository = {
  getShipment,
  getShipmentPnlReport,
  listShipments,
  listShipmentsPage,
  createShipment,
  updateShipment,
  deleteShipment,
  cancelShipment,
  recordBdWarehouseLoss,
  listCargoClaimsForShipment,
  listOpenCargoClaimsForCargoGroup,
  listCargoClaimsForBill,
  createCargoClaim,
  getCargoCompanyDebitBalance,
  applyCargoClaimDeduction,
  settleCargoClaimDebit,
  addShipmentLines,
  setShipmentLineQty,
  setShipmentLineReceive,
  removeShipmentLine,
};