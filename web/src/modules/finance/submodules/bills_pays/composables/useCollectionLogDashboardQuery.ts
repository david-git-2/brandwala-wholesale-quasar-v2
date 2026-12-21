import { useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { collectionLogsRepository } from '../repositories/collectionLogsRepository';
import { collectionLogsQueryKeys } from '../services/collectionLogsQueryKeys';

export function useCollectionLogDashboardQuery(
  tenantId: Ref<number | null | undefined>,
  enabled?: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(() => collectionLogsQueryKeys.dashboardSummary(Number(tenantId.value) || 0)),
    queryFn: () => collectionLogsRepository.dashboardSummary(Number(tenantId.value)),
    enabled: computed(() => Boolean(tenantId.value) && (enabled ? enabled.value : true)),
    staleTime: 30 * 1000,
  });
}
