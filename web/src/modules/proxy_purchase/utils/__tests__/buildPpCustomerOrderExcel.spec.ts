import ExcelJS from 'exceljs';
import { describe, expect, it } from 'vitest';
import type { PpOrderLine } from '../../types/ppPurchaseRequest';
import {
  buildPpStoreExcelWorkbook,
  groupPpCustomerLinesByStoreAndOrder,
  type PpOrderBillCharges,
} from '../buildPpCustomerOrderExcel';

function makeOrderLine(overrides: Partial<PpOrderLine>): PpOrderLine {
  return {
    id: 1,
    purchase_request_id: 10,
    pp_customer_group_id: 100,
    url: 'https://www.zara.com/uk/en/shirt-p123.html',
    tracking_url: null,
    tracking_urls: [],
    tracking_id: null,
    tracking_ids: [],
    needed_qty: 5,
    description: null,
    product_name: 'Zara Linen Shirt',
    image_url: null,
    unit_price: 25,
    web_purchase_price: 20,
    currency_code: 'GBP',
    pp_supplier_group_id: 200,
    shipment_id: null,
    is_added_to_cart: false,
    added_to_cart_at: null,
    placement_status: 'order_placed',
    placed_qty: 5,
    status: 'processing',
    created_at: '2026-12-01T00:00:00Z',
    ...overrides,
  };
}

describe('buildPpCustomerOrderExcel', () => {
  it('groups customer lines by store host and order ID using ordered quantity (placed_qty)', () => {
    const lines: PpOrderLine[] = [
      makeOrderLine({
        id: 1,
        url: 'https://www.zara.com/uk/en/shirt.html',
        product_name: 'Zara Shirt',
        needed_qty: 5,
        placed_qty: 4,
        purchase_batches: [
          {
            id: 11,
            origin_order_number: 'ZARA-101',
            placed_qty: 3,
            web_purchase_price: 22,
            currency_code: 'GBP',
            payment_ref: null,
            uk_good_received: 0,
            created_at: '2026-12-01T00:00:00Z',
          },
          {
            id: 12,
            origin_order_number: 'ZARA-102',
            placed_qty: 1,
            web_purchase_price: 21,
            currency_code: 'GBP',
            payment_ref: null,
            uk_good_received: 0,
            created_at: '2026-12-01T00:00:00Z',
          },
        ],
      }),
      makeOrderLine({
        id: 2,
        url: 'https://www.hm.com/gb/en/jeans.html',
        product_name: 'H&M Jeans',
        needed_qty: 2,
        placed_qty: 2,
        origin_order_number: 'HM-500',
        web_purchase_price: 30,
        purchase_batches: [
          {
            id: 20,
            origin_order_number: 'HM-500',
            placed_qty: 2,
            web_purchase_price: 30,
            currency_code: 'GBP',
            payment_ref: null,
            uk_good_received: 0,
            created_at: '2026-12-01T00:00:00Z',
          },
        ],
      }),
      makeOrderLine({
        id: 3,
        url: 'https://www.zara.com/uk/en/cancelled.html',
        product_name: 'Cancelled Item',
        status: 'cancelled',
        placement_status: 'cancelled',
        purchase_batches: [
          {
            id: 13,
            origin_order_number: 'ZARA-999',
            placed_qty: 2,
            web_purchase_price: 10,
            currency_code: 'GBP',
            payment_ref: null,
            uk_good_received: 0,
            created_at: '2026-12-01T00:00:00Z',
          },
        ],
      }),
    ];

    const charges = new Map<string, PpOrderBillCharges>([
      [
        'ZARA-101',
        {
          billId: 77,
          invoiceNo: 'AP-0077',
          billStatus: 'draft',
          currencyCode: 'GBP',
          shippingFee: 4.5,
          taxFee: 0,
          otherFee: 1.25,
        },
      ],
    ]);

    const stores = groupPpCustomerLinesByStoreAndOrder(lines, 'ordered', charges);
    expect(stores).toHaveLength(2);

    const hm = stores.find((s) => s.storeHost === 'hm.com');
    expect(hm?.orders).toHaveLength(1);
    expect(hm?.orders[0]?.orderNumber).toBe('HM-500');
    expect(hm?.orders[0]?.totalQty).toBe(2);
    expect(hm?.orders[0]?.subtotal).toBe(60);

    const zara = stores.find((s) => s.storeHost === 'zara.com');
    expect(zara?.orders).toHaveLength(2);
    const zara101 = zara?.orders.find((o) => o.orderNumber === 'ZARA-101');
    expect(zara101?.totalQty).toBe(3);
    expect(zara101?.subtotal).toBe(66);
    expect(zara101?.shippingFee).toBe(4.5);
    expect(zara101?.otherFee).toBe(1.25);
    expect(zara101?.grandTotal).toBe(71.75);
    expect(zara101?.billId).toBe(77);
  });

  it('keeps BD warehouse lines out of Ordered export and in Local warehouse', () => {
    const warehouseLine = makeOrderLine({
      id: 5,
      url: 'https://www.marksandspencer.com/embellished-cardigan',
      product_name: 'Embellished Cardigan',
      needed_qty: 1,
      placed_qty: 1,
      local_warehouse_qty: 0,
      origin_order_number: '301-0068097-7192732',
      placement_status: 'delivered',
      delivered_qty: 1,
      ar_billed_qty: 1,
      purchase_batches: [
        {
          id: 4,
          origin_order_number: '301-0068097-7192732',
          placed_qty: 1,
          web_purchase_price: 19.2,
          currency_code: 'GBP',
          payment_ref: null,
          uk_good_received: 0,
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

    const ordered = groupPpCustomerLinesByStoreAndOrder([warehouseLine], 'ordered', new Map());
    expect(ordered).toHaveLength(0);

    const local = groupPpCustomerLinesByStoreAndOrder(
      [warehouseLine],
      'local_warehouse',
      new Map(),
    );
    expect(local).toHaveLength(1);
    expect(local[0]?.orders[0]?.orderNumber).toBe('301-0068097-7192732');
  });

  it('creates one workbook per store with a separate worksheet per Order ID and required columns', async () => {
    const lines: PpOrderLine[] = [
      makeOrderLine({
        id: 1,
        url: 'https://www.zara.com/uk/en/shirt.html',
        product_name: 'Zara Linen Shirt',
        purchase_batches: [
          {
            id: 11,
            origin_order_number: 'ZARA-101',
            order_url: 'https://www.zara.com/uk/en/order/ZARA-101',
            placed_qty: 2,
            web_purchase_price: 25,
            currency_code: 'GBP',
            payment_ref: null,
            uk_good_received: 0,
            created_at: '2026-12-01T00:00:00Z',
          },
          {
            id: 12,
            origin_order_number: 'ZARA-102',
            placed_qty: 1,
            web_purchase_price: 30,
            currency_code: 'GBP',
            payment_ref: null,
            uk_good_received: 0,
            created_at: '2026-12-01T00:00:00Z',
          },
        ],
      }),
    ];

    const charges = new Map<string, PpOrderBillCharges>([
      [
        'ZARA-101',
        {
          billId: 88,
          invoiceNo: 'AP-0088',
          billStatus: 'issued',
          currencyCode: 'GBP',
          shippingFee: 5,
          taxFee: 0,
          otherFee: 2,
        },
      ],
    ]);

    const stores = groupPpCustomerLinesByStoreAndOrder(lines, 'ordered', charges);
    expect(stores).toHaveLength(1);

    const { buffer, filename } = await buildPpStoreExcelWorkbook({
      customerName: 'Acme Buyer',
      statusLabel: 'Ordered',
      store: stores[0]!,
      fetchImages: false,
    });

    expect(filename).toBe('Acme_Buyer_zara.com.xlsx');

    const wb = new ExcelJS.Workbook();
    await wb.xlsx.load(buffer);
    expect(wb.worksheets.map((ws) => ws.name)).toEqual(['ZARA-101', 'ZARA-102']);

    const ws1 = wb.getWorksheet('ZARA-101')!;
    expect(ws1.getRow(1).values).toEqual([undefined, 'SL', 'Image', 'Name', 'Quantity', 'Price in GBP', 'Total in GBP']);
    expect(ws1.getRow(2).getCell(1).value).toBe(1);
    expect(ws1.getRow(2).getCell(3).value).toBe('Zara Linen Shirt');
    expect(ws1.getRow(2).getCell(4).value).toBe(2);
    expect(ws1.getRow(2).getCell(5).value).toBe(25);
    expect(ws1.getRow(2).getCell(6).value).toEqual({ formula: 'D2*E2', result: 50 });

    const valuesText = ws1.getSheetValues().flat().filter(Boolean).map(String);
    expect(valuesText).toContain('Shipping');
    expect(valuesText).toContain('Other Charges');
    expect(valuesText).toContain('Total Cost');
    expect(valuesText).toContain('Profit Rate (%)');
    expect(valuesText).toContain('Profit');
    expect(valuesText).toContain('Cargo Rate / kg');
    expect(valuesText).toContain('Cargo Weight (kg)');
    expect(valuesText).toContain('Total Cargo Cost');
    expect(valuesText).toContain('Total Bill');
    expect(valuesText).toContain('BDT Conversion Rate');
    expect(valuesText).toContain('Total Bill in BDT');
    expect(valuesText).toContain('Customer');
    expect(valuesText).toContain('Export Date');

    // Verify left-side summary block (labels in A:B, values in C)
    const findLeftSummaryValue = (label: string) => {
      for (let r = 1; r <= ws1.rowCount; r += 1) {
        if (ws1.getRow(r).getCell(1).value === label) {
          return ws1.getRow(r).getCell(3).value;
        }
      }
      return undefined;
    };

    const findRightMetaValue = (label: string) => {
      for (let r = 1; r <= ws1.rowCount; r += 1) {
        if (ws1.getRow(r).getCell(5).value === label) {
          return ws1.getRow(r).getCell(6).value;
        }
      }
      return undefined;
    };

    expect(findLeftSummaryValue('Total Cost')).toEqual({ formula: 'C4+C5+C6', result: 57 });
    expect(findLeftSummaryValue('Profit Rate (%)')).toBe(8);
    expect(findLeftSummaryValue('Profit')).toEqual({ formula: 'C7*(C8/100)', result: 4.56 });
    expect(findLeftSummaryValue('Cargo Rate / kg')).toBe(7.2);
    expect(findLeftSummaryValue('Cargo Weight (kg)')).toBe(0);
    expect(findLeftSummaryValue('Total Cargo Cost')).toMatchObject({ formula: 'C10*C11' });
    expect(findLeftSummaryValue('Total Bill')).toEqual({ formula: 'C7+C9+C12', result: 61.56 });
    expect(findLeftSummaryValue('BDT Conversion Rate')).toBe(0);
    expect(findLeftSummaryValue('Total Bill in BDT')).toMatchObject({ formula: 'C13*C14' });

    expect(findRightMetaValue('Customer')).toBe('Acme Buyer');
    expect(findRightMetaValue('Order ID')).toBe('ZARA-101');
    expect(findRightMetaValue('Order Link')).toEqual({
      text: 'https://www.zara.com/uk/en/order/ZARA-101',
      hyperlink: 'https://www.zara.com/uk/en/order/ZARA-101',
    });
  });
});
