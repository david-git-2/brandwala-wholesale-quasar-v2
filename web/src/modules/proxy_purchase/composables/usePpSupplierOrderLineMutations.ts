import { useMutation, useQueryClient } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import type { PpSupplierOrderLineUpdatePayload } from '../types/ppPurchaseRequest';

export function usePpSupplierOrderLineMutations() {
  const queryClient = useQueryClient();
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.tenantId);
  const peopleGroupMemberId = computed(() => authStore.customerGroupMemberId);

  const invalidateSupplierLines = () => {
    void queryClient.invalidateQueries({
      queryKey: ['pp-purchase-supplier-order-lines', tenantId.value],
    });
  };

  const updateLine = useMutation({
    mutationFn: async (payload: PpSupplierOrderLineUpdatePayload) => {
      const tid = tenantId.value;
      const memberId = peopleGroupMemberId.value;
      if (tid == null || memberId == null) throw new Error('Proxy supplier session not ready.');
      return ppPurchaseRequestRepository.updateLineForSupplier(tid, memberId, payload);
    },
    onSuccess: () => {
      showSuccessNotification('Line updated.');
      invalidateSupplierLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update line.';
      showErrorNotification(message);
    },
  });

  const bulkPlace = useMutation({
    mutationFn: async (input: {
      lineIds: number[];
      originOrderNumber: string;
      paymentRef: string;
      placedQty?: number | null;
    }) => {
      const tid = tenantId.value;
      const memberId = peopleGroupMemberId.value;
      if (tid == null || memberId == null) throw new Error('Proxy supplier session not ready.');
      return ppPurchaseRequestRepository.bulkPlaceLinesForSupplier(
        tid,
        memberId,
        input.lineIds,
        input.originOrderNumber,
        input.paymentRef,
        input.placedQty,
      );
    },
    onSuccess: (result) => {
      showSuccessNotification(`Placed ${result.updated_count} line(s).`);
      invalidateSupplierLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not place lines.';
      showErrorNotification(message);
    },
  });

  return { updateLine, bulkPlace };
}