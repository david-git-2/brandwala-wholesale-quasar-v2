// @vitest-environment jsdom
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { describe, expect, it, vi } from 'vitest';
import CustomerReportV2View from '../CustomerReportV2View.vue';
import type {
  CustomerReportBillRow,
  CustomerReportDepositRow,
  CustomerReportHeader,
  CustomerReportLedgerRow,
  CustomerReportOrderRow,
  CustomerReportPaymentRow,
  CustomerReportWithdrawalRow,
} from '../../../types/customersReportTypes';

const baseHeader: CustomerReportHeader = {
  success: true,
  customer_group_id: 25,
  group_name: 'Anna Plaza Liton',
  profile_id: 5,
  phone: '+880 880',
  email: null,
  address: null,
  is_active: true,
  accent_color: '#7D4E8B',
  created_at: '2026-07-29T19:31:22Z',
  still_due: 0,
  overdue_amount: 0,
  open_bill_count: 0,
  overdue_bill_count: 0,
  paid_bill_count: 2,
  voided_bill_count: 4,
  total_billed: 1442470,
  collected_cash: 1442470,
  wallet_applied: 0,
  credit_applied: 0,
  settlement: 0,
  store_credit_balance: 0,
  unallocated_payments: 0,
  credit_limit: null,
  total_orders: 3,
  avg_order_value: 721235,
  last_order_date: '2026-11-05',
  avg_days_to_pay: 0,
  on_time_pay_rate: null,
  payment_mix: [
    { key: 'cheque', label: 'Cheque', amount: 1435270, pct: 99.5 },
    { key: 'cash', label: 'Cash', amount: 7200, pct: 0.5 },
  ],
  aging: [
    { key: 'current', label: 'Current (0–15d)', amount: 0, bill_count: 0 },
    { key: 'days_16_30', label: '16–30 days', amount: 0, bill_count: 0 },
    { key: 'days_31_60', label: '31–60 days', amount: 0, bill_count: 0 },
    { key: 'days_60_plus', label: '60+ days overdue', amount: 0, bill_count: 0 },
  ],
  last_computed_at: '2026-12-20T05:00:00Z',
  is_stale: false,
  members: [
    {
      id: 51,
      name: 'Liton Gomes',
      email: 'gomesliton.dhak75@gmail.com',
      role: 'admin',
      is_active: true,
      created_at: '2026-11-03',
    },
  ],
  shop_access: [
    {
      shop_id: 1,
      shop_name: 'Shop 1',
      shop_type: 'vendor_catalog',
      shop_tenant_id: 15,
      shop_tenant_name: 'BW',
      status: true,
      credit_limit_amount: null,
    },
  ],
};

const depositRows: CustomerReportDepositRow[] = [
  {
    deposit_id: 98,
    deposit_date: '2026-12-18',
    record_date: '2026-12-18',
    paid_date: '2026-11-04',
    method: 'cash',
    amount: 7200,
    deposit_to: 'Main',
    bank_name: null,
    cheque_number: null,
    cheque_date: null,
    note: null,
  },
  {
    deposit_id: 97,
    deposit_date: '2026-12-18',
    record_date: '2026-12-18',
    paid_date: '2026-10-15',
    method: 'cheque',
    amount: 285270,
    deposit_to: 'Main',
    bank_name: 'BRAC Bank PLC',
    cheque_number: '1232',
    cheque_date: '2026-10-15',
    note: null,
  },
];

const orderRows: CustomerReportOrderRow[] = [
  {
    order_id: 57,
    order_no: 'SO-261215-0001',
    name: 'Catalog order',
    status: 'procuring',
    shop_id: 1,
    shop_name: 'Shop 1',
    cod_collect_amount: 1446670,
    payout_settlement_status: null,
    recipient_name: null,
    recipient_phone: null,
    created_at: '2026-08-23T00:00:00Z',
  },
];

function slice<T>(rows: T[]) {
  return {
    rows,
    isLoading: false,
    hasMore: false,
    isLoadingMore: false,
    fetchNextPage: vi.fn(),
  };
}

describe('CustomerReportV2View', () => {
  function mountView() {
    return mount(CustomerReportV2View, {
      props: {
        header: baseHeader,
        bills: slice<CustomerReportBillRow>([]),
        orders: slice(orderRows),
        deposits: slice(depositRows),
        withdrawals: slice<CustomerReportWithdrawalRow>([]),
        payments: slice<CustomerReportPaymentRow>([]),
        ledger: slice<CustomerReportLedgerRow>([]),
      },
      global: { plugins: [Quasar] },
    });
  }

  it('displays separate Record Date and Paid / Cheque Date columns on Deposits tab', async () => {
    const wrapper = mountView();

    const depositsTab = wrapper.findAll('[role="tab"]').find((t) => t.text().includes('Deposits'));
    expect(depositsTab).toBeDefined();
    await depositsTab!.trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain('Record Date');
    expect(wrapper.text()).toContain('Paid / Cheque Date');
    // Cash row keeps record_date (2026-12-18) and shows paid_date (2026-11-04) separately
    expect(wrapper.text()).toContain('2026-12-18');
    expect(wrapper.text()).toContain('2026-11-04');
    // Cheque row shows bank & cheque #
    expect(wrapper.text()).toContain('BRAC Bank PLC');
    expect(wrapper.text()).toContain('1232');
    expect(wrapper.text()).toContain('2026-10-15');
    expect(wrapper.text()).toContain('Main');
  });

  it('shows Amount (not COD) on Orders tab and Shop Name + Tenant on Members & Shops tab', async () => {
    const wrapper = mountView();

    const ordersTab = wrapper.findAll('[role="tab"]').find((t) => t.text().includes('Orders'));
    await ordersTab!.trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain('Amount');
    expect(wrapper.text()).not.toContain('COD');

    const accessTab = wrapper.findAll('[role="tab"]').find((t) => t.text().includes('Members & Shops'));
    await accessTab!.trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain('Shop Name');
    expect(wrapper.text()).toContain('Tenant');
    expect(wrapper.text()).toContain('Shop 1');
    expect(wrapper.text()).toContain('BW');
  });

  it('emits recalculate when Recalculate button is clicked and handles null credit_limit', async () => {
    const wrapper = mountView();
    expect(wrapper.text()).toContain('No credit limit set');

    const recalcBtn = wrapper.findAll('button').find((b) => b.text().includes('Recalculate'));
    expect(recalcBtn).toBeDefined();
    await recalcBtn!.trigger('click');

    expect(wrapper.emitted('recalculate')).toHaveLength(1);
  });
});
