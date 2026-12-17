import { keepPreviousData, useInfiniteQuery } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import type {
  PpCreatedAtIdCursor,
  PpPurchaseRequestStaffListItem,
} from '../types/ppPurchaseRequest';

const PAGE_SIZE = 25;

export function usePpStaffRequestsQuery(enabled: { value: boolean }) {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.tenantId);

  const query = useInfiniteQuery({
    queryKey: computed(() => ppPurchaseQueryKeys.staffRequests(tenantId.value)),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      if (tid == null) throw new Error('Tenant not ready.');
      const cursor = (pageParam as PpCreatedAtIdCursor | undefined) ?? null;
      return ppPurchaseRequestRepository.listForStaffPage(tid, {
        limit: PAGE_SIZE,
        cursor: cursor ?? undefined,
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

  const items = computed<PpPurchaseRequestStaffListItem[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<number>();
    const out: PpPurchaseRequestStaffListItem[] = [];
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
