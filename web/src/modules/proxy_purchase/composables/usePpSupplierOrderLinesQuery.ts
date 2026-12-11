import { keepPreviousData, useInfiniteQuery } from '@tanstack/vue-query';
import { computed, type MaybeRefOrGetter, toValue } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import {
  ppPurchaseQueryKeys,
  ppSupplierListExcludePlacementsCacheKey,
} from '../shared/queryKeys/ppPurchaseQueryKeys';
import { PP_SUPPLIER_LIST_EXCLUDE_PLACEMENT_STATUSES } from '../utils/ppOrderLinePlacement';
import {
  serializePpSupplierOrderLineListFilters,
  type PpSupplierOrderLineListFilters,
} from '../types/ppSupplierOrderLineFilters';
import type { PpCreatedAtIdCursor, PpOrderLine } from '../types/ppPurchaseRequest';

const PAGE_SIZE = 25;

export function usePpSupplierOrderLinesQuery(
  enabled: MaybeRefOrGetter<boolean>,
  appliedFilters: MaybeRefOrGetter<PpSupplierOrderLineListFilters>,
) {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.tenantId);
  const peopleGroupMemberId = computed(() => authStore.customerGroupMemberId);
  const supplierGroupId = computed(() => authStore.customerGroupId);

  const query = useInfiniteQuery({
    queryKey: computed(() =>
      ppPurchaseQueryKeys.supplierOrderLines(
        tenantId.value,
        peopleGroupMemberId.value,
        ppSupplierListExcludePlacementsCacheKey(),
        serializePpSupplierOrderLineListFilters(toValue(appliedFilters)),
        true,
      ),
    ),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      const memberId = peopleGroupMemberId.value;
      if (tid == null || memberId == null) throw new Error('Proxy supplier session not ready.');
      const filters = toValue(appliedFilters);
      const cursor = (pageParam as PpCreatedAtIdCursor | undefined) ?? null;
      const page = await ppPurchaseRequestRepository.listLinesForSupplierPage(tid, memberId, {
        excludePlacementStatuses: PP_SUPPLIER_LIST_EXCLUDE_PLACEMENT_STATUSES,
        placementStatuses: filters.placement_statuses,
        onlyOrdered: true,
        limit: PAGE_SIZE,
        cursor,
      });
      const groupId = supplierGroupId.value;
      if (groupId == null) return page;
      return {
        ...page,
        data: page.data.filter((line) => line.pp_supplier_group_id === groupId),
      };
    },
    getNextPageParam: (lastPage) =>
      lastPage.meta.has_more && lastPage.meta.next_cursor != null
        ? lastPage.meta.next_cursor
        : undefined,
    initialPageParam: null as PpCreatedAtIdCursor,
    placeholderData: keepPreviousData,
    refetchOnWindowFocus: false,
    enabled: computed(
      () =>
        toValue(enabled)
        && tenantId.value != null
        && peopleGroupMemberId.value != null,
    ),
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
