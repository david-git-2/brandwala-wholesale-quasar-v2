import { describe, expect, it } from 'vitest';
import type { PpOrderLine } from '../../types/ppPurchaseRequest';
import { derivePpLineQuantityStatus } from '../ppOrderLineQuantityStatus';

function makeLine(overrides: Partial<PpOrderLine>): PpOrderLine {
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
    placement_status: 'delivered',
    placed_qty: 1,
    status: 'done',
    created_at: '2026-12-01T00:00:00Z',
    ...overrides,
  };
}

describe('derivePpLineQuantityStatus', () => {
  it('does not warn when delivered qty consumes local warehouse stock (M&S-style line)', () => {
    const line = makeLine({
      id: 5,
      placement_status: 'delivered',
      delivered_qty: 1,
      local_warehouse_qty: 1,
      ar_billed_qty: 1,
      purchase_batches: [
        {
          id: 4,
          origin_order_number: '301-0068097-7192732',
          placed_qty: 1,
          web_purchase_price: 19.2,
          currency_code: 'GBP',
          payment_ref: null,
          uk_good_received: 1,
          created_at: '2026-12-01T00:00:00Z',
        },
      ],
      shipment_allocations: [
        {
          shipment_line_id: 1,
          shipment_id: 1,
          shipment_code: 'PPS-261209-0001',
          name: 'Shipment 1',
          status: 'local_warehouse',
          qty: 1,
          cargo_received_qty: 1,
          local_received_qty: 1,
          local_lost_qty: 0,
          local_damaged_qty: 0,
        },
      ],
    });

    const status = derivePpLineQuantityStatus(line);
    expect(status.statusKey).toBe('delivered');
    expect(status.warnings).toEqual([]);
    expect(status.description).toBe('1 delivered');
  });

  it('still warns when BD pipeline truly exceeds UK good qty', () => {
    const line = makeLine({
      purchase_batches: [
        {
          id: 1,
          origin_order_number: 'ORD-1',
          placed_qty: 1,
          web_purchase_price: 10,
          currency_code: 'GBP',
          payment_ref: null,
          uk_good_received: 1,
          created_at: '2026-12-01T00:00:00Z',
        },
      ],
      shipment_allocations: [
        {
          shipment_line_id: 1,
          shipment_id: 1,
          shipment_code: 'PPS-1',
          name: 'Shipment 1',
          status: 'local_warehouse',
          qty: 2,
          cargo_received_qty: 2,
          local_received_qty: 2,
        },
      ],
      delivered_qty: 0,
    });

    const status = derivePpLineQuantityStatus(line);
    expect(status.warnings.some((w) => w.includes('exceeds UK warehouse'))).toBe(true);
  });
});