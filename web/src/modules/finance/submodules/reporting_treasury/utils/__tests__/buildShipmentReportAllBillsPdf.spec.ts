import { describe, expect, it } from 'vitest';
import { buildShipmentReportAllBillsPdfDoc } from '../buildShipmentReportAllBillsPdf';
import type { BillDetailBundle } from '../../../bills_pays/repositories/billsRepository';
import type {
  ShipmentReportDetailPayload,
  ShipmentReportSummaryResponse,
} from '../../types/shipmentReportDetailTypes';

const sampleSummary: ShipmentReportSummaryResponse = {
  header: {
    shipment_id: 46,
    shipment_no: 'SHP-0046',
    shipment_name: 'Shiplu Shipment 24',
    type: 'wholesale',
    status: 'received',
    vendor_id: 3,
    vendor_name: 'PC UK',
    flight_boarded_date: '2026-12-01',
    received_date: '2026-12-05',
    closed_at: null,
    transit_days: 4,
    days_on_floor: 16,
    created_at: '2026-11-29T00:00:00Z',
    updated_at: '2026-12-19T00:00:00Z',
  },
  snapshot: {
    shipment_id: 46,
    tenant_id: 15,
    should_arrive: 1770,
    arrived_qty: 1770,
    sold_qty: 1709,
    warehouse_remaining: 61,
    warehouse_stalled: 0,
    lost_qty: 0,
    warehouse_value_bdt: 37850,
    goods_cost_bdt: 837138,
    freight_cost_bdt: 479040,
    gross_cost_bdt: 1316178,
    vendor_credit_bdt: 22749,
    vendor_credit_count: 1,
    net_cost_bdt: 1293429,
    total_sell_bdt: 1444120,
    unpaid_total_bdt: 1650,
    sold_cogs_bdt: 1278327,
    net_cash_profit_bdt: 150691,
    foreign_currency: 'GBP',
    goods_foreign_amount: 4968.18,
    freight_foreign_amount: 2868.5,
    product_fx_rate: 168.5,
    freight_fx_rate: 167,
    blended_fx_rate: 167.95,
    cargo_foreign_per_kg: 6.69,
    cost_by_currency: [{ currency_code: 'GBP', amount: 7836.68 }],
    last_computed_at: '2026-12-19T17:38:02Z',
    is_stale: false,
  },
};

const sampleDetail = {
  customer_bills: [
    {
      id: 33,
      invoice_no: 'INV-WS-20261218-00005',
      profile_id: 5,
      bill_status: 'paid',
      invoice_date: '2026-12-18',
      invoice_type: 'wholesale',
      currency_code: 'BDT',
      customer_name: 'Anna',
      delivery_kind: 'take',
      attributed_qty: 1637,
      attributed_revenue_bdt: 1435270,
    },
  ],
  ap_bills: [
    {
      id: 4,
      ap_kind: 'material',
      bdt_amount: 837138.33,
      due_amount: 0,
      invoice_no: 'AP-SC-20261129-00003',
      open_books: 0,
      total_amount: 4968.18,
      currency_code: 'GBP',
      invoice_status: 'paid',
      payment_status: 'paid',
      txn_total_amount: 4968.18,
      txn_currency_code: 'GBP',
      books_exchange_rate: null,
    },
  ],
  vendor_credit_notes: [],
  unpaid_customers: [],
} as unknown as ShipmentReportDetailPayload;

const sampleBundles: BillDetailBundle[] = [
  {
    bill: {
      id: 33,
      invoice_no: 'INV-WS-20261218-00005',
      invoice_date: '2026-12-18',
      invoice_type: 'wholesale',
      currency_code: 'BDT',
      total_amount: 1435270,
      paid_amount: 1435270,
      due_amount: 0,
      customer_name: 'Anna',
    } as unknown as BillDetailBundle['bill'],
    paymentHistory: [],
    netBalances: {},
    adjustments: [],
    stockItems: [],
    billLines: [
      {
        id: 1,
        name_snapshot: 'Test Item',
        currency_code: 'BDT',
        line_total_amount: 1435270,
        books_amount: 1435270,
        quantity: 1637,
        sell_price_amount: 876.77,
      },
    ],
    payCashbookLegs: null,
  },
  {
    bill: {
      id: 4,
      invoice_no: 'AP-SC-20261129-00003',
      invoice_date: '2026-11-29',
      invoice_type: 'shipment_ap',
      currency_code: 'GBP',
      total_amount: 4968.18,
      paid_amount: 4968.18,
      due_amount: 0,
      counterparty_name: 'PC UK',
    } as unknown as BillDetailBundle['bill'],
    paymentHistory: [],
    netBalances: {},
    adjustments: [],
    stockItems: [],
    billLines: [
      {
        id: 2,
        name_snapshot: 'Goods Cost',
        currency_code: 'GBP',
        line_total_amount: 4968.18,
        books_amount: 837138.33,
        quantity: 1,
      },
    ],
    payCashbookLegs: null,
  },
];

describe('buildShipmentReportAllBillsPdfDoc', () => {
  it('places the shipment summary first and each bill on a new page', () => {
    const doc = buildShipmentReportAllBillsPdfDoc({
      summary: sampleSummary,
      detail: sampleDetail,
      bundles: sampleBundles,
    });

    const content = doc.content as Array<Record<string, unknown>>;
    expect(content[0]?.text).toBe('SHIPMENT REPORT SUMMARY');

    const pageBreaks = content.filter((c) => c.pageBreak === 'before');
    expect(pageBreaks).toHaveLength(2);

    const textDump = JSON.stringify(content);
    expect(textDump).toContain('Shiplu Shipment 24 (SHP-0046)');
    expect(textDump).toContain('INV-WS-20261218-00005');
    expect(textDump).toContain('AP-SC-20261129-00003');
  });
});
