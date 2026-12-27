import { describe, expect, it } from 'vitest';
import type { PpOrderLine } from '../../types/ppPurchaseRequest';
import type { PpShipment } from '../../types/ppShipment';
import { resolvePpOrderLineBillItems } from '../ppOrderLineBills';

function makeLine(overrides: Partial<PpOrderLine> = {}): PpOrderLine {
  return {
    id: 1,
    purchase_request_id: 10,
    pp_customer_group_id: 20,
    url: 'https://example.com/item',
    tracking_url: null,
    tracking_urls: [],
    tracking_id: null,
    tracking_ids: [],
    needed_qty: 2,
    description: null,
    product_name: 'Test Item',
    image_url: null,
    unit_price: 10,
    pp_supplier_group_id: null,
    shipment_id: null,
    is_added_to_cart: false,
    added_to_cart_at: null,
    placement_status: 'draft',
    placed_qty: 0,
    status: 'requested',
    created_at: '2026-01-01T00:00:00Z',
    ...overrides,
  };
}

function makeShipment(overrides: Partial<PpShipment> = {}): PpShipment {
  return {
    id: 100,
    tenant_id: 1,
    name: 'Flight 1',
    shipment_code: 'SHP-1',
    status: 'in_flight',
    cargo_bill_id: null,
    created_at: '2026-01-01T00:00:00Z',
    ...overrides,
  };
}

describe('resolvePpOrderLineBillItems', () => {
  it('returns empty when line has no placed qty, shipments, or bills', () => {
    expect(resolvePpOrderLineBillItems(makeLine())).toEqual([]);
  });

  it('resolves AP Product unbilled, partial_billed, and paid states', () => {
    const unbilled = resolvePpOrderLineBillItems(makeLine({ placed_qty: 3, ap_billed_qty: 0 }));
    expect(unbilled).toHaveLength(1);
    expect(unbilled[0]).toMatchObject({
      kind: 'ap_product',
      kindLabel: 'AP',
      state: 'unbilled',
      billId: null,
    });

    const partial = resolvePpOrderLineBillItems(
      makeLine({
        placed_qty: 3,
        ap_billed_qty: 1,
        ap_bills: [{ bill_id: 50, invoice_no: 'AP-50', status: 'issued' }],
      }),
    );
    expect(partial[0]).toMatchObject({
      kind: 'ap_product',
      state: 'partial_billed',
      billId: 50,
    });

    const paid = resolvePpOrderLineBillItems(
      makeLine({
        placed_qty: 3,
        ap_billed_qty: 3,
        ap_bills: [{ bill_id: 50, invoice_no: 'AP-50', status: 'paid' }],
      }),
    );
    expect(paid[0]).toMatchObject({
      kind: 'ap_product',
      state: 'paid',
      billId: 50,
    });
  });

  it('falls back to issued when batch has_issued_ap_bill is true without ap_bills', () => {
    const items = resolvePpOrderLineBillItems(
      makeLine({
        placed_qty: 2,
        ap_billed_qty: 2,
        ap_bills: [],
        purchase_batches: [
          {
            id: 7,
            origin_order_number: 'ORD-7',
            placed_qty: 2,
            web_purchase_price: 10,
            currency_code: 'GBP',
            payment_ref: null,
            uk_good_received: 2,
            has_issued_ap_bill: true,
            ap_bill_invoice_no: 'AP-77',
            created_at: '2026-01-01T00:00:00Z',
          },
        ],
      }),
    );
    expect(items[0]).toMatchObject({
      kind: 'ap_product',
      state: 'issued',
      billId: null,
    });
  });

  it('resolves AP Cargo from shipment_allocations and shipmentsById', () => {
    const shipments = new Map<number, PpShipment>([
      [100, makeShipment({ id: 100, cargo_bill_id: 701, cargo_bill_status: 'paid' })],
      [101, makeShipment({ id: 101, cargo_bill_id: null })],
    ]);

    const unbilledCargo = resolvePpOrderLineBillItems(
      makeLine({
        shipment_allocations: [{ shipment_id: 101, shipment_code: 'S1', name: 'S1', status: 'in_flight', qty: 1 }],
      }),
      shipments,
    );
    expect(unbilledCargo.find((i) => i.kind === 'ap_cargo')).toMatchObject({
      kindLabel: 'Cargo',
      state: 'unbilled',
      billId: null,
    });

    const partialCargo = resolvePpOrderLineBillItems(
      makeLine({
        shipment_allocations: [
          { shipment_id: 100, shipment_code: 'S1', name: 'S1', status: 'in_flight', qty: 1 },
          { shipment_id: 101, shipment_code: 'S2', name: 'S2', status: 'in_flight', qty: 1 },
        ],
      }),
      shipments,
    );
    expect(partialCargo.find((i) => i.kind === 'ap_cargo')).toMatchObject({
      kindLabel: 'Cargo',
      state: 'partial_billed',
      billId: 701,
    });

    const paidCargo = resolvePpOrderLineBillItems(
      makeLine({
        shipment_allocations: [
          { shipment_id: 100, shipment_code: 'S1', name: 'S1', status: 'in_flight', qty: 2 },
        ],
      }),
      shipments,
    );
    expect(paidCargo.find((i) => i.kind === 'ap_cargo')).toMatchObject({
      kindLabel: 'Cargo',
      state: 'paid',
      billId: 701,
    });
  });

  it('resolves AR Customer unbilled, partial_paid, and paid states', () => {
    const items = resolvePpOrderLineBillItems(
      makeLine({
        shipped_qty: 2,
        ar_billed_qty: 2,
        ar_bills: [{ bill_id: 901, invoice_no: 'AR-901', status: 'partial' }],
      }),
    );
    expect(items).toHaveLength(1);
    expect(items[0]).toMatchObject({
      kind: 'ar_customer',
      kindLabel: 'AR',
      state: 'partial_paid',
      billId: 901,
    });
  });
});
