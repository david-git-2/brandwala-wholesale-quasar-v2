import type { GlobalInvoiceDetail } from 'src/modules/finance/submodules/bills_pays/types/invoice';
import type { BillDetailBundleLine } from 'src/modules/finance/submodules/bills_pays/repositories/billsRepository';
import { isInvWsWholesaleBill } from './wholesaleKernelBill';

export function metaNumber(
  meta: Record<string, unknown> | null | undefined,
  key: string,
): number | null {
  if (!meta) return null;
  const raw = meta[key];
  if (raw == null || raw === '') return null;
  const n = Number(raw);
  return Number.isFinite(n) ? n : null;
}

export function billLineRefsCaption(input: {
  sku?: string | null;
  globalStockId?: number | null;
  shipmentItemId?: number | null;
  shipmentId?: number | null;
}): string | null {
  const sku = typeof input.sku === 'string' ? input.sku.trim() : '';
  if (sku) return sku;

  const parts: string[] = [];
  const stock = input.globalStockId;
  if (stock != null && Number(stock) > 0) {
    parts.push(`Stock #${stock}`);
  }
  const si = input.shipmentItemId;
  if (si != null && Number(si) > 0) {
    parts.push(`SI #${si}`);
  }
  const ship = input.shipmentId;
  if (ship != null && Number(ship) > 0) {
    parts.push(`Shipment #${ship}`);
  }
  return parts.length ? parts.join(' · ') : null;
}

export function billPreviewLineRefsCaption(
  bill: { invoice_type?: string | null; invoice_no?: string | null } | null | undefined,
  input: {
    sku?: string | null;
    globalStockId?: number | null;
    shipmentItemId?: number | null;
    shipmentId?: number | null;
  },
): string | null {
  if (isInvWsWholesaleBill(bill)) return null;
  return billLineRefsCaption(input);
}

export function metaString(
  meta: Record<string, unknown> | null | undefined,
  key: string,
): string | null {
  if (!meta) return null;
  const raw = meta[key];
  if (typeof raw !== 'string') return null;
  const t = raw.trim();
  return t ? t : null;
}

export function isProxyPurchaseArBill(bill: GlobalInvoiceDetail | null | undefined): boolean {
  if (!bill) return false;
  if (bill.invoice_type !== 'ar') return false;
  return String(bill.source_type ?? '').trim().toLowerCase() === 'proxy_purchase';
}

export type PpArBillLinePricing = {
  sourceUnitPrice: number | null;
  sourceCurrency: string | null;
  billedUnitSource: number | null;
  booksExchangeRate: number | null;
  profitPct: number | null;
};

export function ppArPricingFromLineMeta(
  meta: Record<string, unknown> | null | undefined,
): PpArBillLinePricing {
  return {
    sourceUnitPrice: metaNumber(meta, 'source_unit_price'),
    sourceCurrency: metaString(meta, 'source_currency'),
    billedUnitSource: metaNumber(meta, 'billed_unit_source'),
    booksExchangeRate: metaNumber(meta, 'books_exchange_rate'),
    profitPct: metaNumber(meta, 'profit_pct'),
  };
}

export function ppArPricingFromBillChannelMeta(
  meta: Record<string, unknown> | null | undefined,
): Pick<PpArBillLinePricing, 'booksExchangeRate' | 'profitPct'> & { txnCurrencyCode: string | null } {
  return {
    profitPct: metaNumber(meta, 'profit_pct'),
    booksExchangeRate: metaNumber(meta, 'books_exchange_rate'),
    txnCurrencyCode: metaString(meta, 'txn_currency_code'),
  };
}

export function ppArPricingForDeskLine(line: BillDetailBundleLine): PpArBillLinePricing {
  return ppArPricingFromLineMeta(line.meta ?? null);
}