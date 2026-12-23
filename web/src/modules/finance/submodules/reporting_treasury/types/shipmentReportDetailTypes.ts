import type { ShipmentProfitReportRow } from './shipmentProfitTypes';

export interface ShipmentReportDetailHeader {
  shipment_id: number;
  shipment_name: string;
  shipment_no: string | null;
  tenant_shipment_id: number | null;
  shipment_status: string;
  shipment_type: string;
  vendor_id: number | null;
  vendor_name: string | null;
  created_at: string;
  received_date: string | null;
}

export interface ShipmentReportQtySummary {
  should_arrive: number;
  arrived: number;
  loss_at_shipment: number;
  warehouse_stalled: number;
  warehouse_remaining: number;
  sold: number;
  warehouse_value_bdt: number;
}

export interface ShipmentReportForeignLeg {
  currency_code: string;
  amount: number;
}

export interface ShipmentReportCostBucket {
  ap_kind: string;
  label: string;
  foreign_amount: number | null;
  foreign_currency: string | null;
  foreign_legs: ShipmentReportForeignLeg[];
  bdt_amount: number;
}

export interface ShipmentReportSellLine {
  bill_id: number;
  invoice_no: string;
  invoice_item_id: number;
  product_name: string;
  qty: number;
  amount_bdt: number;
}

export interface ShipmentReportCostByCurrency {
  currency_code: string;
  amount: number;
}

export interface ShipmentReportProfitMatrix {
  total_cost_bdt: number;
  total_cost_by_currency: ShipmentReportCostByCurrency[];
  total_sell_bdt: number;
  receive_loss_bdt: number;
  unpaid_total_bdt: number;
  profit_loss_bdt: number;
  profit_loss_pct: number;
  vendor_credit_bdt?: number;
  vendor_credit_count?: number;
  net_cost_bdt?: number;
  net_profit_loss_bdt?: number;
  net_profit_loss_pct?: number;
}

export interface ShipmentReportVendorCreditLine {
  description: string | null;
  quantity: number;
  line_total: number;
}

export interface ShipmentReportVendorCreditNote {
  id: number;
  invoice_no: string;
  parent_bill_id: number | null;
  parent_invoice_no: string | null;
  txn_amount: number;
  txn_currency_code: string;
  bdt_credit: number;
  invoice_status: string;
  payment_status: string | null;
  reason: string | null;
  lines: ShipmentReportVendorCreditLine[];
}

export interface ShipmentReportUnpaidCustomer {
  bill_id: number;
  invoice_no: string;
  customer_name: string;
  payment_status: string | null;
  open_bdt: number;
}

export interface ShipmentReportApBillRow {
  id: number;
  invoice_no: string;
  ap_kind: string | null;
  invoice_status: string;
  payment_status: string | null;
  currency_code: string | null;
  txn_currency_code: string | null;
  txn_total_amount: number | null;
  books_exchange_rate: number | null;
  total_amount: number;
  bdt_amount?: number | null;
  due_amount: number | null;
  open_books: number | null;
}

export interface ShipmentReportApCurrencyTotal {
  currency_code: string;
  bill_count: number;
  txn_total_amount: number;
  books_total_amount: number;
}

export interface ShipmentReportCustomerBillRow {
  id: number;
  invoice_no: string;
  invoice_date: string | null;
  bill_status?: string | null;
  invoice_type: string | null;
  delivery_kind?: string | null;
  currency_code: string | null;
  profile_id: number | null;
  customer_name: string;
  attributed_revenue_bdt: number;
  attributed_qty: number;
}

export interface ShipmentReportExchangeRates {
  product_rate: number;
  freight_rate: number;
  blended_rate: number;
  cargo_foreign_per_kg: number | null;
  material_payment_count: number;
  freight_payment_count: number;
}

export interface ShipmentReportDetailPayload {
  header: ShipmentReportDetailHeader;
  pnl: ShipmentProfitReportRow | null;
  qty_summary: ShipmentReportQtySummary | null;
  cost_buckets: ShipmentReportCostBucket[];
  sell_lines: ShipmentReportSellLine[];
  profit_matrix: ShipmentReportProfitMatrix | null;
  unpaid_customers: ShipmentReportUnpaidCustomer[];
  ap_bills: ShipmentReportApBillRow[];
  ap_totals_by_currency: ShipmentReportApCurrencyTotal[];
  customer_bills: ShipmentReportCustomerBillRow[];
  customer_attributed_revenue_bdt: number;
  exchange_rates: ShipmentReportExchangeRates | null;
  vendor_credit_notes: ShipmentReportVendorCreditNote[];
  ap_books_total_bdt: number;
}

export interface ShipmentReportSummaryHeader {
  shipment_id: number;
  shipment_no: string;
  shipment_name: string;
  type: string;
  status: string;
  vendor_id: number | null;
  vendor_name: string | null;
  flight_boarded_date: string | null;
  received_date: string | null;
  closed_at: string | null;
  is_closed: boolean;
  created_at: string;
  updated_at: string;
  transit_days: number | null;
  days_on_floor: number | null;
}

export interface ShipmentReportSnapshotSummary {
  shipment_id: number;
  tenant_id: number;
  should_arrive: number;
  arrived_qty: number;
  sold_qty: number;
  warehouse_remaining: number;
  warehouse_stalled: number;
  lost_qty: number;
  missing_qty?: number;
  damaged_qty?: number;
  other_qty?: number;
  warehouse_value_bdt: number;
  goods_cost_bdt: number;
  freight_cost_bdt: number;
  gross_cost_bdt: number;
  vendor_credit_bdt: number;
  vendor_credit_count: number;
  net_cost_bdt: number;
  total_sell_bdt: number;
  unpaid_total_bdt: number;
  sold_cogs_bdt: number;
  net_cash_profit_bdt: number;
  foreign_currency: string | null;
  goods_foreign_amount: number | null;
  freight_foreign_amount: number | null;
  product_fx_rate: number | null;
  freight_fx_rate: number | null;
  blended_fx_rate: number | null;
  cargo_foreign_per_kg: number | null;
  cost_by_currency: ShipmentReportCostByCurrency[];
  last_computed_at: string;
  is_stale: boolean;
  computed_by: string | null;
}

export interface ShipmentReportSummaryResponse {
  header: ShipmentReportSummaryHeader;
  snapshot: ShipmentReportSnapshotSummary;
}

export interface ShipmentReportBillDateInput {
  bill_id: number;
  invoice_date: string;
}

export interface UpdateShipmentReportDatesInput {
  flight_boarded_date: string | null;
  received_date: string | null;
  closed_at: string | null;
  bill_dates: ShipmentReportBillDateInput[];
}

export interface ShipmentReportOutcomeBreakdownSummary {
  missing_qty: number;
  damaged_qty: number;
  other_qty: number;
  total_qty: number;
  missing_cost_bdt: number;
  damaged_cost_bdt: number;
  other_cost_bdt: number;
  total_cost_bdt: number;
}

export interface ShipmentReportOutcomeBreakdownItem {
  outcome_id: number;
  shipment_item_id: number;
  product_id: number | null;
  name: string;
  product_code: string | null;
  barcode: string | null;
  image_url: string | null;
  reason: 'missing' | 'damaged' | 'other';
  kind: 'sellable' | 'unsellable';
  quantity: number;
  ordered_quantity: number;
  purchase_price: number;
  outcome_cost: number | null;
  landed_cost_bdt: number;
  total_cost_bdt: number;
  description: string | null;
  batch_label: string | null;
  created_at: string;
}

export interface ShipmentReportOutcomeBreakdownResponse {
  summary: ShipmentReportOutcomeBreakdownSummary;
  items: ShipmentReportOutcomeBreakdownItem[];
}
