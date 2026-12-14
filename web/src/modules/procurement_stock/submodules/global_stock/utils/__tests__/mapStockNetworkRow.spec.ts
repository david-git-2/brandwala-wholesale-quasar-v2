import { describe, expect, it } from 'vitest';
import type { StockNetworkRow } from '../../types';
import {
  mapStockNetworkToGlobalStockRow,
  mapStockNetworkToInventoryView,
  mapStockNetworkToWarehouseLot,
} from '../mapStockNetworkRow';

const networkRow = (available_atp: number | null): StockNetworkRow => ({
  global_stock_id: 9,
  product_id: 3,
  name: 'Blue shirt',
  barcode: null,
  product_code: null,
  image_url: null,
  shipment_name: 'Ship A',
  tenant_id: 1,
  holding_tenant_id: 1,
  holding_tenant_name: null,
  allocated_qty: 20,
  global_qty: 40,
  excellent_qty: 40,
  box_less_qty: 0,
  box_damage_qty: 0,
  expired_qty: 0,
  stolen_qty: 0,
  reserved_qty: 5,
  total_qty: 40,
  is_own_tenant: true,
  is_pickable: true,
  sort_rank: 0,
  product_group_key: 'p-3',
  available_atp,
  shipment_id: 2,
  shipment_item_id: 4,
  purchase_price: 10,
  product_weight: 0.2,
  package_weight: 0.3,
  ordered_quantity: 40,
  shipment_type: 'international',
});

describe('mapStockNetworkToGlobalStockRow', () => {
  it('keeps available_atp instead of parent on-hand', () => {
    const mapped = mapStockNetworkToGlobalStockRow(networkRow(7));
    expect(mapped.available_atp).toBe(7);
    expect(mapped.is_pickable).toBe(true);
    expect(mapped.excellent_qty).toBe(40);

    const view = mapStockNetworkToInventoryView(networkRow(7));
    expect(view.quantities.available).toBe(7);
    expect(view.quantities.usable).toBe(7);
    expect(view.stock.available_quantity).toBe(7);

    const lot = mapStockNetworkToWarehouseLot(networkRow(7));
    expect(lot.quantity).toBe(7);
    expect(lot.quantity).not.toBe(40);
  });
});
