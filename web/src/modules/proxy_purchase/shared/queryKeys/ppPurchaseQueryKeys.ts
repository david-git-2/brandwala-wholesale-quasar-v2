import { PP_SUPPLIER_LIST_EXCLUDE_PLACEMENT_STATUSES } from '../../utils/ppOrderLinePlacement';

export const ppSupplierListExcludePlacementsCacheKey = () =>
  [...PP_SUPPLIER_LIST_EXCLUDE_PLACEMENT_STATUSES].sort().join(',');

export const ppPurchaseQueryKeys = {
  customerRequests: (tenantId: number | null | undefined) =>
    ['pp-purchase-customer-requests', tenantId] as const,
  customerRequestsPage: (
    tenantId: number | null | undefined,
    search?: string | null,
    status?: string | null,
  ) => ['pp-purchase-customer-requests', tenantId, 'page', search ?? '', status ?? 'all'] as const,
  request: (tenantId: number | null | undefined, requestId: number | null | undefined) =>
    ['pp-purchase-request', tenantId, requestId] as const,
  requestLines: (tenantId: number | null | undefined, requestId: number | null | undefined) =>
    ['pp-purchase-request-lines', tenantId, requestId] as const,
  customerOrderLines: (tenantId: number | null | undefined) =>
    ['pp-purchase-customer-order-lines', tenantId] as const,
  customerOrderLinesPage: (
    tenantId: number | null | undefined,
    search?: string | null,
    status?: string | null,
  ) => ['pp-purchase-customer-order-lines', tenantId, 'page', search ?? '', status ?? 'all'] as const,
  supplierOrderLines: (
    tenantId: number | null | undefined,
    peopleGroupMemberId: number | null | undefined,
    excludePlacementsKey: string | null | undefined,
    filtersKey: string | null | undefined,
    onlyOrdered?: boolean,
  ) =>
    [
      'pp-purchase-supplier-order-lines',
      tenantId,
      peopleGroupMemberId,
      excludePlacementsKey ?? '',
      filtersKey ?? '',
      onlyOrdered === true ? 'ordered' : 'all',
    ] as const,
  staffRequests: (tenantId: number | null | undefined) =>
    ['pp-purchase-staff-requests', tenantId] as const,
  staffOrderLines: (
    tenantId: number | null | undefined,
    filtersKey: string | null | undefined,
  ) => ['pp-purchase-staff-order-lines', tenantId, filtersKey ?? ''] as const,
  staffOrderLineFilterOptions: (tenantId: number | null | undefined) =>
    ['pp-purchase-staff-order-line-filter-options', tenantId] as const,
  configApBills: (
    tenantId: number | null | undefined,
    statusBucket?: string | null,
    sideFilter?: string | null,
  ) => ['pp-purchase-config-ap-bills', tenantId, statusBucket ?? 'all', sideFilter ?? 'all'] as const,
  editApBill: (tenantId: number | null | undefined, billId: number | null | undefined) =>
    ['pp-purchase-edit-ap-bill', tenantId, billId] as const,
  editArBill: (tenantId: number | null | undefined, billId: number | null | undefined) =>
    ['pp-purchase-edit-ar-bill', tenantId, billId] as const,
  customerArBillPrint: (tenantId: number | null | undefined, billId: number | null | undefined) =>
    ['pp-purchase-customer-ar-bill-print', tenantId, billId] as const,
  createApBillLines: (tenantId: number | null | undefined, lineIdsKey: string) =>
    ['pp-purchase-create-ap-bill-lines', tenantId, lineIdsKey] as const,
  createArBillLines: (tenantId: number | null | undefined, lineIdsKey: string) =>
    ['pp-purchase-create-ar-bill-lines', tenantId, lineIdsKey] as const,
  arBillsList: (
    tenantId: number | null | undefined,
    customerGroupId: number | null | undefined,
    kind: string,
  ) => ['pp-purchase-ar-bills-list', tenantId, customerGroupId ?? 'all', kind] as const,
  customerArBillsPage: (
    tenantId: number | null | undefined,
    search?: string | null,
    statusBucket?: string | null,
  ) =>
    ['pp-purchase-ar-bills-list', tenantId, 'customer-page', search ?? '', statusBucket ?? 'all'] as const,
  arBillableLines: (
    tenantId: number | null | undefined,
    customerGroupId: number | null | undefined,
  ) => ['pp-purchase-ar-billable-lines', tenantId, customerGroupId ?? null] as const,
  arCustomerOrderLines: (
    tenantId: number | null | undefined,
    customerGroupId: number | null | undefined,
  ) => ['pp', 'ar-customer-order-lines', tenantId, customerGroupId] as const,
  arCargoBill: (tenantId: number | null | undefined, billId: number | null | undefined) =>
    ['pp-purchase-ar-cargo-bill', tenantId, billId ?? null] as const,
  billBundles: (
    tenantId: number | null | undefined,
    counterpartyProfileId: number | null | undefined,
  ) => ['pp-purchase-bill-bundles', tenantId, counterpartyProfileId ?? 'all'] as const,
  arBundlesPage: (
    tenantId: number | null | undefined,
    counterpartyProfileId: number | null | undefined,
  ) => ['pp-purchase-ar-bundles-page', tenantId, counterpartyProfileId ?? null] as const,
  arStoreOrderGroupsPage: (
    tenantId: number | null | undefined,
    customerGroupId: number | null | undefined,
    filter?: string | null,
  ) =>
    filter !== undefined
      ? ([
          'pp-purchase-ar-store-order-groups-page',
          tenantId,
          customerGroupId ?? null,
          filter ?? 'store',
        ] as const)
      : (['pp-purchase-ar-store-order-groups-page', tenantId, customerGroupId ?? null] as const),
  storeApOrderGroupsPage: (
    tenantId: number | null | undefined,
    storeHost: string | null | undefined,
  ) => ['pp-purchase-store-ap-order-groups-page', tenantId, storeHost ?? ''] as const,
  billBundleDetail: (tenantId: number | null | undefined, bundleId: number | null | undefined) =>
    ['pp-purchase-bill-bundle-detail', tenantId, bundleId ?? null] as const,
  billingReport: (tenantId: number | null | undefined) =>
    ['pp-purchase-billing-report', tenantId] as const,
  customerBillingSummary: (tenantId: number | null | undefined) =>
    ['pp-purchase-customer-billing-summary', tenantId] as const,
  supplierBillingSummary: (tenantId: number | null | undefined) =>
    ['pp-purchase-supplier-billing-summary', tenantId] as const,
  dashboardSummary: (tenantId: number | null | undefined) =>
    ['pp-purchase-dashboard-summary', tenantId ?? 0] as const,
  storeReportList: (
    tenantId: number | null | undefined,
    periodMode: string,
    periodMonth: string,
    periodYear: number,
  ) => ['pp-purchase-store-report-list', tenantId ?? 0, periodMode, periodMonth, periodYear] as const,
  storeReportDetail: (
    tenantId: number | null | undefined,
    storeHost: string | null | undefined,
  ) => ['pp-purchase-store-report-detail', tenantId ?? 0, storeHost ?? ''] as const,
  storeReportBillLines: (billId: number | null | undefined) =>
    ['pp-purchase-store-report-bill-lines', billId ?? 0] as const,
  cargoReportList: (
    tenantId: number | null | undefined,
    periodMode: string,
    periodMonth: string,
    periodYear: number,
  ) => ['pp-purchase-cargo-report-list', tenantId ?? 0, periodMode, periodMonth, periodYear] as const,
  cargoReportDetail: (
    tenantId: number | null | undefined,
    cargoGroupId: number | null | undefined,
    currencyCode: string | null | undefined,
  ) => ['pp-purchase-cargo-report-detail', tenantId ?? 0, cargoGroupId ?? 0, currencyCode ?? ''] as const,
  supplierReportList: (
    tenantId: number | null | undefined,
    periodMode: string,
    periodMonth: string,
    periodYear: number,
  ) => ['pp-purchase-supplier-report-list', tenantId ?? 0, periodMode, periodMonth, periodYear] as const,
  supplierReportDetail: (
    tenantId: number | null | undefined,
    supplierGroupId: number | null | undefined,
    currencyCode: string | null | undefined,
  ) =>
    [
      'pp-purchase-supplier-report-detail',
      tenantId ?? 0,
      supplierGroupId ?? 0,
      currencyCode ?? '',
    ] as const,
  customerReportList: (
    tenantId: number | null | undefined,
    periodMode: string,
    periodMonth: string,
    periodYear: number,
  ) => ['pp-purchase-customer-report-list', tenantId ?? 0, periodMode, periodMonth, periodYear] as const,
  customerReportDetail: (
    tenantId: number | null | undefined,
    customerGroupId: number | null | undefined,
    currencyCode: string | null | undefined,
  ) =>
    [
      'pp-purchase-customer-report-detail',
      tenantId ?? 0,
      customerGroupId ?? 0,
      currencyCode ?? '',
    ] as const,
};