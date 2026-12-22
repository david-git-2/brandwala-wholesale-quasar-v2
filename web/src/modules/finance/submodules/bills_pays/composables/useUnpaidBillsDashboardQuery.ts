import { useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { billsRepository } from '../repositories/billsRepository';
import { billsQueryKeys } from '../services/billsQueryKeys';

export function useUnpaidBillsDashboardQuery(
  tenantId: Ref<number | null | undefined>,
  enabled?: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(() => billsQueryKeys.unpaidDashboard(Number(tenantId.value) || 0)),
    queryFn: () => billsRepository.getUnpaidBillsDashboardSummary(Number(tenantId.value)),
    enabled: computed(() => Boolean(tenantId.value) && (enabled ? enabled.value : true)),
    staleTime: 30 * 1000,
  });
}
