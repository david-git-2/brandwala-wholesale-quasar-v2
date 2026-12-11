import type { PpOrderLine, PpOrderLineBillRef } from '../types/ppPurchaseRequest';

export function parsePpOrderLineBillRefs(raw: unknown): PpOrderLineBillRef[] {
  if (!Array.isArray(raw)) return [];
  const out: PpOrderLineBillRef[] = [];
  for (const item of raw) {
    if (item == null || typeof item !== 'object') continue;
    const row = item as Record<string, unknown>;
    const billId = typeof row.bill_id === 'number' ? row.bill_id : Number(row.bill_id);
    if (!Number.isFinite(billId)) continue;
    out.push({
      bill_id: billId,
      invoice_no: typeof row.invoice_no === 'string' ? row.invoice_no : null,
      status: typeof row.status === 'string' ? row.status : null,
    });
  }
  return out;
}

export function ppOrderLineApBills(line: PpOrderLine): PpOrderLineBillRef[] {
  return line.ap_bills ?? [];
}

export function ppOrderLineArBills(line: PpOrderLine): PpOrderLineBillRef[] {
  return line.ar_bills ?? [];
}

export function ppOrderLineBillLabel(ref: PpOrderLineBillRef): string {
  return ref.invoice_no?.trim() || `#${ref.bill_id}`;
}