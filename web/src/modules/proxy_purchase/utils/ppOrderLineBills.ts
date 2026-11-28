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
  const linked = line.ap_bills ?? [];
  if (linked.length > 0) return linked;
  if (line.bill_id != null) {
    return [
      {
        bill_id: line.bill_id,
        invoice_no: line.invoice_no ?? null,
      },
    ];
  }
  return [];
}

export function ppOrderLineArBills(line: PpOrderLine): PpOrderLineBillRef[] {
  const linked = line.ar_bills ?? [];
  if (linked.length > 0) return linked;
  if (line.ar_bill_id != null) {
    return [
      {
        bill_id: line.ar_bill_id,
        invoice_no: line.ar_invoice_no ?? null,
      },
    ];
  }
  return [];
}

export function ppOrderLineBillLabel(ref: PpOrderLineBillRef): string {
  return ref.invoice_no?.trim() || `#${ref.bill_id}`;
}