import { supabase } from 'src/boot/supabase';
import type {
  ShipmentReportDetailPayload,
  ShipmentReportOutcomeBreakdownResponse,
  ShipmentReportSummaryResponse,
  UpdateShipmentReportDatesInput,
} from '../types/shipmentReportDetailTypes';

const emptyQtySummary: ShipmentReportDetailPayload['qty_summary'] = {
  should_arrive: 0,
  arrived: 0,
  loss_at_shipment: 0,
  warehouse_stalled: 0,
  warehouse_remaining: 0,
  sold: 0,
  warehouse_value_bdt: 0,
};

const emptyProfitMatrix: ShipmentReportDetailPayload['profit_matrix'] = {
  total_cost_bdt: 0,
  total_cost_by_currency: [],
  total_sell_bdt: 0,
  receive_loss_bdt: 0,
  unpaid_total_bdt: 0,
  profit_loss_bdt: 0,
  profit_loss_pct: 0,
  vendor_credit_bdt: 0,
  vendor_credit_count: 0,
  net_cost_bdt: 0,
  net_profit_loss_bdt: 0,
  net_profit_loss_pct: 0,
};

export const shipmentReportDetailRepository = {
  async fetchDetail(
    tenantId: number,
    shipmentId: number,
  ): Promise<ShipmentReportDetailPayload> {
    const { data, error } = await supabase.rpc('get_tenant_shipment_report_detail', {
      p_tenant_id: tenantId,
      p_shipment_id: shipmentId,
    });

    if (error) {
      console.error('[shipmentReportDetailRepository.fetchDetail error]:', error);
      throw error;
    }

    const payload = (data as unknown as ShipmentReportDetailPayload | null) ?? null;

    return {
      header: payload?.header ?? ({} as ShipmentReportDetailPayload['header']),
      pnl: payload?.pnl ?? null,
      qty_summary: payload?.qty_summary ?? emptyQtySummary,
      cost_buckets: payload?.cost_buckets ?? [],
      sell_lines: payload?.sell_lines ?? [],
      profit_matrix: payload?.profit_matrix ?? emptyProfitMatrix,
      unpaid_customers: payload?.unpaid_customers ?? [],
      ap_bills: payload?.ap_bills ?? [],
      ap_totals_by_currency: payload?.ap_totals_by_currency ?? [],
      customer_bills: payload?.customer_bills ?? [],
      customer_attributed_revenue_bdt: payload?.customer_attributed_revenue_bdt ?? 0,
      exchange_rates: payload?.exchange_rates ?? null,
      vendor_credit_notes: payload?.vendor_credit_notes ?? [],
      ap_books_total_bdt: payload?.ap_books_total_bdt ?? 0,
    };
  },

  async fetchSummary(
    tenantId: number,
    shipmentId: number,
    forceRefresh = false,
  ): Promise<ShipmentReportSummaryResponse> {
    const { data, error } = await supabase.rpc('get_shipment_report_summary', {
      p_tenant_id: tenantId,
      p_shipment_id: shipmentId,
      p_force_refresh: forceRefresh,
    });

    if (error) {
      console.error('[shipmentReportDetailRepository.fetchSummary error]:', error);
      throw error;
    }

    return data as unknown as ShipmentReportSummaryResponse;
  },

  async updateDates(
    tenantId: number,
    shipmentId: number,
    input: UpdateShipmentReportDatesInput,
  ): Promise<ShipmentReportSummaryResponse> {
    const { data, error } = await supabase.rpc('update_shipment_report_dates', {
      p_tenant_id: tenantId,
      p_shipment_id: shipmentId,
      p_flight_boarded_date: input.flight_boarded_date ?? undefined,
      p_received_date: input.received_date ?? undefined,
      p_closed_at: input.closed_at ?? undefined,
      p_bill_dates: input.bill_dates as unknown as undefined,
    });

    if (error) {
      console.error('[shipmentReportDetailRepository.updateDates error]:', error);
      throw error;
    }

    return data as unknown as ShipmentReportSummaryResponse;
  },

  async fetchOutcomeBreakdown(
    tenantId: number,
    shipmentId: number,
  ): Promise<ShipmentReportOutcomeBreakdownResponse> {
    const { data, error } = await supabase.rpc('get_shipment_report_outcome_breakdown', {
      p_tenant_id: tenantId,
      p_shipment_id: shipmentId,
    });

    if (error) {
      console.error('[shipmentReportDetailRepository.fetchOutcomeBreakdown error]:', error);
      throw error;
    }

    const payload = (data as unknown as ShipmentReportOutcomeBreakdownResponse | null) ?? null;
    return {
      summary: payload?.summary ?? {
        missing_qty: 0,
        damaged_qty: 0,
        other_qty: 0,
        total_qty: 0,
        missing_cost_bdt: 0,
        damaged_cost_bdt: 0,
        other_cost_bdt: 0,
        total_cost_bdt: 0,
      },
      items: payload?.items ?? [],
    };
  },
};
