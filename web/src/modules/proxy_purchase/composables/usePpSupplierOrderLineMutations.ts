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

  const upsertBatch = useMutation({
    mutationFn: async (input: {
      orderLineId: number;
      originOrderNumber: string;
      placedQty: number;
      batchId?: number | null;
      paymentRef?: string | null;
      orderUrl?: string | null;
    }) => {
      const tid = tenantId.value;
      const memberId = peopleGroupMemberId.value;
      if (tid == null || memberId == null) throw new Error('Proxy supplier session not ready.');
      return ppPurchaseRequestRepository.upsertOrderLinePurchaseBatch(tid, {
        ...input,
        peopleGroupMemberId: memberId,
      });
    },
    onSuccess: () => {
      showSuccessNotification('Order batch saved.');
      invalidateSupplierLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not save order batch.';
      showErrorNotification(message);
    },
  });

  const deleteBatch = useMutation({
    mutationFn: async (batchId: number) => {
      const tid = tenantId.value;
      const memberId = peopleGroupMemberId.value;
      if (tid == null || memberId == null) throw new Error('Proxy supplier session not ready.');
      return ppPurchaseRequestRepository.deleteOrderLinePurchaseBatch(tid, batchId, memberId);
    },
    onSuccess: () => {
      showSuccessNotification('Order batch removed.');
      invalidateSupplierLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not remove order batch.';
      showErrorNotification(message);
    },
  });

  const updateBatchTrackers = useMutation({
    mutationFn: async (input: {
      batchId: number;
      trackingUrls: string[];
      trackingIds: string[];
    }) => {
      const tid = tenantId.value;
      const memberId = peopleGroupMemberId.value;
      if (tid == null || memberId == null) throw new Error('Proxy supplier session not ready.');
      return ppPurchaseRequestRepository.updatePurchaseBatchTrackers(tid, {
        ...input,
        peopleGroupMemberId: memberId,
      });
    },
    onSuccess: () => {
      showSuccessNotification('Trackers updated.');
      invalidateSupplierLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update trackers.';
      showErrorNotification(message);
    },
  });

  const upsertParcel = useMutation({
    mutationFn: async (input: {
      batchId: number;
      trackingNumber: string;
      trackingUrl?: string | null;
      dispatchedAt?: string | null;
      estimatedArrivalAt?: string | null;
      parcelId?: number | null;
    }) => {
      const tid = tenantId.value;
      const memberId = peopleGroupMemberId.value;
      if (tid == null || memberId == null) throw new Error('Proxy supplier session not ready.');
      return ppPurchaseRequestRepository.upsertBatchParcel(tid, {
        ...input,
        peopleGroupMemberId: memberId,
      });
    },
    onSuccess: () => {
      showSuccessNotification('Parcel saved.');
      invalidateSupplierLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not save parcel.';
      showErrorNotification(message);
    },
  });

  const deleteParcel = useMutation({
    mutationFn: async (parcelId: number) => {
      const tid = tenantId.value;
      const memberId = peopleGroupMemberId.value;
      if (tid == null || memberId == null) throw new Error('Proxy supplier session not ready.');
      return ppPurchaseRequestRepository.deleteBatchParcel(tid, parcelId, memberId);
    },
    onSuccess: () => {
      showSuccessNotification('Parcel removed.');
      invalidateSupplierLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not remove parcel.';
      showErrorNotification(message);
    },
  });

  return { updateLine, bulkPlace, upsertBatch, deleteBatch, updateBatchTrackers, upsertParcel, deleteParcel };
}