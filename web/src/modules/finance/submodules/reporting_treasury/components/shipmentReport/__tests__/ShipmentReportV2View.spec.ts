// @vitest-environment jsdom
import { mount, flushPromises } from '@vue/test-utils';
import { VueQueryPlugin } from '@tanstack/vue-query';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import ShipmentReportV2View from '../ShipmentReportV2View.vue';

const fetchOutcomeBreakdownMock = vi.fn();
vi.mock('../../../repositories/shipmentReportDetailRepository', () => ({
  shipmentReportDetailRepository: {
    fetchOutcomeBreakdown: (...args: unknown[]) => fetchOutcomeBreakdownMock(...args),
  },
}));

const pushMock = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({ push: pushMock }),
}));
import type {
  ShipmentReportDetailPayload,
  ShipmentReportSummaryResponse,
} from '../../../types/shipmentReportDetailTypes';

const matureSummary: ShipmentReportSummaryResponse = {
  header: {
    shipment_id: 46,
    shipment_no: 'SHP-0046',
    shipment_name: 'Shiplu Shipment 24',
    type: 'international',
    status: 'received',
    vendor_id: 3,
    vendor_name: 'Price Check',
    flight_boarded_date: '2026-11-25',
    received_date: '2026-11-29',
    closed_at: null,
    is_closed: false,
    created_at: '2026-11-29T12:57:26Z',
    updated_at: '2026-11-29T13:50:01Z',
    transit_days: 4,
    days_on_floor: 54,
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
    warehouse_value_bdt: 37850.47,
    goods_cost_bdt: 837138.33,
    freight_cost_bdt: 479039.5,
    gross_cost_bdt: 1316177.83,
    vendor_credit_bdt: 23091.24,
    vendor_credit_count: 1,
    net_cost_bdt: 1293086.59,
    total_sell_bdt: 1442470,
    unpaid_total_bdt: 0,
    sold_cogs_bdt: 1248533,
    net_cash_profit_bdt: 149383.41,
    foreign_currency: 'GBP',
    goods_foreign_amount: 4968.18,
    freight_foreign_amount: 2868.5,
    product_fx_rate: 168.5,
    freight_fx_rate: 167,
    blended_fx_rate: 167.95,
    cargo_foreign_per_kg: 6.69,
    cost_by_currency: [{ currency_code: 'GBP', amount: 7836.68 }],
    last_computed_at: new Date().toISOString(),
    is_stale: false,
    computed_by: null,
  },
};

const sampleDetail = {
  header: {
    shipment_id: 46,
    shipment_name: 'Shiplu Shipment 24',
    shipment_no: 'SHP-0046',
    tenant_shipment_id: null,
    shipment_status: 'received',
    shipment_type: 'international',
    vendor_id: 3,
    vendor_name: 'Price Check',
    created_at: '2026-11-29T12:57:26Z',
    received_date: '2026-11-29',
  },
  pnl: {
    items: [
      {
        item_id: 1,
        product_name: 'Cargo Utility Pant',
        barcode: 'SKU-3980',
        inbound_qty: 1000,
        unit_cost_bdt: 730,
        total_cost_bdt: 730000,
        sold_qty: 1000,
        sold_revenue: 940000,
        cogs: 730000,
        gross_profit: 210000,
        sellable_qty: 0,
        unsold_stock_value: 0,
        damaged_qty: 0,
        damage_loss_value: 0,
      },
      {
        item_id: 2,
        product_name: 'Winter Fleece Hoodie',
        barcode: 'SKU-4012',
        inbound_qty: 770,
        unit_cost_bdt: 730,
        total_cost_bdt: 562100,
        sold_qty: 709,
        sold_revenue: 502470,
        cogs: 518533,
        gross_profit: -16063,
        sellable_qty: 61,
        unsold_stock_value: 37850,
        damaged_qty: 0,
        damage_loss_value: 0,
      },
    ],
  },
  ap_bills: [
    {
      id: 10,
      invoice_no: 'AP-MAT-001',
      ap_kind: 'material',
      invoice_status: 'paid',
      payment_status: 'paid',
      currency_code: 'BDT',
      txn_currency_code: 'GBP',
      txn_total_amount: 4968.18,
      books_exchange_rate: null,
      total_amount: 837138.33,
      bdt_amount: 837138.33,
      due_amount: 0,
      open_books: 0,
    },
  ],
  customer_bills: [
    {
      id: 33,
      invoice_no: 'INV-WS-0005',
      invoice_date: '2026-12-18',
      bill_status: 'paid',
      invoice_type: 'wholesale',
      delivery_kind: 'take',
      currency_code: 'BDT',
      profile_id: 1,
      customer_name: 'Test Customer',
      attributed_revenue_bdt: 1442470,
      attributed_qty: 1709,
    },
  ],
  vendor_credit_notes: [],
  cost_buckets: [],
  sell_lines: [
    {
      bill_id: 33,
      invoice_no: 'INV-WS-0005',
      invoice_item_id: 901,
      product_name: 'Cargo Utility Pant',
      qty: 1709,
      amount_bdt: 1442470,
    },
  ],
  profit_matrix: null,
  qty_summary: null,
  unpaid_customers: [],
  ap_totals_by_currency: [],
  customer_attributed_revenue_bdt: 1442470,
  exchange_rates: null,
  ap_books_total_bdt: 1316177.83,
} as unknown as ShipmentReportDetailPayload;

describe('ShipmentReportV2View', () => {
  beforeEach(() => {
    Element.prototype.scrollIntoView = vi.fn();
  });

  it('renders live summary KPIs, transit days, aging pill, and emits recalculate', async () => {
    const wrapper = mount(ShipmentReportV2View, {
      props: { summary: matureSummary, detail: sampleDetail },
      global: { plugins: [Quasar, VueQueryPlugin] },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Shiplu Shipment 24');
    expect(wrapper.text()).toContain('SHP-0046');
    expect(wrapper.text()).toContain('Cash-Positive');
    expect(wrapper.text()).toContain('54d Aging Stock');
    expect(wrapper.text()).toContain('(4d)');
    expect(wrapper.text()).toContain('৳12,93,087');
    expect(wrapper.text()).toContain('৳14,42,470');
    expect(wrapper.text()).toContain('Sold Profit');
    expect(wrapper.text()).toContain('+৳1,93,937');
    expect(wrapper.text()).toContain('On 1,709 sold pcs · 13.4% margin');
    expect(wrapper.text()).toContain('Net Cash Position');
    expect(wrapper.text()).toContain('+৳1,49,383');

    const recalcBtn = wrapper.findAll('button').find((b) => b.text().includes('Recalculate'));
    expect(recalcBtn).toBeTruthy();
    await recalcBtn!.trigger('click');
    expect(wrapper.emitted('recalculate')).toHaveLength(1);
  });

  it('shows Customer, Vendor, Cargo, and Credits & Others bill tabs with payment status', async () => {
    const detailWithUnpaid = {
      ...sampleDetail,
      customer_bills: [
        ...sampleDetail.customer_bills,
        {
          id: 34,
          invoice_no: 'INV-WS-0006',
          invoice_date: '2026-12-19',
          invoice_type: 'wholesale',
          delivery_kind: 'condition',
          currency_code: 'BDT',
          profile_id: 2,
          customer_name: 'Due Customer',
          attributed_revenue_bdt: 25000,
          attributed_qty: 30,
        },
      ],
      unpaid_customers: [
        {
          bill_id: 34,
          invoice_no: 'INV-WS-0006',
          customer_name: 'Due Customer',
          payment_status: 'partial',
          open_bdt: 12000,
        },
      ],
    } as unknown as ShipmentReportDetailPayload;

    const wrapper = mount(ShipmentReportV2View, {
      props: { summary: matureSummary, detail: detailWithUnpaid },
      global: { plugins: [Quasar, VueQueryPlugin] },
    });
    await flushPromises();

    // Default tab is Customer Bills (no item names shown in report)
    expect(wrapper.text()).toContain('INV-WS-0005');
    expect(wrapper.text()).toContain('wholesale');
    expect(wrapper.text()).toContain('take');
    expect(wrapper.text()).toContain('condition');
    expect(wrapper.text()).not.toContain('Cargo Utility Pant');
    expect(wrapper.text()).toContain('INV-WS-0006');
    expect(wrapper.text()).toContain('৳12,000');

    // Filter to Has Due
    const dueTab = wrapper.findAll('[role="tab"]').find((b) => b.text().includes('Has Due'));
    expect(dueTab).toBeTruthy();
    await dueTab!.trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain('Due Customer');
    expect(wrapper.text()).not.toContain('Test Customer');

    // Switch to Vendor Bills
    const vendorTab = wrapper.findAll('[role="tab"]').find((b) => b.text().includes('Vendor Bills'));
    await vendorTab!.trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain('AP-MAT-001');
    expect(wrapper.text()).toContain('৳168.50');
  });

  it('validates reversed dates and emits saveDates on valid input in Dates tab', async () => {
    const wrapper = mount(ShipmentReportV2View, {
      props: { summary: matureSummary, detail: sampleDetail },
      global: { plugins: [Quasar, VueQueryPlugin] },
    });
    await flushPromises();

    const datesTab = wrapper.findAll('[role="tab"]').find((b) => b.text().includes('Dates'));
    expect(datesTab).toBeTruthy();
    await datesTab!.trigger('click');
    await flushPromises();

    const dateInputs = wrapper.findAll('input[type="date"]');
    // First two inputs: flight_boarded_date, received_date
    await dateInputs[0]!.setValue('2026-12-05');
    await dateInputs[1]!.setValue('2026-12-01');

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save Dates'));
    expect(saveBtn).toBeTruthy();
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain('Received date cannot be earlier than flight boarded date.');
    expect(wrapper.emitted('saveDates')).toBeUndefined();

    await dateInputs[1]!.setValue('2026-12-08');
    await saveBtn!.trigger('click');
    await flushPromises();

    const emitted = wrapper.emitted('saveDates');
    expect(emitted).toHaveLength(1);
    expect(emitted![0]![0]).toMatchObject({
      flight_boarded_date: '2026-12-05',
      received_date: '2026-12-08',
      bill_dates: [{ bill_id: 33, invoice_date: '2026-12-18' }],
    });
  });

  it('shows In Stock and Sold P&L waterfall bars when unsold warehouse stock exists, and omits them when sold out', async () => {
    const wrapper = mount(ShipmentReportV2View, {
      props: { summary: matureSummary, detail: sampleDetail },
      global: { plugins: [Quasar, VueQueryPlugin] },
    });
    await flushPromises();

    const barsWithStock = wrapper.findAll('.wf-bar-group');
    expect(barsWithStock).toHaveLength(7);
    expect(wrapper.text()).toContain('In Stock');
    expect(wrapper.text()).toContain('Sold P&L');
    expect(wrapper.text()).toContain('Net cash 10.4% · Sold P&L 13.0% of sales');

    // Clicking In Stock selects the Warehouse tab
    await barsWithStock[5]!.trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain('Remaining Warehouse Stock · 61 pcs');

    // When warehouse_remaining is 0, only the 5 cash bars render
    const soldOutSummary: ShipmentReportSummaryResponse = {
      ...matureSummary,
      snapshot: { ...matureSummary.snapshot, warehouse_remaining: 0, warehouse_value_bdt: 0 },
    };
    await wrapper.setProps({ summary: soldOutSummary });
    await flushPromises();

    const barsSoldOut = wrapper.findAll('.wf-bar-group');
    expect(barsSoldOut).toHaveLength(5);
    const svgText = wrapper.find('.waterfall-svg').text();
    expect(svgText).not.toContain('In Stock');
    expect(svgText).not.toContain('Sold P&L');

    // When unpaid_total_bdt > 0, Cust. Due bar renders and clicking it filters customer bills to Has Due
    const dueSummary: ShipmentReportSummaryResponse = {
      ...matureSummary,
      snapshot: { ...matureSummary.snapshot, unpaid_total_bdt: 1650 },
    };
    await wrapper.setProps({ summary: dueSummary });
    await flushPromises();

    const barsWithDue = wrapper.findAll('.wf-bar-group');
    expect(barsWithDue).toHaveLength(8);
    const svgWithDue = wrapper.find('.waterfall-svg').text();
    expect(svgWithDue).toContain('Cust. Due');
    expect(svgWithDue).toContain('Cash Pos.');
    expect(svgWithDue).toContain('Cash+Stock');

    await barsWithDue[1]!.trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain('Customer Bills · ৳14,42,470');
  });

  it('navigates to bill details page when clicking a bill number in any bill tab', async () => {
    pushMock.mockReset();
    const wrapper = mount(ShipmentReportV2View, {
      props: { summary: matureSummary, detail: sampleDetail },
      global: { plugins: [Quasar, VueQueryPlugin] },
    });
    await flushPromises();

    // Clicking the row itself does not navigate
    await wrapper.find('tbody tr').trigger('click');
    expect(pushMock).not.toHaveBeenCalled();

    // Click customer bill number (id: 33)
    const custLink = wrapper.findAll('tbody button').find((b) => b.text().includes('INV-WS-0005'));
    expect(custLink).toBeTruthy();
    await custLink!.trigger('click');
    expect(pushMock).toHaveBeenCalledWith({
      name: 'app-bill-detail-page',
      params: { billId: '33' },
    });

    // Switch to Vendor Bills tab and click vendor bill number (id: 10)
    const vendorTab = wrapper.findAll('[role="tab"]').find((b) => b.text().includes('Vendor Bills'));
    await vendorTab!.trigger('click');
    await flushPromises();
    const vendorLink = wrapper.findAll('tbody button').find((b) => b.text().includes('AP-MAT-001'));
    expect(vendorLink).toBeTruthy();
    await vendorLink!.trigger('click');
    expect(pushMock).toHaveBeenCalledWith({
      name: 'app-bill-detail-page',
      params: { billId: '10' },
    });
  });

  it('shows separate missing, damaged, other counts and calls outcome breakdown RPC on button click', async () => {
    fetchOutcomeBreakdownMock.mockResolvedValueOnce({
      summary: {
        missing_qty: 3,
        damaged_qty: 2,
        other_qty: 1,
        total_qty: 6,
        missing_cost_bdt: 1500,
        damaged_cost_bdt: 1000,
        other_cost_bdt: 500,
        total_cost_bdt: 3000,
      },
      items: [
        {
          outcome_id: 101,
          shipment_item_id: 1,
          product_id: 11,
          name: 'Cargo Utility Pant',
          product_code: 'SKU-3980',
          barcode: null,
          image_url: null,
          reason: 'missing',
          kind: 'unsellable',
          quantity: 3,
          ordered_quantity: 10,
          purchase_price: 3.5,
          outcome_cost: 500,
          landed_cost_bdt: 500,
          total_cost_bdt: 1500,
          description: 'Short-shipped',
          batch_label: null,
          created_at: '2026-12-23T00:00:00Z',
        },
      ],
    });

    const summaryWithLosses: ShipmentReportSummaryResponse = {
      ...matureSummary,
      snapshot: {
        ...matureSummary.snapshot,
        lost_qty: 5,
        missing_qty: 3,
        damaged_qty: 2,
        other_qty: 1,
      },
    };

    const wrapper = mount(ShipmentReportV2View, {
      props: { summary: summaryWithLosses, detail: sampleDetail },
      global: { plugins: [Quasar, VueQueryPlugin] },
    });
    await flushPromises();

    const breakdownText = wrapper.find('.outcome-reason-breakdown').text();
    expect(breakdownText).toContain('Missing');
    expect(breakdownText).toContain('3');
    expect(breakdownText).toContain('Damaged');
    expect(breakdownText).toContain('2');
    expect(breakdownText).toContain('Other');
    expect(breakdownText).toContain('1');

    expect(fetchOutcomeBreakdownMock).not.toHaveBeenCalled();

    const missingBtn = wrapper.findAll('.reason-chip').find((b) => b.text().includes('Missing'));
    expect(missingBtn).toBeTruthy();
    await missingBtn!.trigger('click');
    await flushPromises();

    expect(fetchOutcomeBreakdownMock).toHaveBeenCalledWith(15, 46);
  });

  it('opens floating breakdown menus explaining Sold Profit vs Net Cash Position', async () => {
    const wrapper = mount(ShipmentReportV2View, {
      props: { summary: matureSummary, detail: sampleDetail },
      global: {
        plugins: [Quasar, VueQueryPlugin],
        stubs: {
          QMenu: { template: '<div class="q-menu-stub"><slot /></div>' },
        },
      },
    });
    await flushPromises();

    const menus = wrapper.findAll('.q-menu-stub');
    expect(menus.length).toBe(2);

    const soldMenuText = menus[0]!.text();
    expect(soldMenuText).toContain('Sold Profit (Realized)');
    expect(soldMenuText).toContain('Cost of Sold Goods (COGS)');
    expect(soldMenuText).toContain('Why it differs from Net Cash Position');
    expect(soldMenuText).toContain('Unsold stock (61 pcs)');

    const cashMenuText = menus[1]!.text();
    expect(cashMenuText).toContain('Net Cash Position (Whole Shipment)');
    expect(cashMenuText).toContain('Gross Spend (Goods + Cargo)');
    expect(cashMenuText).toContain('Vendor Credits');
    expect(cashMenuText).toContain('Cash tied up in 61 unsold pcs');
  });
});
