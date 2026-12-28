import { useMutation, useQueryClient, type QueryClient } from '@tanstack/vue-query';
import { productBasedCostingQueryKeys } from '../shared/queryKeys/productBasedCostingQueryKeys';
import { productBasedCostingRepository } from '../repositories/productBasedCostingRepository';
import {
  addPbcItemToDetailsBundleCache,
  removePbcItemFromDetailsBundleCache,
  updatePbcItemInDetailsBundleCache,
} from '../utils/pbcDetailsBundleCache';
import { parseSupabaseError, showSuccessNotification, showWarningDialog } from 'src/utils/appFeedback';
import type {
  ProductBasedCostingItem,
  ProductBasedCostingItemCreateInput,
  ProductBasedCostingItemListPage,
  ProductBasedCostingItemUpdateInput,
} from '../types';

type DeletePbcItemInput = number | { id: number; fileId?: number };

type InfiniteItemsData = {
  pages: ProductBasedCostingItemListPage[];
  pageParams: unknown[];
};

function resolvePbcFileIdFromItemsCache(
  queryClient: QueryClient,
  itemId: number,
): number | undefined {
  const queries = queryClient.getQueriesData<ProductBasedCostingItem[]>({
    queryKey: ['productBasedCosting', 'items'],
  });

  for (const [, items] of queries) {
    const found = items?.find((item) => item.id === itemId);
    if (found?.product_based_costing_file_id) {
      return found.product_based_costing_file_id;
    }
  }

  return undefined;
}

function isInfiniteItemsData(value: unknown): value is InfiniteItemsData {
  return (
    !!value &&
    typeof value === 'object' &&
    'pages' in value &&
    Array.isArray((value as InfiniteItemsData).pages)
  );
}

function invalidatePbcFileSummary(queryClient: QueryClient, fileId: number) {
  void queryClient.invalidateQueries({
    queryKey: productBasedCostingQueryKeys.fileSummaryRoot(fileId),
  });
  void queryClient.invalidateQueries({
    queryKey: productBasedCostingQueryKeys.fileDetailsPageRoot(fileId),
  });
}

function syncPbcItemCaches(
  queryClient: QueryClient,
  fileId: number,
  action: 'add' | 'remove' | 'update',
  item: ProductBasedCostingItem,
) {
  if (action === 'add') {
    addPbcItemToCache(queryClient, fileId, item);
    addPbcItemToDetailsBundleCache(queryClient, fileId, item);
    return;
  }
  if (action === 'remove') {
    removePbcItemFromCache(queryClient, fileId, item.id);
    removePbcItemFromDetailsBundleCache(queryClient, fileId, item.id);
    return;
  }
  updatePbcItemInCache(queryClient, fileId, item);
  updatePbcItemInDetailsBundleCache(queryClient, fileId, item);
}

function removePbcItemFromCache(queryClient: QueryClient, fileId: number, itemId: number) {
  queryClient.setQueryData<ProductBasedCostingItem[]>(
    productBasedCostingQueryKeys.itemsList(fileId),
    (oldItems) => (oldItems ?? []).filter((item) => item.id !== itemId),
  );

  queryClient.setQueriesData<InfiniteItemsData | ProductBasedCostingItem[]>(
    { queryKey: productBasedCostingQueryKeys.itemsRoot(fileId) },
    (oldData) => {
      if (Array.isArray(oldData)) {
        return oldData.filter((item) => item.id !== itemId);
      }

      if (!isInfiniteItemsData(oldData)) {
        return oldData;
      }

      let removed = false;
      const pages = oldData.pages.map((page) => {
        const hadItem = page.data.some((item) => item.id === itemId);
        if (hadItem) removed = true;
        return {
          ...page,
          data: page.data.filter((item) => item.id !== itemId),
        };
      });

      if (!removed) {
        return oldData;
      }

      return {
        ...oldData,
        pages,
      };
    },
  );
}

export function reorderPbcItemsInCache(
  queryClient: QueryClient,
  fileId: number,
  orderedIds: number[],
) {
  const sortByOrder = (items: ProductBasedCostingItem[]): ProductBasedCostingItem[] => {
    const used = new Set<number>();
    const reordered: ProductBasedCostingItem[] = [];

    for (const id of orderedIds) {
      const item = items.find((row) => row.id === id);
      if (item) {
        reordered.push(item);
        used.add(id);
      }
    }

    for (const item of items) {
      if (!used.has(item.id)) {
        reordered.push(item);
      }
    }

    return reordered;
  };

  queryClient.setQueryData<ProductBasedCostingItem[]>(
    productBasedCostingQueryKeys.itemsList(fileId),
    (oldItems) => (oldItems ? sortByOrder(oldItems) : oldItems),
  );

  queryClient.setQueriesData<InfiniteItemsData | ProductBasedCostingItem[]>(
    { queryKey: productBasedCostingQueryKeys.itemsRoot(fileId) },
    (oldData) => {
      if (Array.isArray(oldData)) {
        return sortByOrder(oldData);
      }

      if (!isInfiniteItemsData(oldData) || oldData.pages.length === 0) {
        return oldData;
      }

      const seen = new Set<number>();
      const allItems: ProductBasedCostingItem[] = [];
      for (const page of oldData.pages) {
        for (const item of page.data) {
          if (!seen.has(item.id)) {
            seen.add(item.id);
            allItems.push(item);
          }
        }
      }

      const reordered = sortByOrder(allItems);
      let offset = 0;
      const pages = oldData.pages.map((page) => {
        const pageSize = page.data.length;
        const data = reordered.slice(offset, offset + pageSize);
        offset += pageSize;
        return { ...page, data };
      });

      return { ...oldData, pages };
    },
  );
}

export function updatePbcItemInCache(
  queryClient: QueryClient,
  fileId: number,
  updated: ProductBasedCostingItem,
) {
  const mergeList = (items: ProductBasedCostingItem[]) =>
    items.map((item) => (item.id === updated.id ? { ...item, ...updated } : item));

  queryClient.setQueryData<ProductBasedCostingItem[]>(
    productBasedCostingQueryKeys.itemsList(fileId),
    (oldItems) => (oldItems ? mergeList(oldItems) : oldItems),
  );

  queryClient.setQueriesData<InfiniteItemsData | ProductBasedCostingItem[]>(
    { queryKey: productBasedCostingQueryKeys.itemsRoot(fileId) },
    (oldData) => {
      if (Array.isArray(oldData)) {
        return mergeList(oldData);
      }

      if (!isInfiniteItemsData(oldData)) {
        return oldData;
      }

      return {
        ...oldData,
        pages: oldData.pages.map((page) => ({
          ...page,
          data: page.data.map((item) =>
            item.id === updated.id ? { ...item, ...updated } : item,
          ),
        })),
      };
    },
  );
}

function addPbcItemToCache(queryClient: QueryClient, fileId: number, item: ProductBasedCostingItem) {
  queryClient.setQueryData<ProductBasedCostingItem[]>(
    productBasedCostingQueryKeys.itemsList(fileId),
    (oldItems) => {
      if (!oldItems) return [item];
      if (oldItems.some((existing) => existing.id === item.id)) return oldItems;
      return [...oldItems, item];
    },
  );

  queryClient.setQueriesData<InfiniteItemsData | ProductBasedCostingItem[]>(
    { queryKey: productBasedCostingQueryKeys.itemsRoot(fileId) },
    (oldData) => {
      if (Array.isArray(oldData)) {
        if (oldData.some((existing) => existing.id === item.id)) return oldData;
        return [...oldData, item];
      }

      if (!isInfiniteItemsData(oldData) || oldData.pages.length === 0) {
        return oldData;
      }

      if (oldData.pages.some((page) => page.data.some((existing) => existing.id === item.id))) {
        return oldData;
      }

      const [firstPage, ...restPages] = oldData.pages;
      if (!firstPage) return oldData;

      return {
        ...oldData,
        pages: [
          {
            ...firstPage,
            data: [...firstPage.data, item],
          },
          ...restPages,
        ],
      };
    },
  );
}

function errorText(error: unknown): string {
  if (typeof error === 'string') return error;
  if (error && typeof error === 'object' && 'message' in error) {
    return String((error as { message?: unknown }).message ?? '');
  }
  return '';
}

export function describePbcItemMutationError(
  error: unknown,
  fallback: string,
  kind: 'add' | 'remove' | 'update',
): { message: string; title: string } {
  const raw = errorText(error);
  const lower = raw.toLowerCase();
  if (kind === 'add' && (lower.includes('v_item') || lower.includes('has no field "status"'))) {
    return { message: "Couldn't add this product.", title: "Couldn't add this product" };
  }
  if (
    kind === 'remove' &&
    (lower.includes('v_item') ||
      lower.includes('has no field "status"') ||
      /costing item \d+ not found/i.test(raw))
  ) {
    return { message: "Couldn't remove this product.", title: "Couldn't remove this product" };
  }
  return { message: parseSupabaseError(error, fallback), title: 'Request failed' };
}

const showMutationWarning = (
  error: unknown,
  fallback: string,
  kind: 'add' | 'remove' | 'update' = 'update',
) => {
  const described = describePbcItemMutationError(error, fallback, kind);
  showWarningDialog(described.message, described.title);
};

type CreatePbcItemVariables = ProductBasedCostingItemCreateInput & {
  silentSuccessNotification?: boolean;
};

type DeletePbcItemVariables = DeletePbcItemInput & {
  silentSuccessNotification?: boolean;
};

export function useCreateProductBasedCostingItemMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (variables: CreatePbcItemVariables) => {
      const { silentSuccessNotification: _silent, ...payload } = variables;
      return productBasedCostingRepository.createProductBasedCostingItem(payload);
    },
    onSuccess: (data, variables) => {
      if (!variables.silentSuccessNotification) {
        showSuccessNotification('Product based costing item created successfully.');
      }
      if (data?.product_based_costing_file_id) {
        syncPbcItemCaches(queryClient, data.product_based_costing_file_id, 'add', data);
      }
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to create costing item.', 'add');
    },
  });
}

export function useUpdateProductBasedCostingItemMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (payload: ProductBasedCostingItemUpdateInput) =>
      productBasedCostingRepository.updateProductBasedCostingItem(payload),
    onSuccess: (data) => {
      if (data?.product_based_costing_file_id) {
        syncPbcItemCaches(queryClient, data.product_based_costing_file_id, 'update', data);
      }
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to update costing item.');
    },
  });
}

export function useDeleteProductBasedCostingItemMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (input: DeletePbcItemVariables) => {
      const id = typeof input === 'number' ? input : input.id;
      return productBasedCostingRepository.deleteProductBasedCostingItem(id);
    },
    onSuccess: (data, input) => {
      const silent =
        typeof input === 'object' && input !== null && input.silentSuccessNotification === true;
      if (!silent) {
        showSuccessNotification('Product based costing item deleted successfully.');
      }
      const fileId =
        data.product_based_costing_file_id ??
        (typeof input === 'object' ? input.fileId : undefined) ??
        resolvePbcFileIdFromItemsCache(queryClient, data.id);

      if (!fileId) {
        void queryClient.invalidateQueries({ queryKey: ['productBasedCosting', 'items'] });
        return;
      }

      syncPbcItemCaches(queryClient, fileId, 'remove', data);
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to delete costing item.', 'remove');
    },
  });
}

export function useDeleteProductBasedCostingItemsBulkMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ ids }: { fileId: number; ids: number[] }) =>
      productBasedCostingRepository.deleteProductBasedCostingItemsBulk(ids),
    onSuccess: (deletedItems, variables) => {
      showSuccessNotification(
        `${variables.ids.length} costing item${variables.ids.length === 1 ? '' : 's'} deleted successfully.`,
      );
      for (const item of deletedItems) {
        syncPbcItemCaches(queryClient, variables.fileId, 'remove', item);
      }
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to delete costing items.', 'remove');
    },
  });
}

export function useUpdateProductBasedCostingItemsByFileIdMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ fileId, payload }: { fileId: number; payload: Partial<ProductBasedCostingItem> }) =>
      productBasedCostingRepository.updateProductBasedCostingItemsByFileId(fileId, payload),
    onSuccess: (updatedItems, variables) => {
      if (updatedItems && updatedItems.length > 0) {
        for (const item of updatedItems) {
          syncPbcItemCaches(queryClient, variables.fileId, 'update', item);
        }
      } else {
        void queryClient.invalidateQueries({
          queryKey: productBasedCostingQueryKeys.itemsList(variables.fileId),
        });
        invalidatePbcFileSummary(queryClient, variables.fileId);
      }
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to update costing items.');
    },
  });
}

export function useRecalculateOfferPricesMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (fileId: number) =>
      productBasedCostingRepository.recalculateProductBasedCostingFileOfferPrices(fileId),
    onSuccess: (_, fileId) => {
      void queryClient.invalidateQueries({
        queryKey: productBasedCostingQueryKeys.itemsRoot(fileId),
      });
      invalidatePbcFileSummary(queryClient, fileId);
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to recalculate offer prices.');
    },
  });
}

export function useDistributePbcVendorChargesMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (fileId: number) =>
      productBasedCostingRepository.distributePbcVendorCharges(fileId),
    onSuccess: (_, fileId) => {
      void queryClient.invalidateQueries({
        queryKey: productBasedCostingQueryKeys.fileDetailsPageRoot(fileId),
      });
      void queryClient.invalidateQueries({
        queryKey: productBasedCostingQueryKeys.itemsRoot(fileId),
      });
      invalidatePbcFileSummary(queryClient, fileId);
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to distribute vendor charges.');
    },
  });
}

export function useReorderProductBasedCostingItemsMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({
      itemsOrder,
    }: {
      fileId: number;
      itemsOrder: { id: number; sort_order: number }[];
    }) => productBasedCostingRepository.updateProductBasedCostingItemsOrder(itemsOrder),
    onSuccess: (_, variables) => {
      showSuccessNotification('Items reordered successfully.');
      void queryClient.invalidateQueries({
        queryKey: productBasedCostingQueryKeys.itemsRoot(variables.fileId),
      });
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to reorder items.');
    },
  });
}

