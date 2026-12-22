export const procurementStockQueryKeys = {
  all: ['procurementStock'] as const,
  allocatableStockList: (params: {
    tenantId: number;
    page: number;
    pageSize: number;
    search?: string | null;
    shipmentId?: number | null;
    stockTypeId?: number | null;
  }) => ['procurementStock', 'allocatableStockList', params] as const,

  warehouseStockList: (params: {
    tenantId: number;
    limit: number;
    search?: string | null;
    shipmentId?: number | null;
    shipmentStatus?: string | null;
    locationId?: number | null;
    availability?: string | null;
    gradeTagId?: number | null;
    isSellable?: boolean | null;
    hideZeroStock?: boolean;
    groupBy?: string | null;
    groupKey?: string | null;
  }) => ['procurementStock', 'warehouseStockList', params] as const,

  warehouseStockGroups: (params: {
    tenantId: number;
    groupBy: string;
    limit: number;
    search?: string | null;
    shipmentId?: number | null;
    shipmentStatus?: string | null;
    locationId?: number | null;
    availability?: string | null;
    gradeTagId?: number | null;
    hideZeroStock?: boolean;
  }) => ['procurementStock', 'warehouseStockGroups', params] as const,

  stockAllocations: (stockId: number) =>
    ['procurementStock', 'stockAllocations', { stockId }] as const,

  childTenants: (tenantId: number) =>
    ['procurementStock', 'childTenants', { tenantId }] as const,

  shipments: (tenantId: number, params?: { isArchived?: boolean; search?: string | null; status?: string | null }) =>
    ['procurementStock', 'shipments', { tenantId, ...params }] as const,

  archivedShipments: (tenantId: number) =>
    ['procurementStock', 'archivedShipments', { tenantId }] as const,

  stockTypes: (tenantId: number) =>
    ['procurementStock', 'stockTypes', { tenantId }] as const,

  stockLocations: (tenantId: number, includeInactive?: boolean) =>
    ['procurementStock', 'stockLocations', { tenantId, includeInactive }] as const,

  shipmentCostEntries: (shipmentId: number) =>
    ['procurementStock', 'shipmentCostEntries', { shipmentId }] as const,

  progressFlows: (tenantId: number, includeArchived?: boolean) =>
    ['procurementStock', 'progressFlows', { tenantId, includeArchived }] as const,

  progressStages: (flowId: number, includeArchived?: boolean) =>
    ['procurementStock', 'progressStages', { flowId, includeArchived }] as const,

  shipmentOverview: (shipmentId: number) =>
    ['procurementStock', 'shipmentOverview', { shipmentId }] as const,

  childStockAtp: (params: {
    childTenantId: number;
    search?: string | null;
    limit?: number;
    offset?: number;
  }) => ['procurementStock', 'childStockAtp', params] as const,

  demandBuyDocuments: (params: {
    tenantId: number;
    search?: string | null;
    childTenantId?: number | null;
    limit?: number;
    offset?: number;
  }) => ['procurementStock', 'demandBuyDocuments', params] as const,

  demandBuyDocument: (params: {
    tenantId: number;
    documentType: string;
    documentId: number;
    search?: string | null;
    limit?: number;
  }) => ['procurementStock', 'demandBuyDocument', params] as const,

  demandGroups: (params: {
    tenantId: number;
    procurementStatus: string;
    search?: string | null;
    childTenantId?: number | null;
    profileId?: number | null;
    limit?: number;
    offset?: number;
  }) => ['procurementStock', 'demandGroups', params] as const,

  demandGroupItems: (params: {
    tenantId: number;
    documentType: string;
    documentId: number;
    search?: string | null;
    limit?: number;
  }) => ['procurementStock', 'demandGroupItems', params] as const,

  dashboard: (tenantId: number) => ['procurementStock', 'dashboard', tenantId] as const,

  shipmentsDashboard: (tenantId: number) =>
    ['procurementStock', 'shipmentsDashboard', tenantId] as const,

  unsoldStockDashboard: (tenantId: number) =>
    ['procurementStock', 'unsoldStockDashboard', tenantId] as const,

  batchCodeLists: (tenantId: number) =>
    ['procurementStock', 'batchCodeLists', { tenantId }] as const,

  batchCodeList: (listId: number) =>
    ['procurementStock', 'batchCodeList', { listId }] as const,

  batchCodeListByShipment: (shipmentId: number) =>
    ['procurementStock', 'batchCodeListByShipment', { shipmentId }] as const,

  batchCodeItems: (listId: number) =>
    ['procurementStock', 'batchCodeItems', { listId }] as const,

  batchCodeItemsByShipment: (shipmentId: number) =>
    ['procurementStock', 'batchCodeItemsByShipment', { shipmentId }] as const,
};