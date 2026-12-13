import { useInfiniteQuery, keepPreviousData } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { useRoute } from 'vue-router';
import { shopOrderQueryKeys } from '../shared/queryKeys/shopOrderQueryKeys';
import { shopOrderRepository } from '../repositories/shopOrderRepository';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import type { OrderGlanceBucket } from 'src/modules/workspace/submodules/dashboard/utils/customerDashboardStatus';
import { resolveCustomerShopTypePath, shopTypeEnumFromCustomerRoute } from '../utils/catalogShop';
import {
  CUSTOMER_ORDERS_PAGE_SIZE,
  getNextCustomerOrdersOffset,
} from '../utils/customerOrdersPagination';
import type { CustomerOrderListItem } from '../types';

export function useCustomerOrdersQuery(
  statusBucket?: Ref<OrderGlanceBucket | null | undefined>,
) {
  const authStore = useAuthStore();
  const route = useRoute();
  const tenantId = computed(() => authStore.tenantId ?? 0);
  const bucket = computed(() => statusBucket?.value ?? null);
  const shopTypePath = computed(() => resolveCustomerShopTypePath(route, authStore.tenantId));
  const shopType = computed(() => shopTypeEnumFromCustomerRoute(route, authStore.tenantId));

  const query = useInfiniteQuery({
    queryKey: computed(() =>
      shopOrderQueryKeys.customerOrders(tenantId.value, bucket.value, shopTypePath.value),
    ),
    queryFn: async ({ pageParam }) => {
      const type = shopType.value;
      if (!type) {
        return [] as CustomerOrderListItem[];
      }
      const offset = typeof pageParam === 'number' ? pageParam : 0;
      return shopOrderRepository.listCustomerShopOrders(tenantId.value, {
        limit: CUSTOMER_ORDERS_PAGE_SIZE,
        offset,
        statusBucket: bucket.value,
        shopType: type,
      });
    },
    getNextPageParam: (lastPage, allPages) =>
      getNextCustomerOrdersOffset(lastPage, allPages),
    initialPageParam: 0,
    enabled: computed(() => tenantId.value > 0 && shopType.value != null),
    staleTime: 60 * 1000,
    placeholderData: keepPreviousData,
    refetchOnWindowFocus: false,
  });

  const orders = computed(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<number>();
    const items: CustomerOrderListItem[] = [];
    for (const page of pages) {
      for (const order of page) {
        if (seen.has(order.id)) continue;
        seen.add(order.id);
        items.push(order);
      }
    }
    return items;
  });

  const isLoading = computed(
    () => query.isLoading.value || (query.isFetching.value && !query.data.value?.pages.length),
  );

  return {
    ...query,
    data: orders,
    orders,
    isLoading,
  };
}

export function useCustomerDashboardOrdersQuery() {
  return useCustomerOrdersQuery();
}