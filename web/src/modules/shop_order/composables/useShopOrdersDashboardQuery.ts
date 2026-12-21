import { useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { shopOrderRepository } from '../repositories/shopOrderRepository';
import { shopOrderQueryKeys } from '../shared/queryKeys/shopOrderQueryKeys';

export function useShopOrdersDashboardQuery(
  tenantId: Ref<number | null | undefined>,
  enabled?: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(() => shopOrderQueryKeys.dashboard(Number(tenantId.value) || 0)),
    queryFn: () => shopOrderRepository.getShopOrdersDashboardSummary(Number(tenantId.value)),
    enabled: computed(() => Boolean(tenantId.value) && (enabled ? enabled.value : true)),
    staleTime: 30 * 1000,
  });
}
