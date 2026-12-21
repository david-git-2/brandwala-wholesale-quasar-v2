import { supabase } from 'src/boot/supabase';
import { globalShipmentCostEntryRepository } from './globalShipmentCostEntryRepository';
import { globalShipmentBoxRepository, type GlobalShipmentBox } from './globalShipmentBoxRepository';
import type { ShipmentSection } from '../types/shipmentSection';
import type { GlobalShipmentCostEntry } from '../types/shipmentCostEntry';
import {
  calculateShipmentCostSummary,
  costingShipmentForPreview,
} from 'src/shared/shipment-engine';
import {
  isShipmentStockPosted,
  isShipmentCostsLocked,
  sumProductEntryAmount,
} from '../utils/costEntriesCosting';
import { parseShipmentApFxSnapshot } from './shipmentApBillsRepository';
import type { BatchCodeItem, BatchCodeList } from './batchCodeRepository';

const db = supabase as any;

export interface ShipmentProgressTag {
  id: number;
  name: string;
  slug: string;
  group_name: string | null;
  sort_order: number | null;
  color?: string | null | undefined;
  is_active?: boolean | undefined;
}

export interface ShipmentProgressFlow {
  id: number;
  tenant_id: number;
  name: string;
  slug: string;
  is_active: boolean;
  is_default: boolean;
  created_at?: string | undefined;
  stage_count?: number | undefined;
}


export interface ShipmentProgressFlowStage {
  flow_stage_id: number;
  flow_id: number;
  tag_id: number;
  sort_order: number;
  name: string;
  slug: string;
  color: string | null;
  is_active: boolean;
}

export interface GlobalShipment {
  id: number;
  /** Tenant-scoped display number when assigned. */
  tenant_shipment_id?: number | null;
  tenant_id: number;
  vendor_id: number;
  vendor_name?: string | null;
  vendor_code?: string | null;
  cargo_company_id: number | null;
  name: string;
  type: 'international' | 'local' | 'transfer';
  status: string;
  assigned_child_tenant_id?: number | null;
  shipment_purchase_currency_id: number | null;
  shipment_cost_currency_id: number | null;
  cargo_invoice_total: number | null;
  purchase_invoice_total: number | null;
  /** Live column — dual-written with total_weight_kg */
  received_weight: number | null;
  /** Plan name for cargo invoice weight (kg) */
  total_weight_kg?: number | null;
  flight_boarded_date?: string | null;
  received_date: string | null;
  closed_at?: string | null;
  /** Live column — dual-written with inventory_added */
  stock_ready: boolean;
  /** Plan name for stock posted */
  inventory_added?: boolean;
  progress_flow_id?: number | null;
  progress_flow?: ShipmentProgressFlow | null;
  progress_tag_id?: number | null;
  progress_tag?: ShipmentProgressTag | null;
  is_archived?: boolean;
  archived_at?: string | null;
  costs_locked?: boolean;
  costs_locked_at?: string | null;
  costs_locked_by?: string | null;
  is_closed?: boolean;
  public_tracking_token?: string | null;
  /** From AP pays on the material bill — not stored on the row. */
  product_conversion_rate?: number | null;
  /** From AP pays on the freight bill — not stored on the row. */
  cargo_conversion_rate?: number | null;
  /** Freight foreign ÷ kg. */
  cargo_rate?: number | null;
  /** Money-weighted blend of material + freight pays. */
  transaction_rate?: number | null;
  created_at: string;
  updated_at: string;
}

export interface GlobalShipmentItem {
  id: number;
  shipment_id: number;
  product_id: number | null;
  vendor_id: number | null;
  name: string;
  ordered_quantity: number;
  received_quantity?: number | null;
  image_url: string | null;
  add_method: 'order' | 'costing' | 'manual';
  purchase_price: number;
  product_weight: number;
  package_weight: number;
  barcode: string | null;
  product_code: string | null;
  style_code?: string | null;
  sku?: string | null;
  source_child_tenant_id: number | null;
  source_type: string | null;
  source_id: number | null;
  /** Stamped on finalize/revise — null while draft. */
  landed_cost_bdt?: number | null;
  sort_order?: number;
  section_id?: number | null;
  created_at: string;
  updated_at: string;
}

export interface PaginationMeta {
  pageSize: number;
  nextCursor: number | null;
  hasMore: boolean;
  archivedTotal?: number;
}

export interface PaginatedResult<T> {
  data: T[];
  meta: PaginationMeta;
}

export type InboundShipmentListVendor = {
  id: number;
  name: string;
  code: string;
  market_code: string;
  tenant_id: number | null;
  is_default: boolean;
};

export type InboundShipmentListCargoCompany = {
  id: number;
  name: string;
  code: string;
  is_default: boolean;
};

export type InboundShipmentsWorkspaceResult = PaginatedResult<GlobalShipment> & {
  vendors: InboundShipmentListVendor[];
  cargoCompanies: InboundShipmentListCargoCompany[];
};

export const mergeShipmentApFxSnapshot = (
  shipment: GlobalShipment,
  snapshot: ReturnType<typeof parseShipmentApFxSnapshot>,
): GlobalShipment => {
  if (!snapshot) return shipment;
  return {
    ...shipment,
    product_conversion_rate: snapshot.product_conversion_rate,
    cargo_conversion_rate: snapshot.cargo_conversion_rate,
    cargo_rate: snapshot.cargo_rate,
    transaction_rate: snapshot.transaction_rate,
  };
};

export const mergeShipmentApFx = (
  shipment: GlobalShipment,
  apFxRaw: unknown,
): GlobalShipment => mergeShipmentApFxSnapshot(shipment, parseShipmentApFxSnapshot(apFxRaw));

const applyShipmentApFx = async (shipment: GlobalShipment): Promise<GlobalShipment> => {
  const { data, error } = await supabase.rpc('refresh_global_shipment_fx_from_ap_payments', {
    p_shipment_id: shipment.id,
  });
  if (error || !data) return shipment;
  return mergeShipmentApFx(shipment, data);
};

const normalizeShipment = (row: GlobalShipment & Record<string, unknown>): GlobalShipment => {
  const total =
    (row.total_weight_kg as number | null | undefined) ??
    (row.received_weight as number | null | undefined) ??
    null;
  const inventory =
    (row.inventory_added as boolean | undefined) ??
    (row.stock_ready as boolean | undefined) ??
    false;
  const progressRaw = row.progress_tag as ShipmentProgressTag | null | undefined;
  const progressFlowRaw = row.progress_flow as ShipmentProgressFlow | null | undefined;
  return {
    ...row,
    total_weight_kg: total,
    received_weight: (row.received_weight as number | null | undefined) ?? total,
    inventory_added: inventory,
    stock_ready: (row.stock_ready as boolean | undefined) ?? inventory,
    progress_flow: progressFlowRaw ?? null,
    progress_tag: progressRaw ?? null,
  };
};

export interface ShipmentOverviewDetailsPayload {
  shipment: GlobalShipment;
  sections: ShipmentSection[];
  items: GlobalShipmentItem[];
  boxes: GlobalShipmentBox[];
  cost_entries: GlobalShipmentCostEntry[];
  flow_stages: ShipmentProgressFlowStage[];
  item_outcomes: ShipmentItemOutcome[];
  outcome_vendor_credits: ShipmentOutcomeVendorCredit[];
  batch_code_list: BatchCodeList | null;
  batch_code_items: BatchCodeItem[];
  ap_bills?: unknown;
  ap_issue_parties?: unknown;
  ap_fx: ReturnType<typeof parseShipmentApFxSnapshot>;
}

const getShipmentOverviewDetails = async (
  shipmentId: number,
): Promise<ShipmentOverviewDetailsPayload> => {
  const { data, error } = await supabase.rpc('get_shipment_overview_details', {
    p_shipment_id: shipmentId,
  });

  if (error) throw error;
  if (!data) throw new Error('Shipment not found');

  const raw = data as Record<string, unknown>;
  const shipment = mergeShipmentApFx(
    normalizeShipment(raw.shipment as GlobalShipment & Record<string, unknown>),
    raw.ap_fx,
  );

  return {
    shipment,
    sections: (raw.sections ?? []) as ShipmentSection[],
    items: (raw.items ?? []) as GlobalShipmentItem[],
    boxes: (raw.boxes ?? []) as GlobalShipmentBox[],
    cost_entries: (raw.cost_entries ?? []) as GlobalShipmentCostEntry[],
    flow_stages: (raw.flow_stages ?? []) as ShipmentProgressFlowStage[],
    item_outcomes: (raw.item_outcomes ?? []) as ShipmentItemOutcome[],
    outcome_vendor_credits: (raw.outcome_vendor_credits ?? []) as ShipmentOutcomeVendorCredit[],
    batch_code_list: (raw.batch_code_list as BatchCodeList | null) ?? null,
    batch_code_items: (raw.batch_code_items ?? []) as BatchCodeItem[],
    ap_bills: raw.ap_bills,
    ap_issue_parties: raw.ap_issue_parties,
    ap_fx: parseShipmentApFxSnapshot(raw.ap_fx),
  };
};

const stampShipmentLandedCosts = async (shipmentId: number): Promise<void> => {
  const { error } = await db.rpc('stamp_global_shipment_landed_costs', {
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
};

const getById = async (id: number): Promise<GlobalShipment> => {
  const { data, error } = await db
    .from('global_shipments')
    .select(
      '*, progress_flow:shipment_progress_flows!global_shipments_progress_flow_id_fkey(*), progress_tag:tags!global_shipments_progress_tag_id_fkey(*)',
    )
    .eq('id', id)
    .single();

  if (error) {
    throw error;
  }

  const row = data as GlobalShipment & {
    progress_flow?: ShipmentProgressFlow | null;
    progress_tag?: (ShipmentProgressTag & { color?: string | null }) | null;
  };
  const tag = row.progress_tag;
  const flow = row.progress_flow;
  return applyShipmentApFx(
    normalizeShipment({
    ...row,
    progress_flow: flow?.id
      ? {
          id: flow.id,
          tenant_id: flow.tenant_id,
          name: flow.name,
          slug: flow.slug,
          is_active: flow.is_active,
          is_default: flow.is_default,
          created_at: flow.created_at,
        }
      : null,
    progress_tag: tag?.id
      ? {
          id: tag.id,
          name: tag.name,
          slug: tag.slug,
          group_name: tag.group_name ?? 'shipment_progress',
          sort_order: tag.sort_order ?? null,
          color: tag.color ?? null,
        }
      : null,
  }),
  );
};

const listInboundShipmentsWorkspace = async (
  tenantId: number,
  pageSize: number = 20,
  cursor: number | null = null,
  search?: string,
  status?: string,
  isArchived: boolean = false,
  vendorId?: number | null,
  cargoCompanyId?: number | null,
  includeReferenceData: boolean = true,
): Promise<InboundShipmentsWorkspaceResult> => {
  const { data, error } = await db.rpc('list_inbound_shipments_workspace', {
    p_tenant_id: tenantId,
    p_page_size: pageSize,
    p_cursor: cursor,
    p_search: search || null,
    p_status: status || null,
    p_is_archived: isArchived,
    p_vendor_id: vendorId ?? null,
    p_cargo_company_id: cargoCompanyId ?? null,
    p_include_reference_data: includeReferenceData,
  });

  if (error) throw error;

  const result = data as {
    data: GlobalShipment[];
    meta: {
      page_size: number;
      next_cursor: number | null;
      has_more: boolean;
      archived_total?: number;
    };
    vendors?: InboundShipmentListVendor[];
    cargo_companies?: InboundShipmentListCargoCompany[];
  };

  return {
    data: (result.data || []).map((row) =>
      normalizeShipment(row as GlobalShipment & Record<string, unknown>),
    ),
    meta: {
      pageSize: result.meta?.page_size || pageSize,
      nextCursor: result.meta?.next_cursor ?? null,
      hasMore: result.meta?.has_more === true,
      archivedTotal: result.meta?.archived_total ?? 0,
    },
    vendors: result.vendors ?? [],
    cargoCompanies: result.cargo_companies ?? [],
  };
};

const listPaginated = async (
  tenantId: number,
  pageSize: number = 20,
  cursor: number | null = null,
  search?: string,
  status?: string,
  isArchived: boolean = false,
  vendorId?: number | null,
  cargoCompanyId?: number | null,
): Promise<PaginatedResult<GlobalShipment>> => {
  const { data, error } = await db.rpc('list_global_shipments_paginated', {
    p_tenant_id: tenantId,
    p_page_size: pageSize,
    p_cursor: cursor,
    p_search: search || null,
    p_status: status || null,
    p_is_archived: isArchived,
    p_vendor_id: vendorId ?? null,
    p_cargo_company_id: cargoCompanyId ?? null,
  });

  if (error) {
    throw error;
  }

  const result = data as {
    data: GlobalShipment[];
    meta: {
      page_size: number;
      next_cursor: number | null;
      has_more: boolean;
      archived_total?: number;
    };
  };

  return {
    data: (result.data || []).map((row) =>
      normalizeShipment(row as GlobalShipment & Record<string, unknown>),
    ),
    meta: {
      pageSize: result.meta?.page_size || pageSize,
      nextCursor: result.meta?.next_cursor ?? null,
      hasMore: result.meta?.has_more === true,
      archivedTotal: result.meta?.archived_total ?? 0,
    },
  };
};

const archiveShipment = async (id: number): Promise<GlobalShipment> => {
  const { data, error } = await db.rpc('archive_shipment', { p_id: id });
  if (error) throw error;
  return normalizeShipment(data as GlobalShipment & Record<string, unknown>);
};

const unarchiveShipment = async (id: number): Promise<GlobalShipment> => {
  const { data, error } = await db.rpc('unarchive_shipment', { p_id: id });
  if (error) throw error;
  return normalizeShipment(data as GlobalShipment & Record<string, unknown>);
};

const purgeArchivedShipment = async (id: number): Promise<void> => {
  const { error } = await db.rpc('purge_archived_shipment', { p_id: id });
  if (error) throw error;
};

const deleteShipment = async (id: number): Promise<void> => {
  const { error } = await db.from('global_shipments').delete().eq('id', id);
  if (error) throw error;
};

const createShipment = async (
  tenantId: number,
  payload: {
    name: string;
    type: 'international' | 'local' | 'transfer';
    shipment_purchase_currency_id: number | null;
    shipment_cost_currency_id: number | null;
  },
): Promise<GlobalShipment> => {
  const draft = await createShipmentDraft(tenantId, {
    name: payload.name,
    type: payload.type,
  });

  if (
    payload.shipment_purchase_currency_id == null &&
    payload.shipment_cost_currency_id == null
  ) {
    return draft;
  }

  return updateShipment(draft.id, {
    shipment_purchase_currency_id: payload.shipment_purchase_currency_id,
    shipment_cost_currency_id: payload.shipment_cost_currency_id,
  });
};

const createShipmentDraft = async (
  tenantId: number,
  payload: {
    name: string;
    type: 'international' | 'local' | 'transfer';
    vendor_id?: number | null;
    cargo_company_id?: number | null;
  },
): Promise<GlobalShipment> => {
  const { data, error } = await db.rpc('create_shipment_draft', {
    p_tenant_id: tenantId,
    p_name: payload.name.trim(),
    p_type: payload.type,
    p_vendor_id: payload.vendor_id ?? null,
    p_cargo_company_id: payload.cargo_company_id ?? null,
  });

  if (error) throw error;
  return normalizeShipment(data as GlobalShipment & Record<string, unknown>);
};

const updateShipment = async (
  id: number,
  payload: Partial<Omit<GlobalShipment, 'id' | 'created_at' | 'updated_at' | 'tenant_id'>>,
): Promise<GlobalShipment> => {
  const { data, error } = await db
    .from('global_shipments')
    .update(payload)
    .eq('id', id)
    .select()
    .single();

  if (error) throw error;
  return normalizeShipment(data as GlobalShipment & Record<string, unknown>);
};

export interface UpdateShipmentDatesInput {
  flight_boarded_date: string | null;
  received_date: string | null;
  closed_at: string | null;
  bill_dates: Array<{ bill_id: number; invoice_date: string }>;
}

const updateShipmentDates = async (
  tenantId: number,
  shipmentId: number,
  input: UpdateShipmentDatesInput,
): Promise<void> => {
  const { error } = await supabase.rpc('update_shipment_report_dates', {
    p_tenant_id: tenantId,
    p_shipment_id: shipmentId,
    p_flight_boarded_date: input.flight_boarded_date ?? undefined,
    p_received_date: input.received_date ?? undefined,
    p_closed_at: input.closed_at ?? undefined,
    p_bill_dates: input.bill_dates as unknown as undefined,
  });

  if (error) throw error;
};

const lockShipmentCosts = async (shipmentId: number): Promise<GlobalShipment> => {
  const { data, error } = await db.rpc('lock_global_shipment_costs', {
    p_shipment_id: shipmentId,
  });

  if (error) throw error;
  return normalizeShipment(data as GlobalShipment & Record<string, unknown>);
};

const listShipmentItems = async (shipmentId: number): Promise<GlobalShipmentItem[]> => {
  const { data, error } = await db
    .from('global_shipment_items')
    .select('*, products(image_url)')
    .eq('shipment_id', shipmentId)
    .order('sort_order', { ascending: true })
    .order('id', { ascending: true });

  if (error) throw error;
  return ((data as Array<GlobalShipmentItem & { products?: { image_url?: string | null } | null }> | null) ?? []).map(
    ({ products, ...item }) => ({
      ...item,
      image_url: item.image_url?.trim() || products?.image_url?.trim() || null,
    }),
  );
};

const listShipmentItemsBatch = async (
  shipmentIds: number[],
): Promise<
  Record<
    number,
    Array<{
      id: number;
      purchase_price: number;
      product_weight: number;
      package_weight: number;
      ordered_quantity: number;
      landed_cost_bdt: number | null;
    }>
  >
> => {
  if (!shipmentIds.length) return {};
  const { data, error } = await db
    .from('global_shipment_items')
    .select(
      'id, shipment_id, purchase_price, product_weight, package_weight, ordered_quantity, landed_cost_bdt',
    )
    .in('shipment_id', shipmentIds)
    .order('sort_order', { ascending: true })
    .order('id', { ascending: true });

  if (error) throw error;

  const results: Record<
    number,
    Array<{
      id: number;
      purchase_price: number;
      product_weight: number;
      package_weight: number;
      ordered_quantity: number;
      landed_cost_bdt: number | null;
    }>
  > = {};
  for (const item of (data || []) as {
    id: number;
    shipment_id: number;
    purchase_price: number;
    product_weight: number;
    package_weight: number;
    ordered_quantity: number;
    landed_cost_bdt: number | null;
  }[]) {
    const sId = Number(item.shipment_id);
    if (!results[sId]) {
      results[sId] = [];
    }
    results[sId].push({
      id: Number(item.id),
      purchase_price: Number(item.purchase_price),
      product_weight: Number(item.product_weight),
      package_weight: Number(item.package_weight),
      ordered_quantity: Number(item.ordered_quantity),
      landed_cost_bdt:
        item.landed_cost_bdt == null ? null : Number(item.landed_cost_bdt),
    });
  }
  return results;
};

const updateShipmentItemsOrder = async (
  items: { id: number; sort_order: number }[],
): Promise<void> => {
  const { error } = await db.rpc('update_global_shipment_items_order', {
    p_items: items,
  });

  if (error) throw error;
};

export interface ApplyWeightBalanceAdjustment {
  item_id: number;
  package_weight: number;
}

export interface ApplyWeightBalanceRpcResult {
  estimated_kg: number;
  actual_kg: number;
  delta_kg: number;
}

const applyWeightBalance = async (
  shipmentId: number,
  adjustments: ApplyWeightBalanceAdjustment[],
): Promise<ApplyWeightBalanceRpcResult> => {
  const { data, error } = await db.rpc('apply_global_shipment_weight_balance', {
    p_shipment_id: shipmentId,
    p_adjustments: adjustments,
  });

  if (error) throw error;
  return data as ApplyWeightBalanceRpcResult;
};

export interface ShipmentSummaryKPIs {
  total_lines: number;
  total_ordered_quantity: number;
  total_received_quantity: number;
  packaging_weight_kg: number;
  cargo_weight_kg: number;
  boxes_received_weight_kg: number;
  boxes_shipping_weight_kg: number;
  boxes_count: number;
  purchase_currency_symbol: string;
  cost_currency_symbol: string;
  goods_purchase_total: number;
  cargo_purchase_total: number;
  total_purchase_amount: number;
  goods_cost_bdt: number;
  cargo_cost_bdt: number;
  total_landed_cost_bdt: number;
  avg_cost_per_unit_bdt: number;
  effective_exchange_rate: number | null;
  has_cargo_weight: boolean;
  has_product_invoice: boolean;
  weight_matched: boolean;
  purchase_matched: boolean;
  weight_delta_kg: number;
  purchase_delta_amount: number;
  matched_invoices_ratio: string;
  is_cost_finalized: boolean;
  is_stock_posted: boolean;
  is_costs_locked: boolean;
}

const getShipmentSummary = async (
  shipmentId: number,
  preload?: {
    shipment?: GlobalShipment;
    items?: GlobalShipmentItem[];
    cost_entries?: GlobalShipmentCostEntry[];
    boxes?: GlobalShipmentBox[];
    apFx?: ReturnType<typeof parseShipmentApFxSnapshot>;
  },
): Promise<ShipmentSummaryKPIs> => {
  let shipment = preload?.shipment;
  let items = preload?.items;
  let costEntries = preload?.cost_entries;
  let boxes = preload?.boxes;
  let apFx = preload?.apFx ?? null;

  if (!shipment || !items || !costEntries || !boxes) {
    const overview = await getShipmentOverviewDetails(shipmentId);
    shipment = shipment ?? overview.shipment;
    items = items ?? overview.items;
    costEntries = costEntries ?? overview.cost_entries;
    boxes = boxes ?? overview.boxes;
    apFx = apFx ?? overview.ap_fx;
  }

  const totalLines = items.length;
  const totalOrderedQty = items.reduce((sum, it) => sum + (Number(it.ordered_quantity) || 0), 0);
  const totalReceivedQty = items.reduce((sum, it) => sum + (Number(it.received_quantity) || 0), 0);
  const packagingWeightKg = items.reduce(
    (sum, it) => sum + (Number(it.ordered_quantity) || 0) * (Number(it.package_weight) || 0),
    0,
  );
  const boxesReceivedKg = boxes.reduce((sum, b) => sum + (Number(b.received_weight) || 0), 0);
  const boxesShippingKg = boxes.reduce((sum, b) => sum + (Number(b.shipping_weight) || 0), 0);
  const cargoWeightKg = Number(shipment.total_weight_kg ?? shipment.received_weight) || 0;
  const hasCargoWeight = cargoWeightKg > 0;

  const costingShipment = costingShipmentForPreview(
    shipment,
    costEntries as any,
    apFx,
    items,
  );
  const costSummary = calculateShipmentCostSummary(costingShipment, items);

  const productCostEntriesTotal = sumProductEntryAmount(costEntries as any);
  const hasProductInvoice = productCostEntriesTotal > 0;

  const weightDeltaKg = Math.round(Math.abs(packagingWeightKg - cargoWeightKg) * 100) / 100;
  const purchaseDeltaAmount =
    Math.round(Math.abs(productCostEntriesTotal - costSummary.goodsPurchase) * 100) / 100;

  const weightMatched = hasCargoWeight && weightDeltaKg <= 0.01;
  const purchaseMatched = hasProductInvoice && purchaseDeltaAmount <= 0.05;

  let matchCount = 0;
  if (weightMatched) matchCount++;
  if (purchaseMatched) matchCount++;

  const avgCost = totalOrderedQty > 0 ? costSummary.totalCost / totalOrderedQty : 0;

  return {
    total_lines: totalLines,
    total_ordered_quantity: totalOrderedQty,
    total_received_quantity: totalReceivedQty,
    packaging_weight_kg: Math.round(packagingWeightKg * 100) / 100,
    cargo_weight_kg: Math.round(cargoWeightKg * 100) / 100,
    boxes_received_weight_kg: Math.round(boxesReceivedKg * 100) / 100,
    boxes_shipping_weight_kg: Math.round(boxesShippingKg * 100) / 100,
    boxes_count: boxes.length,
    purchase_currency_symbol: '£',
    cost_currency_symbol: '৳',
    goods_purchase_total: costSummary.goodsPurchase,
    cargo_purchase_total: costSummary.cargoPurchase,
    total_purchase_amount: costSummary.totalPurchase,
    goods_cost_bdt: costSummary.goodsCost,
    cargo_cost_bdt: costSummary.cargoCost,
    total_landed_cost_bdt: costSummary.totalCost,
    avg_cost_per_unit_bdt: Math.round(avgCost * 100) / 100,
    effective_exchange_rate: costSummary.transactionRate,
    has_cargo_weight: hasCargoWeight,
    has_product_invoice: hasProductInvoice,
    weight_matched: weightMatched,
    purchase_matched: purchaseMatched,
    weight_delta_kg: weightDeltaKg,
    purchase_delta_amount: purchaseDeltaAmount,
    matched_invoices_ratio: `${matchCount}/2`,
    is_cost_finalized: isShipmentStockPosted(shipment),
    is_stock_posted: isShipmentStockPosted(shipment),
    is_costs_locked: isShipmentCostsLocked(shipment),
  };
};

export interface ApplyPurchaseBalanceAdjustment {
  item_id: number;
  purchase_price: number;
}

export interface ApplyPurchaseBalanceRpcResult {
  estimated_total: number;
  actual_total: number;
  delta_total: number;
}

const applyPurchaseBalance = async (
  shipmentId: number,
  adjustments: ApplyPurchaseBalanceAdjustment[],
): Promise<ApplyPurchaseBalanceRpcResult> => {
  const { data, error } = await db.rpc('apply_global_shipment_purchase_balance', {
    p_shipment_id: shipmentId,
    p_adjustments: adjustments,
  });

  if (error) throw error;
  return data as ApplyPurchaseBalanceRpcResult;
};

export type CreateShipmentItemResult = {
  item: GlobalShipmentItem;
  orderedOutcome: ShipmentItemOutcome;
};

const createShipmentItem = async (
  payload: Omit<GlobalShipmentItem, 'id' | 'created_at' | 'updated_at'>,
): Promise<CreateShipmentItemResult> => {
  const { shipment_id, ...itemFields } = payload;
  const { data, error } = await db.rpc('add_global_shipment_item', {
    p_shipment_id: shipment_id,
    p_item: itemFields as Record<string, unknown>,
  });

  if (error) throw error;
  const body = data as { item: GlobalShipmentItem; ordered_outcome: ShipmentItemOutcome };
  return {
    item: body.item,
    orderedOutcome: body.ordered_outcome,
  };
};

export type UpdateShipmentItemResult = {
  items: GlobalShipmentItem[];
  orderedOutcome: ShipmentItemOutcome | null;
  item: GlobalShipmentItem;
};

const updateShipmentItem = async (
  id: number,
  payload: Partial<Omit<GlobalShipmentItem, 'id' | 'created_at' | 'updated_at' | 'shipment_id'>>,
): Promise<UpdateShipmentItemResult> => {
  const { data, error } = await db.rpc('update_global_shipment_item', {
    p_item_id: id,
    p_patch: payload as Record<string, unknown>,
  });

  if (error) throw error;
  const body = data as {
    items: GlobalShipmentItem[] | null;
    ordered_outcome: ShipmentItemOutcome | null;
  };
  const items = body.items ?? [];
  const item = items.find((row) => row.id === id);
  if (!item) {
    throw new Error('Updated shipment item not found in response');
  }
  return {
    items,
    orderedOutcome: body.ordered_outcome ?? null,
    item,
  };
};

const createShipmentItemsBulk = async (
  shipmentId: number,
  items: Omit<GlobalShipmentItem, 'id' | 'created_at' | 'updated_at'>[],
): Promise<GlobalShipmentItem[]> => {
  if (items.length === 0) return [];
  const { data, error } = await db.rpc('bulk_add_global_shipment_items', {
    p_shipment_id: shipmentId,
    p_items: items as any,
  });

  if (error) throw error;
  return (data as GlobalShipmentItem[] | null) ?? [];
};

const updateShipmentItemsBulk = async (
  shipmentId: number,
  updates: Array<{
    id: number;
    payload: Partial<
      Omit<GlobalShipmentItem, 'id' | 'created_at' | 'updated_at' | 'shipment_id'>
    >;
  }>,
): Promise<GlobalShipmentItem[]> => {
  if (updates.length === 0) return [];
  const formattedUpdates = updates.map((u) => ({
    id: u.id,
    ...u.payload,
  }));

  const { data, error } = await db.rpc('bulk_update_global_shipment_items', {
    p_shipment_id: shipmentId,
    p_updates: formattedUpdates as any,
  });

  if (error) throw error;
  return (data as GlobalShipmentItem[] | null) ?? [];
};

const deleteShipmentItem = async (id: number): Promise<void> => {
  const { error } = await db.from('global_shipment_items').delete().eq('id', id);
  if (error) throw error;
};

const deleteShipmentItemsBulk = async (
  shipmentId: number,
  ids: number[],
): Promise<number> => {
  if (ids.length === 0) return 0;
  const { data, error } = await supabase.rpc('bulk_delete_global_shipment_items', {
    p_shipment_id: shipmentId,
    p_item_ids: ids,
  });
  if (error) throw error;
  return Number(data) || 0;
};

const checkShipmentInvoiceReferences = async (shipmentId: number): Promise<string[]> => {
  const { data, error } = await db.rpc('check_shipment_bill_references', {
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
  return Array.isArray(data) ? (data as string[]) : [];
};

const checkShipmentStockReferences = async (shipmentId: number): Promise<boolean> => {
  // First get all items of this shipment
  const items = await listShipmentItems(shipmentId);
  if (!items.length) return false;

  const itemIds = items.map((i) => i.id);
  const { data, error } = await db
    .from('global_stocks')
    .select('id')
    .in('shipment_item_id', itemIds)
    .limit(1);

  if (error) throw error;
  return (data && data.length > 0) || false;
};

const checkShipmentItemStockReferences = async (itemId: number): Promise<boolean> => {
  const { data, error } = await db
    .from('global_stocks')
    .select('id')
    .eq('shipment_item_id', itemId)
    .limit(1);

  if (error) throw error;
  return (data && data.length > 0) || false;
};

export interface FinalizeShipmentStockRow {
  shipment_item_id: number;
  stock_type_id?: number;
  availability?: 'sellable' | 'held' | 'unsellable';
  quantity: number;
  is_usable?: boolean;
  location_id?: number | null;
}

export interface FinalizeShipmentResult {
  shipment_id: number;
  items_stamped: number;
  stock_rows_posted: number;
  stock_ready: boolean;
  wallet_posted: boolean;
  movement_id?: number;
}

export interface PostShipmentOutcomeStockRow {
  outcome_id?: number;
  shipment_item_id?: number;
  location_id?: number | null;
}

export interface PostShipmentOutcomeStockResult {
  shipment_id: number;
  items_stamped: number;
  stock_rows_posted: number;
  stock_ready: boolean;
  movement_id?: number;
}

const postShipmentOutcomeStock = async (
  shipmentId: number,
  stockRows?: PostShipmentOutcomeStockRow[] | null,
): Promise<PostShipmentOutcomeStockResult> => {
  const { data, error } = await db.rpc('post_shipment_outcome_stock', {
    p_shipment_id: shipmentId,
    p_stock_rows: stockRows ?? null,
  });
  if (error) throw error;
  return data as PostShipmentOutcomeStockResult;
};

const restampShipmentOnHand = async (
  shipmentId: number,
  outcomeId?: number,
): Promise<void> => {
  const { error } = await db.rpc('restamp_global_shipment_on_hand', {
    p_shipment_id: shipmentId,
    p_outcome_id: outcomeId ?? null,
  });
  if (error) throw error;
};

export interface ApplyShipmentOutcomeVendorDiscountResult {
  mode: 'record';
  id: number;
  shipment_id: number;
  outcome_id: number;
  quantity: number;
  previous_purchase_price: number;
  new_purchase_price: number;
  credit_amount: number;
  credit_note_id?: number | null;
  credit_note_no?: string | null;
  credit_note_status?: string | null;
}

export interface ShipmentOutcomeVendorCredit {
  id: number;
  shipment_id: number;
  shipment_item_id: number;
  outcome_id: number;
  quantity: number;
  previous_purchase_price: number;
  new_purchase_price: number;
  credit_amount: number;
  credit_note_id?: number | null;
  credit_note_no?: string | null;
  credit_note_status?: string | null;
  created_by_email: string | null;
  created_at: string;
  item_name: string;
}

const applyShipmentOutcomeVendorDiscount = async (
  shipmentId: number,
  sourceOutcomeId: number,
  quantity: number,
  newPurchasePrice: number,
): Promise<ApplyShipmentOutcomeVendorDiscountResult> => {
  const { data, error } = await db.rpc('apply_shipment_outcome_vendor_discount', {
    p_shipment_id: shipmentId,
    p_source_outcome_id: sourceOutcomeId,
    p_quantity: quantity,
    p_new_purchase_price: newPurchasePrice,
  });
  if (error) throw error;
  return data as ApplyShipmentOutcomeVendorDiscountResult;
};

const listShipmentOutcomeVendorCredits = async (
  shipmentId: number,
): Promise<ShipmentOutcomeVendorCredit[]> => {
  const { data, error } = await db.rpc('list_shipment_outcome_vendor_credits', {
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
  return (data as ShipmentOutcomeVendorCredit[] | null) ?? [];
};

const deleteShipmentOutcomeVendorCredit = async (creditId: number): Promise<void> => {
  const { error } = await db.rpc('delete_shipment_outcome_vendor_credit', {
    p_credit_id: creditId,
  });
  if (error) throw error;
};

export interface OutcomeOnHandSnapshot {
  byOutcomeId: Record<number, number>;
  byShipmentItemId: Record<number, number>;
}

const sumOutcomeOnHandByShipmentItemIds = async (
  shipmentItemIds: number[],
): Promise<OutcomeOnHandSnapshot> => {
  if (shipmentItemIds.length === 0) {
    return { byOutcomeId: {}, byShipmentItemId: {} };
  }
  const { data, error } = await db
    .from('global_stocks')
    .select('shipment_item_id, outcome_id, quantity')
    .in('shipment_item_id', shipmentItemIds);
  if (error) throw error;
  const byOutcomeId: Record<number, number> = {};
  const byShipmentItemId: Record<number, number> = {};
  for (const row of data ?? []) {
    const qty = Number(row.quantity ?? 0);
    const itemId = Number(row.shipment_item_id);
    if (itemId) {
      byShipmentItemId[itemId] = (byShipmentItemId[itemId] ?? 0) + qty;
    }
    const oid = Number(row.outcome_id);
    if (oid) {
      byOutcomeId[oid] = (byOutcomeId[oid] ?? 0) + qty;
    }
  }
  return { byOutcomeId, byShipmentItemId };
};

/** Stamp landed costs + optional stock post. Never posts wallet ledger. */
const finalizeShipment = async (
  shipmentId: number,
  stockRows?: FinalizeShipmentStockRow[] | null,
): Promise<FinalizeShipmentResult> => {
  const mapped: PostShipmentOutcomeStockRow[] | null =
    stockRows?.map((row) => ({
      shipment_item_id: row.shipment_item_id,
      location_id: row.location_id ?? null,
    })) ?? null;
  const data = await postShipmentOutcomeStock(shipmentId, mapped);
  return {
    shipment_id: data.shipment_id,
    items_stamped: data.items_stamped,
    stock_rows_posted: data.stock_rows_posted,
    stock_ready: data.stock_ready === true,
    wallet_posted: false,
    movement_id: data.movement_id,
  };
};

const normalizeProgressTag = (t: Record<string, unknown>): ShipmentProgressTag => ({
  id: t.id as number,
  name: t.name as string,
  slug: t.slug as string,
  group_name: (t.group_name as string | null) ?? 'shipment_progress',
  sort_order: (t.sort_order as number | null) ?? null,
  color: (t.color as string | null) ?? null,
  is_active: (t.is_active as boolean | undefined) ?? true,
});

const normalizeProgressFlow = (row: Record<string, unknown>): ShipmentProgressFlow => ({
  id: row.id as number,
  tenant_id: row.tenant_id as number,
  name: row.name as string,
  slug: row.slug as string,
  is_active: (row.is_active as boolean | undefined) ?? true,
  is_default: (row.is_default as boolean | undefined) ?? false,
  created_at: row.created_at as string | undefined,
  stage_count: row.stage_count as number | undefined,
});

const normalizeProgressFlowStage = (
  row: Record<string, unknown>,
): ShipmentProgressFlowStage => ({
  flow_stage_id: row.flow_stage_id as number,
  flow_id: row.flow_id as number,
  tag_id: row.tag_id as number,
  sort_order: row.sort_order as number,
  name: row.name as string,
  slug: row.slug as string,
  color: (row.color as string | null) ?? null,
  is_active: (row.is_active as boolean | undefined) ?? true,
});

const ensureShipmentProgressTags = async (tenantId: number): Promise<ShipmentProgressTag[]> => {
  const { data, error } = await db.rpc('ensure_shipment_progress_tags', {
    p_tenant_id: tenantId,
  });
  if (error) throw error;
  return ((data as Record<string, unknown>[] | null) ?? []).map(normalizeProgressTag);
};

const setShipmentProgressTag = async (
  shipmentId: number,
  tagId: number | null,
): Promise<ShipmentProgressTag | null> => {
  const { data, error } = await db.rpc('set_shipment_progress_stage', {
    p_shipment_id: shipmentId,
    p_tag_id: tagId,
  });
  if (error) throw error;
  const result = data as { progress_tag?: ShipmentProgressTag | null };
  return result?.progress_tag ?? null;
};

export interface ReturnShipmentItemQty {
  shipment_item_id: number;
  quantity: number;
}

export interface ReturnShipmentToVendorResult {
  shipment_id: number;
  outcome: string;
  return_processed: boolean;
}

const returnShipmentToVendor = async (
  shipmentId: number,
  itemsQty: ReturnShipmentItemQty[],
  outcome: 'cash_refund' | 'store_credit',
): Promise<ReturnShipmentToVendorResult> => {
  const { data, error } = await db.rpc('return_shipment_to_vendor', {
    p_shipment_id: shipmentId,
    p_items_qty: itemsQty,
    p_outcome: outcome,
  });
  if (error) throw error;
  return data as ReturnShipmentToVendorResult;
};

const generateTrackingToken = async (shipmentId: number): Promise<string> => {
  const { data, error } = await db.rpc('generate_shipment_tracking_token', {
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
  return data as string;
};

const revokeTrackingToken = async (shipmentId: number): Promise<void> => {
  const { error } = await db.rpc('revoke_shipment_tracking_token', {
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
};

const listShipmentProgressFlows = async (
  tenantId: number,
  includeArchived = false,
): Promise<ShipmentProgressFlow[]> => {
  const { data, error } = await db.rpc('list_shipment_progress_flows', {
    p_tenant_id: tenantId,
    p_include_archived: includeArchived,
  });
  if (error) throw error;
  return ((data as Record<string, unknown>[] | null) ?? []).map(normalizeProgressFlow);
};

const createShipmentProgressFlow = async (
  tenantId: number,
  name: string,
): Promise<ShipmentProgressFlow> => {
  const { data, error } = await db.rpc('create_shipment_progress_flow', {
    p_tenant_id: tenantId,
    p_name: name,
  });
  if (error) throw error;
  return normalizeProgressFlow(data as Record<string, unknown>);
};

const updateShipmentProgressFlow = async (
  flowId: number,
  name: string,
): Promise<ShipmentProgressFlow> => {
  const { data, error } = await db.rpc('update_shipment_progress_flow', {
    p_flow_id: flowId,
    p_name: name,
  });
  if (error) throw error;
  return normalizeProgressFlow(data as Record<string, unknown>);
};

const archiveShipmentProgressFlow = async (
  flowId: number,
  archive: boolean,
): Promise<ShipmentProgressFlow> => {
  const { data, error } = await db.rpc('archive_shipment_progress_flow', {
    p_flow_id: flowId,
    p_archive: archive,
  });
  if (error) throw error;
  return normalizeProgressFlow(data as Record<string, unknown>);
};

const setDefaultShipmentProgressFlow = async (
  flowId: number,
): Promise<ShipmentProgressFlow> => {
  const { data, error } = await db.rpc('set_default_shipment_progress_flow', {
    p_flow_id: flowId,
  });
  if (error) throw error;
  return normalizeProgressFlow(data as Record<string, unknown>);
};

const listShipmentProgressFlowStages = async (
  flowId: number,
  includeArchived = true,
): Promise<ShipmentProgressFlowStage[]> => {
  const { data, error } = await db.rpc('list_shipment_progress_flow_stages', {
    p_flow_id: flowId,
    p_include_archived: includeArchived,
  });
  if (error) throw error;
  return ((data as Record<string, unknown>[] | null) ?? []).map(normalizeProgressFlowStage);
};

const createShipmentProgressFlowStage = async (
  flowId: number,
  name: string,
  color?: string | null,
  sortOrder?: number | null,
): Promise<ShipmentProgressFlowStage> => {
  const { data, error } = await db.rpc('create_shipment_progress_flow_stage', {
    p_flow_id: flowId,
    p_name: name,
    p_color: color ?? '#64748b',
    p_sort_order: sortOrder ?? null,
  });
  if (error) throw error;
  const rows = (data as Record<string, unknown>[] | null) ?? [];
  return normalizeProgressFlowStage(rows[0] ?? {});
};

const updateShipmentProgressFlowStage = async (
  flowStageId: number,
  fields: { name?: string; color?: string | null },
): Promise<ShipmentProgressFlowStage> => {
  const { data, error } = await db.rpc('update_shipment_progress_flow_stage', {
    p_flow_stage_id: flowStageId,
    p_name: fields.name ?? null,
    p_color: fields.color ?? null,
  });
  if (error) throw error;
  const rows = (data as Record<string, unknown>[] | null) ?? [];
  return normalizeProgressFlowStage(rows[0] ?? {});
};

const archiveShipmentProgressFlowStage = async (
  flowStageId: number,
  archive: boolean,
): Promise<ShipmentProgressFlowStage> => {
  const { data, error } = await db.rpc('archive_shipment_progress_flow_stage', {
    p_flow_stage_id: flowStageId,
    p_archive: archive,
  });
  if (error) throw error;
  const rows = (data as Record<string, unknown>[] | null) ?? [];
  return normalizeProgressFlowStage(rows[0] ?? {});
};

const reorderShipmentProgressFlowStages = async (
  flowId: number,
  flowStageIds: number[],
): Promise<void> => {
  const { error } = await db.rpc('reorder_shipment_progress_flow_stages', {
    p_flow_id: flowId,
    p_flow_stage_ids: flowStageIds,
  });
  if (error) throw error;
};

const setShipmentProgressFlow = async (
  shipmentId: number,
  flowId: number,
): Promise<{ shipment_id: number; progress_flow_id: number }> => {
  const { data, error } = await db.rpc('set_shipment_progress_flow', {
    p_shipment_id: shipmentId,
    p_flow_id: flowId,
  });
  if (error) throw error;
  return data as { shipment_id: number; progress_flow_id: number };
};

const listShipmentProgressTags = async (
  tenantId: number,
  includeArchived = false,
): Promise<ShipmentProgressTag[]> => {
  const { data, error } = await db.rpc('list_shipment_progress_tags', {
    p_tenant_id: tenantId,
    p_include_archived: includeArchived,
  });
  if (error) throw error;
  return ((data as Record<string, unknown>[] | null) ?? []).map(normalizeProgressTag);
};

const createShipmentProgressTag = async (
  tenantId: number,
  name: string,
  color?: string | null,
  sortOrder?: number | null,
): Promise<ShipmentProgressTag> => {
  const { data, error } = await db.rpc('create_shipment_progress_tag', {
    p_tenant_id: tenantId,
    p_name: name,
    p_color: color ?? '#64748b',
    p_sort_order: sortOrder ?? null,
  });
  if (error) throw error;
  return normalizeProgressTag(data as Record<string, unknown>);
};

const updateShipmentProgressTag = async (
  tagId: number,
  fields: { name?: string; color?: string; sort_order?: number },
): Promise<ShipmentProgressTag> => {
  const { data, error } = await db.rpc('update_shipment_progress_tag', {
    p_tag_id: tagId,
    p_name: fields.name ?? null,
    p_color: fields.color ?? null,
    p_sort_order: fields.sort_order ?? null,
  });
  if (error) throw error;
  return normalizeProgressTag(data as Record<string, unknown>);
};

const archiveShipmentProgressTag = async (
  tagId: number,
  archive: boolean,
): Promise<ShipmentProgressTag> => {
  const { data, error } = await db.rpc('archive_shipment_progress_tag', {
    p_tag_id: tagId,
    p_archive: archive,
  });
  if (error) throw error;
  return normalizeProgressTag(data as Record<string, unknown>);
};

export type ShipmentOutcomeKind = 'sellable' | 'unsellable';
export type ShipmentOutcomeReason =
  | 'ordered'
  | 'general'
  | 'vendor_discount'
  | 'missing'
  | 'damaged'
  | 'other';

export interface ShipmentItemOutcome {
  id: number;
  tenant_id: number;
  shipment_item_id: number;
  quantity: number;
  kind: ShipmentOutcomeKind;
  reason: ShipmentOutcomeReason;
  purchase_price: number;
  cost: number | null;
  description: string | null;
  batch_label: string | null;
}

const listShipmentItemOutcomes = async (
  shipmentItemIds: number[],
): Promise<ShipmentItemOutcome[]> => {
  if (shipmentItemIds.length === 0) return [];
  const { data, error } = await db
    .from('global_shipment_item_outcomes')
    .select('*')
    .in('shipment_item_id', shipmentItemIds)
    .order('id', { ascending: true });
  if (error) throw error;
  return (data as ShipmentItemOutcome[] | null) ?? [];
};

const createShipmentItemOutcomesBulk = async (
  rows: Array<{
    tenant_id: number;
    shipment_item_id: number;
    quantity: number;
    kind: ShipmentOutcomeKind;
    reason: ShipmentOutcomeReason;
    purchase_price: number;
    cost?: number | null;
  }>,
): Promise<ShipmentItemOutcome[]> => {
  if (rows.length === 0) return [];
  const { data, error } = await db
    .from('global_shipment_item_outcomes')
    .insert(rows)
    .select();
  if (error) throw error;
  return (data as ShipmentItemOutcome[] | null) ?? [];
};

const createShipmentItemOutcome = async (payload: {
  tenant_id: number;
  shipment_item_id: number;
  quantity: number;
  kind: ShipmentOutcomeKind;
  reason: ShipmentOutcomeReason;
  purchase_price: number;
  cost?: number | null;
}): Promise<ShipmentItemOutcome> => {
  const rows = await createShipmentItemOutcomesBulk([payload]);
  const created = rows[0];
  if (!created) throw new Error('Could not add outcome');
  return created;
};

const ensureReceivedGeneralOutcomes = async (
  tenantId: number,
  items: Array<{
    id: number;
    ordered_quantity: number;
    purchase_price: number;
    landed_cost_bdt?: number | null;
  }>,
): Promise<ShipmentItemOutcome[]> => {
  if (items.length === 0) return [];
  const existing = await listShipmentItemOutcomes(items.map((item) => item.id));
  const hasGeneral = new Set(
    existing.filter((row) => row.reason === 'general').map((row) => row.shipment_item_id),
  );
  const toInsert = items
    .filter((item) => !hasGeneral.has(item.id))
    .map((item) => ({
      tenant_id: tenantId,
      shipment_item_id: item.id,
      quantity: item.ordered_quantity,
      kind: 'sellable' as const,
      reason: 'general' as const,
      purchase_price: Number(item.purchase_price) || 0,
      cost: item.landed_cost_bdt ?? null,
    }));
  return createShipmentItemOutcomesBulk(toInsert);
};

const updateShipmentItemOutcome = async (
  id: number,
  payload: Partial<Pick<ShipmentItemOutcome, 'quantity' | 'kind' | 'reason' | 'purchase_price' | 'cost' | 'description'>>,
  options?: { shipmentId?: number; restampOnHand?: boolean },
): Promise<ShipmentItemOutcome> => {
  const { data, error } = await db
    .from('global_shipment_item_outcomes')
    .update(payload)
    .eq('id', id)
    .select()
    .single();
  if (error) throw error;
  const updated = data as ShipmentItemOutcome;
  if (options?.restampOnHand !== false && options?.shipmentId != null) {
    if (
      payload.purchase_price !== undefined ||
      payload.cost !== undefined ||
      payload.quantity !== undefined ||
      payload.kind !== undefined
    ) {
      await restampShipmentOnHand(options.shipmentId, id);
    }
  }
  return updated;
};

const deleteShipmentItemOutcome = async (id: number): Promise<void> => {
  const { error } = await db.from('global_shipment_item_outcomes').delete().eq('id', id);
  if (error) throw error;
};

const reorderShipmentProgressTags = async (
  tenantId: number,
  tagIds: number[],
): Promise<void> => {
  const { error } = await db.rpc('reorder_shipment_progress_tags', {
    p_tenant_id: tenantId,
    p_tag_ids: tagIds,
  });
  if (error) throw error;
};

export interface ShipmentsDashboardSummary {
  draft: number;
  in_transit: number;
  total: number;
}

const getShipmentsDashboardSummary = async (
  tenantId: number,
): Promise<ShipmentsDashboardSummary> => {
  const { data, error } = await db.rpc('rpc_shipments_dashboard_summary', {
    p_tenant_id: tenantId,
  });
  if (error) throw error;
  const row = (data ?? {}) as Record<string, unknown>;
  return {
    draft: Number(row.draft ?? 0),
    in_transit: Number(row.in_transit ?? 0),
    total: Number(row.total ?? 0),
  };
};

export const globalShipmentRepository = {
  getById,
  getShipmentOverviewDetails,
  getShipmentsDashboardSummary,
  listInboundShipmentsWorkspace,
  listPaginated,
  createShipment,
  createShipmentDraft,
  updateShipment,
  updateShipmentDates,
  lockShipmentCosts,
  archiveShipment,
  unarchiveShipment,
  purgeArchivedShipment,
  deleteShipment,
  listShipmentItems,
  listShipmentItemOutcomes,
  createShipmentItemOutcome,
  createShipmentItemOutcomesBulk,
  ensureReceivedGeneralOutcomes,
  updateShipmentItemOutcome,
  deleteShipmentItemOutcome,
  listShipmentItemsBatch,
  createShipmentItem,
  createShipmentItemsBulk,
  updateShipmentItem,
  updateShipmentItemsBulk,
  deleteShipmentItem,
  deleteShipmentItemsBulk,
  checkShipmentStockReferences,
  checkShipmentItemStockReferences,
  checkShipmentInvoiceReferences,
  updateShipmentItemsOrder,
  applyWeightBalance,
  applyPurchaseBalance,
  finalizeShipment,
  postShipmentOutcomeStock,
  restampShipmentOnHand,
  applyShipmentOutcomeVendorDiscount,
  listShipmentOutcomeVendorCredits,
  deleteShipmentOutcomeVendorCredit,
  sumOutcomeOnHandByShipmentItemIds,
  ensureShipmentProgressTags,
  setShipmentProgressTag,
  listShipmentProgressTags,
  createShipmentProgressTag,
  updateShipmentProgressTag,
  archiveShipmentProgressTag,
  reorderShipmentProgressTags,
  generateTrackingToken,
  revokeTrackingToken,
  listShipmentProgressFlows,
  createShipmentProgressFlow,
  updateShipmentProgressFlow,
  archiveShipmentProgressFlow,
  setDefaultShipmentProgressFlow,
  listShipmentProgressFlowStages,
  createShipmentProgressFlowStage,
  updateShipmentProgressFlowStage,
  archiveShipmentProgressFlowStage,
  reorderShipmentProgressFlowStages,
  setShipmentProgressFlow,
  returnShipmentToVendor,
  getShipmentSummary,
  stampShipmentLandedCosts,
};

