import { useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { globalStockRepository } from '../repositories/globalStockRepository';
import { procurementStockQueryKeys } from '../shared/queryKeys/procurementStockQueryKeys';

export function useUnsoldStockDashboardQuery(
  tenantId: Ref<number | null | undefined>,
  enabled?: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(() =>
      procurementStockQueryKeys.unsoldStockDashboard(Number(tenantId.value) || 0),
    ),
    queryFn: () => globalStockRepository.getUnsoldStockDashboardSummary(Number(tenantId.value)),
    enabled: computed(() => Boolean(tenantId.value) && (enabled ? enabled.value : true)),
    staleTime: 30 * 1000,
  });
}
