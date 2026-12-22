import type { StockNetworkRow } from 'src/modules/procurement_stock/submodules/global_stock/types';
import {
  catalogBillLineRowToKernelLine,
  isCatalogBillChargeLine,
  kernelLinesToJson,
  type CatalogBillLineSourceRow,
} from 'src/modules/shop_order/utils/catalogBillKernelLines';
import type { ProductBasedCostingItem } from '../types';

export const PBC_BILL_LINE_SOURCE_ENTITY = 'public.product_based_costing_items';

export function pbcBillLineCostingItemId(row: CatalogBillLineSourceRow): number {
  if (row.source_entity === PBC_BILL_LINE_SOURCE_ENTITY && row.source_id) {
    const fromSource = Number(row.source_id);
    if (fromSource > 0) return fromSource;
  }
  const meta = row.line_meta ?? {};
  return Number(meta.product_based_costing_item_id ?? 0);
}

export function qtyOnBillForPbcItem(
  lines: CatalogBillLineSourceRow[],
  costingItemId: number,
): number {
  return lines.reduce((sum, row) => {
    if (isCatalogBillChargeLine(row)) return sum;
    if (pbcBillLineCostingItemId(row) !== costingItemId) return sum;
    return sum + Number(row.quantity ?? 0);
  }, 0);
}

const kernelLinePbcItemId = (line: Record<string, unknown>): number => {
  if (line.source_entity === PBC_BILL_LINE_SOURCE_ENTITY && line.source_id != null) {
    const fromSource = Number(line.source_id);
    if (fromSource > 0) return fromSource;
  }
  const meta = (line.meta ?? {}) as Record<string, unknown>;
  return Number(meta.product_based_costing_item_id ?? 0);
};

const kernelLineSourceStockId = (line: Record<string, unknown>): number => {
  const meta = (line.meta ?? {}) as Record<string, unknown>;
  const source = Number(meta.source_global_stock_id ?? 0);
  return source > 0 ? source : Number(line.global_stock_id ?? 0);
};

export type PbcStockPickRowLike = {
  global_stock_id: number | string;
  shipment_item_id?: number | null;
  shipment_id?: number | null;
  shipment_name?: string | null;
  name?: string | null;
  item_name?: string | null;
  barcode?: string | null;
  product_code?: string | null;
};

export function buildPbcBillKernelLineFromStock(input: {
  costingItem: ProductBasedCostingItem;
  stockRow: PbcStockPickRowLike | StockNetworkRow;
  quantity: number;
  currencyCode: string;
}): Record<string, unknown> {
  const offer = Number(input.costingItem.offer_price ?? 0);
  const unit = Number.isFinite(offer) && offer >= 0 ? offer : 0;
  const qty = input.quantity;
  const stockId = Number(input.stockRow.global_stock_id);
  const rowAny = input.stockRow as PbcStockPickRowLike;
  const name =
    (input.costingItem.name ?? '').trim() ||
    (rowAny.name ?? rowAny.item_name ?? '').trim() ||
    'Line';

  return {
    item_kind: 'stock',
    description: name,
    quantity: qty,
    unit_price: unit,
    line_total: unit * qty,
    source_entity: PBC_BILL_LINE_SOURCE_ENTITY,
    source_id: String(input.costingItem.id),
    global_stock_id: stockId,
    shipment_item_id: input.stockRow.shipment_item_id ?? undefined,
    meta: {
      currency_code: input.currencyCode,
      barcode: input.stockRow.barcode,
      product_code: input.stockRow.product_code,
      product_based_costing_item_id: input.costingItem.id,
      source_global_stock_id: stockId,
    },
  };
}

export function removePbcKernelLineForItemStock(
  lines: Record<string, unknown>[],
  costingItemId: number,
  sourceStockId: number,
): Record<string, unknown>[] {
  return lines.filter((line) => {
    if (kernelLinePbcItemId(line) !== costingItemId) return true;
    return kernelLineSourceStockId(line) !== sourceStockId;
  });
}

export function removePbcKernelLinesForItem(
  lines: Record<string, unknown>[],
  costingItemId: number,
): Record<string, unknown>[] {
  return lines.filter((line) => kernelLinePbcItemId(line) !== costingItemId);
}

export function mergePbcStockIntoKernelLines(
  existing: Record<string, unknown>[],
  costingItemId: number,
  sourceStockId: number,
  newLine: Record<string, unknown>,
): Record<string, unknown>[] {
  const idx = existing.findIndex(
    (line) =>
      kernelLinePbcItemId(line) === costingItemId &&
      kernelLineSourceStockId(line) === sourceStockId,
  );
  if (idx < 0) {
    return [...existing, newLine];
  }
  const nextQty = Number(newLine.quantity ?? 0);
  const unit = Number(newLine.unit_price ?? existing[idx]!.unit_price ?? 0);
  return existing.map((line, i) =>
    i === idx
      ? {
          ...line,
          ...newLine,
          quantity: nextQty,
          unit_price: unit,
          line_total: unit * nextQty,
        }
      : line,
  );
}

export function catalogRowsToPbcKernelLines(rows: CatalogBillLineSourceRow[]): Record<string, unknown>[] {
  return rows
    .filter((row) => !isCatalogBillChargeLine(row))
    .map(catalogBillLineRowToKernelLine);
}

export { kernelLinesToJson };