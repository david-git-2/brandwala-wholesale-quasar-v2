import { useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { cashbookRepository } from '../repositories/cashbookRepository';
import { cashbookQueryKeys } from '../services/cashbookQueryKeys';

export function useCashbookPointPotsQuery(
  tenantId: Ref<number>,
  pointId: Ref<number | null>,
  enabled: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(() => [...cashbookQueryKeys.pointPots(pointId.value), tenantId.value] as const),
    queryFn: () => cashbookRepository.listCashbookPointPots(tenantId.value, pointId.value!),
    enabled: computed(
      () => enabled.value && tenantId.value > 0 && pointId.value != null && pointId.value > 0,
    ),
    staleTime: 30_000,
  });
}

export function useCashbookPointPotsBatchQuery(
  tenantId: Ref<number>,
  pointIds: Ref<number[]>,
  enabled: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(
      () => [...cashbookQueryKeys.root, 'point_pots_batch', tenantId.value, pointIds.value] as const,
    ),
    queryFn: () => cashbookRepository.listCashbookPointPotsForPoints(tenantId.value, pointIds.value),
    enabled: computed(() => enabled.value && tenantId.value > 0 && pointIds.value.length > 0),
    staleTime: 30_000,
  });
}
