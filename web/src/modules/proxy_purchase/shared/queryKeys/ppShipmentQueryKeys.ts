export const ppShipmentQueryKeys = {
  all: ['pp-shipment'] as const,
  list: (tenantId: number | null) => [...ppShipmentQueryKeys.all, 'list', tenantId] as const,
  page: (tenantId: number | null, search: string, status: string) =>
    [...ppShipmentQueryKeys.all, 'page', tenantId, search, status] as const,
  detail: (tenantId: number | null, shipmentId: number | null) =>
    [...ppShipmentQueryKeys.all, 'detail', tenantId, shipmentId] as const,
  lines: (tenantId: number | null, shipmentId: number | null) =>
    [...ppShipmentQueryKeys.all, 'lines', tenantId, shipmentId] as const,
  pnlReport: (tenantId: number | null, shipmentId: number | null) =>
    [...ppShipmentQueryKeys.all, 'pnl-report', tenantId, shipmentId] as const,
};