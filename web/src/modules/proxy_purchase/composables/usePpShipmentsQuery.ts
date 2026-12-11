import { keepPreviousData, useInfiniteQuery, useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppShipmentRepository } from '../repositories/ppShipmentRepository';
import { ppShipmentQueryKeys } from '../shared/queryKeys/ppShipmentQueryKeys';
import type { PpShipment, PpShipmentCursor, PpShipmentStatusFilter } from '../types/ppShipment';

const SHIPMENTS_PAGE_SIZE = 25;

export function usePpShipmentsQuery() {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

  return useQuery({
    queryKey: computed(() => ppShipmentQueryKeys.list(tenantId.value)),
    queryFn: () => ppShipmentRepository.listShipments(tenantId.value!),
    enabled: computed(() => tenantId.value != null && tenantId.value > 0),
    staleTime: 0,
    gcTime: 10 * 60_000,
  });
}

export function usePpShipmentsInfiniteQuery(
  search: Ref<string>,
  status: Ref<PpShipmentStatusFilter>,
) {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

  const query = useInfiniteQuery({
    queryKey: computed(() =>
      ppShipmentQueryKeys.page(tenantId.value, search.value.trim(), status.value),
    ),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      if (tid == null) throw new Error('Tenant not ready.');
      const cursor = (pageParam as PpShipmentCursor | undefined) ?? null;
      return ppShipmentRepository.listShipmentsPage(tid, {
        search: search.value.trim() || null,
        status: status.value === 'all' ? null : status.value,
        limit: SHIPMENTS_PAGE_SIZE,
        cursor,
      });
    },
    getNextPageParam: (lastPage) =>
      lastPage.meta.has_more && lastPage.meta.next_cursor != null
        ? lastPage.meta.next_cursor
        : undefined,
    initialPageParam: null as PpShipmentCursor,
    placeholderData: keepPreviousData,
    refetchOnWindowFocus: false,
    enabled: computed(() => tenantId.value != null && tenantId.value > 0),
  });

  const items = computed<PpShipment[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<number>();
    const out: PpShipment[] = [];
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