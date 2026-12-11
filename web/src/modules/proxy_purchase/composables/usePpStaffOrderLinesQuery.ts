import { keepPreviousData, useInfiniteQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import type { PpAppOrderLineListFilters } from '../types/ppAppOrderLineFilters';
import { serializePpAppOrderLineListFilters } from '../types/ppAppOrderLineFilters';
import type { PpCreatedAtIdCursor, PpOrderLine } from '../types/ppPurchaseRequest';

const PAGE_SIZE = 25;

export function usePpStaffOrderLinesQuery(
  enabled: { value: boolean },
  filters: Ref<PpAppOrderLineListFilters>,
) {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.tenantId);
  const filtersKey = computed(() => serializePpAppOrderLineListFilters(filters.value));

  const query = useInfiniteQuery({
    queryKey: computed(() =>
      ppPurchaseQueryKeys.staffOrderLines(tenantId.value, filtersKey.value),
    ),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      if (tid == null) throw new Error('Tenant not ready.');
      const cursor = (pageParam as PpCreatedAtIdCursor | undefined) ?? null;
      return ppPurchaseRequestRepository.listLinesForStaffPage(tid, {
        filters: filters.value,
        limit: PAGE_SIZE,
        cursor,
      });
    },
    getNextPageParam: (lastPage) =>
      lastPage.meta.has_more && lastPage.meta.next_cursor != null
        ? lastPage.meta.next_cursor
        : undefined,
    initialPageParam: null as PpCreatedAtIdCursor,
    placeholderData: keepPreviousData,
    refetchOnWindowFocus: false,
    enabled: computed(() => enabled.value && tenantId.value != null),
  });

  const items = computed<PpOrderLine[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<number>();
    const out: PpOrderLine[] = [];
    for (const page of pages) {
      for (const row of page.data) {
        if (seen.has(row.id)) continue;
        seen.add(row.id);
        out.push(row);
      }
    }
    return out;
  });

  return {
    ...query,
    items,
  };
}
