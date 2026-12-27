import { keepPreviousData, useInfiniteQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import type { KernelBillBundleListItem } from 'src/modules/finance/submodules/bills_pays/repositories/billBundleRepository';
import {
  ppBillsRepository,
  type PpArStoreOrderGroupCursor,
  type PpArStoreOrderGroupRow,
} from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const AR_BUNDLES_PAGE_SIZE = 25;
const AR_STORE_ORDER_GROUPS_PAGE_SIZE = 25;

export function usePpCustomerBundlesInfiniteQuery(
  tenantId: Ref<number | null>,
  customerProfileId: Ref<number | null>,
) {
  const query = useInfiniteQuery({
    queryKey: computed(() =>
      ppPurchaseQueryKeys.arBundlesPage(tenantId.value, customerProfileId.value),
    ),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      const profId = customerProfileId.value;
      if (tid == null || profId == null) {
        return { data: [], meta: { has_more: false, next_cursor: null } };
      }
      const cursorId = (pageParam as number | null | undefined) ?? null;
      return ppBillsRepository.listArBundlesPage(tid, {
        bundleKind: 'proxy_purchase_ar',
        counterpartyProfileId: profId,
        limit: AR_BUNDLES_PAGE_SIZE,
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
    enabled: computed(() => tenantId.value != null && customerProfileId.value != null),
  });

  const items = computed<KernelBillBundleListItem[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<number>();
    const out: KernelBillBundleListItem[] = [];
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

export type PpArStoreOrderGroupFilter = 'store' | 'ready' | 'billed' | 'not_billed_not_ready';

export function usePpArStoreOrderGroupsInfiniteQuery(
  tenantId: Ref<number | null>,
  selectedCustomerId: Ref<number | null>,
  filter?: Ref<PpArStoreOrderGroupFilter>,
) {
  const query = useInfiniteQuery({
    queryKey: computed(() =>
      ppPurchaseQueryKeys.arStoreOrderGroupsPage(
        tenantId.value,
        selectedCustomerId.value,
        filter?.value,
      ),
    ),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      const cid = selectedCustomerId.value;
      if (tid == null || cid == null) {
        return { data: [], meta: { has_more: false, next_cursor: null } };
      }
      const cursor = (pageParam as PpArStoreOrderGroupCursor | undefined) ?? null;
      const activeFilter = filter?.value;
      return ppBillsRepository.listArStoreOrderGroupsPage(tid, {
        customerGroupId: cid,
        limit: AR_STORE_ORDER_GROUPS_PAGE_SIZE,
        cursor,
        ...(activeFilter && activeFilter !== 'store' ? { filter: activeFilter } : {}),
      });
    },
    getNextPageParam: (lastPage) =>
      lastPage.meta.has_more && lastPage.meta.next_cursor != null
        ? lastPage.meta.next_cursor
        : undefined,
    initialPageParam: null as PpArStoreOrderGroupCursor,
    placeholderData: keepPreviousData,
    refetchOnWindowFocus: false,
    enabled: computed(() => tenantId.value != null && selectedCustomerId.value != null),
  });

  const items = computed<PpArStoreOrderGroupRow[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<string>();
    const out: PpArStoreOrderGroupRow[] = [];
    for (const page of pages) {
      for (const row of page.data) {
        if (seen.has(row.key)) continue;
        seen.add(row.key);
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
