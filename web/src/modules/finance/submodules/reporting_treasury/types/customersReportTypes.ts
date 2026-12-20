export type CustomerReportSectionKind =
  | 'payments'
  | 'deposits'
  | 'withdrawals'
  | 'orders'
  | 'bills'
  | 'ledger';

export type CustomersReportListRow = {
  customer_group_id: number;
  profile_id: number | null;
  name: string;
  phone: string | null;
  is_active: boolean;
  member_count: number;
  still_due: number;
  store_credit_balance: number;
  created_at: string;
};

export type CustomerReportListPayload = {
  success: boolean;
  error?: string;
  items: CustomersReportListRow[];
  next_cursor: string | null;
};

export type CustomerReportMember = {
  id: number;
  name: string;
  email: string;
  role: string;
  is_active: boolean;
  created_at: string;
};

export type CustomerReportShopAccess = {
  shop_id: number;
  shop_name: string;
  shop_type: string;
  shop_tenant_id: number;
  shop_tenant_name: string;
  status: boolean;
  credit_limit_amount: number | null;
};

export type CustomerReportAgingBucket = {
  key: 'current' | 'days_16_30' | 'days_31_60' | 'days_60_plus';
  label: string;
  amount: number;
  bill_count: number;
};

export type CustomerReportPaymentMixItem = {
  key: string;
  label: string;
  amount: number;
  pct: number;
};

export type CustomerReportHeader = {
  success: boolean;
  error?: string;
  customer_group_id: number;
  group_name: string;
  profile_id: number | null;
  phone: string | null;
  email: string | null;
  address: string | null;
  is_active: boolean;
  accent_color: string | null;
  created_at: string;
  still_due: number;
  overdue_amount?: number;
  open_bill_count?: number;
  overdue_bill_count?: number;
  paid_bill_count?: number;
  voided_bill_count?: number;
  total_billed: number;
  collected_cash: number;
  wallet_applied: number;
  credit_applied?: number;
  settlement: number;
  store_credit_balance: number;
  unallocated_payments: number;
  credit_limit?: number | null;
  total_orders?: number;
  avg_order_value?: number;
  last_order_date?: string | null;
  avg_days_to_pay?: number | null;
  on_time_pay_rate?: number | null;
  payment_mix?: CustomerReportPaymentMixItem[];
  aging?: CustomerReportAgingBucket[];
  last_computed_at?: string | null;
  is_stale?: boolean;
  members: CustomerReportMember[];
  shop_access: CustomerReportShopAccess[];
};

export type CustomerReportPaymentRow = {
  payment_id: number;
  payment_date: string;
  method: string | null;
  amount: number;
  unallocated_amount: number;
  purpose_code: string | null;
  source: string | null;
  deposit_to?: string | null;
  voided_at: string | null;
  note: string | null;
};

export type CustomerReportDepositRow = {
  deposit_id: number;
  deposit_date: string;
  record_date?: string | null;
  paid_date?: string | null;
  method: string | null;
  amount: number;
  deposit_to: string | null;
  bank_name: string | null;
  cheque_number: string | null;
  cheque_date: string | null;
  note: string | null;
};

export type CustomerReportWithdrawalRow = {
  withdrawal_id: number;
  record_date: string;
  paid_date: string | null;
  method: string | null;
  amount: number;
  withdrawn_from: string | null;
  note: string | null;
};

export type CustomerReportOrderRow = {
  order_id: number;
  order_no: string;
  name: string | null;
  status: string;
  shop_id: number | null;
  shop_name: string | null;
  cod_collect_amount: number | null;
  payout_settlement_status: string | null;
  recipient_name: string | null;
  recipient_phone: string | null;
  created_at: string;
};

export type CustomerReportBillRow = {
  bill_id: number;
  invoice_no: string;
  invoice_status: string;
  payment_status: string;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  written_off_amount: number;
  shop_order_id: number | null;
  invoice_date: string;
  due_date?: string | null;
};

export type CustomerReportLedgerRow = {
  entry_id: string;
  type: string;
  amount: number;
  balance_after: number;
  currency_code: string;
  source_type: string;
  source_id: string | null;
  created_at: string;
  label: string;
  payment_id: string | null;
};

export type CustomerReportSectionPayload = {
  success: boolean;
  error?: string;
  kind: CustomerReportSectionKind;
  items: unknown[];
  next_cursor: string | null;
};