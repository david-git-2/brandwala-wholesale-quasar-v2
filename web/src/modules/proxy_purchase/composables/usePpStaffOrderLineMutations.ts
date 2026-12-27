import { useMutation, useQueryClient, type InfiniteData } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import type { PpOrderLineExcelImportItem } from '../utils/ppOrderLineExcel';
import type {
  PpOrderLine,
  PpStaffOrderLineBulkPatch,
  PpStaffOrderLineUpdatePayload,
  PpStaffOrderLineWritePayload,
} from '../types/ppPurchaseRequest';

export function usePpStaffOrderLineMutations() {
  const queryClient = useQueryClient();
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.tenantId);

  const patchOrderLinesCache = (updatedLines: PpOrderLine[]) => {
    if (updatedLines.length === 0) return;
    const byId = new Map(updatedLines.map((line) => [line.id, line]));
    const updater = (
      prev: InfiniteData<{ data: PpOrderLine[]; meta: Record<string, unknown> }> | undefined,
    ) => {
      if (!prev) return prev;
      let changed = false;
      const pages = prev.pages.map((page) => {
        let pageChanged = false;
        const data = page.data.map((row) => {
          const next = byId.get(row.id);
          if (!next) return row;
          pageChanged = true;
          return next;
        });
        if (!pageChanged) return page;
        changed = true;
        return { ...page, data };
      });
      return changed ? { ...prev, pages } : prev;
    };
    queryClient.setQueriesData(
      { queryKey: ['pp-purchase-staff-order-lines', tenantId.value] },
      updater,
    );
    queryClient.setQueriesData(
      { queryKey: ['pp-purchase-supplier-order-lines', tenantId.value] },
      updater,
    );
  };

  const invalidateStaffLines = () => {
    void queryClient.invalidateQueries({
      queryKey: ['pp-purchase-staff-order-lines', tenantId.value],
    });
    void queryClient.invalidateQueries({
      queryKey: ppPurchaseQueryKeys.staffOrderLineFilterOptions(tenantId.value),
    });
    void queryClient.invalidateQueries({
      queryKey: ppPurchaseQueryKeys.staffRequests(tenantId.value),
    });
  };

  const addLine = useMutation({
    mutationFn: async (payload: { requestId: number; line: PpStaffOrderLineWritePayload }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppPurchaseRequestRepository.addLineForStaff(tid, payload.requestId, payload.line);
    },
    onSuccess: () => {
      showSuccessNotification('Item added.');
      invalidateStaffLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not add item.';
      showErrorNotification(message);
    },
  });

  const updateLine = useMutation({
    mutationFn: async (payload: PpStaffOrderLineUpdatePayload) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppPurchaseRequestRepository.updateLineForStaff(tid, payload);
    },
    onSuccess: () => {
      showSuccessNotification('Item updated.');
      invalidateStaffLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update item.';
      showErrorNotification(message);
    },
  });

  const deleteLine = useMutation({
    mutationFn: async (lineId: number) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      await ppPurchaseRequestRepository.deleteLineForStaff(tid, lineId);
    },
    onSuccess: () => {
      showSuccessNotification('Item removed.');
      invalidateStaffLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not remove item.';
      showErrorNotification(message);
    },
  });

  const deleteLines = useMutation({
    mutationFn: async (lineIds: number[]) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      const uniqueIds = [...new Set(lineIds.filter((id) => Number.isFinite(id) && id > 0))];
      if (uniqueIds.length === 0) return 0;
      for (const lineId of uniqueIds) {
        await ppPurchaseRequestRepository.deleteLineForStaff(tid, lineId);
      }
      return uniqueIds.length;
    },
    onSuccess: (count) => {
      showSuccessNotification(count === 1 ? 'Item removed.' : `${count} items removed.`);
      invalidateStaffLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not remove items.';
      showErrorNotification(message);
      invalidateStaffLines();
    },
  });

  const updateLines = useMutation({
    mutationFn: async (payload: { lineIds: number[]; patch: PpStaffOrderLineBulkPatch }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppPurchaseRequestRepository.bulkUpdateLinesForStaff(
        tid,
        payload.lineIds,
        payload.patch,
      );
    },
    onSuccess: (result) => {
      const count = result.updated_count;
      showSuccessNotification(count === 1 ? 'Item updated.' : `${count} items updated.`);
      invalidateStaffLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update items.';
      showErrorNotification(message);
      invalidateStaffLines();
    },
  });

  const importLines = useMutation({
    mutationFn: async (payload: {
      requestId: number;
      items: PpOrderLineExcelImportItem[];
    }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      for (const item of payload.items) {
        const created = await ppPurchaseRequestRepository.addLineForStaff(
          tid,
          payload.requestId,
          item.payload,
        );
        if (item.batchImport && created.pp_supplier_group_id != null) {
          const batches = await ppPurchaseRequestRepository.upsertOrderLinePurchaseBatch(tid, {
            orderLineId: created.id,
            originOrderNumber: item.batchImport.originOrderNumber,
            placedQty: item.batchImport.placedQty,
          });
          const targetBatch = batches.find(
            (b) =>
              b.origin_order_number.trim().toLowerCase() ===
              item.batchImport!.originOrderNumber.trim().toLowerCase(),
          );
          if (targetBatch) {
            for (const parcel of item.batchImport.parcels) {
              await ppPurchaseRequestRepository.upsertBatchParcel(tid, {
                batchId: targetBatch.id,
                trackingNumber: parcel.trackingNumber,
                trackingUrl: parcel.trackingUrl,
              });
            }
          }
        }
      }
      return payload.items.length;
    },
    onSuccess: (count) => {
      showSuccessNotification(count === 1 ? '1 item imported.' : `${count} items imported.`);
      invalidateStaffLines();
      void queryClient.invalidateQueries({ queryKey: ['pp-origin-parcels', tenantId.value] });
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not import items.';
      showErrorNotification(message);
      invalidateStaffLines();
    },
  });

  const upsertBatch = useMutation({
    mutationFn: async (input: {
      orderLineId: number;
      originOrderNumber: string;
      placedQty: number;
      batchId?: number | null;
      paymentRef?: string | null;
      webPurchasePrice?: number | null;
      orderUrl?: string | null;
    }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppPurchaseRequestRepository.upsertOrderLinePurchaseBatch(tid, input);
    },
    onSuccess: () => {
      showSuccessNotification('Order batch saved.');
      invalidateStaffLines();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not save order batch.';
      showErrorNotification(message);
    },
  });

  const deleteBatch = useMutation({
    mutationFn: async (batchId: number) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppPurchaseRequestRepository.deleteOrderLinePurchaseBatch(tid, batchId);
    },
    onSuccess: () => {
      showSuccessNotification('Order batch removed.');
      invalidateStaffLines();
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
      if (!tid) throw new Error('Tenant not ready.');
      return ppPurchaseRequestRepository.updatePurchaseBatchTrackers(tid, input);
    },
    onSuccess: () => {
      showSuccessNotification('Trackers updated.');
      invalidateStaffLines();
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
      allocatedQty?: number | null;
    }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppPurchaseRequestRepository.upsertBatchParcel(tid, input);
    },
    onSuccess: () => {
      showSuccessNotification('Parcel saved.');
      invalidateStaffLines();
      void queryClient.invalidateQueries({ queryKey: ['pp-origin-parcels', tenantId.value] });
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not save parcel.';
      showErrorNotification(message);
    },
  });

  const deleteParcel = useMutation({
    mutationFn: async (parcelId: number) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppPurchaseRequestRepository.deleteBatchParcel(tid, parcelId);
    },
    onSuccess: () => {
      showSuccessNotification('Parcel removed.');
      invalidateStaffLines();
      void queryClient.invalidateQueries({ queryKey: ['pp-origin-parcels', tenantId.value] });
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not remove parcel.';
      showErrorNotification(message);
    },
  });

  const markParcelLost = useMutation({
    mutationFn: async (parcelId: number) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      await ppPurchaseRequestRepository.markBatchParcelLost(tid, parcelId);
    },
    onSuccess: () => {
      showSuccessNotification('Parcel marked as lost.');
      invalidateStaffLines();
      void queryClient.invalidateQueries({ queryKey: ['pp-origin-parcels', tenantId.value] });
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not mark parcel lost.';
      showErrorNotification(message);
    },
  });

  const unreceiveParcel = useMutation({
    mutationFn: async (input: number | { parcelId: number; batchId?: number | null }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      const parcelId = typeof input === 'number' ? input : input.parcelId;
      const batchId = typeof input === 'number' ? null : (input.batchId ?? null);
      return ppPurchaseRequestRepository.unreceiveOriginParcel(tid, parcelId, batchId);
    },
    onSuccess: (lines) => {
      showSuccessNotification('Arrival undone.');
      if (lines.length > 0) {
        patchOrderLinesCache(lines);
      } else {
        invalidateStaffLines();
      }
      void queryClient.invalidateQueries({ queryKey: ['pp-origin-parcels', tenantId.value] });
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not undo arrival.';
      showErrorNotification(message);
    },
  });

  const receiveParcel = useMutation({
    mutationFn: async (input: {
      parcelId: number;
      batchId: number;
      receivedQty: number;
      itemCondition: 'good' | 'damaged' | 'wrong_item';
      comment?: string;
    }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return ppPurchaseRequestRepository.receiveOriginParcel(tid, input.parcelId, [
        {
          purchase_batch_id: input.batchId,
          received_qty: input.receivedQty,
          item_condition: input.itemCondition,
          ...(input.comment ? { comment: input.comment } : {}),
        },
      ]);
    },
    onSuccess: (lines) => {
      showSuccessNotification('Parcel marked as arrived.');
      if (lines.length > 0) {
        patchOrderLinesCache(lines);
      } else {
        invalidateStaffLines();
      }
      void queryClient.invalidateQueries({ queryKey: ['pp-origin-parcels', tenantId.value] });
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not mark parcel arrived.';
      showErrorNotification(message);
    },
  });

  const receiveParcels = useMutation({
    mutationFn: async (
      inputs: Array<{
        parcelId: number;
        batchId: number;
        receivedQty: number;
        itemCondition: 'good' | 'damaged' | 'wrong_item';
        comment?: string;
      }>,
    ) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      const updatedLines = new Map<number, PpOrderLine>();
      for (const input of inputs) {
        const lines = await ppPurchaseRequestRepository.receiveOriginParcel(tid, input.parcelId, [
          {
            purchase_batch_id: input.batchId,
            received_qty: input.receivedQty,
            item_condition: input.itemCondition,
            ...(input.comment ? { comment: input.comment } : {}),
          },
        ]);
        for (const line of lines) updatedLines.set(line.id, line);
      }
      return { count: inputs.length, lines: [...updatedLines.values()] };
    },
    onSuccess: ({ count, lines }) => {
      showSuccessNotification(
        count === 1 ? 'Parcel marked as arrived.' : `${count} parcels marked as arrived.`,
      );
      if (lines.length > 0) {
        patchOrderLinesCache(lines);
      } else {
        invalidateStaffLines();
      }
      void queryClient.invalidateQueries({ queryKey: ['pp-origin-parcels', tenantId.value] });
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not mark parcels arrived.';
      showErrorNotification(message);
      invalidateStaffLines();
    },
  });

  const bulkAddOrderAndParcel = useMutation({
    mutationFn: async (input: {
      lines: PpOrderLine[];
      originOrderNumber: string | null;
      orderUrl?: string | null;
      trackingNumber: string | null;
      trackingUrl: string | null;
      dispatchedAt: string | null;
      estimatedArrivalAt: string | null;
    }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      const orderNum = input.originOrderNumber?.trim() || null;
      const orderUrl = input.orderUrl?.trim() || null;
      const trackingNum = input.trackingNumber?.trim() || null;
      if (!orderNum && !trackingNum) {
        throw new Error('Enter an Order ID or Package / Tracking ID.');
      }

      let updatedCount = 0;
      let skippedCount = 0;

      for (const line of input.lines) {
        if (line.pp_supplier_group_id == null) {
          skippedCount += 1;
          continue;
        }

        const batches = line.purchase_batches ?? [];
        let targetBatchId: number | null = null;

        if (orderNum) {
          const existing = batches.find(
            (b) => b.origin_order_number.trim().toLowerCase() === orderNum.toLowerCase(),
          );
          if (existing) {
            targetBatchId = existing.id;
            if (orderUrl && (existing.order_url ?? null) !== orderUrl) {
              await ppPurchaseRequestRepository.upsertOrderLinePurchaseBatch(tid, {
                orderLineId: line.id,
                batchId: existing.id,
                originOrderNumber: existing.origin_order_number,
                placedQty: existing.placed_qty,
                orderUrl,
              });
            }
          } else {
            const placedTotal = batches.reduce((s, b) => s + Number(b.placed_qty || 0), 0);
            const remaining = Math.max(0, Number(line.needed_qty || 0) - placedTotal);
            const qtyToPlace = remaining > 0 ? remaining : Number(line.needed_qty || 0);
            if (qtyToPlace <= 0) {
              skippedCount += 1;
              continue;
            }
            const nextBatches = await ppPurchaseRequestRepository.upsertOrderLinePurchaseBatch(
              tid,
              {
                orderLineId: line.id,
                originOrderNumber: orderNum,
                placedQty: qtyToPlace,
                orderUrl,
              },
            );
            const created = nextBatches.find(
              (b) => b.origin_order_number.trim().toLowerCase() === orderNum.toLowerCase(),
            );
            targetBatchId = created?.id ?? null;
          }
        } else {
          if (batches.length === 0) {
            skippedCount += 1;
            continue;
          }
          targetBatchId = batches[batches.length - 1]!.id;
        }

        if (trackingNum && targetBatchId != null) {
          await ppPurchaseRequestRepository.upsertBatchParcel(tid, {
            batchId: targetBatchId,
            trackingNumber: trackingNum,
            trackingUrl: input.trackingUrl,
            dispatchedAt: input.dispatchedAt,
            estimatedArrivalAt: input.estimatedArrivalAt,
          });
        }

        updatedCount += 1;
      }

      return { updatedCount, skippedCount };
    },
    onSuccess: ({ updatedCount, skippedCount }) => {
      const base =
        updatedCount === 1 ? '1 item updated.' : `${updatedCount} items updated.`;
      const note = skippedCount > 0 ? ` (${skippedCount} skipped)` : '';
      showSuccessNotification(`${base}${note}`);
      invalidateStaffLines();
      void queryClient.invalidateQueries({ queryKey: ['pp-origin-parcels', tenantId.value] });
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not apply bulk order/parcel.';
      showErrorNotification(message);
      invalidateStaffLines();
    },
  });

  return {
    addLine,
    importLines,
    updateLine,
    updateLines,
    deleteLine,
    deleteLines,
    upsertBatch,
    deleteBatch,
    updateBatchTrackers,
    upsertParcel,
    deleteParcel,
    markParcelLost,
    receiveParcel,
    receiveParcels,
    unreceiveParcel,
    bulkAddOrderAndParcel,
  };
}