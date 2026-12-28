import { useMutation, useQueryClient, type InfiniteData } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { productBasedCostingQueryKeys } from '../shared/queryKeys/productBasedCostingQueryKeys';
import { productBasedCostingRepository } from '../repositories/productBasedCostingRepository';
import { resolveProductBasedCostingStorageTenantId } from '../utils/pbcStorageTenantId';
import {
  pbcFileBuyCurrencyCode,
  pbcFileSellCurrencyCode,
} from '../utils/pbcFileCurrencies';
import { parseSupabaseError, showSuccessNotification, showWarningDialog } from 'src/utils/appFeedback';
import { mapCatalogOrderToPbcCreate } from 'src/modules/shop_order/utils/mapCatalogOrderToPbcCreate';
import type { ShopOrder, ShopOrderItem } from 'src/modules/shop_order/types';
import type {
  ProductBasedCostingFileCreateInput,
  ProductBasedCostingFileListPage,
  ProductBasedCostingFileListRow,
  ProductBasedCostingFileUpdateInput,
} from '../types';

const showMutationWarning = (error: unknown, fallback: string) => {
  showWarningDialog(parseSupabaseError(error, fallback), 'Request failed');
};

export function useCreateProductBasedCostingFileMutation() {
  const queryClient = useQueryClient();
  const authStore = useAuthStore();

  return useMutation({
    mutationFn: (payload: ProductBasedCostingFileCreateInput) => {
      const storageTenantId = resolveProductBasedCostingStorageTenantId(
        authStore.selectedTenant,
        authStore.tenantId,
      );
      return productBasedCostingRepository.createProductBasedCostingFile({
        ...payload,
        tenant_id: storageTenantId ?? payload.tenant_id ?? null,
      });
    },
    onSuccess: (newFile) => {
      showSuccessNotification('Product based costing file created successfully.');
      queryClient.setQueryData(
        productBasedCostingQueryKeys.fileDetail(newFile.id),
        newFile,
      );
      void queryClient.invalidateQueries({ queryKey: productBasedCostingQueryKeys.all });
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to create costing file.');
    },
  });
}

export function useUpdateProductBasedCostingFileMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (payload: ProductBasedCostingFileUpdateInput) =>
      productBasedCostingRepository.updateProductBasedCostingFile(payload),
    onSuccess: (updatedFile) => {
      showSuccessNotification('Product based costing file updated successfully.');
      // 1. Update the detail query cache directly
      queryClient.setQueryData(
        productBasedCostingQueryKeys.fileDetail(updatedFile.id),
        updatedFile,
      );
      void queryClient.invalidateQueries({
        queryKey: productBasedCostingQueryKeys.fileDetailsPageRoot(updatedFile.id),
      });

      // 2. Update the item in any cached files list queries
      queryClient.setQueriesData<InfiniteData<ProductBasedCostingFileListPage>>(
        { queryKey: ['productBasedCosting', 'files', 'list'] },
        (oldData) => {
          if (!oldData?.pages?.length) return oldData;
          return {
            ...oldData,
            pages: oldData.pages.map((page) => ({
              ...page,
              data: page.data.map((item) =>
                item.id === updatedFile.id ? { ...item, ...updatedFile } : item,
              ),
            })),
          };
        },
      );
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to update costing file.');
    },
  });
}

export function useDeleteProductBasedCostingFileMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (id: number) => productBasedCostingRepository.deleteProductBasedCostingFile(id),
    onSuccess: (deletedFile, id) => {
      showSuccessNotification('Product based costing file deleted successfully.');
      queryClient.removeQueries({
        queryKey: productBasedCostingQueryKeys.fileDetail(id),
      });
      queryClient.setQueriesData<InfiniteData<ProductBasedCostingFileListPage>>(
        { queryKey: ['productBasedCosting', 'files', 'list'] },
        (oldData) => {
          if (!oldData?.pages?.length) return oldData;
          return {
            ...oldData,
            pages: oldData.pages.map((page) => ({
              ...page,
              data: page.data.filter((item) => item.id !== id),
            })),
          };
        },
      );
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to delete costing file.');
    },
  });
}

export function useCopyProductBasedCostingFileMutation() {
  const queryClient = useQueryClient();
  const authStore = useAuthStore();

  return useMutation({
    mutationFn: async (item: ProductBasedCostingFileListRow) => {
      const source = await productBasedCostingRepository.getProductBasedCostingFileById(item.id);

      const fileName = (source.name ?? '').trim();
      const nextName = fileName.length > 0 ? `${fileName} Copy` : `File #${source.id} Copy`;
      const storageTenantId = resolveProductBasedCostingStorageTenantId(
        authStore.selectedTenant,
        source.tenant_id ?? authStore.tenantId,
      );

      if (storageTenantId == null) {
        throw new Error('Tenant is required to copy a costing file.');
      }
      const fileCreateResult = await productBasedCostingRepository.createProductBasedCostingFile({
        tenant_id: storageTenantId,
        name: nextName,
        customer_group_id: source.customer_group_id ?? null,
        note: source.note ?? null,
        vendor_code: source.vendor_code ?? null,
        market_code: source.market_code ?? null,
        cargo_rate_kg_gbp: source.cargo_rate_kg_gbp ?? null,
        profit_rate: source.profit_rate ?? null,
        vat_rate: source.vat_rate ?? null,
        offer_pricing_mode: source.offer_pricing_mode ?? 'landed_cost_plus',
        conversion_rate: source.conversion_rate ?? null,
        status: 'pending',
        buy_currency_id: source.buy_currency_id,
        sell_currency_id: source.sell_currency_id,
        buy_currency_code: pbcFileBuyCurrencyCode(source),
        sell_currency_code: pbcFileSellCurrencyCode(source),
        vendor_shipping_charge: source.vendor_shipping_charge ?? 0,
        vendor_tax_charge: source.vendor_tax_charge ?? 0,
        vendor_other_charge: source.vendor_other_charge ?? 0,
        vendor_charges_distributed_total: source.vendor_charges_distributed_total ?? null,
        vendor_charges_distributed_qty: source.vendor_charges_distributed_qty ?? null,
        vendor_charges_distributed_at: source.vendor_charges_distributed_at ?? null,
      });

      if (!fileCreateResult?.id) {
        throw new Error('Failed to create copied costing file.');
      }

      const sourceItems = await productBasedCostingRepository.listProductBasedCostingItems(source.id);
      const copiedFileId = fileCreateResult.id;
      const sortedItems = [...sourceItems].sort((a, b) => (a.id ?? 0) - (b.id ?? 0));

      for (const sourceItem of sortedItems) {
        await productBasedCostingRepository.createProductBasedCostingItem({
          product_based_costing_file_id: copiedFileId,
          product_id: sourceItem.product_id ?? null,
          name: sourceItem.name ?? null,
          image_url: sourceItem.image_url ?? null,
          note: sourceItem.note ?? null,
          quantity: sourceItem.quantity ?? null,
          barcode: sourceItem.barcode ?? null,
          product_code: sourceItem.product_code ?? null,
          brand: sourceItem.brand ?? null,
          vendor_code: sourceItem.vendor_code ?? null,
          market_code: sourceItem.market_code ?? null,
          web_link: sourceItem.web_link ?? null,
          price_gbp: sourceItem.price_gbp ?? null,
          net_price_gbp: sourceItem.net_price_gbp ?? null,
          product_weight: sourceItem.product_weight ?? null,
          package_weight: sourceItem.package_weight ?? null,
          offer_price: sourceItem.offer_price ?? null,
          input_type: sourceItem.input_type ?? null,
          assigned_shipment_id: null,
        });
      }

      return { copiedFileId, nextName };
    },
    onSuccess: (data) => {
      showSuccessNotification(`Copied as #${data.copiedFileId} ${data.nextName}`);
      void queryClient.invalidateQueries({ queryKey: productBasedCostingQueryKeys.all });
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to copy costing file.');
    },
  });
}

export type CopyCatalogOrderToPbcInput = {
  order: ShopOrder;
  items: ShopOrderItem[];
};

export function useCopyCatalogOrderToPbcMutation() {
  const queryClient = useQueryClient();
  const authStore = useAuthStore();

  return useMutation({
    mutationFn: async ({ order, items }: CopyCatalogOrderToPbcInput) => {
      if (!items.length) {
        throw new Error('Add at least one line before copying to PBC.');
      }

      const storageTenantId = resolveProductBasedCostingStorageTenantId(
        authStore.selectedTenant,
        order.tenant_id ?? authStore.tenantId,
      );

      if (storageTenantId == null) {
        throw new Error('Tenant is required to copy to PBC.');
      }

      const { file, items: lineItems } = mapCatalogOrderToPbcCreate(order, items);

      const fileCreateResult = await productBasedCostingRepository.createProductBasedCostingFile({
        ...file,
        tenant_id: storageTenantId,
      });

      if (!fileCreateResult?.id) {
        throw new Error('Failed to create PBC file from catalog order.');
      }

      const copiedFileId = fileCreateResult.id;
      const nextName = file.name ?? `File #${copiedFileId}`;

      for (const line of lineItems) {
        await productBasedCostingRepository.createProductBasedCostingItem({
          ...line,
          product_based_costing_file_id: copiedFileId,
        });
      }

      return { copiedFileId, nextName };
    },
    onSuccess: (data) => {
      showSuccessNotification(`PBC file #${data.copiedFileId} created`);
      void queryClient.invalidateQueries({ queryKey: productBasedCostingQueryKeys.all });
    },
    onError: (error) => {
      showMutationWarning(error, 'Failed to copy catalog order to PBC.');
    },
  });
}
