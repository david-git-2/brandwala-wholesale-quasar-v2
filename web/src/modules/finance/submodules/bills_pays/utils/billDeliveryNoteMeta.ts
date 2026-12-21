export type BillDeliveryNoteMeta = {
  line_batches: Record<string, string[]>;
};

export function stripBatchCodeDate(value: string): string {
  return value
    .replace(/\s*-\s*\d{1,4}[/-]\d{1,2}[/-]\d{1,4}(?:\s+\d{1,2}:\d{2}(?::\d{2})?)?$/, '')
    .trim();
}

export function normalizeBatchCodeList(raw: unknown): string[] {
  const rawItems = Array.isArray(raw) ? raw : typeof raw === 'string' ? [raw] : [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const entry of rawItems) {
    if (typeof entry !== 'string') continue;
    for (const part of entry.split(',')) {
      const cleaned = stripBatchCodeDate(part.trim());
      if (!cleaned || seen.has(cleaned)) continue;
      seen.add(cleaned);
      out.push(cleaned);
    }
  }
  return out;
}

export function parseBillDeliveryNoteMeta(
  channelMeta: Record<string, unknown> | null | undefined,
): BillDeliveryNoteMeta {
  if (!channelMeta || typeof channelMeta !== 'object') {
    return { line_batches: {} };
  }
  const dn = channelMeta.delivery_note;
  if (!dn || typeof dn !== 'object' || Array.isArray(dn)) {
    return { line_batches: {} };
  }
  const rawMap = (dn as Record<string, unknown>).line_batches;
  if (!rawMap || typeof rawMap !== 'object' || Array.isArray(rawMap)) {
    return { line_batches: {} };
  }
  const line_batches: Record<string, string[]> = {};
  for (const [key, val] of Object.entries(rawMap as Record<string, unknown>)) {
    line_batches[key] = normalizeBatchCodeList(val);
  }
  return { line_batches };
}

export function resolveLineBatchCodes(params: {
  lineId: number;
  savedLineBatches: Record<string, string[]>;
  productBatchCode?: string | null;
  shipmentBatchCodes?: string[];
}): string[] {
  const key = String(params.lineId);
  if (Object.prototype.hasOwnProperty.call(params.savedLineBatches, key)) {
    return normalizeBatchCodeList(params.savedLineBatches[key]);
  }
  const fromShipment = normalizeBatchCodeList(params.shipmentBatchCodes ?? []);
  if (fromShipment.length) return fromShipment;
  return normalizeBatchCodeList(params.productBatchCode ?? null);
}
