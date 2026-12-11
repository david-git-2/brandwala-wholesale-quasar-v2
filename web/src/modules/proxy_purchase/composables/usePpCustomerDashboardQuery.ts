import { keepPreviousData, useInfiniteQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import type {
  PpCreatedAtIdCursor,
  PpCustomerRequestStatusFilter,
  PpPurchaseRequestListItem,
} from '../types/ppPurchaseRequest';

const PAGE_SIZE = 25;

export function usePpCustomerDashboardQuery(
  enabled: Ref<boolean>,
  search: Ref<string>,
  status: Ref<PpCustomerRequestStatusFilter>,
) {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.tenantId);

  const query = useInfiniteQuery({
    queryKey: computed(() =>
      ppPurchaseQueryKeys.customerRequestsPage(tenantId.value, search.value.trim(), status.value),
    ),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      if (tid == null) throw new Error('Tenant not ready.');
      const cursor = (pageParam as PpCreatedAtIdCursor | undefined) ?? null;
      return ppPurchaseRequestRepository.listForCustomerPage(tid, {
        search: search.value.trim() || null,
        status: status.value === 'all' ? null : status.value,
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

  const items = computed<PpPurchaseRequestListItem[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<number>();
    const out: PpPurchaseRequestListItem[] = [];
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
