import { useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { tasksRepository } from '../repositories/tasksRepository';
import { tasksQueryKeys } from '../shared/queryKeys/tasksQueryKeys';

export function useTasksDashboardQuery(
  tenantId: Ref<number | null | undefined>,
  enabled?: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(() => tasksQueryKeys.dashboardSummary(Number(tenantId.value) || 0)),
    queryFn: () => tasksRepository.getTasksDashboardSummary(Number(tenantId.value)),
    enabled: computed(() => Boolean(tenantId.value) && (enabled ? enabled.value : true)),
    staleTime: 30 * 1000,
  });
}
