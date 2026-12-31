import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
  },
}));

import { cashInReportRepository } from '../cashInReportRepository';
import { customersReportRepository } from '../customersReportRepository';
import { financeReportsRepository } from '../financeReportsRepository';
import { shipmentProfitRepository } from '../shipmentProfitRepository';

describe('financeReportsRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('calls get_tenant_invoice_book_report with trimmed search and returns empty fallback when null', async () => {
    rpcMock.mockResolvedValueOnce({ data: null, error: null });
    const empty = await financeReportsRepository.fetchInvoiceBookReport({
      tenantId: 5,
      search: '   ',
      page: 2,
      pageSize: 25,
    });

    expect(rpcMock).toHaveBeenCalledWith('get_tenant_invoice_book_report', {
      p_tenant_id: 5,
      p_start_date: undefined,
      p_end_date: undefined,
      p_search: undefined,
      p_invoice_type: undefined,
      p_payment_status: undefined,
      p_page: 2,
      p_page_size: 25,
      p_skip_count: true,
    });
    expect(empty.rows).toEqual([]);
    expect(empty.totals.invoice_count).toBe(0);
  });

  it('calls get_tenant_month_snapshot_report and propagates RPC errors', async () => {
    const payload = {
      start_date: '2026-04-01',
      end_date: '2026-04-30',
      kpis: { net_sales: 5000, cogs: 3000, gross_profit: 2000, cash_collected: 4500, ar_outstanding: 500 },
    };
    rpcMock.mockResolvedValueOnce({ data: payload, error: null });
    const res = await financeReportsRepository.fetchMonthSnapshotReport({ tenantId: 5, month: '2026-04-01' });
    expect(res).toEqual(payload);

    rpcMock.mockResolvedValueOnce({ data: null, error: new Error('RPC failed') });
    await expect(
      financeReportsRepository.fetchMonthSnapshotReport({ tenantId: 5, month: '2026-04-01' }),
    ).rejects.toThrow('RPC failed');
  });
});

describe('cashInReportRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('normalizes numeric totals and empty arrays from get_tenant_cash_in_report', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        cash_in_total: '12500.5',
        entry_count: '3',
        by_method: [{ method: 'cash', total: 12500.5, count: 3 }],
      },
      error: null,
    });

    const report = await cashInReportRepository.fetchCashInReport({
      tenantId: 9,
      startDate: '2026-04-01',
      endDate: '2026-04-30',
    });

    expect(rpcMock).toHaveBeenCalledWith('get_tenant_cash_in_report', {
      p_tenant_id: 9,
      p_start_date: '2026-04-01',
      p_end_date: '2026-04-30',
    });
    expect(report).toMatchObject({
      tenant_id: 9,
      cash_in_total: 12500.5,
      entry_count: 3,
      entries: [],
    });
  });
});

describe('shipmentProfitRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('returns default summary/meta when payload is null and trims search', async () => {
    rpcMock.mockResolvedValueOnce({ data: null, error: null });
    const res = await shipmentProfitRepository.fetchShipmentProfitReport({
      tenantId: 4,
      search: '  SHP-12  ',
      page: 1,
      pageSize: 10,
    });

    expect(rpcMock).toHaveBeenCalledWith('get_tenant_shipment_profit_report', {
      p_tenant_id: 4,
      p_shipment_id: undefined,
      p_search: 'SHP-12',
      p_start_date: undefined,
      p_end_date: undefined,
      p_page: 1,
      p_page_size: 10,
    });
    expect(res.summary.total_shipments_count).toBe(0);
    expect(res.shipments).toEqual([]);
    expect(res.meta.page_size).toBe(10);
  });
});

describe('customersReportRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('throws domain error when RPC returns success: false and passes through valid payloads', async () => {
    rpcMock.mockResolvedValueOnce({ data: { success: false, error: 'Not allowed' }, error: null });
    await expect(customersReportRepository.listCustomers({ tenantId: 3 })).rejects.toThrow('Not allowed');

    rpcMock.mockResolvedValueOnce({
      data: { success: true, items: [{ customer_group_id: 1, name: 'VIP' }], next_cursor: null },
      error: null,
    });
    const list = await customersReportRepository.listCustomers({ tenantId: 3, search: ' VIP ' });
    expect(list.items).toHaveLength(1);

    rpcMock.mockResolvedValueOnce({ data: { success: true }, error: null });
    await expect(customersReportRepository.recalculateSnapshot(3, 1)).resolves.toBeUndefined();
  });
});
