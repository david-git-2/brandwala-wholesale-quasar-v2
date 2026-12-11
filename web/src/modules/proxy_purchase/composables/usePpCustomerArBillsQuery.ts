import { keepPreviousData, useInfiniteQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  ppBillsRepository,
  type PpApBillStatusFilter,
  type PpArBillListRow,
} from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const PAGE_SIZE = 25;

export function usePpCustomerArBillsQuery(
  enabled: Ref<boolean>,
  search: Ref<string>,
  statusBucket: Ref<PpApBillStatusFilter>,
) {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.tenantId);

  const query = useInfiniteQuery({
    queryKey: computed(() =>
      ppPurchaseQueryKeys.customerArBillsPage(
        tenantId.value,
        search.value.trim(),
        statusBucket.value,
      ),
    ),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      if (tid == null) throw new Error('Tenant not ready.');
      const cursorId = (pageParam as number | null | undefined) ?? null;
      return ppBillsRepository.listArBillsForCustomerPage(tid, {
        search: search.value.trim() || null,
        statusBucket: statusBucket.value === 'all' ? null : statusBucket.value,
        kind: 'all',
        limit: PAGE_SIZE,
        cursorId,
      });
    },
    getNextPageParam: (lastPage) =>
      lastPage.meta.has_more && lastPage.meta.next_cursor != null
        ? lastPage.meta.next_cursor
        : undefined,
    initialPageParam: null as number | null,
    placeholderData: keepPreviousData,
    refetchOnWindowFocus: false,
    enabled: computed(() => enabled.value && tenantId.value != null),
  });

  const items = computed<PpArBillListRow[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<number>();
    const out: PpArBillListRow[] = [];
    for (const page of pages) {
      for (const row of page.data) {
        if (seen.has(row.bill_id)) continue;
        seen.add(row.bill_id);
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
