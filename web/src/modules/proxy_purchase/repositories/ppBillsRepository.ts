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
  profit_pct?: number | null;
  books_exchange_rate?: number | null;
  txn_currency_code?: string | null;
  apply_profit_on_fees?: boolean;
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
      currency_code: typeof row.currency_code === 'string' ? row.currency_code : 'GBP',
      store_host: typeof row.store_host === 'string' ? row.store_host : null,
      customer_count: Number(row.customer_count ?? 1),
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

function parseArBillBundle(data: unknown): PpArBillBundle {
  if (data == null || typeof data !== 'object') {
    throw new Error('Invalid bill response.');
  }
  const root = data as Record<string, unknown>;
  const billRaw = root.bill;
  if (billRaw == null || typeof billRaw !== 'object') {
    throw new Error('Invalid bill response.');
  }
  const bill = parseArBillHeader(billRaw as Record<string, unknown>);
  if (!bill) throw new Error('Invalid bill response.');
  return {
    bill,
    lines: parseLines(root.lines),
    candidates: parseLines(root.candidates),
    ap_extras_summary: parseApExtrasSummary(root.ap_extras_summary),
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

export const ppBillsRepository = {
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
    });
    if (error) throw error;
    return parseCreateBillResult(data);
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
    });
    if (error) throw error;
    return parseCreateBillResult(data) as UpdatePpApBillDraftResult;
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
};