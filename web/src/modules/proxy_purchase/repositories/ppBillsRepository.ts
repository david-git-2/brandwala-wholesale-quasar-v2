import { supabase } from 'src/boot/supabase';
import { parseLines } from './ppPurchaseRequestRepository';
import type { PpOrderLine } from '../types/ppPurchaseRequest';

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
    created_at: typeof row.created_at === 'string' ? row.created_at : '',
    updated_at: typeof row.updated_at === 'string' ? row.updated_at : '',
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
  };
}

export const ppBillsRepository = {
  async listProxyPurchaseApBills(
    tenantId: number,
    limit = 100,
  ): Promise<PpKernelBillListRow[]> {
    const { data, error } = await supabase.rpc('rpc_query_bills', {
      p_tenant_id: tenantId,
      p_kinds: ['proxy_purchase_ap'],
      p_include_voided: false,
      p_limit: limit,
    });
    if (error) throw error;
    const envelope = data as { rows?: unknown } | null;
    const rows = Array.isArray(envelope?.rows) ? envelope.rows : [];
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
  ): Promise<CreatePpApBillResult> {
    const { data, error } = await supabase.rpc('create_pp_ap_bill_from_lines', {
      p_tenant_id: tenantId,
      p_line_ids: lineIds,
      p_currency_code: currencyCode,
      p_note: note?.trim() || undefined,
    });
    if (error) throw error;
    return parseCreateBillResult(data);
  },
};