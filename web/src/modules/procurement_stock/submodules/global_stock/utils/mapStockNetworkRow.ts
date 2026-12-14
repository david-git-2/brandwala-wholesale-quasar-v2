import type { GlobalStock } from 'src/modules/procurement_stock/repositories/globalStockRepository';
import type { InventoryItemWithStock, Shipment } from '../types';

import type { GlobalStockRow, StockNetworkRow } from '../types';
import { mapGlobalStockToInventoryView } from './mapGlobalStockToInventoryView';

/** Prefer shared ATP; fall back to allocation/excellent qty for legacy rows. */
export const stockNetworkAvailableQty = (row: StockNetworkRow): number => {
  if (row.available_atp != null && Number.isFinite(row.available_atp)) {
    return Math.max(0, Math.floor(row.available_atp));
  }
  if (row.allocated_qty > 0) return row.allocated_qty;
  return row.excellent_qty;
};

export const mapStockNetworkToGlobalStockRow = (row: StockNetworkRow): GlobalStockRow => ({
  id: row.global_stock_id,
  tenant_id: row.tenant_id ?? row.holding_tenant_id,
  name: row.name,
  shipment_id: row.shipment_id,
  shipment_item_id: row.shipment_item_id,
  ordered_quantity: row.ordered_quantity,
  purchase_price: row.purchase_price,
  product_weight: row.product_weight,
  package_weight: row.package_weight,
  shipment_type: row.shipment_type,
  received_weight: row.received_weight,
  landed_cost_bdt: row.landed_cost_bdt,
  product_id: row.product_id,
  barcode: row.barcode,
  product_code: row.product_code,
  image_url: row.image_url,
  excellent_qty: row.excellent_qty,
  box_less_qty: row.box_less_qty,
  box_damage_qty: row.box_damage_qty,
  expired_qty: row.expired_qty,
  stolen_qty: row.stolen_qty,
  reserved_qty: row.reserved_qty,
  total_qty: row.total_qty,
  available_atp: row.available_atp ?? null,
  is_pickable: row.is_pickable,
});

/** Child stock list: show free-to-sell ATP, not parent on-hand. */
export const mapStockNetworkToWarehouseLot = (row: StockNetworkRow): GlobalStock => {
  const quantity = stockNetworkAvailableQty(row);
  const availability = row.excellent_qty > 0 ? 'sellable' : row.reserved_qty > 0 ? 'held' : 'unsellable';
  return {
    id: row.global_stock_id,
    tenant_id: row.tenant_id,
    shipment_item_id: row.shipment_item_id,
    product_id: row.product_id,
    shipment_id: row.shipment_id,
    quantity,
    is_usable: row.is_pickable,
    created_at: '',
    updated_at: '',
    ordered_quantity: row.ordered_quantity,
    item_name: row.name,
    product_code: row.product_code,
    barcode: row.barcode,
    image_url: row.image_url,
    purchase_price: row.purchase_price,
    product_weight: row.product_weight,
    package_weight: row.package_weight,
    landed_cost_bdt: row.landed_cost_bdt ?? null,
    shipment_name: row.shipment_name ?? '',
    shipment_type: row.shipment_type,
    shipment_status: 'received',
    received_weight: row.received_weight,
    availability,
    location_id: row.location_id ?? null,
    location_name: row.location_name ?? null,
    stock_type_description: '',
    is_sellable: row.is_pickable && availability === 'sellable',
  };
};

export const mapStockNetworkToInventoryView = (
  row: StockNetworkRow,
  shipment?: Shipment | null,
): InventoryItemWithStock =>
  mapGlobalStockToInventoryView(mapStockNetworkToGlobalStockRow(row), shipment);

export type StockNetworkProductGroup = {
  key: string;
  product_id: number | null;
  name: string;
  image_url: string | null;
  barcode: string | null;
  product_code: string | null;
  resolvedUnitCost?: number;
  global_stock_id: number;
  shipment_id: number;
  contexts: StockNetworkRow[];
};

export const groupStockNetworkRows = (rows: StockNetworkRow[]): StockNetworkProductGroup[] => {
  const groups = new Map<string, StockNetworkProductGroup>();

  for (const row of rows) {
    const key = row.product_group_key;
    let group = groups.get(key);
    if (!group) {
      group = {
        key,
        product_id: row.product_id,
        name: row.name,
        image_url: row.image_url,
        barcode: row.barcode,
        product_code: row.product_code,
        global_stock_id: row.global_stock_id,
        shipment_id: row.shipment_id,
        contexts: [],
        ...(row.resolvedUnitCost != null ? { resolvedUnitCost: row.resolvedUnitCost } : {}),
      };
      groups.set(key, group);
    }
    group.contexts.push(row);
    if (row.resolvedUnitCost != null) {
      group.resolvedUnitCost = row.resolvedUnitCost;
    }
  }

  return Array.from(groups.values());
};

export const pickableContext = (group: StockNetworkProductGroup) =>
  group.contexts.find((ctx) => ctx.is_pickable) ?? group.contexts[0] ?? null;
