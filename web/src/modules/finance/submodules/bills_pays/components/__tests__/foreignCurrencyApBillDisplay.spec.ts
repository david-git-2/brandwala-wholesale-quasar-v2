import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { describe, expect, it } from 'vitest';
import ApBillPaper from '../ApBillPaper.vue';
import BillNetSettlementPanel from '../BillNetSettlementPanel.vue';
import type { BillNetBalances } from '../../types/billBalances';

describe('Foreign-currency kernel AP bill display (AP-PP-20261204-00003)', () => {
  const balancesGbpPaid: BillNetBalances = {
    bill_id: 10,
    invoice_no: 'AP-PP-20261204-00003',
    original_total: 35.99,
    paid_amount: 35.99,
    written_off_amount: 0,
    credits_issued: 0,
    debits_issued: 0,
    due_amount: 0,
    open_books: 0,
    open_txn: 0,
    credit_open: 0,
    effective_books_rate: 166,
    books_total_amount: 5974.34,
    settlement_books_amount: 5974.34,
    document_kind: 'standard',
  };

  it('shows conversion rate and BDT equivalents in BillNetSettlementPanel', () => {
    const wrapper = mount(BillNetSettlementPanel, {
      global: { plugins: [Quasar] },
      props: {
        balances: balancesGbpPaid,
        isAp: true,
        settlementCurrencyCode: 'GBP',
        channelMeta: {
          pp_store_host: 'shop.mango.com',
          pp_supplier_group_id: 2,
          pp_origin_order_number: 'FETE37',
          money_kernel_v2: true,
        },
      },
    });

    const text = wrapper.text();
    expect(text).toContain('166 BDT per 1 £');
    expect(text).toContain('£35.99');
    expect(text).toContain('5,974.34');
    expect(text).not.toContain('35.995,974.34৳');
    expect(text).not.toContain('You paid£35.9935.99');
  });

  it('omits BDT secondary amount when no conversion rate is available', () => {
    const wrapper = mount(BillNetSettlementPanel, {
      global: { plugins: [Quasar] },
      props: {
        balances: {
          ...balancesGbpPaid,
          paid_amount: 0,
          due_amount: 35.99,
          open_books: 35.99,
          open_txn: 35.99,
          effective_books_rate: null,
          books_total_amount: null,
          settlement_books_amount: null,
        },
        isAp: true,
        settlementCurrencyCode: 'GBP',
        channelMeta: { money_kernel_v2: true },
      },
    });

    const text = wrapper.text();
    expect(text).toContain('£35.99');
    expect(text).not.toContain('৳35.99');
  });

  it('shows conversion rate and Amount (BDT) on ApBillPaper for kernel desk lines', () => {
    const wrapper = mount(ApBillPaper, {
      global: { plugins: [Quasar] },
      props: {
        channelMeta: { money_kernel_v2: true },
        totalAmount: 35.99,
        conversionRate: 166,
        booksTotalAmount: 5974.34,
        deskBillLines: [
          {
            name_snapshot: 'Metallic leather sandals',
            line_total_amount: 35.99,
            currency_code: 'GBP',
          },
        ],
      },
    });

    const text = wrapper.text();
    expect(text).toContain('£35.99');
    expect(text).toContain('Conversion rate');
    expect(text).toContain('166.00');
    expect(text).toContain('Amount (BDT)');
    expect(text).toContain('5,974.34');
  });

  it('shows Qty and Unit price columns on ApBillPaper when deskBillLines include quantity and sell_price_amount', () => {
    const wrapper = mount(ApBillPaper, {
      global: { plugins: [Quasar] },
      props: {
        channelMeta: { money_kernel_v2: true },
        totalAmount: 4.8,
        deskBillLines: [
          {
            name_snapshot: 'Bon Bon Mini Lipgloss',
            quantity: 2,
            sell_price_amount: 2.4,
            line_total_amount: 4.8,
            currency_code: 'GBP',
          },
        ],
      },
    });

    const text = wrapper.text();
    expect(text).toContain('Qty');
    expect(text).toContain('Unit price');
    expect(text).toContain('2');
    expect(text).toContain('£2.40');
    expect(text).toContain('£4.80');
  });
});
