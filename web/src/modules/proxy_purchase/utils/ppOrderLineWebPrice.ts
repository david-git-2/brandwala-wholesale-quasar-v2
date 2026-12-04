/** Checkout web price lives on purchase batches, not the order-line estimate. */
export function ppOrderLineCheckoutWebPrice(line: {
  purchase_batches?: Array<{ web_purchase_price?: number | null }> | null;
}): number | null {
  for (const batch of line.purchase_batches ?? []) {
    const n = Number(batch.web_purchase_price);
    if (batch.web_purchase_price != null && Number.isFinite(n)) return n;
  }
  return null;
}
