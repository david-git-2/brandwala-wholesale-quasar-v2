import { supabase } from 'src/boot/supabase';
import type {
  PpShipment,
  PpShipmentCursor,
  PpShipmentPageParams,
  PpShipmentPageResult,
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

export const ppShipmentRepository = {
  getShipment,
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