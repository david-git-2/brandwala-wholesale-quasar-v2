import { PP_SUPPLIER_LIST_EXCLUDE_PLACEMENT_STATUSES } from '../../utils/ppOrderLinePlacement';

export const ppSupplierListExcludePlacementsCacheKey = () =>
  [...PP_SUPPLIER_LIST_EXCLUDE_PLACEMENT_STATUSES].sort().join(',');

export const ppPurchaseQueryKeys = {
  customerRequests: (tenantId: number | null | undefined) =>
    ['pp-purchase-customer-requests', tenantId] as const,
  request: (tenantId: number | null | undefined, requestId: number | null | undefined) =>
    ['pp-purchase-request', tenantId, requestId] as const,
  requestLines: (tenantId: number | null | undefined, requestId: number | null | undefined) =>
    ['pp-purchase-request-lines', tenantId, requestId] as const,
  customerOrderLines: (tenantId: number | null | undefined) =>
    ['pp-purchase-customer-order-lines', tenantId] as const,
  supplierOrderLines: (
    tenantId: number | null | undefined,
    peopleGroupMemberId: number | null | undefined,
    excludePlacementsKey: string | null | undefined,
    filtersKey: string | null | undefined,
  ) =>
    [
      'pp-purchase-supplier-order-lines',
      tenantId,
      peopleGroupMemberId,
      excludePlacementsKey ?? '',
      filtersKey ?? '',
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
  createApBillLines: (tenantId: number | null | undefined, lineIdsKey: string) =>
    ['pp-purchase-create-ap-bill-lines', tenantId, lineIdsKey] as const,
  createArBillLines: (tenantId: number | null | undefined, lineIdsKey: string) =>
    ['pp-purchase-create-ar-bill-lines', tenantId, lineIdsKey] as const,
};