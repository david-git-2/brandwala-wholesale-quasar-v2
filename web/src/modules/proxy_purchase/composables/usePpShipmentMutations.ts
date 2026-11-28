import { useMutation, useQueryClient } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import {
  ppShipmentRepository,
  type PpShipmentLineAllocation,
} from '../repositories/ppShipmentRepository';
import type { PpShipmentStatus } from '../types/ppShipment';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import { ppShipmentQueryKeys } from '../shared/queryKeys/ppShipmentQueryKeys';

export function usePpShipmentMutations() {
  const queryClient = useQueryClient();
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

  const invalidateList = () => {
    void queryClient.invalidateQueries({
      queryKey: ppShipmentQueryKeys.all,
    });
  };

  const invalidateOrderLines = () => {
    const tid = tenantId.value;
    void queryClient.invalidateQueries({
      predicate: (query) => {
        const key = query.queryKey;
        return (
          Array.isArray(key) &&
          typeof key[0] === 'string' &&
          key[0].startsWith('pp-purchase-') &&
          key[0].includes('order-lines') &&
          key[1] === tid
        );
      },
    });
  };

  const createShipment = useMutation({
    mutationFn: async (payload: { name: string; pp_cargo_group_id?: number | null }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppShipmentRepository.createShipment(tid, payload.name, payload.pp_cargo_group_id);
    },
    onSuccess: () => {
      showSuccessNotification('Shipment created.');
      invalidateList();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not create shipment.';
      showErrorNotification(message);
    },
  });

  const updateShipment = useMutation({
    mutationFn: async (payload: {
      shipmentId: number;
      name?: string;
      status?: PpShipmentStatus;
      pp_cargo_group_id?: number | null;
      clear_cargo_group?: boolean;
    }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppShipmentRepository.updateShipment(tid, payload.shipmentId, {
        name: payload.name,
        status: payload.status,
        pp_cargo_group_id: payload.pp_cargo_group_id,
        clear_cargo_group: payload.clear_cargo_group,
      });
    },
    onSuccess: () => {
      showSuccessNotification('Shipment updated.');
      invalidateList();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update shipment.';
      showErrorNotification(message);
    },
  });

  const setShipmentLineQty = useMutation({
    mutationFn: async (payload: { shipmentId: number; orderLineId: number; qty: number }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      await ppShipmentRepository.setShipmentLineQty(
        tid,
        payload.shipmentId,
        payload.orderLineId,
        payload.qty,
      );
    },
    onSuccess: () => {
      invalidateList();
      invalidateOrderLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update line qty.';
      showErrorNotification(message);
    },
  });

  const setShipmentLineReceive = useMutation({
    mutationFn: async (payload: {
      shipmentId: number;
      orderLineId: number;
      cargo_received_qty?: number | null;
      local_received_qty?: number | null;
      local_damaged_qty?: number | null;
    }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      await ppShipmentRepository.setShipmentLineReceive(tid, payload.shipmentId, payload.orderLineId, {
        cargo_received_qty: payload.cargo_received_qty,
        local_received_qty: payload.local_received_qty,
        local_damaged_qty: payload.local_damaged_qty,
      });
    },
    onSuccess: () => {
      invalidateList();
      invalidateOrderLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update receive qty.';
      showErrorNotification(message);
    },
  });

  const addLinesToShipment = useMutation({
    mutationFn: async (payload: { shipmentId: number; allocations: PpShipmentLineAllocation[] }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      await ppShipmentRepository.addShipmentLines(tid, payload.shipmentId, payload.allocations);
    },
    onSuccess: () => {
      showSuccessNotification('Lines added to shipment.');
      invalidateList();
      invalidateOrderLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not add lines to shipment.';
      showErrorNotification(message);
    },
  });

  return {
    createShipment,
    updateShipment,
    setShipmentLineQty,
    setShipmentLineReceive,
    addLinesToShipment,
  };
}