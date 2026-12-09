import type { PpOrderLine } from '../types/ppPurchaseRequest';

export function ppArCustomerUnitPrice(line: PpOrderLine): number {
  const n = Number(line.unit_price ?? 0);
  return Number.isFinite(n) ? n : 0;
}

/** Local stock available to AR-bill: shipment BD arrival, or manifested qty once the flight is local. */
export function ppArLocalWarehouseCap(line: PpOrderLine): number {
  const fromAlloc = (line.shipment_allocations ?? []).reduce((sum, a) => {
    if (!a.status || a.status === 'cancelled') return sum;
    const lost = a.local_lost_qty ?? 0;
    const dmg = a.local_damaged_qty ?? 0;
    const received = a.local_received_qty ?? 0;
    const atLocal = a.status === 'local_warehouse' || a.status === 'delivered';
    const gross = atLocal
      ? Math.max(received, a.cargo_received_qty ?? 0, a.qty ?? 0)
      : received;
    return sum + Math.max(0, gross - lost - dmg);
  }, 0);
  return Math.max(fromAlloc, line.local_warehouse_qty ?? 0);
}

/** AR bills: remaining local warehouse qty after prior AR bills. Packed qty is not a gate. */
export function ppArBillableQty(
  line: PpOrderLine & { ar_billable_qty?: number | null; packed_qty?: number | null },
): number {
  const billed = line.ar_billed_qty ?? 0;
  const computed = Math.max(0, ppArLocalWarehouseCap(line) - billed);
  const fromRpc =
    line.ar_billable_qty != null && Number.isFinite(Number(line.ar_billable_qty))
      ? Math.max(0, Number(line.ar_billable_qty))
      : 0;
  return Math.max(computed, fromRpc);
}

export function ppArBilledUnitSource(sourceUnit: number, profitPct: number): number {
  return Math.round(sourceUnit * (1 + profitPct / 100) * 10000) / 10000;
}

export function ppArLineTotalBdt(
  line: PpOrderLine,
  profitPct: number,
  booksExchangeRate: number,
  qtyOverride?: number,
): number {
  const qty = qtyOverride ?? ppArBillableQty(line);
  const source = ppArCustomerUnitPrice(line);
  const billedSrc = ppArBilledUnitSource(source, profitPct);
  const unitBdt = billedSrc * booksExchangeRate;
  return Math.round(unitBdt * qty);
}

export function ppArSourceSubtotal(
  lines: PpOrderLine[],
  qtyOf: (l: PpOrderLine) => number = ppArBillableQty,
): number {
  return lines.reduce((sum, l) => sum + qtyOf(l) * ppArCustomerUnitPrice(l), 0);
}

export function ppArProfitAmount(sourceSubtotal: number, profitPct: number): number {
  return Math.round(sourceSubtotal * (profitPct / 100) * 100) / 100;
}

export function ppArAfterProfitSubtotal(sourceSubtotal: number, profitPct: number): number {
  return Math.round((sourceSubtotal + ppArProfitAmount(sourceSubtotal, profitPct)) * 100) / 100;
}

export function ppArFeeTotalBdt(
  amountSource: number,
  profitPct: number,
  applyProfitOnFees: boolean,
  booksExchangeRate: number,
): number {
  const src = Math.max(0, Number(amountSource || 0));
  if (src <= 0) return 0;
  const effProfit = applyProfitOnFees ? Number(profitPct || 0) : 0;
  const billedSrc = ppArBilledUnitSource(src, effProfit);
  return Math.round(billedSrc * booksExchangeRate);
}

export function ppArExtrasBdtTotal(
  shippingFee: number,
  taxFee: number,
  otherFee: number,
  profitPct: number,
  applyProfitOnFees: boolean,
  booksExchangeRate: number,
): number {
  return (
    ppArFeeTotalBdt(shippingFee, profitPct, applyProfitOnFees, booksExchangeRate) +
    ppArFeeTotalBdt(taxFee, profitPct, applyProfitOnFees, booksExchangeRate) +
    ppArFeeTotalBdt(otherFee, profitPct, applyProfitOnFees, booksExchangeRate)
  );
}

export function ppArBdtGrandTotal(
  lines: PpOrderLine[],
  profitPct: number,
  booksExchangeRate: number,
  qtyOf: (l: PpOrderLine) => number = ppArBillableQty,
): number {
  return Math.round(
    lines.reduce(
      (sum, l) => sum + ppArLineTotalBdt(l, profitPct, booksExchangeRate, qtyOf(l)),
      0,
    ),
  );
}