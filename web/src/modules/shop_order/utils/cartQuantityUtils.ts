import type { ShopType } from '../types';

/** Catalog shop default step / minimum when product MOQ is ≤ this value. */
export const VENDOR_CATALOG_DEFAULT_MOQ = 6;

type MoqSource = {
  minimum_order_quantity?: number | null;
  minimum_quantity?: number | null;
  moq?: number | null;
};

/** fixed_price / dropship step by 1. vendor_catalog: min 6, or product MOQ when > 6. */
export function resolveShopCartItemMoq(
  item: MoqSource,
  shopType?: ShopType | null,
): number {
  if (shopType !== 'vendor_catalog') return 1;

  const productMoq = Math.floor(Number(item.minimum_order_quantity ?? item.moq ?? 0)) || 0;
  if (productMoq > VENDOR_CATALOG_DEFAULT_MOQ) return productMoq;
  return VENDOR_CATALOG_DEFAULT_MOQ;
}

/** Max qty the buyer may select (ATP / listing display). Null = no client cap. */
export function resolveCartItemMaxQuantity(
  item: { available_units?: number | null },
): number | null {
  if (item.available_units == null) return null;
  const max = Math.floor(Number(item.available_units));
  if (!Number.isFinite(max) || max < 0) return null;
  return max;
}

export function adjustQtyByMoq(
  currentQty: number,
  delta: number,
  moq: number,
  maxQty?: number | null,
): number {
  const step = Math.max(1, Number(moq) || 1);
  const current = Math.max(step, Number(currentQty) || step);
  const stepDelta = Number(delta) || (delta < 0 ? -step : step);
  let next = current + stepDelta;
  if (next < step) next = step;
  const cap = resolveCartItemMaxQuantity({ available_units: maxQty });
  if (cap != null && cap > 0) {
    next = Math.min(next, cap);
  }
  return next;
}
