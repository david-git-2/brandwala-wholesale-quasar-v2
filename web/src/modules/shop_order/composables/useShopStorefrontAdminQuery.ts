import { useInfiniteQuery, keepPreviousData, useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { shopStorefrontAdminRepository } from '../repositories/shopStorefrontAdminRepository';
import { shopOrderQueryKeys } from '../shared/queryKeys/shopOrderQueryKeys';
import type {
  ShopStorefrontAdminListing,
  ShopStorefrontAdminListingsCursor,
  ShopStorefrontAdminListingsResult,
} from '../types';

export const STOREFRONT_ADMIN_LISTINGS_PAGE_SIZE = 20;

export type ShopStorefrontAdminListingsPage = {
  listings: ShopStorefrontAdminListing[];
  meta: ShopStorefrontAdminListingsResult['meta'];
  nextCursor: ShopStorefrontAdminListingsCursor | null;
  hasMore: boolean;
};

export function useShopStorefrontAdminListingsInfiniteQuery(
  shopId: Ref<number | null | undefined>,
  search: Ref<string>,
  enabled?: Ref<boolean>,
) {
  const enabledRef = enabled ?? computed(() => true);
  const searchParam = computed(() => search.value.trim() || null);

  return useInfiniteQuery({
    queryKey: computed(() =>
      shopOrderQueryKeys.storefrontAdminListings(shopId.value ?? 0, searchParam.value),
    ),
    queryFn: async ({ pageParam }) => {
      const cursor = (pageParam ?? null) as ShopStorefrontAdminListingsCursor | null;
      const result = await shopStorefrontAdminRepository.listStorefrontAdminListings(
        shopId.value!,
        {
          search: searchParam.value,
          limit: STOREFRONT_ADMIN_LISTINGS_PAGE_SIZE,
          cursor,
        },
      );

      const listings = result.data;
      const hasMore = Boolean(result.meta.has_more);

      return {
        listings,
        meta: result.meta,
        nextCursor: result.meta.next_cursor,
        hasMore,
      } satisfies ShopStorefrontAdminListingsPage;
    },
    getNextPageParam: (lastPage) => {
      if (lastPage.hasMore && lastPage.nextCursor) {
        return lastPage.nextCursor;
      }
      return undefined;
    },
    initialPageParam: null as ShopStorefrontAdminListingsCursor | null,
    staleTime: 60 * 1000,
    placeholderData: keepPreviousData,
    enabled: computed(
      () => enabledRef.value && !!shopId.value && shopId.value > 0,
    ),
  });
}

/** @deprecated Use useShopStorefrontAdminListingsInfiniteQuery */
export function useShopStorefrontAdminListingsQuery(
  shopId: Ref<number | null | undefined>,
  search: Ref<string>,
  enabled?: Ref<boolean>,
) {
  const enabledRef = enabled ?? computed(() => true);
  const searchParam = computed(() => search.value.trim() || null);

  return useQuery({
    queryKey: computed(() =>
      shopOrderQueryKeys.storefrontAdminListings(shopId.value ?? 0, searchParam.value),
    ),
    queryFn: () =>
      shopStorefrontAdminRepository.listStorefrontAdminListings(shopId.value!, {
        search: searchParam.value,
        limit: STOREFRONT_ADMIN_LISTINGS_PAGE_SIZE,
        cursor: null,
      }),
    enabled: computed(
      () => enabledRef.value && !!shopId.value && shopId.value > 0,
    ),
    staleTime: 60 * 1000,
  });
}