import { useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

export function useProxyPurchaseDashboardQuery(
  tenantId: Ref<number | null | undefined>,
  enabled?: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(() => ppPurchaseQueryKeys.dashboardSummary(Number(tenantId.value) || 0)),
    queryFn: () =>
      ppPurchaseRequestRepository.getProxyPurchaseDashboardSummary(Number(tenantId.value)),
    enabled: computed(() => Boolean(tenantId.value) && (enabled ? enabled.value : true)),
    staleTime: 30 * 1000,
  });
}
