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
};

export type PpArBillHeader = PpApBillHeader & {
  profit_pct?: number | null;
  books_exchange_rate?: number | null;
  txn_currency_code?: string | null;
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
  };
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
  ): Promise<CreatePpApBillResult> {
    const { data, error } = await supabase.rpc('create_pp_ap_bill_from_lines', {
      p_tenant_id: tenantId,
      p_line_ids: lineIds,
      p_currency_code: currencyCode,
      p_note: note?.trim() || undefined,
      p_quantities: quantities ?? undefined,
      p_web_purchase_prices: webPurchasePrices ?? undefined,
      p_shipping_fee: shippingFee ?? undefined,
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

  async createArBillFromLines(
    tenantId: number,
    lineIds: number[],
    profitPct: number,
    booksExchangeRate: number,
    note?: string | null,
    quantities?: PpBillQuantitiesMap | null,
  ): Promise<CreatePpApBillResult> {
    const { data, error } = await supabase.rpc('create_pp_ar_bill_from_lines', {
      p_tenant_id: tenantId,
      p_line_ids: lineIds,
      p_profit_pct: profitPct,
      p_books_exchange_rate: booksExchangeRate,
      p_note: note?.trim() || undefined,
      p_quantities: quantities ?? undefined,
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
    });
    if (error) throw error;
    return parseCreateBillResult(data) as UpdatePpApBillDraftResult;
  },
};