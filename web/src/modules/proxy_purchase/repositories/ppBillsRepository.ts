import { supabase } from 'src/boot/supabase';
import { parseLines } from './ppPurchaseRequestRepository';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import type { PpBillQuantitiesMap } from '../utils/ppBillQuantities';

export type PpApBillStatusFilter = 'all' | 'draft' | 'issued' | 'paid';
export type PpBillSideFilter = 'all' | 'ap' | 'ar' | 'cargo';

export type PpKernelBillListRow = {
  bill_id: number;
  kind: string;
  status: string;
  invoice_no: string | null;
  invoice_date: string | null;
  currency_code: string;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  note: string | null;
  store_host?: string | null;
  origin_order_number?: string | null;
  pp_supplier_group_id?: number | null;
  created_at: string;
  updated_at: string;
};

export type CreatePpApBillResult = {
  bill_id: number;
  invoice_no: string | null;
  status: string;
  kind: string;
  total_amount: number;
  due_amount: number;
  store_host?: string | null;
  pp_supplier_group_id?: number | null;
  shipping_fee?: number;
  tax_fee?: number;
  other_fee?: number;
};

export type PpApBillHeader = {
  bill_id: number;
  invoice_no: string | null;
  status: string;
  currency_code: string;
  note: string | null;
  invoice_date: string | null;
  due_date: string | null;
  total_amount: number;
  due_amount: number;
  store_host?: string | null;
  pp_supplier_group_id?: number | null;
  shipping_fee?: number;
  tax_fee?: number;
  other_fee?: number;
};

export type PpApExtrasSummaryRow = {
  ap_bill_id: number;
  invoice_no: string | null;
  status: string;
  currency_code: string;
  store_host: string | null;
  customer_count: number;
  existing_group_ar_bill_count: number;
  shipping_fee: number;
  tax_fee: number;
  other_fee: number;
  billed_shipping_fee: number;
  billed_tax_fee: number;
  billed_other_fee: number;
  remaining_shipping_fee: number;
  remaining_tax_fee: number;
  remaining_other_fee: number;
};

export type PpArApFeeAllocation = {
  ap_bill_id: number;
  shipping_fee: number;
  tax_fee: number;
  other_fee: number;
};

export type PpArStoreExtrasInput = {
  shippingFee?: number | null;
  taxFee?: number | null;
  otherFee?: number | null;
  applyProfitOnFees?: boolean;
  apFeeAllocations?: PpArApFeeAllocation[] | null;
};

export type PpArBillHeader = PpApBillHeader & {
  paid_amount?: number;
  profit_pct?: number | null;
  books_exchange_rate?: number | null;
  txn_currency_code?: string | null;
  apply_profit_on_fees?: boolean;
  pp_store_host?: string | null;
  pp_origin_order_number?: string | null;
  pp_ar_bill_group_key?: string | null;
  pp_is_group_charges_bill?: boolean;
};

export type PpArBillLineCreditInfo = {
  bill_line_id: number;
  description: string | null;
  quantity: number;
  unit_price: number;
  line_total: number;
  source_entity: string | null;
  source_id: string | null;
  credited_qty: number;
  remaining_qty: number;
};

export type PpArCreditNoteSummary = {
  bill_id: number;
  parent_bill_id: number | null;
  invoice_no: string | null;
  status: string;
  currency_code: string;
  total_amount: number;
  due_amount: number;
  note: string | null;
  created_at: string;
};

export type PpApBillBundle = {
  bill: PpApBillHeader;
  lines: PpOrderLine[];
  candidates: PpOrderLine[];
};

export type PpArBillBundle = {
  bill: PpArBillHeader;
  lines: PpOrderLine[];
  candidates: PpOrderLine[];
  ap_extras_summary: PpApExtrasSummaryRow[];
  bill_lines: PpArBillLineCreditInfo[];
  credit_notes: PpArCreditNoteSummary[];
};

export type PpArBillBundleSummary = {
  bundle_id: number;
  bundle_no: string | null;
  title: string | null;
  status: string;
};

export type PpArBillListRow = PpKernelBillListRow & {
  meta: Record<string, unknown>;
  counterparty_profile_id: number | null;
  pp_customer_group_id: number | null;
  customer_group_name: string | null;
  pp_store_host: string | null;
  pp_origin_order_number: string | null;
  pp_ar_bill_group_key: string | null;
  pp_is_group_charges_bill: boolean;
  bundles: PpArBillBundleSummary[];
};

export type PpArCargoBillDetail = {
  bill: {
    bill_id: number;
    kind: string;
    status: string;
    invoice_no: string | null;
    invoice_date: string | null;
    currency_code: string;
    total_amount: number;
    paid_amount: number;
    due_amount: number;
    note: string | null;
    meta: Record<string, unknown>;
    counterparty_profile_id: number | null;
    pp_customer_group_id: number | null;
    customer_group_name: string | null;
  };
  bundles: PpArBillBundleSummary[];
};

export type PpArCargoBillMutationResult = CreatePpApBillResult & {
  pp_customer_group_id?: number | null;
  weight_kg?: number;
  cargo_rate_per_kg?: number;
  txn_currency_code?: string;
  books_exchange_rate?: number;
};

export type PpArBillableLine = PpOrderLine & {
  ar_billable_qty: number;
};

export type UpdatePpApBillDraftResult = CreatePpApBillResult & {
  updated?: boolean;
};

function parseKernelBillRow(row: Record<string, unknown>): PpKernelBillListRow | null {
  const billId = typeof row.bill_id === 'number' ? row.bill_id : Number(row.bill_id);
  if (!Number.isFinite(billId)) return null;
  return {
    bill_id: billId,
    kind: typeof row.kind === 'string' ? row.kind : '',
    status: typeof row.status === 'string' ? row.status : '',
    invoice_no: typeof row.invoice_no === 'string' ? row.invoice_no : null,
    invoice_date: typeof row.invoice_date === 'string' ? row.invoice_date : null,
    currency_code: typeof row.currency_code === 'string' ? row.currency_code : 'BDT',
    total_amount: Number(row.total_amount ?? 0),
    paid_amount: Number(row.paid_amount ?? 0),
    due_amount: Number(row.due_amount ?? 0),
    note: typeof row.note === 'string' ? row.note : null,
    store_host: typeof row.store_host === 'string' ? row.store_host : null,
    origin_order_number:
      typeof row.origin_order_number === 'string' ? row.origin_order_number : null,
    pp_supplier_group_id:
      row.pp_supplier_group_id == null ? null : Number(row.pp_supplier_group_id),
    created_at: typeof row.created_at === 'string' ? row.created_at : '',
    updated_at: typeof row.updated_at === 'string' ? row.updated_at : '',
  };
}

function parseApBillHeader(row: Record<string, unknown>): PpApBillHeader | null {
  const billId = typeof row.bill_id === 'number' ? row.bill_id : Number(row.bill_id);
  if (!Number.isFinite(billId)) return null;
  return {
    bill_id: billId,
    invoice_no: typeof row.invoice_no === 'string' ? row.invoice_no : null,
    status: typeof row.status === 'string' ? row.status : '',
    currency_code: typeof row.currency_code === 'string' ? row.currency_code : 'BDT',
    note: typeof row.note === 'string' ? row.note : null,
    invoice_date: typeof row.invoice_date === 'string' ? row.invoice_date : null,
    due_date: typeof row.due_date === 'string' ? row.due_date : null,
    total_amount: Number(row.total_amount ?? 0),
    due_amount: Number(row.due_amount ?? 0),
    store_host: typeof row.store_host === 'string' ? row.store_host : null,
    pp_supplier_group_id:
      row.pp_supplier_group_id == null ? null : Number(row.pp_supplier_group_id),
    shipping_fee: Number(row.shipping_fee ?? 0),
    tax_fee: Number(row.tax_fee ?? 0),
    other_fee: Number(row.other_fee ?? 0),
  };
}

function parseApExtrasSummary(raw: unknown): PpApExtrasSummaryRow[] {
  if (!Array.isArray(raw)) return [];
  const out: PpApExtrasSummaryRow[] = [];
  for (const item of raw) {
    if (item == null || typeof item !== 'object') continue;
    const row = item as Record<string, unknown>;
    const apBillId = typeof row.ap_bill_id === 'number' ? row.ap_bill_id : Number(row.ap_bill_id);
    if (!Number.isFinite(apBillId)) continue;
    out.push({
      ap_bill_id: apBillId,
      invoice_no: typeof row.invoice_no === 'string' ? row.invoice_no : null,
      status: typeof row.status === 'string' ? row.status : '',
      currency_code: typeof row.currency_code === 'string' ? row.currency_code : '',
      store_host: typeof row.store_host === 'string' ? row.store_host : null,
      customer_count: Number(row.customer_count ?? 1),
      existing_group_ar_bill_count: Number(row.existing_group_ar_bill_count ?? 0),
      shipping_fee: Number(row.shipping_fee ?? 0),
      tax_fee: Number(row.tax_fee ?? 0),
      other_fee: Number(row.other_fee ?? 0),
      billed_shipping_fee: Number(row.billed_shipping_fee ?? 0),
      billed_tax_fee: Number(row.billed_tax_fee ?? 0),
      billed_other_fee: Number(row.billed_other_fee ?? 0),
      remaining_shipping_fee: Number(row.remaining_shipping_fee ?? 0),
      remaining_tax_fee: Number(row.remaining_tax_fee ?? 0),
      remaining_other_fee: Number(row.remaining_other_fee ?? 0),
    });
  }
  return out;
}

function parseArBillHeader(row: Record<string, unknown>): PpArBillHeader | null {
  const base = parseApBillHeader(row);
  if (!base) return null;
  const profit = row.profit_pct;
  const rate = row.books_exchange_rate;
  const txnCcy = row.txn_currency_code;
  return {
    ...base,
    profit_pct: profit == null || profit === '' ? null : Number(profit),
    books_exchange_rate: rate == null || rate === '' ? null : Number(rate),
    txn_currency_code: typeof txnCcy === 'string' ? txnCcy : null,
    apply_profit_on_fees: Boolean(row.apply_profit_on_fees ?? false),
  };
}

function parseApBillBundle(data: unknown): PpApBillBundle {
  if (data == null || typeof data !== 'object') {
    throw new Error('Invalid bill response.');
  }
  const root = data as Record<string, unknown>;
  const billRaw = root.bill;
  if (billRaw == null || typeof billRaw !== 'object') {
    throw new Error('Invalid bill response.');
  }
  const bill = parseApBillHeader(billRaw as Record<string, unknown>);
  if (!bill) throw new Error('Invalid bill response.');
  return {
    bill,
    lines: parseLines(root.lines),
    candidates: parseLines(root.candidates),
    ap_extras_summary: parseApExtrasSummary(root.ap_extras_summary),
  };
}

function parseArBillLineCreditInfos(raw: unknown): PpArBillLineCreditInfo[] {
  if (!Array.isArray(raw)) return [];
  return raw.map((item) => {
    const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
    return {
      bill_line_id: Number(r.bill_line_id ?? 0),
      description: typeof r.description === 'string' ? r.description : null,
      quantity: Number(r.quantity ?? 0),
      unit_price: Number(r.unit_price ?? 0),
      line_total: Number(r.line_total ?? 0),
      source_entity: typeof r.source_entity === 'string' ? r.source_entity : null,
      source_id: typeof r.source_id === 'string' ? r.source_id : null,
      credited_qty: Number(r.credited_qty ?? 0),
      remaining_qty: Number(r.remaining_qty ?? 0),
    };
  });
}

function parseArCreditNotes(raw: unknown): PpArCreditNoteSummary[] {
  if (!Array.isArray(raw)) return [];
  return raw.map((item) => {
    const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
    return {
      bill_id: Number(r.bill_id ?? 0),
      parent_bill_id: r.parent_bill_id == null ? null : Number(r.parent_bill_id),
      invoice_no: typeof r.invoice_no === 'string' ? r.invoice_no : null,
      status: typeof r.status === 'string' ? r.status : 'issued',
      currency_code: typeof r.currency_code === 'string' ? r.currency_code : 'BDT',
      total_amount: Number(r.total_amount ?? 0),
      due_amount: Number(r.due_amount ?? 0),
      note: typeof r.note === 'string' ? r.note : null,
      created_at: typeof r.created_at === 'string' ? r.created_at : '',
    };
  });
}

function parseArBillBundle(data: unknown): PpArBillBundle {
  if (data == null || typeof data !== 'object') {
    throw new Error('Invalid bill response.');
  }
  const root = data as Record<string, unknown>;
  const billRaw = root.bill;
  if (billRaw == null || typeof billRaw !== 'object') {
    throw new Error('Invalid bill response.');
  }
  const billObj = billRaw as Record<string, unknown>;
  const bill = parseArBillHeader(billObj);
  if (!bill) throw new Error('Invalid bill response.');
  bill.paid_amount = Number(billObj.paid_amount ?? 0);
  return {
    bill,
    lines: parseLines(root.lines),
    candidates: parseLines(root.candidates),
    ap_extras_summary: parseApExtrasSummary(root.ap_extras_summary),
    bill_lines: parseArBillLineCreditInfos(root.bill_lines),
    credit_notes: parseArCreditNotes(root.credit_notes),
  };
}

function parseCreateBillResult(data: unknown): CreatePpApBillResult {
  if (data == null || typeof data !== 'object') {
    throw new Error('Invalid create bill response.');
  }
  const row = data as Record<string, unknown>;
  const billId = typeof row.bill_id === 'number' ? row.bill_id : Number(row.bill_id);
  if (!Number.isFinite(billId)) {
    throw new Error('Invalid create bill response.');
  }
  return {
    bill_id: billId,
    invoice_no: typeof row.invoice_no === 'string' ? row.invoice_no : null,
    status: typeof row.status === 'string' ? row.status : 'draft',
    kind: typeof row.kind === 'string' ? row.kind : 'proxy_purchase_ap',
    total_amount: Number(row.total_amount ?? 0),
    due_amount: Number(row.due_amount ?? 0),
    store_host: typeof row.store_host === 'string' ? row.store_host : null,
    pp_supplier_group_id:
      row.pp_supplier_group_id == null ? null : Number(row.pp_supplier_group_id),
    shipping_fee: Number(row.shipping_fee ?? 0),
  };
}

async function sumPackedQtyByOrderLineId(
  tenantId: number,
  orderLineIds: number[],
): Promise<Map<number, number>> {
  const sums = new Map<number, number>();
  if (!orderLineIds.length) return sums;

  const { data: slRows, error: slError } = await supabase
    .from('pp_shipment_line')
    .select('id, order_line_id, pp_shipment(status, deleted_at)')
    .eq('tenant_id', tenantId)
    .is('deleted_at', null)
    .in('order_line_id', orderLineIds);
  if (slError) throw slError;

  const slIdToOrderLineId = new Map<number, number>();
  const packableShipmentLineIds: number[] = [];
  for (const row of slRows ?? []) {
    const r = row as Record<string, unknown>;
    const shipmentLineId = Number(r.id);
    const orderLineId = Number(r.order_line_id);
    const shipment = r.pp_shipment as Record<string, unknown> | null;
    if (shipment?.deleted_at != null) continue;
    if (shipment?.status === 'cancelled') continue;
    if (!Number.isFinite(shipmentLineId) || !Number.isFinite(orderLineId)) continue;
    slIdToOrderLineId.set(shipmentLineId, orderLineId);
    packableShipmentLineIds.push(shipmentLineId);
  }
  if (!packableShipmentLineIds.length) return sums;

  const { data: bbslRows, error: bbslError } = await supabase
    .from('bill_bundle_shipment_lines')
    .select('shipment_line_id, packed_qty')
    .eq('tenant_id', tenantId)
    .is('deleted_at', null)
    .in('shipment_line_id', packableShipmentLineIds);
  if (bbslError) throw bbslError;

  for (const row of bbslRows ?? []) {
    const r = row as Record<string, unknown>;
    const shipmentLineId = Number(r.shipment_line_id);
    const orderLineId = slIdToOrderLineId.get(shipmentLineId);
    if (orderLineId == null) continue;
    const packed = Number(r.packed_qty ?? 0);
    sums.set(orderLineId, (sums.get(orderLineId) ?? 0) + packed);
  }
  return sums;
}

async function loadOrderLineBundlePackingStats(
  tenantId: number,
  customerGroupId: number,
  orderLineIds: number[],
): Promise<Map<number, { arBilledQty: number; totalPackedQty: number }>> {
  const stats = new Map<number, { arBilledQty: number; totalPackedQty: number }>();
  if (!orderLineIds.length) return stats;

  const orderLineIdSet = new Set(orderLineIds);
  const [{ data: linesData, error: linesError }, packedByOrderLineId] = await Promise.all([
    supabase.rpc('list_pp_order_lines', {
      p_tenant_id: tenantId,
      p_pp_customer_group_id: customerGroupId,
    }),
    sumPackedQtyByOrderLineId(tenantId, orderLineIds),
  ]);
  if (linesError) throw linesError;

  for (const line of parseLines(linesData)) {
    if (!orderLineIdSet.has(line.id)) continue;
    stats.set(line.id, {
      arBilledQty: Number(line.ar_billed_qty ?? 0),
      totalPackedQty: packedByOrderLineId.get(line.id) ?? 0,
    });
  }
  for (const orderLineId of orderLineIds) {
    if (stats.has(orderLineId)) continue;
    stats.set(orderLineId, {
      arBilledQty: 0,
      totalPackedQty: packedByOrderLineId.get(orderLineId) ?? 0,
    });
  }
  return stats;
}

export type PpBundlePackableShipmentLine = {
  shipment_line_id: number;
  shipment_id: number;
  shipment_code: string;
  shipment_name: string;
  order_line_id: number;
  product_name: string | null;
  url: string;
  origin_order_number: string | null;
  local_received_qty: number;
  local_lost_qty: number;
  packed_in_bundle_qty: number;
  delivered_in_bundle_qty: number;
  item_weight_kg: number | null;
  packed_in_other_bundles_qty: number;
  available_to_pack: number;
  unpacked_qty: number;
  ar_billed_qty: number;
  total_order_line_packed_qty: number;
  min_packed_in_bundle: number;
};

export const ppBillsRepository = {
  async listCustomerBundleShipmentLines(
    tenantId: number,
    customerGroupId: number,
    bundleId: number,
  ): Promise<PpBundlePackableShipmentLine[]> {
    const { data: slRows, error: slError } = await supabase
      .from('pp_shipment_line')
      .select(
        'id, shipment_id, order_line_id, local_received_qty, local_lost_qty, pp_shipment!inner(id, shipment_code, name), pp_order_lines!inner(id, pp_customer_group_id, product_name, url, origin_order_number)',
      )
      .eq('tenant_id', tenantId)
      .is('deleted_at', null)
      .gt('local_received_qty', 0)
      .eq('pp_order_lines.pp_customer_group_id', customerGroupId)
      .order('id', { ascending: false });
    if (slError) throw slError;

    const rawRows = Array.isArray(slRows) ? slRows : [];
    const slIds = rawRows.map((r) => Number((r as Record<string, unknown>).id)).filter(Number.isFinite);
    if (!slIds.length) return [];

    const orderLineIds = [
      ...new Set(
        rawRows
          .map((r) => Number((r as Record<string, unknown>).order_line_id))
          .filter(Number.isFinite),
      ),
    ];

    const [{ data: bbslRows, error: bbslError }, orderLineStats] = await Promise.all([
      supabase
        .from('bill_bundle_shipment_lines')
        .select('bundle_id, shipment_line_id, packed_qty, delivered_qty, item_weight_kg')
        .eq('tenant_id', tenantId)
        .is('deleted_at', null)
        .in('shipment_line_id', slIds),
      loadOrderLineBundlePackingStats(tenantId, customerGroupId, orderLineIds),
    ]);
    if (bbslError) throw bbslError;

    const byShipmentLine = new Map<
      number,
      {
        inBundlePacked: number;
        inBundleDelivered: number;
        inBundleWeight: number | null;
        otherPacked: number;
      }
    >();
    for (const row of bbslRows ?? []) {
      const r = row as Record<string, unknown>;
      const slId = Number(r.shipment_line_id);
      const bId = Number(r.bundle_id);
      const packed = Number(r.packed_qty ?? 0);
      const delivered = Number(r.delivered_qty ?? 0);
      const weight = r.item_weight_kg == null ? null : Number(r.item_weight_kg);
      const cur = byShipmentLine.get(slId) ?? {
        inBundlePacked: 0,
        inBundleDelivered: 0,
        inBundleWeight: null,
        otherPacked: 0,
      };
      if (bId === bundleId) {
        cur.inBundlePacked += packed;
        cur.inBundleDelivered += delivered;
        cur.inBundleWeight = weight;
      } else {
        cur.otherPacked += packed;
      }
      byShipmentLine.set(slId, cur);
    }

    return rawRows.map((raw) => {
      const r = raw as Record<string, unknown>;
      const slId = Number(r.id);
      const ship = (r.pp_shipment ?? {}) as Record<string, unknown>;
      const ol = (r.pp_order_lines ?? {}) as Record<string, unknown>;
      const localReceived = Number(r.local_received_qty ?? 0);
      const localLost = Number(r.local_lost_qty ?? 0);
      const alloc = byShipmentLine.get(slId) ?? {
        inBundlePacked: 0,
        inBundleDelivered: 0,
        inBundleWeight: null,
        otherPacked: 0,
      };
      const availableToPack = Math.max(0, localReceived - localLost - alloc.otherPacked);
      const unpackedQty = Math.max(
        0,
        localReceived - localLost - alloc.otherPacked - alloc.inBundlePacked,
      );
      const olId = Number(r.order_line_id);
      const olStat = orderLineStats.get(olId);
      const arBilledQty = olStat?.arBilledQty ?? 0;
      const totalOrderLinePacked = olStat?.totalPackedQty ?? alloc.otherPacked + alloc.inBundlePacked;
      const excessPacked = Math.max(0, totalOrderLinePacked - arBilledQty);
      const minPackedInBundle = Math.max(0, alloc.inBundlePacked - excessPacked);
      return {
        shipment_line_id: slId,
        shipment_id: Number(r.shipment_id),
        shipment_code:
          typeof ship.shipment_code === 'string'
            ? ship.shipment_code
            : `#${String(r.shipment_id)}`,
        shipment_name: typeof ship.name === 'string' ? ship.name : '',
        order_line_id: olId,
        product_name: typeof ol.product_name === 'string' ? ol.product_name : null,
        url: typeof ol.url === 'string' ? ol.url : '',
        origin_order_number: typeof ol.origin_order_number === 'string' ? ol.origin_order_number : null,
        local_received_qty: localReceived,
        local_lost_qty: localLost,
        packed_in_bundle_qty: alloc.inBundlePacked,
        delivered_in_bundle_qty: alloc.inBundleDelivered,
        item_weight_kg: alloc.inBundleWeight,
        packed_in_other_bundles_qty: alloc.otherPacked,
        available_to_pack: availableToPack,
        unpacked_qty: unpackedQty,
        ar_billed_qty: arBilledQty,
        total_order_line_packed_qty: totalOrderLinePacked,
        min_packed_in_bundle: minPackedInBundle,
      };
    });
  },

  async packBundleLines(
    tenantId: number,
    bundleId: number,
    lines: Array<{ shipment_line_id: number; packed_qty: number; item_weight_kg?: number | null }>,
  ): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('pack_pp_bundle_lines', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
      p_lines: lines,
    });
    if (error) throw error;
    return data;
  },

  async setBundleWeight(
    tenantId: number,
    bundleId: number,
    weightKg: number,
  ): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('set_pp_bundle_weight', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
      p_weight_kg: weightKg,
    });
    if (error) throw error;
    return data;
  },

  async handoverBundle(
    tenantId: number,
    bundleId: number,
    deliveries?: Array<{ shipment_line_id: number; delivered_qty: number }> | null,
  ): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('handover_pp_bundle', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
      p_deliveries: deliveries ?? null,
    });
    if (error) throw error;
    return data;
  },

  async listProxyPurchaseApBills(
    tenantId: number,
    options?: {
      limit?: number;
      statusFilter?: PpApBillStatusFilter;
      sideFilter?: PpBillSideFilter;
    },
  ): Promise<PpKernelBillListRow[]> {
    const limit = options?.limit ?? 100;
    const statusFilter = options?.statusFilter ?? 'all';
    const sideFilter = options?.sideFilter ?? 'all';
    const { data, error } = await supabase.rpc('list_pp_ap_bills', {
      p_tenant_id: tenantId,
      p_limit: limit,
      p_status_bucket: statusFilter === 'all' ? null : statusFilter,
      p_side: sideFilter,
    });
    if (error) throw error;
    const rows = Array.isArray(data) ? data : [];
    return rows
      .map((r) =>
        r != null && typeof r === 'object' ? parseKernelBillRow(r as Record<string, unknown>) : null,
      )
      .filter((r): r is PpKernelBillListRow => r != null);
  },

  async getOrderLinesByIds(tenantId: number, lineIds: number[]): Promise<PpOrderLine[]> {
    const { data, error } = await supabase.rpc('get_pp_order_lines_by_ids', {
      p_tenant_id: tenantId,
      p_line_ids: lineIds,
    });
    if (error) throw error;
    return parseLines(data);
  },

  async createApBillFromLines(
    tenantId: number,
    lineIds: number[],
    currencyCode: string,
    note?: string | null,
    quantities?: PpBillQuantitiesMap | null,
    webPurchasePrices?: PpBillQuantitiesMap | null,
    shippingFee?: number | null,
    taxFee?: number | null,
    otherFee?: number | null,
  ): Promise<CreatePpApBillResult> {
    const { data, error } = await supabase.rpc('create_pp_ap_bill_from_lines', {
      p_tenant_id: tenantId,
      p_line_ids: lineIds,
      p_currency_code: currencyCode,
      p_note: note?.trim() || undefined,
      p_quantities: quantities ?? undefined,
      p_web_purchase_prices: webPurchasePrices ?? undefined,
      p_shipping_fee: shippingFee ?? undefined,
      p_tax_fee: taxFee ?? undefined,
      p_other_fee: otherFee ?? undefined,
      p_request_nonce: crypto.randomUUID(),
    });
    if (error) throw error;
    return parseCreateBillResult(data);
  },

  async syncApBillDraftFromOrder(tenantId: number, billId: number): Promise<void> {
    const { error } = await supabase.rpc('sync_pp_ap_bill_draft_from_order', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
    });
    if (error) throw error;
  },

  async createCargoBillFromShipment(
    tenantId: number,
    shipmentId: number,
    amount: number,
    currencyCode: string,
    note?: string | null,
  ): Promise<CreatePpApBillResult> {
    const { data, error } = await supabase.rpc('create_pp_cargo_bill_from_shipment', {
      p_tenant_id: tenantId,
      p_shipment_id: shipmentId,
      p_amount: amount,
      p_currency_code: currencyCode,
      p_note: note?.trim() || undefined,
    });
    if (error) throw error;
    return parseCreateBillResult(data);
  },

  async updateCargoBillDraft(
    tenantId: number,
    shipmentId: number,
    amount: number,
    currencyCode: string,
    note?: string | null,
  ): Promise<UpdatePpApBillDraftResult> {
    const { data, error } = await supabase.rpc('update_pp_cargo_bill_draft', {
      p_tenant_id: tenantId,
      p_shipment_id: shipmentId,
      p_amount: amount,
      p_currency_code: currencyCode,
      p_note: note?.trim() || undefined,
    });
    if (error) throw error;
    return parseCreateBillResult(data);
  },

  async deleteCargoBillDraft(tenantId: number, shipmentId: number): Promise<void> {
    const { error } = await supabase.rpc('delete_pp_cargo_bill_draft', {
      p_tenant_id: tenantId,
      p_shipment_id: shipmentId,
    });
    if (error) throw error;
  },

  async deleteApBillDraft(tenantId: number, billId: number): Promise<void> {
    const { error } = await supabase.rpc('delete_pp_ap_bill_draft', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
    });
    if (error) throw error;
  },

  async getArApExtrasSummary(
    tenantId: number,
    customerGroupId: number | null,
    lineIds: number[],
    excludeArBillId?: number | null,
  ): Promise<PpApExtrasSummaryRow[]> {
    if (lineIds.length === 0) return [];
    const { data, error } = await supabase.rpc('get_pp_ar_ap_extras_summary', {
      p_tenant_id: tenantId,
      p_customer_group_id: customerGroupId ?? undefined,
      p_line_ids: lineIds,
      p_exclude_ar_bill_id: excludeArBillId ?? undefined,
    });
    if (error) throw error;
    return parseApExtrasSummary(data);
  },

  async createArBillFromLines(
    tenantId: number,
    lineIds: number[],
    profitPct: number,
    booksExchangeRate: number,
    note?: string | null,
    quantities?: PpBillQuantitiesMap | null,
    extras?: PpArStoreExtrasInput | null,
    requestNonce?: string | null,
  ): Promise<CreatePpApBillResult> {
    const { data, error } = await supabase.rpc('create_pp_ar_bill_from_lines', {
      p_tenant_id: tenantId,
      p_line_ids: lineIds,
      p_profit_pct: profitPct,
      p_books_exchange_rate: booksExchangeRate,
      p_note: note?.trim() || undefined,
      p_quantities: quantities ?? undefined,
      p_shipping_fee: extras?.shippingFee ?? undefined,
      p_tax_fee: extras?.taxFee ?? undefined,
      p_other_fee: extras?.otherFee ?? undefined,
      p_apply_profit_on_fees: extras?.applyProfitOnFees ?? false,
      p_ap_fee_allocations: extras?.apFeeAllocations ?? undefined,
      p_request_nonce: requestNonce || crypto.randomUUID(),
    });
    if (error) throw error;
    return parseCreateBillResult(data);
  },

  async getApBill(tenantId: number, billId: number): Promise<PpApBillBundle> {
    const { data, error } = await supabase.rpc('get_pp_ap_bill', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
    });
    if (error) throw error;
    return parseApBillBundle(data);
  },

  async updateApBillDraft(
    tenantId: number,
    billId: number,
    lineIds: number[],
    currencyCode: string,
    note?: string | null,
    invoiceDate?: string | null,
    quantities?: PpBillQuantitiesMap | null,
    webPurchasePrices?: PpBillQuantitiesMap | null,
    shippingFee?: number | null,
    taxFee?: number | null,
    otherFee?: number | null,
  ): Promise<UpdatePpApBillDraftResult> {
    const { data, error } = await supabase.rpc('update_pp_ap_bill_draft', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
      p_line_ids: lineIds,
      p_currency_code: currencyCode,
      p_note: note?.trim() || undefined,
      p_invoice_date: invoiceDate?.trim() || undefined,
      p_quantities: quantities ?? undefined,
      p_web_purchase_prices: webPurchasePrices ?? undefined,
      p_shipping_fee: shippingFee ?? undefined,
      p_tax_fee: taxFee ?? undefined,
      p_other_fee: otherFee ?? undefined,
    });
    if (error) throw error;
    return parseCreateBillResult(data) as UpdatePpApBillDraftResult;
  },

  async getArBill(tenantId: number, billId: number): Promise<PpArBillBundle> {
    const { data, error } = await supabase.rpc('get_pp_ar_bill', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
    });
    if (error) throw error;
    return parseArBillBundle(data);
  },

  async updateArBillDraft(
    tenantId: number,
    billId: number,
    lineIds: number[],
    profitPct: number,
    booksExchangeRate: number,
    note?: string | null,
    invoiceDate?: string | null,
    quantities?: PpBillQuantitiesMap | null,
    extras?: PpArStoreExtrasInput | null,
  ): Promise<UpdatePpApBillDraftResult> {
    const { data, error } = await supabase.rpc('update_pp_ar_bill_draft', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
      p_line_ids: lineIds,
      p_profit_pct: profitPct,
      p_books_exchange_rate: booksExchangeRate,
      p_note: note?.trim() || undefined,
      p_invoice_date: invoiceDate?.trim() || undefined,
      p_quantities: quantities ?? undefined,
      p_shipping_fee: extras?.shippingFee ?? undefined,
      p_tax_fee: extras?.taxFee ?? undefined,
      p_other_fee: extras?.otherFee ?? undefined,
      p_apply_profit_on_fees: extras?.applyProfitOnFees ?? false,
      p_ap_fee_allocations: extras?.apFeeAllocations ?? undefined,
      p_request_nonce: crypto.randomUUID(),
    });
    if (error) throw error;
    return parseCreateBillResult(data) as UpdatePpApBillDraftResult;
  },

  async voidArBill(
    tenantId: number,
    billId: number,
    reason?: string | null,
  ): Promise<unknown> {
    const { data, error } = await supabase.rpc('void_pp_ar_bill', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
      p_reason: reason?.trim() || undefined,
    });
    if (error) throw error;
    return data;
  },

  async markArBillDelivered(
    tenantId: number,
    billId: number,
  ): Promise<{ ok?: boolean; fulfillment_status?: string; idempotent?: boolean }> {
    const { data, error } = await supabase.rpc('mark_pp_ar_bill_delivered', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
    });
    if (error) throw error;
    return (data ?? {}) as { ok?: boolean; fulfillment_status?: string; idempotent?: boolean };
  },

  async createArCreditNote(params: {
    tenantId: number;
    parentBillId: number;
    amount?: number | null;
    lineQuantities?: Record<string, number> | null;
    note?: string | null;
    applyToParent?: boolean;
  }): Promise<CreatePpApBillResult & { credit_amount?: number }> {
    const { data, error } = await supabase.rpc('create_pp_ar_credit_note', {
      p_tenant_id: params.tenantId,
      p_parent_bill_id: params.parentBillId,
      p_amount: params.amount ?? undefined,
      p_line_quantities: params.lineQuantities ?? undefined,
      p_note: params.note?.trim() || undefined,
      p_apply_to_parent: params.applyToParent ?? true,
      p_request_nonce: crypto.randomUUID(),
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    return {
      ...parseCreateBillResult(data),
      credit_amount: obj.credit_amount == null ? undefined : Number(obj.credit_amount),
    };
  },

  async listArCreditNotes(
    tenantId: number,
    parentBillIds: number[],
  ): Promise<PpArCreditNoteSummary[]> {
    const ids = parentBillIds.filter((id) => Number.isFinite(id) && id > 0);
    if (!ids.length) return [];
    const { data, error } = await supabase.rpc('list_pp_ar_credit_notes', {
      p_tenant_id: tenantId,
      p_parent_bill_ids: ids,
    });
    if (error) throw error;
    return parseArCreditNotes(data);
  },

  async listArBills(
    tenantId: number,
    customerGroupId?: number | null,
    statusBucket?: Exclude<PpApBillStatusFilter, 'all'> | null,
    kind: 'all' | 'proxy_purchase_ar' | 'proxy_purchase_ar_cargo' = 'proxy_purchase_ar',
    limit = 100,
  ): Promise<PpArBillListRow[]> {
    const { data, error } = await supabase.rpc('list_pp_ar_bills', {
      p_tenant_id: tenantId,
      p_customer_group_id: customerGroupId ?? undefined,
      p_status_bucket: statusBucket ?? undefined,
      p_kind: kind,
      p_limit: limit,
    });
    if (error) throw error;
    const rows = Array.isArray(data) ? data : [];
    const out: PpArBillListRow[] = [];
    for (const raw of rows) {
      if (!raw || typeof raw !== 'object') continue;
      const r = raw as Record<string, unknown>;
      const base = parseKernelBillRow(r);
      if (!base) continue;
      const bundlesRaw = Array.isArray(r.bundles) ? r.bundles : [];
      out.push({
        ...base,
        meta: (r.meta && typeof r.meta === 'object' ? r.meta : {}) as Record<string, unknown>,
        counterparty_profile_id:
          r.counterparty_profile_id == null ? null : Number(r.counterparty_profile_id),
        pp_customer_group_id:
          r.pp_customer_group_id == null ? null : Number(r.pp_customer_group_id),
        customer_group_name:
          typeof r.customer_group_name === 'string' ? r.customer_group_name : null,
        pp_store_host:
          typeof r.pp_store_host === 'string' ? r.pp_store_host : null,
        pp_origin_order_number:
          typeof r.pp_origin_order_number === 'string' ? r.pp_origin_order_number : null,
        pp_ar_bill_group_key:
          typeof r.pp_ar_bill_group_key === 'string' ? r.pp_ar_bill_group_key : null,
        pp_is_group_charges_bill: Boolean(r.pp_is_group_charges_bill),
        bundles: bundlesRaw.map((b) => {
          const br = (b && typeof b === 'object' ? b : {}) as Record<string, unknown>;
          return {
            bundle_id: Number(br.bundle_id ?? 0),
            bundle_no: typeof br.bundle_no === 'string' ? br.bundle_no : null,
            title: typeof br.title === 'string' ? br.title : null,
            status: typeof br.status === 'string' ? br.status : 'open',
          };
        }),
      });
    }
    return out;
  },

  async listArBillableLines(
    tenantId: number,
    customerGroupId: number,
  ): Promise<PpArBillableLine[]> {
    const { data, error } = await supabase.rpc('list_pp_ar_billable_lines', {
      p_tenant_id: tenantId,
      p_customer_group_id: customerGroupId,
    });
    if (error) throw error;
    const rawRows = Array.isArray(data) ? data : [];
    const parsed = parseLines(rawRows);
    return parsed.map((line, idx) => {
      const raw = (rawRows[idx] && typeof rawRows[idx] === 'object'
        ? rawRows[idx]
        : {}) as Record<string, unknown>;
      return {
        ...line,
        ar_billable_qty: Number(raw.ar_billable_qty ?? 0),
      };
    });
  },

  async createArCargoBill(params: {
    tenantId: number;
    customerGroupId: number;
    weightKg: number;
    cargoRatePerKg: number;
    txnCurrencyCode: string;
    booksExchangeRate: number;
    note?: string | null;
    invoiceDate?: string | null;
    bundleId?: number | null;
  }): Promise<PpArCargoBillMutationResult> {
    const { data, error } = await supabase.rpc('create_pp_ar_cargo_bill', {
      p_tenant_id: params.tenantId,
      p_customer_group_id: params.customerGroupId,
      p_weight_kg: params.weightKg,
      p_cargo_rate_per_kg: params.cargoRatePerKg,
      p_txn_currency_code: params.txnCurrencyCode,
      p_books_exchange_rate: params.booksExchangeRate,
      p_note: params.note?.trim() || undefined,
      p_invoice_date: params.invoiceDate?.trim() || undefined,
      p_bundle_id: params.bundleId ?? undefined,
    });
    if (error) throw error;
    return parseCreateBillResult(data) as PpArCargoBillMutationResult;
  },

  async updateArCargoBillDraft(params: {
    tenantId: number;
    billId: number;
    weightKg: number;
    cargoRatePerKg: number;
    txnCurrencyCode: string;
    booksExchangeRate: number;
    note?: string | null;
    invoiceDate?: string | null;
  }): Promise<PpArCargoBillMutationResult> {
    const { data, error } = await supabase.rpc('update_pp_ar_cargo_bill_draft', {
      p_tenant_id: params.tenantId,
      p_bill_id: params.billId,
      p_weight_kg: params.weightKg,
      p_cargo_rate_per_kg: params.cargoRatePerKg,
      p_txn_currency_code: params.txnCurrencyCode,
      p_books_exchange_rate: params.booksExchangeRate,
      p_note: params.note?.trim() || undefined,
      p_invoice_date: params.invoiceDate?.trim() || undefined,
    });
    if (error) throw error;
    return parseCreateBillResult(data) as PpArCargoBillMutationResult;
  },

  async getArCargoBill(tenantId: number, billId: number): Promise<PpArCargoBillDetail> {
    const { data, error } = await supabase.rpc('get_pp_ar_cargo_bill', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const b = (obj.bill && typeof obj.bill === 'object' ? obj.bill : {}) as Record<string, unknown>;
    const bundlesRaw = Array.isArray(obj.bundles) ? obj.bundles : [];
    return {
      bill: {
        bill_id: Number(b.bill_id ?? 0),
        kind: typeof b.kind === 'string' ? b.kind : 'proxy_purchase_ar_cargo',
        status: typeof b.status === 'string' ? b.status : 'draft',
        invoice_no: typeof b.invoice_no === 'string' ? b.invoice_no : null,
        invoice_date: typeof b.invoice_date === 'string' ? b.invoice_date : null,
        currency_code: typeof b.currency_code === 'string' ? b.currency_code : 'BDT',
        total_amount: Number(b.total_amount ?? 0),
        paid_amount: Number(b.paid_amount ?? 0),
        due_amount: Number(b.due_amount ?? 0),
        note: typeof b.note === 'string' ? b.note : null,
        meta: (b.meta && typeof b.meta === 'object' ? b.meta : {}) as Record<string, unknown>,
        counterparty_profile_id:
          b.counterparty_profile_id == null ? null : Number(b.counterparty_profile_id),
        pp_customer_group_id:
          b.pp_customer_group_id == null ? null : Number(b.pp_customer_group_id),
        customer_group_name:
          typeof b.customer_group_name === 'string' ? b.customer_group_name : null,
      },
      bundles: bundlesRaw.map((item) => {
        const br = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
        return {
          bundle_id: Number(br.bundle_id ?? 0),
          bundle_no: typeof br.bundle_no === 'string' ? br.bundle_no : null,
          title: typeof br.title === 'string' ? br.title : null,
          status: typeof br.status === 'string' ? br.status : 'open',
        };
      }),
    };
  },

  async refreshBillingSnapshots(tenantId: number): Promise<PpRefreshBillingSnapshotsResult> {
    const { data, error } = await supabase.rpc('refresh_pp_billing_snapshots', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    return {
      refreshed_at: typeof obj.refreshed_at === 'string' ? obj.refreshed_at : new Date().toISOString(),
      refreshed_by: typeof obj.refreshed_by === 'string' ? obj.refreshed_by : null,
      customer_rows: Number(obj.customer_rows ?? 0),
      ap_bill_rows: Number(obj.ap_bill_rows ?? 0),
    };
  },

  async getBillingReconciliationReport(tenantId: number): Promise<PpBillingReport> {
    const { data, error } = await supabase.rpc('get_pp_billing_reconciliation_report', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const metaRaw = (obj.meta && typeof obj.meta === 'object' ? obj.meta : {}) as Record<string, unknown>;
    const kpisRaw = (obj.kpis && typeof obj.kpis === 'object' ? obj.kpis : {}) as Record<string, unknown>;
    const paidByCcyRaw = Array.isArray(kpisRaw.paid_to_stores_by_currency)
      ? kpisRaw.paid_to_stores_by_currency
      : [];
    const byCustRaw = Array.isArray(obj.by_customer) ? obj.by_customer : [];
    const byApRaw = Array.isArray(obj.by_ap_bill) ? obj.by_ap_bill : [];

    return {
      meta: {
        refreshed_at: typeof metaRaw.refreshed_at === 'string' ? metaRaw.refreshed_at : null,
        refreshed_by: typeof metaRaw.refreshed_by === 'string' ? metaRaw.refreshed_by : null,
        is_stale: metaRaw.is_stale !== false,
      },
      kpis: {
        paid_to_stores_by_currency: paidByCcyRaw.map((c) => {
          const r = (c && typeof c === 'object' ? c : {}) as Record<string, unknown>;
          return {
            currency_code: typeof r.currency_code === 'string' ? r.currency_code : 'BDT',
            bill_count: Number(r.bill_count ?? 0),
            items_paid: Number(r.items_paid ?? 0),
            extras_paid: Number(r.extras_paid ?? 0),
            extras_collected_ar: Number(r.extras_collected_ar ?? 0),
            net_extras_profit: Number(r.net_extras_profit ?? 0),
            total_amount: Number(r.total_amount ?? 0),
            paid_amount: Number(r.paid_amount ?? 0),
            due_amount: Number(r.due_amount ?? 0),
          };
        }),
        items_billed_bdt: Number(kpisRaw.items_billed_bdt ?? 0),
        store_charges_billed_bdt: Number(kpisRaw.store_charges_billed_bdt ?? 0),
        cargo_billed_bdt: Number(kpisRaw.cargo_billed_bdt ?? 0),
        total_billed_bdt: Number(kpisRaw.total_billed_bdt ?? 0),
        total_paid_bdt: Number(kpisRaw.total_paid_bdt ?? 0),
        total_due_bdt: Number(kpisRaw.total_due_bdt ?? 0),
        total_unbilled_store_charges: Number(kpisRaw.total_unbilled_store_charges ?? 0),
        ap_bill_count: Number(kpisRaw.ap_bill_count ?? 0),
        customer_count: Number(kpisRaw.customer_count ?? 0),
      },
      by_customer: byCustRaw.map((item) => {
        const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
        const billsRaw = Array.isArray(r.bills_json) ? r.bills_json : [];
        const apBreakRaw = Array.isArray(r.ap_breakdown_json) ? r.ap_breakdown_json : [];
        return {
          pp_customer_group_id: Number(r.pp_customer_group_id ?? 0),
          customer_name: typeof r.customer_name === 'string' ? r.customer_name : '',
          items_count: Number(r.items_count ?? 0),
          items_source_cost: Number(r.items_source_cost ?? 0),
          items_billed_source: Number(r.items_billed_source ?? 0),
          items_billed_bdt: Number(r.items_billed_bdt ?? 0),
          store_charges_billed_source: Number(r.store_charges_billed_source ?? 0),
          store_charges_billed_bdt: Number(r.store_charges_billed_bdt ?? 0),
          cargo_billed_bdt: Number(r.cargo_billed_bdt ?? 0),
          total_billed_bdt: Number(r.total_billed_bdt ?? 0),
          paid_bdt: Number(r.paid_bdt ?? 0),
          due_bdt: Number(r.due_bdt ?? 0),
          unbilled_store_charges_remaining: Number(r.unbilled_store_charges_remaining ?? 0),
          bills_json: billsRaw.map((b) => {
            const br = (b && typeof b === 'object' ? b : {}) as Record<string, unknown>;
            return {
              bill_id: Number(br.bill_id ?? 0),
              kind: typeof br.kind === 'string' ? br.kind : 'proxy_purchase_ar',
              status: typeof br.status === 'string' ? br.status : 'issued',
              invoice_no: typeof br.invoice_no === 'string' ? br.invoice_no : null,
              invoice_date: typeof br.invoice_date === 'string' ? br.invoice_date : null,
              currency_code: typeof br.currency_code === 'string' ? br.currency_code : 'BDT',
              total_amount: Number(br.total_amount ?? 0),
              paid_amount: Number(br.paid_amount ?? 0),
              due_amount: Number(br.due_amount ?? 0),
            };
          }),
          ap_breakdown_json: apBreakRaw.map((b) => {
            const br = (b && typeof b === 'object' ? b : {}) as Record<string, unknown>;
            return {
              ap_bill_id: Number(br.ap_bill_id ?? 0),
              invoice_no: typeof br.invoice_no === 'string' ? br.invoice_no : null,
              store_host: typeof br.store_host === 'string' ? br.store_host : null,
              currency_code: typeof br.currency_code === 'string' ? br.currency_code : 'BDT',
              items_count: Number(br.items_count ?? 0),
              items_source_cost: Number(br.items_source_cost ?? 0),
              expected_extras_share: Number(br.expected_extras_share ?? 0),
              billed_extras: Number(br.billed_extras ?? 0),
              remaining_extras: Number(br.remaining_extras ?? 0),
            };
          }),
        };
      }),
      by_ap_bill: byApRaw.map((item) => {
        const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
        const custStatRaw = Array.isArray(r.customer_status_json) ? r.customer_status_json : [];
        return {
          ap_bill_id: Number(r.ap_bill_id ?? 0),
          pp_supplier_group_id: r.pp_supplier_group_id == null ? null : Number(r.pp_supplier_group_id),
          supplier_name: typeof r.supplier_name === 'string' ? r.supplier_name : null,
          invoice_no: typeof r.invoice_no === 'string' ? r.invoice_no : null,
          store_host: typeof r.store_host === 'string' ? r.store_host : null,
          currency_code: typeof r.currency_code === 'string' ? r.currency_code : 'BDT',
          status: typeof r.status === 'string' ? r.status : 'draft',
          invoice_date: typeof r.invoice_date === 'string' ? r.invoice_date : null,
          items_paid: Number(r.items_paid ?? 0),
          shipping_paid: Number(r.shipping_paid ?? 0),
          tax_paid: Number(r.tax_paid ?? 0),
          other_paid: Number(r.other_paid ?? 0),
          total_extras_paid: Number(r.total_extras_paid ?? 0),
          total_amount: Number(r.total_amount ?? 0),
          paid_amount: Number(r.paid_amount ?? 0),
          due_amount: Number(r.due_amount ?? 0),
          total_extras_collected_ar: Number(r.total_extras_collected_ar ?? 0),
          net_extras_profit: Number(r.net_extras_profit ?? 0),
          customer_status_json: custStatRaw.map((cs) => {
            const cr = (cs && typeof cs === 'object' ? cs : {}) as Record<string, unknown>;
            return {
              pp_customer_group_id: Number(cr.pp_customer_group_id ?? 0),
              customer_name: typeof cr.customer_name === 'string' ? cr.customer_name : '',
              items_count: Number(cr.items_count ?? 0),
              items_source_cost: Number(cr.items_source_cost ?? 0),
              expected_extras_share: Number(cr.expected_extras_share ?? 0),
              billed_shipping: Number(cr.billed_shipping ?? 0),
              billed_tax: Number(cr.billed_tax ?? 0),
              billed_other: Number(cr.billed_other ?? 0),
              billed_total: Number(cr.billed_total ?? 0),
              remaining_extras: Number(cr.remaining_extras ?? 0),
            };
          }),
        };
      }),
    };
  },

  async getCustomerBillingSummary(tenantId: number): Promise<PpCustomerBillingSummary> {
    const { data, error } = await supabase.rpc('get_pp_customer_billing_summary', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const sumRaw = (obj.summary && typeof obj.summary === 'object' ? obj.summary : {}) as Record<string, unknown>;
    const billsRaw = Array.isArray(obj.bills) ? obj.bills : [];
    const bundlesRaw = Array.isArray(obj.bundles) ? obj.bundles : [];
    return {
      refreshed_at: typeof obj.refreshed_at === 'string' ? obj.refreshed_at : null,
      summary: {
        customer_name: typeof sumRaw.customer_name === 'string' ? sumRaw.customer_name : null,
        items_count: Number(sumRaw.items_count ?? 0),
        items_billed_source: Number(sumRaw.items_billed_source ?? 0),
        items_billed_bdt: Number(sumRaw.items_billed_bdt ?? 0),
        store_charges_billed_source: Number(sumRaw.store_charges_billed_source ?? 0),
        store_charges_billed_bdt: Number(sumRaw.store_charges_billed_bdt ?? 0),
        cargo_billed_bdt: Number(sumRaw.cargo_billed_bdt ?? 0),
        total_billed_bdt: Number(sumRaw.total_billed_bdt ?? 0),
        paid_bdt: Number(sumRaw.paid_bdt ?? 0),
        due_bdt: Number(sumRaw.due_bdt ?? 0),
      },
      bills: billsRaw.map((b) => {
        const br = (b && typeof b === 'object' ? b : {}) as Record<string, unknown>;
        const linesRaw = Array.isArray(br.lines) ? br.lines : [];
        return {
          bill_id: Number(br.bill_id ?? 0),
          kind: typeof br.kind === 'string' ? br.kind : 'proxy_purchase_ar',
          status: typeof br.status === 'string' ? br.status : 'issued',
          invoice_no: typeof br.invoice_no === 'string' ? br.invoice_no : null,
          invoice_date: typeof br.invoice_date === 'string' ? br.invoice_date : null,
          currency_code: typeof br.currency_code === 'string' ? br.currency_code : 'BDT',
          total_amount: Number(br.total_amount ?? 0),
          paid_amount: Number(br.paid_amount ?? 0),
          due_amount: Number(br.due_amount ?? 0),
          note: typeof br.note === 'string' ? br.note : null,
          txn_currency_code: typeof br.txn_currency_code === 'string' ? br.txn_currency_code : null,
          books_exchange_rate: br.books_exchange_rate == null ? null : Number(br.books_exchange_rate),
          lines: linesRaw.map((ln) => {
            const lr = (ln && typeof ln === 'object' ? ln : {}) as Record<string, unknown>;
            return {
              line_id: Number(lr.line_id ?? 0),
              description: typeof lr.description === 'string' ? lr.description : '',
              qty: Number(lr.qty ?? 0),
              unit_price: Number(lr.unit_price ?? 0),
              line_total: Number(lr.line_total ?? 0),
              kind: typeof lr.kind === 'string' ? lr.kind : 'item',
            };
          }),
        };
      }),
      bundles: bundlesRaw.map((bnd) => {
        const bnr = (bnd && typeof bnd === 'object' ? bnd : {}) as Record<string, unknown>;
        const billIdsRaw = Array.isArray(bnr.bill_ids) ? bnr.bill_ids : [];
        return {
          bundle_id: Number(bnr.bundle_id ?? 0),
          bundle_no: typeof bnr.bundle_no === 'string' ? bnr.bundle_no : null,
          title: typeof bnr.title === 'string' ? bnr.title : null,
          status: typeof bnr.status === 'string' ? bnr.status : 'open',
          currency_code: typeof bnr.currency_code === 'string' ? bnr.currency_code : 'BDT',
          created_at: typeof bnr.created_at === 'string' ? bnr.created_at : '',
          total_amount: Number(bnr.total_amount ?? 0),
          paid_amount: Number(bnr.paid_amount ?? 0),
          due_amount: Number(bnr.due_amount ?? 0),
          bill_ids: billIdsRaw.map((id) => Number(id)),
        };
      }),
    };
  },

  async getSupplierBillingSummary(tenantId: number): Promise<PpSupplierBillingSummary> {
    const { data, error } = await supabase.rpc('get_pp_supplier_billing_summary', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const summaryRaw = Array.isArray(obj.summary) ? obj.summary : [];
    const apBillsRaw = Array.isArray(obj.ap_bills) ? obj.ap_bills : [];
    const byStoreRaw = Array.isArray(obj.by_store) ? obj.by_store : [];
    return {
      refreshed_at: typeof obj.refreshed_at === 'string' ? obj.refreshed_at : null,
      summary: summaryRaw.map((s) => {
        const sr = (s && typeof s === 'object' ? s : {}) as Record<string, unknown>;
        return {
          currency_code: typeof sr.currency_code === 'string' ? sr.currency_code : 'BDT',
          bill_count: Number(sr.bill_count ?? 0),
          items_paid: Number(sr.items_paid ?? 0),
          store_extras_paid: Number(sr.store_extras_paid ?? 0),
          total_amount: Number(sr.total_amount ?? 0),
          paid_amount: Number(sr.paid_amount ?? 0),
          due_amount: Number(sr.due_amount ?? 0),
        };
      }),
      ap_bills: apBillsRaw.map((b) => {
        const br = (b && typeof b === 'object' ? b : {}) as Record<string, unknown>;
        const linesRaw = Array.isArray(br.lines) ? br.lines : [];
        return {
          ap_bill_id: Number(br.ap_bill_id ?? 0),
          invoice_no: typeof br.invoice_no === 'string' ? br.invoice_no : null,
          store_host: typeof br.store_host === 'string' ? br.store_host : null,
          currency_code: typeof br.currency_code === 'string' ? br.currency_code : 'BDT',
          status: typeof br.status === 'string' ? br.status : 'draft',
          invoice_date: typeof br.invoice_date === 'string' ? br.invoice_date : null,
          items_paid: Number(br.items_paid ?? 0),
          shipping_paid: Number(br.shipping_paid ?? 0),
          tax_paid: Number(br.tax_paid ?? 0),
          other_paid: Number(br.other_paid ?? 0),
          total_extras_paid: Number(br.total_extras_paid ?? 0),
          total_amount: Number(br.total_amount ?? 0),
          paid_amount: Number(br.paid_amount ?? 0),
          due_amount: Number(br.due_amount ?? 0),
          lines: linesRaw.map((ln) => {
            const lr = (ln && typeof ln === 'object' ? ln : {}) as Record<string, unknown>;
            return {
              line_id: Number(lr.line_id ?? 0),
              description: typeof lr.description === 'string' ? lr.description : '',
              qty: Number(lr.qty ?? 0),
              unit_price: Number(lr.unit_price ?? 0),
              line_total: Number(lr.line_total ?? 0),
              kind: typeof lr.kind === 'string' ? lr.kind : 'item',
            };
          }),
        };
      }),
      by_store: byStoreRaw.map((st) => {
        const str = (st && typeof st === 'object' ? st : {}) as Record<string, unknown>;
        return {
          store_host: typeof str.store_host === 'string' ? str.store_host : 'unknown',
          currency_code: typeof str.currency_code === 'string' ? str.currency_code : 'BDT',
          bill_count: Number(str.bill_count ?? 0),
          items_paid: Number(str.items_paid ?? 0),
          store_extras_paid: Number(str.store_extras_paid ?? 0),
          total_amount: Number(str.total_amount ?? 0),
          paid_amount: Number(str.paid_amount ?? 0),
          due_amount: Number(str.due_amount ?? 0),
        };
      }),
    };
  },
};

export type PpRefreshBillingSnapshotsResult = {
  refreshed_at: string;
  refreshed_by: string | null;
  customer_rows: number;
  ap_bill_rows: number;
};

export type PpBillingReportCurrencyKpi = {
  currency_code: string;
  bill_count: number;
  items_paid: number;
  extras_paid: number;
  extras_collected_ar: number;
  net_extras_profit: number;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
};

export type PpBillingReportCustomerApBreakdown = {
  ap_bill_id: number;
  invoice_no: string | null;
  store_host: string | null;
  currency_code: string;
  items_count: number;
  items_source_cost: number;
  expected_extras_share: number;
  billed_extras: number;
  remaining_extras: number;
};

export type PpBillingReportCustomerBill = {
  bill_id: number;
  kind: string;
  status: string;
  invoice_no: string | null;
  invoice_date: string | null;
  currency_code: string;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
};

export type PpBillingReportCustomerRow = {
  pp_customer_group_id: number;
  customer_name: string;
  items_count: number;
  items_source_cost: number;
  items_billed_source: number;
  items_billed_bdt: number;
  store_charges_billed_source: number;
  store_charges_billed_bdt: number;
  cargo_billed_bdt: number;
  total_billed_bdt: number;
  paid_bdt: number;
  due_bdt: number;
  unbilled_store_charges_remaining: number;
  bills_json: PpBillingReportCustomerBill[];
  ap_breakdown_json: PpBillingReportCustomerApBreakdown[];
};

export type PpBillingReportApCustomerStatus = {
  pp_customer_group_id: number;
  customer_name: string;
  items_count: number;
  items_source_cost: number;
  expected_extras_share: number;
  billed_shipping: number;
  billed_tax: number;
  billed_other: number;
  billed_total: number;
  remaining_extras: number;
};

export type PpBillingReportApBillRow = {
  ap_bill_id: number;
  pp_supplier_group_id: number | null;
  supplier_name: string | null;
  invoice_no: string | null;
  store_host: string | null;
  currency_code: string;
  status: string;
  invoice_date: string | null;
  items_paid: number;
  shipping_paid: number;
  tax_paid: number;
  other_paid: number;
  total_extras_paid: number;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  total_extras_collected_ar: number;
  net_extras_profit: number;
  customer_status_json: PpBillingReportApCustomerStatus[];
};

export type PpBillingReport = {
  meta: {
    refreshed_at: string | null;
    refreshed_by: string | null;
    is_stale: boolean;
  };
  kpis: {
    paid_to_stores_by_currency: PpBillingReportCurrencyKpi[];
    items_billed_bdt: number;
    store_charges_billed_bdt: number;
    cargo_billed_bdt: number;
    total_billed_bdt: number;
    total_paid_bdt: number;
    total_due_bdt: number;
    total_unbilled_store_charges: number;
    ap_bill_count: number;
    customer_count: number;
  };
  by_customer: PpBillingReportCustomerRow[];
  by_ap_bill: PpBillingReportApBillRow[];
};

export type PpReportSafeLine = {
  line_id: number;
  description: string;
  qty: number;
  unit_price: number;
  line_total: number;
  kind: string;
};

export type PpCustomerBillingSummary = {
  refreshed_at: string | null;
  summary: {
    customer_name: string | null;
    items_count: number;
    items_billed_source: number;
    items_billed_bdt: number;
    store_charges_billed_source: number;
    store_charges_billed_bdt: number;
    cargo_billed_bdt: number;
    total_billed_bdt: number;
    paid_bdt: number;
    due_bdt: number;
  };
  bills: Array<{
    bill_id: number;
    kind: string;
    status: string;
    invoice_no: string | null;
    invoice_date: string | null;
    currency_code: string;
    total_amount: number;
    paid_amount: number;
    due_amount: number;
    note: string | null;
    txn_currency_code: string | null;
    books_exchange_rate: number | null;
    lines: PpReportSafeLine[];
  }>;
  bundles: Array<{
    bundle_id: number;
    bundle_no: string | null;
    title: string | null;
    status: string;
    currency_code: string;
    created_at: string;
    total_amount: number;
    paid_amount: number;
    due_amount: number;
    bill_ids: number[];
  }>;
};

export type PpSupplierBillingSummary = {
  refreshed_at: string | null;
  summary: Array<{
    currency_code: string;
    bill_count: number;
    items_paid: number;
    store_extras_paid: number;
    total_amount: number;
    paid_amount: number;
    due_amount: number;
  }>;
  ap_bills: Array<{
    ap_bill_id: number;
    invoice_no: string | null;
    store_host: string | null;
    currency_code: string;
    status: string;
    invoice_date: string | null;
    items_paid: number;
    shipping_paid: number;
    tax_paid: number;
    other_paid: number;
    total_extras_paid: number;
    total_amount: number;
    paid_amount: number;
    due_amount: number;
    lines: PpReportSafeLine[];
  }>;
  by_store: Array<{
    store_host: string;
    currency_code: string;
    bill_count: number;
    items_paid: number;
    store_extras_paid: number;
    total_amount: number;
    paid_amount: number;
    due_amount: number;
  }>;
};