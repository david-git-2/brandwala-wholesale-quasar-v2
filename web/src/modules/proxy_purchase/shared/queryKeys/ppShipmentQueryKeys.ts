export const ppShipmentQueryKeys = {
  all: ['pp-shipment'] as const,
  list: (tenantId: number | null) => [...ppShipmentQueryKeys.all, 'list', tenantId] as const,
  detail: (tenantId: number | null, shipmentId: number | null) =>
    [...ppShipmentQueryKeys.all, 'detail', tenantId, shipmentId] as const,
  lines: (tenantId: number | null, shipmentId: number | null) =>
    [...ppShipmentQueryKeys.all, 'lines', tenantId, shipmentId] as const,
};