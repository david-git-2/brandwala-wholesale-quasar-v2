import { ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  selectedTenantRef,
  useQueryMock,
  exportCashInToCsvMock,
  exportMonthSnapshotCsvMock,
  exportShipmentProfitCsvMock,
  exportInvoiceBookCsvMock,
} = vi.hoisted(() => ({
  selectedTenantRef: { value: { id: 42, slug: 'acme' } as { id: number; slug: string } | null },
  useQueryMock: vi.fn(),
  exportCashInToCsvMock: vi.fn(),
  exportMonthSnapshotCsvMock: vi.fn(),
  exportShipmentProfitCsvMock: vi.fn(),
  exportInvoiceBookCsvMock: vi.fn(),
}));

vi.mock('@tanstack/vue-query', () => ({
  useQuery: useQueryMock,
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => ({
    get selectedTenant() {
      return selectedTenantRef.value;
    },
  }),
}));

vi.mock('../../repositories/cashInReportRepository', () => ({
  cashInReportRepository: {
    fetchCashInReport: vi.fn(),
    exportCashInToCsv: exportCashInToCsvMock,
  },
}));

vi.mock('../../repositories/financeReportsRepository', () => ({
  financeReportsRepository: {
    fetchMonthSnapshotReport: vi.fn(),
    fetchInvoiceBookReport: vi.fn(),
    exportMonthSnapshotCsv: exportMonthSnapshotCsvMock,
    exportInvoiceBookCsv: exportInvoiceBookCsvMock,
  },
}));

vi.mock('../../repositories/shipmentProfitRepository', () => ({
  shipmentProfitRepository: {
    fetchShipmentProfitReport: vi.fn(),
    exportReportToCsv: exportShipmentProfitCsvMock,
  },
}));

import { useCashInReport } from '../useCashInReport';
import { useInvoiceBookReport } from '../useInvoiceBookReport';
import { useMonthSnapshotReport } from '../useMonthSnapshotReport';
import { useShipmentProfitReport } from '../useShipmentProfitReport';

describe('reporting_treasury composables', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    selectedTenantRef.value = { id: 42, slug: 'acme' };
  });

  it('useCashInReport filters entries by selectedMethod, switches date presets, and exports CSV', () => {
    const queryData = ref({
      tenant_id: 42,
      start_date: '2026-04-01',
      end_date: '2026-04-01',
      cash_in_total: 1500,
      entry_count: 2,
      by_method: [],
      entries: [
        { id: '1', method: 'cash', amount: 1000, label: 'Cash pay', source_type: 'pay', source_id: '1', invoice_id: null, created_at: '2026-04-01T00:00:00Z' },
        { id: '2', method: 'bkash', amount: 500, label: 'bKash pay', source_type: 'pay', source_id: '2', invoice_id: null, created_at: '2026-04-01T01:00:00Z' },
      ],
    });
    useQueryMock.mockReturnValue({
      data: queryData,
      isLoading: ref(false),
      isError: ref(false),
      error: ref(null),
      refetch: vi.fn(),
    });

    const report = useCashInReport();
    expect(report.cashInTotal.value).toBe(1500);
    expect(report.entries.value).toHaveLength(2);

    report.selectedMethod.value = 'bkash';
    expect(report.entries.value).toHaveLength(1);
    expect(report.entries.value[0]?.id).toBe('2');

    report.setPreset('week');
    expect(report.preset.value).toBe('week');
    expect(report.startDate.value).toBeTruthy();

    report.exportCsv();
    expect(exportCashInToCsvMock).toHaveBeenCalledWith(queryData.value);
  });

  it('useMonthSnapshotReport shifts months forward/backward and exports snapshot CSV', () => {
    const snapshotData = ref({
      start_date: '2026-04-01',
      end_date: '2026-04-30',
      kpis: { net_sales: 10000, cogs: 6000, gross_profit: 4000, cash_collected: 9000, ar_outstanding: 1000 },
      position: { tenant_cash: 5000, courier_holding: 0, ar_outstanding: 1000, cod_unremitted: 0, ap_payable: 2000, dropshipper_payable: 0, customer_store_credit: 0, net_buffer: 4000 },
    });
    useQueryMock.mockReturnValue({
      data: snapshotData,
      isLoading: ref(false),
      error: ref(null),
      refetch: vi.fn(),
    });

    const snap = useMonthSnapshotReport();
    snap.month.value = '2026-04-01';
    snap.prevMonth();
    expect(snap.month.value).toBe('2026-03-01');
    snap.nextMonth();
    expect(snap.month.value).toBe('2026-04-01');

    snap.exportCsv();
    expect(exportMonthSnapshotCsvMock).toHaveBeenCalledWith(snapshotData.value);
  });

  it('useShipmentProfitReport resets page on preset change and exports CSV', () => {
    const profitData = ref({
      summary: { total_shipments_count: 1, total_realized_gross_profit: 2500 },
      shipments: [{ shipment_id: 10, shipment_name: 'S-10' }],
      meta: { total: 1, page: 1, page_size: 20, total_pages: 1 },
    });
    useQueryMock.mockReturnValue({
      data: profitData,
      isLoading: ref(false),
      isFetching: ref(false),
      isError: ref(false),
      error: ref(null),
      refetch: vi.fn(),
    });

    const profit = useShipmentProfitReport();
    profit.page.value = 3;
    profit.setPreset('month');
    expect(profit.preset.value).toBe('month');
    expect(profit.page.value).toBe(1);
    expect(profit.startDate.value).toBeTruthy();

    profit.setPreset('all');
    expect(profit.startDate.value).toBeNull();
    expect(profit.endDate.value).toBeNull();

    profit.exportCsv();
    expect(exportShipmentProfitCsvMock).toHaveBeenCalledWith(profitData.value);
  });

  it('useInvoiceBookReport applies date presets and exports CSV', () => {
    const bookData = ref({
      totals: { billed: 1000, returned: 0, collected_cash: 800, wallet_applied: 0, settlement: 0, still_due: 200, invoice_count: 1 },
      rows: [],
      page: 1,
      page_size: 50,
      total_count: null,
    });
    useQueryMock.mockReturnValue({
      data: bookData,
      isLoading: ref(false),
      error: ref(null),
      refetch: vi.fn(),
    });

    const book = useInvoiceBookReport();
    expect(book.totals.value?.billed).toBe(1000);
    book.setPreset('today');
    expect(book.preset.value).toBe('today');
    book.exportCsv();
    expect(exportInvoiceBookCsvMock).toHaveBeenCalledWith(bookData.value);
  });
});
