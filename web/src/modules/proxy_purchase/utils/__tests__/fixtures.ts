import type {
  PpOrderLine,
  PpOrderLineShipmentAllocation,
  PpPurchaseBatch,
} from '../../types/ppPurchaseRequest';

/** Create a deterministic `PpOrderLine` fixture for unit tests. */
export function makeOrderLine(overrides: Partial<PpOrderLine> = {}): PpOrderLine {
  return {
    id: 1,
    purchase_request_id: 1,
    pp_customer_group_id: 1,
    url: 'https://example.com/item',
    tracking_url: null,
    tracking_urls: [],
    tracking_id: null,
    tracking_ids: [],
    needed_qty: 1,
    description: null,
    product_name: 'Test item',
    image_url: null,
    unit_price: 10,
    web_purchase_price: 10,
    currency_code: 'GBP',
    pp_supplier_group_id: 2,
    shipment_id: null,
    is_added_to_cart: false,
    added_to_cart_at: null,
    placement_status: 'order_placed',
    placed_qty: 1,
    status: 'processing',
    created_at: '2026-12-01T00:00:00Z',
    ...overrides,
  };
}

/** Create a deterministic `PpPurchaseBatch` fixture for unit tests. */
export function makePurchaseBatch(overrides: Partial<PpPurchaseBatch> = {}): PpPurchaseBatch {
  return {
    id: 1,
    origin_order_number: 'ORD-1001',
    placed_qty: 1,
    web_purchase_price: 10,
    currency_code: 'GBP',
    payment_ref: null,
    uk_good_received: 0,
    created_at: '2026-12-01T00:00:00Z',
    ...overrides,
  };
}

/** Create a deterministic `PpOrderLineShipmentAllocation` fixture for unit tests. */
export function makeShipmentAllocation(
  overrides: Partial<PpOrderLineShipmentAllocation> = {},
): PpOrderLineShipmentAllocation {
  return {
    shipment_line_id: 1,
    shipment_id: 1,
    shipment_code: 'PPS-261209-0001',
    name: 'Shipment 1',
    status: 'in_flight',
    qty: 1,
    cargo_received_qty: 0,
    local_received_qty: 0,
    local_lost_qty: 0,
    local_damaged_qty: 0,
    ...overrides,
  };
}
