import { useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { globalShipmentRepository } from '../repositories/globalShipmentRepository';
import { procurementStockQueryKeys } from '../shared/queryKeys/procurementStockQueryKeys';

export function useShipmentsDashboardQuery(
  tenantId: Ref<number | null | undefined>,
  enabled?: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(() =>
      procurementStockQueryKeys.shipmentsDashboard(Number(tenantId.value) || 0),
    ),
    queryFn: () => globalShipmentRepository.getShipmentsDashboardSummary(Number(tenantId.value)),
    enabled: computed(() => Boolean(tenantId.value) && (enabled ? enabled.value : true)),
    staleTime: 30 * 1000,
  });
}
