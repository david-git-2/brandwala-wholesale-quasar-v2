import { supabase } from 'src/boot/supabase';
import { parseLines } from './ppPurchaseRequestRepository';
import type { PpCursorPage, PpOrderLine } from '../types/ppPurchaseRequest';
import type { PpBillQuantitiesMap } from '../utils/ppBillQuantities';
import type {
  BillBundleStatus,
  KernelBillBundleListItem,
} from 'src/modules/finance/submodules/bills_pays/repositories/billBundleRepository';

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
  books_exchange_rate?: number | null;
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
  kind?: string | null;
  paid_amount?: number;
  profit_pct?: number | null;
  weight_kg?: number | null;
  cargo_rate_per_kg?: number | null;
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

export type PpStoreApOrderGroupRow = {
  sort_key: string;
  order_key: string;
  order_no: string | null;
  lines: PpOrderLine[];
  bill: PpKernelBillListRow | null;
};

export type PpArStoreOrderGroupCursor = {
  store_host: string;
  order_no: string;
} | null;

export type PpArStoreOrderGroupRow = {
  key: string;
  store_host: string;
  order_no: string;
  order_lines: PpOrderLine[];
  billable_lines: PpArBillableLine[];
  bills: PpArBillListRow[];
  has_charges_bill: boolean;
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
    books_exchange_rate:
      row.books_exchange_rate == null || row.books_exchange_rate === ''
        ? null
        : Number(row.books_exchange_rate),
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
  const weightKg = row.weight_kg;
  const cargoRate = row.cargo_rate_per_kg;
  const rate = row.books_exchange_rate;
  const txnCcy = row.txn_currency_code;
  return {
    ...base,
    kind: typeof row.kind === 'string' ? row.kind : null,
    profit_pct: profit == null || profit === '' ? null : Number(profit),
    weight_kg: weightKg == null || weightKg === '' ? null : Number(weightKg),
    cargo_rate_per_kg: cargoRate == null || cargoRate === '' ? null : Number(cargoRate),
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
  } as PpApBillBundle;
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

export type PpBundleBoxLine = {
  order_line_id: number;
  packed_qty: number;
  delivered_qty: number;
  product_name: string | null;
  image_url: string | null;
  url: string;
};

export type PpBundleBox = {
  id: number;
  box_no: number;
  weight_kg: number | null;
  lines: PpBundleBoxLine[];
};

export type PpBundleBilledItem = {
  order_line_id: number;
  billed_qty: number;
  boxed_qty: number;
  product_name: string | null;
  image_url: string | null;
  url: string;
};

export type PpBundleBoxesSnapshot = {
  bundle_id: number;
  boxes: PpBundleBox[];
  billed_items: PpBundleBilledItem[];
};

function parseBundleBoxLine(raw: unknown): PpBundleBoxLine | null {
  if (raw == null || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const orderLineId = Number(r.order_line_id);
  if (!Number.isFinite(orderLineId)) return null;
  return {
    order_line_id: orderLineId,
    packed_qty: Number(r.packed_qty ?? 0),
    delivered_qty: Number(r.delivered_qty ?? 0),
    product_name: typeof r.product_name === 'string' ? r.product_name : null,
    image_url: typeof r.image_url === 'string' ? r.image_url : null,
    url: typeof r.url === 'string' ? r.url : '',
  };
}

function parseBundleBoxesSnapshot(data: unknown): PpBundleBoxesSnapshot {
  const root = data != null && typeof data === 'object' ? (data as Record<string, unknown>) : {};
  const boxesRaw = Array.isArray(root.boxes) ? root.boxes : [];
  const billedRaw = Array.isArray(root.billed_items) ? root.billed_items : [];
  const boxes: PpBundleBox[] = boxesRaw
    .map((bx): PpBundleBox | null => {
      if (bx == null || typeof bx !== 'object') return null;
      const b = bx as Record<string, unknown>;
      const id = Number(b.id);
      const boxNo = Number(b.box_no);
      if (!Number.isFinite(id) || !Number.isFinite(boxNo)) return null;
      const linesRaw = Array.isArray(b.lines) ? b.lines : [];
      return {
        id,
        box_no: boxNo,
        weight_kg: b.weight_kg == null ? null : Number(b.weight_kg),
        lines: linesRaw
          .map(parseBundleBoxLine)
          .filter((line): line is PpBundleBoxLine => line != null),
      };
    })
    .filter((bx): bx is PpBundleBox => bx != null);

  const billed_items: PpBundleBilledItem[] = billedRaw
    .map((item): PpBundleBilledItem | null => {
      if (item == null || typeof item !== 'object') return null;
      const r = item as Record<string, unknown>;
      const orderLineId = Number(r.order_line_id);
      if (!Number.isFinite(orderLineId)) return null;
      return {
        order_line_id: orderLineId,
        billed_qty: Number(r.billed_qty ?? 0),
        boxed_qty: Number(r.boxed_qty ?? 0),
        product_name: typeof r.product_name === 'string' ? r.product_name : null,
        image_url: typeof r.image_url === 'string' ? r.image_url : null,
        url: typeof r.url === 'string' ? r.url : '',
      };
    })
    .filter((item): item is PpBundleBilledItem => item != null);

  return {
    bundle_id: Number(root.bundle_id ?? 0),
    boxes,
    billed_items,
  };
}

function parseArBillRows(data: unknown): PpArBillListRow[] {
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
}

export const ppBillsRepository = {
  async ensureBundleDefaultBox(
    tenantId: number,
    bundleId: number,
  ): Promise<PpBundleBoxesSnapshot> {
    const { data, error } = await supabase.rpc('ensure_pp_bundle_default_box', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
    });
    if (error) throw error;
    return parseBundleBoxesSnapshot(data);
  },

  async syncBundleBoxesToBilled(
    tenantId: number,
    bundleId: number,
  ): Promise<PpBundleBoxesSnapshot> {
    const { data, error } = await supabase.rpc('sync_pp_bundle_boxes_to_billed', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
    });
    if (error) throw error;
    return parseBundleBoxesSnapshot(data);
  },

  async loadBundleBoxesForUi(
    tenantId: number,
    bundleId: number,
    bundleStatus: string,
  ): Promise<PpBundleBoxesSnapshot> {
    const { data: listData, error: listError } = await supabase.rpc('list_pp_bundle_boxes', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
    });
    if (listError) throw listError;
    const listed = parseBundleBoxesSnapshot(listData);
    if (listed.boxes.length === 0 && bundleStatus === 'open') {
      const { data, error } = await supabase.rpc('ensure_pp_bundle_default_box', {
        p_tenant_id: tenantId,
        p_bundle_id: bundleId,
      });
      if (error) throw error;
      return parseBundleBoxesSnapshot(data);
    }
    return listed;
  },

  async listBundleBoxes(tenantId: number, bundleId: number): Promise<PpBundleBoxesSnapshot> {
    const { data, error } = await supabase.rpc('list_pp_bundle_boxes', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
    });
    if (error) throw error;
    return parseBundleBoxesSnapshot(data);
  },

  async createBundleBox(tenantId: number, bundleId: number): Promise<{ id: number; box_no: number }> {
    const { data, error } = await supabase.rpc('create_pp_bundle_box', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
    });
    if (error) throw error;
    const r = data != null && typeof data === 'object' ? (data as Record<string, unknown>) : {};
    return { id: Number(r.id), box_no: Number(r.box_no) };
  },

  async saveBundleBoxLines(
    tenantId: number,
    boxId: number,
    lines: Array<{ order_line_id: number; packed_qty: number }>,
  ): Promise<unknown> {
    const { data, error } = await supabase.rpc('save_pp_bundle_box_lines', {
      p_tenant_id: tenantId,
      p_box_id: boxId,
      p_lines: lines,
    });
    if (error) throw error;
    return data;
  },

  async setBundleBoxWeight(
    tenantId: number,
    boxId: number,
    weightKg: number,
  ): Promise<unknown> {
    const { data, error } = await supabase.rpc('set_pp_bundle_box_weight', {
      p_tenant_id: tenantId,
      p_box_id: boxId,
      p_weight_kg: weightKg,
    });
    if (error) throw error;
    return data;
  },

  async handoverBundleBox(tenantId: number, boxId: number): Promise<unknown> {
    const { data, error } = await supabase.rpc('handover_pp_bundle_box', {
      p_tenant_id: tenantId,
      p_box_id: boxId,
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

  async listStoreApOrderGroupsPage(
    tenantId: number,
    options: {
      storeHost: string;
      limit?: number;
      cursorSortKey?: string | null;
    },
  ): Promise<PpCursorPage<PpStoreApOrderGroupRow, string | null>> {
    const { data, error } = await supabase.rpc('list_pp_store_ap_order_groups_page', {
      p_tenant_id: tenantId,
      p_store_host: options.storeHost,
      p_limit: options.limit ?? 25,
      p_cursor_sort_key: options.cursorSortKey ?? undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const meta = (obj.meta && typeof obj.meta === 'object' ? obj.meta : {}) as Record<string, unknown>;
    const rawRows = Array.isArray(obj.data) ? obj.data : [];
    const parsed: PpStoreApOrderGroupRow[] = [];
    for (const item of rawRows) {
      if (item == null || typeof item !== 'object') continue;
      const r = item as Record<string, unknown>;
      const orderKey = typeof r.order_key === 'string' ? r.order_key : '__UNASSIGNED__';
      const sortKey = typeof r.sort_key === 'string' ? r.sort_key : '';
      const orderNo = typeof r.order_no === 'string' && r.order_no.trim() ? r.order_no : null;
      const lines = parseLines(r.lines);
      const bill =
        r.bill != null && typeof r.bill === 'object'
          ? parseKernelBillRow(r.bill as Record<string, unknown>)
          : null;
      parsed.push({
        sort_key: sortKey,
        order_key: orderKey,
        order_no: orderNo,
        lines,
        bill,
      });
    }
    return {
      data: parsed,
      meta: {
        has_more: Boolean(meta.has_more),
        next_cursor: typeof meta.next_cursor === 'string' ? meta.next_cursor : null,
      },
    };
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
    invoiceDate?: string | null,
    cargoInvoiceNo?: string | null,
  ): Promise<CreatePpApBillResult> {
    const { data, error } = await supabase.rpc('create_pp_cargo_bill_from_shipment', {
      p_tenant_id: tenantId,
      p_shipment_id: shipmentId,
      p_amount: amount,
      p_currency_code: currencyCode,
      p_note: note?.trim() || undefined,
      p_invoice_date: invoiceDate?.trim() || undefined,
      p_cargo_invoice_no: cargoInvoiceNo?.trim() || undefined,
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
    invoiceDate?: string | null,
    cargoInvoiceNo?: string | null,
  ): Promise<UpdatePpApBillDraftResult> {
    const { data, error } = await supabase.rpc('update_pp_cargo_bill_draft', {
      p_tenant_id: tenantId,
      p_shipment_id: shipmentId,
      p_amount: amount,
      p_currency_code: currencyCode,
      p_note: note?.trim() || undefined,
      p_invoice_date: invoiceDate?.trim() || undefined,
      p_cargo_invoice_no: cargoInvoiceNo?.trim() || undefined,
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

  async getArBillForCustomerPrint(
    tenantId: number,
    billId: number,
  ): Promise<Pick<PpArBillBundle, 'bill' | 'lines'>> {
    const { data, error } = await supabase.rpc('get_pp_ar_bill_for_customer_print', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
    });
    if (error) throw error;
    const bundle = parseArBillBundle(data);
    return {
      bill: bundle.bill,
      lines: bundle.lines,
    };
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
    return parseArBillRows(data);
  },

  async listArBillsForCustomerPage(
    tenantId: number,
    options?: {
      search?: string | null;
      statusBucket?: Exclude<PpApBillStatusFilter, 'all'> | null;
      kind?: 'all' | 'proxy_purchase_ar' | 'proxy_purchase_ar_cargo';
      limit?: number;
      cursorId?: number | null;
    },
  ): Promise<PpCursorPage<PpArBillListRow, number | null>> {
    const search = options?.search?.trim() || null;
    const statusBucket = options?.statusBucket ?? null;
    const { data, error } = await supabase.rpc('list_pp_ar_bills_for_customer_page', {
      p_tenant_id: tenantId,
      p_search: search ?? undefined,
      p_status_bucket: statusBucket ?? undefined,
      p_kind: options?.kind ?? 'all',
      p_limit: options?.limit ?? 25,
      p_cursor_id: options?.cursorId ?? undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const meta = (obj.meta && typeof obj.meta === 'object' ? obj.meta : {}) as Record<string, unknown>;
    const rawCursor = meta.next_cursor;
    const nextCursor =
      rawCursor != null && Number.isFinite(Number(rawCursor)) ? Number(rawCursor) : null;
    return {
      data: parseArBillRows(obj.data),
      meta: {
        has_more: Boolean(meta.has_more),
        next_cursor: nextCursor,
      },
    };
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

  async listArBundlesPage(
    tenantId: number,
    options?: {
      bundleKind?: string | null;
      counterpartyProfileId?: number | null;
      status?: BillBundleStatus | null;
      limit?: number;
      cursorId?: number | null;
    },
  ): Promise<PpCursorPage<KernelBillBundleListItem, number | null>> {
    const { data, error } = await supabase.rpc('list_pp_ar_bundles_page', {
      p_tenant_id: tenantId,
      p_bundle_kind: options?.bundleKind ?? 'proxy_purchase_ar',
      p_counterparty_profile_id: options?.counterpartyProfileId ?? undefined,
      p_status: options?.status ?? undefined,
      p_limit: options?.limit ?? 25,
      p_cursor_id: options?.cursorId ?? undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const meta = (obj.meta && typeof obj.meta === 'object' ? obj.meta : {}) as Record<string, unknown>;
    const rawRows = Array.isArray(obj.data) ? obj.data : [];
    const parsed: KernelBillBundleListItem[] = [];
    for (const item of rawRows) {
      if (item == null || typeof item !== 'object') continue;
      const r = item as Record<string, unknown>;
      const id = Number(r.id);
      if (!Number.isFinite(id)) continue;
      parsed.push({
        id,
        bundle_no: typeof r.bundle_no === 'string' ? r.bundle_no : null,
        bundle_kind: typeof r.bundle_kind === 'string' ? r.bundle_kind : 'proxy_purchase_ar',
        title: typeof r.title === 'string' ? r.title : null,
        status: (typeof r.status === 'string' ? r.status : 'open') as BillBundleStatus,
        counterparty_profile_id:
          r.counterparty_profile_id == null ? null : Number(r.counterparty_profile_id),
        currency_code: typeof r.currency_code === 'string' ? r.currency_code : 'BDT',
        meta: (r.meta && typeof r.meta === 'object' ? r.meta : {}) as Record<string, unknown>,
        note: typeof r.note === 'string' ? r.note : null,
        created_at: typeof r.created_at === 'string' ? r.created_at : '',
        updated_at: typeof r.updated_at === 'string' ? r.updated_at : '',
        bill_count: Number(r.bill_count ?? 0),
        total_amount: Number(r.total_amount ?? 0),
        paid_amount: Number(r.paid_amount ?? 0),
        due_amount: Number(r.due_amount ?? 0),
        written_off_amount: Number(r.written_off_amount ?? 0),
      });
    }
    const rawCursor = meta.next_cursor;
    const nextCursor =
      rawCursor != null && Number.isFinite(Number(rawCursor)) ? Number(rawCursor) : null;
    return {
      data: parsed,
      meta: {
        has_more: Boolean(meta.has_more),
        next_cursor: nextCursor,
      },
    };
  },

  async listArStoreOrderGroupsPage(
    tenantId: number,
    options: {
      customerGroupId: number;
      limit?: number;
      cursor?: PpArStoreOrderGroupCursor;
      filter?: 'store' | 'ready' | 'billed' | 'not_billed_not_ready';
    },
  ): Promise<PpCursorPage<PpArStoreOrderGroupRow, PpArStoreOrderGroupCursor>> {
    const { data, error } = await supabase.rpc('list_pp_ar_store_order_groups_page', {
      p_tenant_id: tenantId,
      p_customer_group_id: options.customerGroupId,
      p_limit: options.limit ?? 25,
      p_cursor_store_host: options.cursor?.store_host ?? undefined,
      p_cursor_order_no: options.cursor?.order_no ?? undefined,
      p_filter: options.filter && options.filter !== 'store' ? options.filter : undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const meta = (obj.meta && typeof obj.meta === 'object' ? obj.meta : {}) as Record<string, unknown>;
    const rawRows = Array.isArray(obj.data) ? obj.data : [];
    const parsed: PpArStoreOrderGroupRow[] = [];
    for (const item of rawRows) {
      if (item == null || typeof item !== 'object') continue;
      const r = item as Record<string, unknown>;
      const storeHost = typeof r.store_host === 'string' ? r.store_host : 'unknown';
      const orderNo = typeof r.order_no === 'string' ? r.order_no : 'NO_ORDER';
      const key = typeof r.key === 'string' ? r.key : `${storeHost}::${orderNo}`;
      const rawBillable = Array.isArray(r.billable_lines) ? r.billable_lines : [];
      const parsedBillable = parseLines(rawBillable).map((line, idx) => {
        const raw = (rawBillable[idx] && typeof rawBillable[idx] === 'object'
          ? rawBillable[idx]
          : {}) as Record<string, unknown>;
        return {
          ...line,
          ar_billable_qty: Number(raw.ar_billable_qty ?? 0),
        };
      });
      parsed.push({
        key,
        store_host: storeHost,
        order_no: orderNo,
        order_lines: parseLines(r.order_lines),
        billable_lines: parsedBillable,
        bills: parseArBillRows(r.bills),
        has_charges_bill: Boolean(r.has_charges_bill),
      });
    }
    const rawCursor = meta.next_cursor;
    let nextCursor: PpArStoreOrderGroupCursor = null;
    if (rawCursor && typeof rawCursor === 'object') {
      const c = rawCursor as Record<string, unknown>;
      if (typeof c.store_host === 'string' && typeof c.order_no === 'string') {
        nextCursor = { store_host: c.store_host, order_no: c.order_no };
      }
    }
    return {
      data: parsed,
      meta: {
        has_more: Boolean(meta.has_more),
        next_cursor: nextCursor,
      },
    };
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
    const byCargoApRaw = Array.isArray(obj.by_cargo_ap_bill) ? obj.by_cargo_ap_bill : [];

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
        const linesRaw = Array.isArray(r.lines_json) ? r.lines_json : [];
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
          lines_json: linesRaw.map((line) => {
            const lr = (line && typeof line === 'object' ? line : {}) as Record<string, unknown>;
            return {
              line_id: Number(lr.line_id ?? 0),
              description: typeof lr.description === 'string' ? lr.description : '',
              qty: Number(lr.qty ?? 0),
              unit_price: Number(lr.unit_price ?? 0),
              line_total: Number(lr.line_total ?? 0),
              kind: typeof lr.kind === 'string' ? lr.kind : 'item',
            };
          }),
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
      by_cargo_ap_bill: byCargoApRaw.map((item) => {
        const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
        return {
          ap_bill_id: Number(r.ap_bill_id ?? 0),
          invoice_no: typeof r.invoice_no === 'string' ? r.invoice_no : null,
          cargo_invoice_no: typeof r.cargo_invoice_no === 'string' ? r.cargo_invoice_no : null,
          invoice_date: typeof r.invoice_date === 'string' ? r.invoice_date : null,
          status: typeof r.status === 'string' ? r.status : 'draft',
          pp_cargo_group_id: r.pp_cargo_group_id == null ? null : Number(r.pp_cargo_group_id),
          cargo_partner_name: typeof r.cargo_partner_name === 'string' ? r.cargo_partner_name : null,
          pp_shipment_id: r.pp_shipment_id == null ? null : Number(r.pp_shipment_id),
          shipment_code: typeof r.shipment_code === 'string' ? r.shipment_code : null,
          shipment_name: typeof r.shipment_name === 'string' ? r.shipment_name : null,
          total_weight_kg: r.total_weight_kg == null ? null : Number(r.total_weight_kg),
          currency_code: typeof r.currency_code === 'string' ? r.currency_code : 'BDT',
          total_amount: Number(r.total_amount ?? 0),
          paid_amount: Number(r.paid_amount ?? 0),
          due_amount: Number(r.due_amount ?? 0),
          note: typeof r.note === 'string' ? r.note : null,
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

  async getStoreReportList(
    tenantId: number,
    params?: {
      periodMode?: 'month' | 'year' | null;
      periodMonth?: string | null;
      periodYear?: number | null;
    },
  ): Promise<PpStoreReportRow[]> {
    const { data, error } = await supabase.rpc('get_pp_store_report_list' as never, {
      p_tenant_id: tenantId,
      p_period_mode: params?.periodMode ?? null,
      p_period_month: params?.periodMonth ?? null,
      p_period_year: params?.periodYear ?? null,
    } as never);
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const rowsRaw = Array.isArray(obj.rows) ? obj.rows : [];
    return rowsRaw.map((item) => {
      const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
      const storeHost = typeof r.store_host === 'string' ? r.store_host : 'unknown';
      const currencyCode = typeof r.currency_code === 'string' ? r.currency_code : 'BDT';
      return {
        row_key: typeof r.row_key === 'string' ? r.row_key : `${storeHost}::${currencyCode}`,
        store_host: storeHost,
        currency_code: currencyCode,
        bill_count: Number(r.bill_count ?? 0),
        open_bill_count: Number(r.open_bill_count ?? 0),
        draft_bill_count: Number(r.draft_bill_count ?? 0),
        total_order_value: Number(r.total_order_value ?? 0),
        items_total: Number(r.items_total ?? 0),
        extras_total: Number(r.extras_total ?? 0),
        total_paid: Number(r.total_paid ?? 0),
        total_due: Number(r.total_due ?? 0),
        paid_in_period: Number(r.paid_in_period ?? 0),
      };
    });
  },

  async getStoreReportDetail(tenantId: number, storeHost: string): Promise<PpStoreReportDetail> {
    const { data, error } = await supabase.rpc('get_pp_store_report_detail' as never, {
      p_tenant_id: tenantId,
      p_store_host: storeHost,
    } as never);
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const summariesRaw = Array.isArray(obj.currency_summaries) ? obj.currency_summaries : [];
    const billsRaw = Array.isArray(obj.bills) ? obj.bills : [];
    return {
      store_host: typeof obj.store_host === 'string' ? obj.store_host : storeHost,
      currency_summaries: summariesRaw.map((item) => {
        const s = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
        return {
          currency_code: typeof s.currency_code === 'string' ? s.currency_code : 'BDT',
          bill_count: Number(s.bill_count ?? 0),
          open_bill_count: Number(s.open_bill_count ?? 0),
          draft_bill_count: Number(s.draft_bill_count ?? 0),
          paid_bill_count: Number(s.paid_bill_count ?? 0),
          total_order_value: Number(s.total_order_value ?? 0),
          items_total: Number(s.items_total ?? 0),
          extras_total: Number(s.extras_total ?? 0),
          total_paid: Number(s.total_paid ?? 0),
          total_due: Number(s.total_due ?? 0),
        };
      }),
      bills: billsRaw.map((item) => {
        const b = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
        return {
          bill_id: Number(b.bill_id ?? 0),
          invoice_no: typeof b.invoice_no === 'string' ? b.invoice_no : null,
          invoice_date: typeof b.invoice_date === 'string' ? b.invoice_date : null,
          created_at: typeof b.created_at === 'string' ? b.created_at : null,
          status: typeof b.status === 'string' ? b.status : 'draft',
          currency_code: typeof b.currency_code === 'string' ? b.currency_code : 'BDT',
          pp_supplier_group_id:
            b.pp_supplier_group_id == null ? null : Number(b.pp_supplier_group_id),
          supplier_name: typeof b.supplier_name === 'string' ? b.supplier_name : null,
          items_amount: Number(b.items_amount ?? 0),
          shipping_amount: Number(b.shipping_amount ?? 0),
          tax_amount: Number(b.tax_amount ?? 0),
          other_amount: Number(b.other_amount ?? 0),
          extras_amount: Number(b.extras_amount ?? 0),
          total_amount: Number(b.total_amount ?? 0),
          paid_amount: Number(b.paid_amount ?? 0),
          due_amount: Number(b.due_amount ?? 0),
          note: typeof b.note === 'string' ? b.note : null,
          line_count: Number(b.line_count ?? 0),
        };
      }),
    };
  },

  async getCargoReportList(
    tenantId: number,
    params?: {
      periodMode?: 'month' | 'year' | null;
      periodMonth?: string | null;
      periodYear?: number | null;
    },
  ): Promise<PpCargoReportRow[]> {
    const { data, error } = await supabase.rpc('get_pp_cargo_report_list', {
      p_tenant_id: tenantId,
      p_period_mode: params?.periodMode ?? undefined,
      p_period_month: params?.periodMonth ?? undefined,
      p_period_year: params?.periodYear ?? undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const rowsRaw = Array.isArray(obj.rows) ? obj.rows : [];
    return rowsRaw.map((item) => {
      const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
      const cargoGroupId = r.pp_cargo_group_id == null ? null : Number(r.pp_cargo_group_id);
      const currencyCode = typeof r.currency_code === 'string' ? r.currency_code : 'GBP';
      return {
        row_key:
          typeof r.row_key === 'string'
            ? r.row_key
            : `${cargoGroupId ?? 'none'}::${currencyCode}`,
        pp_cargo_group_id: cargoGroupId,
        cargo_partner_name:
          typeof r.cargo_partner_name === 'string' ? r.cargo_partner_name : 'Unassigned Cargo',
        currency_code: currencyCode,
        bill_count: Number(r.bill_count ?? 0),
        open_bill_count: Number(r.open_bill_count ?? 0),
        draft_bill_count: Number(r.draft_bill_count ?? 0),
        shipped_weight_kg: Number(r.shipped_weight_kg ?? 0),
        billed_weight_kg: Number(r.billed_weight_kg ?? 0),
        total_billed: Number(r.total_billed ?? 0),
        total_paid: Number(r.total_paid ?? 0),
        total_due: Number(r.total_due ?? 0),
        paid_in_period: Number(r.paid_in_period ?? 0),
        claim_debit_balance: Number(r.claim_debit_balance ?? 0),
        ap_cargo_bdt: Number(r.ap_cargo_bdt ?? 0),
        ar_cargo_bdt: Number(r.ar_cargo_bdt ?? 0),
        cargo_margin_bdt: Number(r.cargo_margin_bdt ?? 0),
      };
    });
  },

  async getCargoReportDetail(
    tenantId: number,
    cargoGroupId: number | null,
    currencyCode?: string | null,
  ): Promise<PpCargoReportDetailBill[]> {
    const { data, error } = await supabase.rpc('get_pp_cargo_report_detail', {
      p_tenant_id: tenantId,
      p_pp_cargo_group_id: cargoGroupId ?? undefined,
      p_currency_code: currencyCode ?? undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const billsRaw = Array.isArray(obj.bills) ? obj.bills : [];
    return billsRaw.map((item) => {
      const b = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
      return {
        ap_bill_id: Number(b.ap_bill_id ?? 0),
        invoice_no: typeof b.invoice_no === 'string' ? b.invoice_no : null,
        cargo_invoice_no: typeof b.cargo_invoice_no === 'string' ? b.cargo_invoice_no : null,
        invoice_date: typeof b.invoice_date === 'string' ? b.invoice_date : null,
        status: typeof b.status === 'string' ? b.status : 'draft',
        shipment_id: b.shipment_id == null ? null : Number(b.shipment_id),
        shipment_code: typeof b.shipment_code === 'string' ? b.shipment_code : null,
        shipment_name: typeof b.shipment_name === 'string' ? b.shipment_name : null,
        weight_kg: Number(b.weight_kg ?? 0),
        billed_weight_kg: Number(b.billed_weight_kg ?? 0),
        currency_code: typeof b.currency_code === 'string' ? b.currency_code : 'GBP',
        total_amount: Number(b.total_amount ?? 0),
        paid_amount: Number(b.paid_amount ?? 0),
        due_amount: Number(b.due_amount ?? 0),
        ap_cargo_bdt: Number(b.ap_cargo_bdt ?? 0),
        ar_cargo_bdt: Number(b.ar_cargo_bdt ?? 0),
        note: typeof b.note === 'string' ? b.note : null,
      };
    });
  },

  async getSupplierReportList(
    tenantId: number,
    params?: {
      periodMode?: 'month' | 'year' | null;
      periodMonth?: string | null;
      periodYear?: number | null;
    },
  ): Promise<PpSupplierReportRow[]> {
    const { data, error } = await supabase.rpc('get_pp_supplier_report_list', {
      p_tenant_id: tenantId,
      p_period_mode: params?.periodMode ?? undefined,
      p_period_month: params?.periodMonth ?? undefined,
      p_period_year: params?.periodYear ?? undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const rowsRaw = Array.isArray(obj.rows) ? obj.rows : [];
    return rowsRaw.map((item) => {
      const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
      const supplierGroupId =
        r.pp_supplier_group_id == null ? null : Number(r.pp_supplier_group_id);
      const currencyCode = typeof r.currency_code === 'string' ? r.currency_code : 'GBP';
      return {
        row_key:
          typeof r.row_key === 'string'
            ? r.row_key
            : `${supplierGroupId ?? 'none'}::${currencyCode}`,
        pp_supplier_group_id: supplierGroupId,
        supplier_name:
          typeof r.supplier_name === 'string' ? r.supplier_name : 'Unassigned Supplier',
        currency_code: currencyCode,
        bill_count: Number(r.bill_count ?? 0),
        open_bill_count: Number(r.open_bill_count ?? 0),
        draft_bill_count: Number(r.draft_bill_count ?? 0),
        total_billed: Number(r.total_billed ?? 0),
        items_total: Number(r.items_total ?? 0),
        extras_total: Number(r.extras_total ?? 0),
        draft_amount: Number(r.draft_amount ?? 0),
        total_paid: Number(r.total_paid ?? 0),
        total_due: Number(r.total_due ?? 0),
        paid_in_period: Number(r.paid_in_period ?? 0),
      };
    });
  },

  async getSupplierReportDetail(
    tenantId: number,
    supplierGroupId: number | null,
    currencyCode?: string | null,
  ): Promise<PpSupplierReportBill[]> {
    const { data, error } = await supabase.rpc('get_pp_supplier_report_detail', {
      p_tenant_id: tenantId,
      p_pp_supplier_group_id: supplierGroupId ?? undefined,
      p_currency_code: currencyCode ?? undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const billsRaw = Array.isArray(obj.bills) ? obj.bills : [];
    return billsRaw.map((item) => {
      const b = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
      return {
        bill_id: Number(b.bill_id ?? 0),
        invoice_no: typeof b.invoice_no === 'string' ? b.invoice_no : null,
        invoice_date: typeof b.invoice_date === 'string' ? b.invoice_date : null,
        status: typeof b.status === 'string' ? b.status : 'draft',
        store_host: typeof b.store_host === 'string' ? b.store_host : 'unknown',
        currency_code: typeof b.currency_code === 'string' ? b.currency_code : 'GBP',
        items_amount: Number(b.items_amount ?? 0),
        extras_amount: Number(b.extras_amount ?? 0),
        total_amount: Number(b.total_amount ?? 0),
        paid_amount: Number(b.paid_amount ?? 0),
        due_amount: Number(b.due_amount ?? 0),
        note: typeof b.note === 'string' ? b.note : null,
        line_count: Number(b.line_count ?? 0),
      };
    });
  },

  async getCustomerReportList(
    tenantId: number,
    params?: {
      periodMode?: 'month' | 'year' | null;
      periodMonth?: string | null;
      periodYear?: number | null;
    },
  ): Promise<PpCustomerReportRow[]> {
    const { data, error } = await supabase.rpc('get_pp_customer_report_list', {
      p_tenant_id: tenantId,
      p_period_mode: params?.periodMode ?? undefined,
      p_period_month: params?.periodMonth ?? undefined,
      p_period_year: params?.periodYear ?? undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const rowsRaw = Array.isArray(obj.rows) ? obj.rows : [];
    return rowsRaw.map((item) => {
      const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
      const customerGroupId =
        r.pp_customer_group_id == null ? null : Number(r.pp_customer_group_id);
      const currencyCode = typeof r.currency_code === 'string' ? r.currency_code : 'BDT';
      return {
        row_key:
          typeof r.row_key === 'string'
            ? r.row_key
            : `${customerGroupId ?? 'none'}::${currencyCode}`,
        pp_customer_group_id: customerGroupId,
        customer_name:
          typeof r.customer_name === 'string' ? r.customer_name : 'Unassigned Customer',
        currency_code: currencyCode,
        bill_count: Number(r.bill_count ?? 0),
        open_bill_count: Number(r.open_bill_count ?? 0),
        draft_bill_count: Number(r.draft_bill_count ?? 0),
        items_total: Number(r.items_total ?? 0),
        store_charges_total: Number(r.store_charges_total ?? 0),
        cargo_total: Number(r.cargo_total ?? 0),
        total_billed: Number(r.total_billed ?? 0),
        draft_amount: Number(r.draft_amount ?? 0),
        total_paid: Number(r.total_paid ?? 0),
        total_due: Number(r.total_due ?? 0),
        paid_in_period: Number(r.paid_in_period ?? 0),
      };
    });
  },

  async getCustomerReportDetail(
    tenantId: number,
    customerGroupId: number | null,
    currencyCode?: string | null,
  ): Promise<PpCustomerReportBill[]> {
    const { data, error } = await supabase.rpc('get_pp_customer_report_detail', {
      p_tenant_id: tenantId,
      p_pp_customer_group_id: customerGroupId ?? undefined,
      p_currency_code: currencyCode ?? undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const billsRaw = Array.isArray(obj.bills) ? obj.bills : [];
    return billsRaw.map((item) => {
      const b = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
      return {
        bill_id: Number(b.bill_id ?? 0),
        invoice_no: typeof b.invoice_no === 'string' ? b.invoice_no : null,
        invoice_date: typeof b.invoice_date === 'string' ? b.invoice_date : null,
        kind: typeof b.kind === 'string' ? b.kind : 'proxy_purchase_ar',
        status: typeof b.status === 'string' ? b.status : 'draft',
        store_host: typeof b.store_host === 'string' ? b.store_host : null,
        currency_code: typeof b.currency_code === 'string' ? b.currency_code : 'BDT',
        items_amount: Number(b.items_amount ?? 0),
        extras_amount: Number(b.extras_amount ?? 0),
        total_amount: Number(b.total_amount ?? 0),
        paid_amount: Number(b.paid_amount ?? 0),
        due_amount: Number(b.due_amount ?? 0),
        note: typeof b.note === 'string' ? b.note : null,
        line_count: Number(b.line_count ?? 0),
      };
    });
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
  lines_json: PpReportSafeLine[];
  customer_status_json: PpBillingReportApCustomerStatus[];
};

export type PpBillingReportCargoApBillRow = {
  ap_bill_id: number;
  invoice_no: string | null;
  cargo_invoice_no: string | null;
  invoice_date: string | null;
  status: string;
  pp_cargo_group_id: number | null;
  cargo_partner_name: string | null;
  pp_shipment_id: number | null;
  shipment_code: string | null;
  shipment_name: string | null;
  total_weight_kg: number | null;
  currency_code: string;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  note: string | null;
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
  by_cargo_ap_bill: PpBillingReportCargoApBillRow[];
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

export type PpStoreReportRow = {
  row_key: string;
  store_host: string;
  currency_code: string;
  bill_count: number;
  open_bill_count: number;
  draft_bill_count: number;
  total_order_value: number;
  items_total: number;
  extras_total: number;
  total_paid: number;
  total_due: number;
  paid_in_period: number;
};

export type PpStoreReportCurrencySummary = {
  currency_code: string;
  bill_count: number;
  open_bill_count: number;
  draft_bill_count: number;
  paid_bill_count: number;
  total_order_value: number;
  items_total: number;
  extras_total: number;
  total_paid: number;
  total_due: number;
};

export type PpStoreReportBill = {
  bill_id: number;
  invoice_no: string | null;
  invoice_date: string | null;
  created_at: string | null;
  status: string;
  currency_code: string;
  pp_supplier_group_id: number | null;
  supplier_name: string | null;
  items_amount: number;
  shipping_amount: number;
  tax_amount: number;
  other_amount: number;
  extras_amount: number;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  note: string | null;
  line_count: number;
};

export type PpStoreReportDetail = {
  store_host: string;
  currency_summaries: PpStoreReportCurrencySummary[];
  bills: PpStoreReportBill[];
};

export type PpCargoReportRow = {
  row_key: string;
  pp_cargo_group_id: number | null;
  cargo_partner_name: string;
  currency_code: string;
  bill_count: number;
  open_bill_count: number;
  draft_bill_count: number;
  shipped_weight_kg: number;
  billed_weight_kg: number;
  total_billed: number;
  total_paid: number;
  total_due: number;
  paid_in_period: number;
  claim_debit_balance: number;
  ap_cargo_bdt: number;
  ar_cargo_bdt: number;
  cargo_margin_bdt: number;
};

export type PpCargoReportDetailBill = {
  ap_bill_id: number;
  invoice_no: string | null;
  cargo_invoice_no: string | null;
  invoice_date: string | null;
  status: string;
  shipment_id: number | null;
  shipment_code: string | null;
  shipment_name: string | null;
  weight_kg: number;
  billed_weight_kg: number;
  currency_code: string;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  ap_cargo_bdt: number;
  ar_cargo_bdt: number;
  note: string | null;
};

export type PpSupplierReportRow = {
  row_key: string;
  pp_supplier_group_id: number | null;
  supplier_name: string;
  currency_code: string;
  bill_count: number;
  open_bill_count: number;
  draft_bill_count: number;
  total_billed: number;
  items_total: number;
  extras_total: number;
  draft_amount: number;
  total_paid: number;
  total_due: number;
  paid_in_period: number;
};

export type PpSupplierReportBill = {
  bill_id: number;
  invoice_no: string | null;
  invoice_date: string | null;
  status: string;
  store_host: string;
  currency_code: string;
  items_amount: number;
  extras_amount: number;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  note: string | null;
  line_count: number;
};

export type PpCustomerReportRow = {
  row_key: string;
  pp_customer_group_id: number | null;
  customer_name: string;
  currency_code: string;
  bill_count: number;
  open_bill_count: number;
  draft_bill_count: number;
  items_total: number;
  store_charges_total: number;
  cargo_total: number;
  total_billed: number;
  draft_amount: number;
  total_paid: number;
  total_due: number;
  paid_in_period: number;
};

export type PpCustomerReportBill = {
  bill_id: number;
  invoice_no: string | null;
  invoice_date: string | null;
  kind: string;
  status: string;
  store_host: string | null;
  currency_code: string;
  items_amount: number;
  extras_amount: number;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  note: string | null;
  line_count: number;
};