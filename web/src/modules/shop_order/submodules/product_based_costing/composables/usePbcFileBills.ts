import { useQuery } from '@tanstack/vue-query';
import { computed, unref, type MaybeRef } from 'vue';
import { billsRepository } from 'src/modules/finance/submodules/bills_pays/repositories/billsRepository';
import { parseShopOrderBills } from 'src/modules/shop_order/composables/useShopOrderBills';
import { productBasedCostingQueryKeys } from '../shared/queryKeys/productBasedCostingQueryKeys';

export function usePbcFileBills(options: {
  tenantId: MaybeRef<number | null>;
  fileId: MaybeRef<number | null>;
  enabled?: MaybeRef<boolean>;
}) {
  const tenantId = computed(() => unref(options.tenantId));
  const fileId = computed(() => unref(options.fileId));
  const enabled = computed(
    () =>
      (unref(options.enabled) ?? true) &&
      tenantId.value != null &&
      fileId.value != null &&
      fileId.value > 0,
  );

  const listQuery = useQuery({
    queryKey: computed(() =>
      productBasedCostingQueryKeys.billsForFile(tenantId.value ?? 0, fileId.value ?? 0),
    ),
    queryFn: async () => {
      const raw = await billsRepository.listBillsForSource({
        tenantId: tenantId.value!,
        sourceType: 'product_based_costing_file',
        sourceId: String(fileId.value!),
      });
      return parseShopOrderBills(raw);
    },
    enabled,
    staleTime: 0,
    refetchOnMount: 'always',
  });

  const bills = computed(() => listQuery.data.value ?? []);

  return {
    bills,
    isLoading: computed(() => listQuery.isLoading.value),
    isError: computed(() => listQuery.isError.value),
    refetch: listQuery.refetch,
  };
}