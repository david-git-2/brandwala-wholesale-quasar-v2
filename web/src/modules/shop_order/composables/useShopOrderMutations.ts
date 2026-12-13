import { useMutation, useQueryClient } from '@tanstack/vue-query';
import { shopOrderRepository } from '../repositories/shopOrderRepository';
import { handleApiFailure, showSuccessNotification } from 'src/utils/appFeedback';
import { shopOrderQueryKeys } from '../shared/queryKeys/shopOrderQueryKeys';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { applyStaffOrderDetailToCache } from '../utils/staffOrderDetailCacheUtils';
import { invalidateDropshipOrderDetailV2 } from '../utils/dropshipOrderDetailV2CacheUtils';

export function useProcessDropshipOrderMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (orderId: number) => shopOrderRepository.processDropshipShopOrder(orderId),
    onSuccess: (res, orderId) => {
      if (res.success) {
        showSuccessNotification('Order opened for processing.');
        void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.orderDetailRoot() });
        const tenantId = useAuthStore().tenantId ?? 0;
        if (tenantId > 0) invalidateDropshipOrderDetailV2(tenantId, orderId);
      } else {
        handleApiFailure(res as any, res.error || 'Failed to process dropship order');
      }
    },
    onError: (err: any) => {
      handleApiFailure({ success: false }, err.message || 'Error processing dropship order');
    },
  });
}

export function useUpdateOrderStatusMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async ({ orderId, status }: { orderId: number; status: string }) => {
      const tenantId = useAuthStore().tenantId;
      if (!tenantId) throw new Error('Tenant context required.');
      return shopOrderRepository.updateOrderStatus(tenantId, orderId, status);
    },
    onSuccess: (data, variables) => {
      showSuccessNotification('Order status updated successfully.');
      const tenantId = useAuthStore().tenantId;
      if (tenantId && data) {
        applyStaffOrderDetailToCache(queryClient, tenantId, variables.orderId, data);
      }
      void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
    },
    onError: (err: any) => {
      handleApiFailure({ success: false }, err.message || 'Failed to update order status');
    },
  });
}

export function useSubmitStaffPricingMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async ({
      orderId,
      items,
      isInitialSubmission,
    }: {
      orderId: number;
      items: Array<{ id: number; staff_offer_amount: number; staff_offer_currency_id: number }>;
      isInitialSubmission: boolean;
    }) => {
      if (isInitialSubmission) {
        return shopOrderRepository.staffPriceShopOrder(orderId, items);
      }
      await shopOrderRepository.staffCounterOffer(orderId, items);
      return null;
    },
    onSuccess: (data, variables) => {
      showSuccessNotification('Pricing submitted successfully.');
      const tenantId = useAuthStore().tenantId;
      if (tenantId && data) {
        applyStaffOrderDetailToCache(queryClient, tenantId, variables.orderId, data);
      } else if (!data) {
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.orderDetailRoot() });
      }
      void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
    },
    onError: (err: any) => {
      handleApiFailure({ success: false }, err.message || 'Failed to submit pricing');
    },
  });
}

export function useConfirmShopOrderMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (orderId: number) => shopOrderRepository.confirmShopOrder(orderId),
    onSuccess: (_, orderId) => {
      showSuccessNotification('Order confirmed successfully.');
      void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.orderDetailRoot() });
      void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
    },
    onError: (err: any) => {
      handleApiFailure({ success: false }, err.message || 'Failed to confirm order');
    },
  });
}

export function usePlaceOrderForProcurementMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (orderId: number) => shopOrderRepository.placeShopOrderForProcurement(orderId),
    onSuccess: (_, orderId) => {
      showSuccessNotification('Order placed for procurement.');
      void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.orderDetailRoot() });
      void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
    },
    onError: (err: any) => {
      handleApiFailure({ success: false }, err.message || 'Failed to place order for procurement');
    },
  });
}

export function useFulfillOrderToInvoiceMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (orderId: number) => shopOrderRepository.fulfillShopOrderToInvoice(orderId),
    onSuccess: (_, orderId) => {
      showSuccessNotification('Order fulfilled to invoice successfully.');
      void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.orderDetailRoot() });
      void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
    },
    onError: (err: any) => {
      handleApiFailure({ success: false }, err.message || 'Failed to fulfill order to invoice');
    },
  });
}

export function useUpdateOrderChargesMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async ({
      orderId,
      payload,
    }: {
      orderId: number;
      payload: {
        delivery_charge_amount: number;
        deduct_delivery_from_margin: boolean;
        cod_charge_amount: number;
        deduct_cod_from_margin: boolean;
        print_charge_amount: number;
        deduct_print_from_margin: boolean;
        packing_charge_amount: number;
        deduct_packing_from_margin: boolean;
      };
    }) => {
      const tenantId = useAuthStore().tenantId;
      if (!tenantId) throw new Error('Tenant context required.');
      return shopOrderRepository.updateOrderCharges(tenantId, orderId, payload);
    },
    onSuccess: (data, variables) => {
      showSuccessNotification('Order charges updated successfully.');
      const tenantId = useAuthStore().tenantId;
      if (tenantId && data) {
        applyStaffOrderDetailToCache(queryClient, tenantId, variables.orderId, data);
      }
    },
    onError: (err: any) => {
      handleApiFailure({ success: false }, err.message || 'Failed to update order charges');
    },
  });
}

export function useDeleteShopOrderMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (orderId: number) => shopOrderRepository.deleteShopOrder(orderId),
    onSuccess: (_, orderId) => {
      showSuccessNotification('Order deleted successfully.');
      void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.orderDetailRoot() });
      void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
    },
    onError: (err: any) => {
      handleApiFailure({ success: false }, err.message || 'Failed to delete order');
    },
  });
}

export function useDeleteShopOrdersForStaffMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ tenantId, orderIds }: { tenantId: number; orderIds: number[] }) =>
      shopOrderRepository.deleteShopOrdersForStaff(tenantId, orderIds),
    onSuccess: (result) => {
      const n = result.deleted_count;
      showSuccessNotification(
        n === 1 ? 'Deleted 1 cancelled order.' : `Deleted ${n} cancelled orders.`,
      );
      void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.orderDetailRoot() });
      void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
      void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
    },
    onError: (err: any) => {
      handleApiFailure({ success: false }, err.message || 'Failed to delete orders');
    },
  });
}

export function useCancelShopOrderMutation() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({
      orderId,
      reason,
      keepDraftBills,
    }: {
      orderId: number;
      reason?: string | null;
      keepDraftBills?: boolean;
    }) => shopOrderRepository.cancelShopOrder(orderId, reason ?? null, keepDraftBills ?? false),
    onSuccess: () => {
      showSuccessNotification('Order cancelled.');
      void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.orderDetailRoot() });
      void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
      void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
    },
    onError: (err: unknown) => {
      handleApiFailure(
        { success: false },
        err instanceof Error ? err.message : 'Failed to cancel order',
      );
    },
  });
}

export function useCancelDropshipOrderMutation() {
  const queryClient = useQueryClient();
  const authStore = useAuthStore();

  return useMutation({
    mutationFn: ({ orderId, reason }: { orderId: number; reason?: string | null }) =>
      shopOrderRepository.cancelShopOrderDropship(orderId, reason ?? null),
    onSuccess: (_, variables) => {
      showSuccessNotification('Order cancelled.');
      void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.orderDetailRoot() });
      const tenantId = authStore.tenantId ?? 0;
      if (tenantId > 0) invalidateDropshipOrderDetailV2(tenantId, variables.orderId);
      void queryClient.invalidateQueries({ queryKey: ['shopOrder', 'staffOrders'] });
        void queryClient.invalidateQueries({ queryKey: shopOrderQueryKeys.staffOrdersPageRoot() });
    },
    onError: (err: unknown) => {
      handleApiFailure(
        { success: false },
        err instanceof Error ? err.message : 'Failed to cancel order',
      );
    },
  });
}

