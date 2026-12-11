import { keepPreviousData, useInfiniteQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import {
  ppBillsRepository,
  type PpStoreApOrderGroupRow,
} from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const STORE_AP_ORDER_GROUPS_PAGE_SIZE = 25;

export function usePpStoreApOrderGroupsInfiniteQuery(
  tenantId: Ref<number | null>,
  selectedStore: Ref<string | null>,
) {
  const query = useInfiniteQuery({
    queryKey: computed(() =>
      ppPurchaseQueryKeys.storeApOrderGroupsPage(tenantId.value, selectedStore.value),
    ),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      const store = selectedStore.value;
      if (tid == null || !store) {
        return { data: [], meta: { has_more: false, next_cursor: null } };
      }
      const cursorSortKey = (pageParam as string | null | undefined) ?? null;
      return ppBillsRepository.listStoreApOrderGroupsPage(tid, {
        storeHost: store,
        limit: STORE_AP_ORDER_GROUPS_PAGE_SIZE,
        cursorSortKey,
      });
    },
    getNextPageParam: (lastPage) =>
      lastPage.meta.has_more && lastPage.meta.next_cursor != null
        ? lastPage.meta.next_cursor
        : undefined,
    initialPageParam: null as string | null,
    placeholderData: keepPreviousData,
    refetchOnWindowFocus: false,
    enabled: computed(() => tenantId.value != null && selectedStore.value != null),
  });

  const items = computed<PpStoreApOrderGroupRow[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<string>();
    const out: PpStoreApOrderGroupRow[] = [];
    for (const page of pages) {
      for (const row of page.data) {
        if (seen.has(row.order_key)) continue;
        seen.add(row.order_key);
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
