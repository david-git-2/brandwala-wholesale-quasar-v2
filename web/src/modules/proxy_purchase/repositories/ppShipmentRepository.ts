import { supabase } from 'src/boot/supabase';
import type { PpShipment, PpShipmentStatus } from '../types/ppShipment';

const VALID_STATUSES = new Set<string>([
  'draft',
  'cargo_warehouse',
  'in_flight',
  'local_warehouse',
  'delivered',
  'cancelled',
]);

function normalizeShipmentStatus(value: string): PpShipmentStatus {
  if (value === 'in_transit') return 'in_flight';
  if (value === 'received') return 'local_warehouse';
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
  });
  if (error) throw error;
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
  createShipment,
  updateShipment,
  deleteShipment,
  addShipmentLines,
  setShipmentLineQty,
  setShipmentLineReceive,
  removeShipmentLine,
};