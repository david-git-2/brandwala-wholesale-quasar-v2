import { ref } from 'vue';
import type { QVueGlobals } from 'quasar';
import { supabase } from 'src/boot/supabase';
import { safeNamePart } from 'src/modules/shop_order/submodules/product_based_costing/composables/useProductBasedCostingFileDetailsState';
import type { ShopOrder, ShopOrderItem } from '../types';
import { buildWtsReportExcelWorkbook } from '../utils/buildWtsReportExcelWorkbook';
import {
  fillWtsOrderExcel,
  type WtsFillOrderItem,
  type WtsNotFoundItem,
  type WtsNotOrderedItem,
  type WtsOrderedLessItem,
  type WtsOrderedMoreItem,
} from '../utils/fillWtsOrderExcel';

export interface WtsExcelFillReport {
  fileName: string;
  reportFileName: string;
  matchedRowCount: number;
  matchedItemCount: number;
  orderedMoreItems: WtsOrderedMoreItem[];
  orderedLessItems: WtsOrderedLessItem[];
  notFoundItems: WtsNotFoundItem[];
  notOrderedItems: WtsNotOrderedItem[];
}

function triggerBrowserDownload(
  content: ArrayBuffer | string,
  mimeType: string,
  fileName: string,
) {
  const blob = new Blob([content], { type: mimeType });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement('a');
  anchor.href = url;
  anchor.download = fileName;
  anchor.click();
  URL.revokeObjectURL(url);
}

export async function fetchWtsProductIds(productIds: number[]): Promise<Set<number>> {
  const uniqueIds = Array.from(new Set(productIds.filter((id) => Number.isFinite(id) && id > 0)));
  if (uniqueIds.length === 0) return new Set();

  const wtsIds = new Set<number>();
  const chunkSize = 500;
  for (let i = 0; i < uniqueIds.length; i += chunkSize) {
    const chunk = uniqueIds.slice(i, i + chunkSize);
    const { data, error } = await supabase
      .from('products')
      .select('id, vendor_code')
      .in('id', chunk);

    if (error) {
      throw new Error(error.message || 'Failed to verify product vendor codes.');
    }

    for (const row of data ?? []) {
      const code = typeof row.vendor_code === 'string' ? row.vendor_code.trim().toUpperCase() : '';
      if (code === 'WTS') {
        wtsIds.add(Number(row.id));
      }
    }
  }

  return wtsIds;
}

export function useWtsOrderExcelFill() {
  const reportDialogOpen = ref(false);
  const reportData = ref<WtsExcelFillReport | null>(null);
  const reportWorkbookBuffer = ref<ArrayBuffer | null>(null);
  const isProcessing = ref(false);

  const downloadReportExcel = () => {
    if (!reportWorkbookBuffer.value || !reportData.value) return;
    triggerBrowserDownload(
      reportWorkbookBuffer.value,
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      reportData.value.reportFileName,
    );
  };

  const processWtsOrderFile = async (
    $q: QVueGlobals,
    file: File,
    order: ShopOrder | null,
    getItems: () => ShopOrderItem[],
    ensureAllItemsLoaded: () => Promise<void>,
  ) => {
    if (!order) {
      $q.notify({ type: 'warning', message: 'No order loaded.' });
      return;
    }

    isProcessing.value = true;
    const hideLoading = $q.loading.show({ message: 'Updating WTS Excel & generating report...' });

    try {
      await ensureAllItemsLoaded();
      const items = getItems();
      if (!items.length) {
        $q.notify({ type: 'warning', message: 'No line items found in this order.' });
        return;
      }

      const wtsProductIds = await fetchWtsProductIds(items.map((item) => item.product_id));
      if (wtsProductIds.size === 0) {
        $q.notify({ type: 'warning', message: 'No WTS products found in this order.' });
        return;
      }

      const fillItems: WtsFillOrderItem[] = items.map((item) => ({
        id: item.id,
        name: item.name,
        sku: item.sku ?? null,
        barcode: item.barcode ?? null,
        confirmed_quantity: item.confirmed_quantity ?? null,
        is_wts: wtsProductIds.has(item.product_id),
      }));

      const result = await fillWtsOrderExcel(file, fillItems);

      const orderPart = safeNamePart(order.order_no || `shop_order_${order.id}`);
      const filledFileName = `${orderPart}_wts_filled.${result.extension}`;
      const reportFileName = `${orderPart}_wts_report.xlsx`;

      const reportBuffer = await buildWtsReportExcelWorkbook({
        orderNo: order.order_no || `#${order.id}`,
        sourceFileName: file.name,
        matchedRowCount: result.matchedRowCount,
        matchedItemCount: result.matchedItemCount,
        orderedMoreItems: result.orderedMoreItems,
        orderedLessItems: result.orderedLessItems,
        notFoundItems: result.notFoundItems,
        notOrderedItems: result.notOrderedItems,
      });

      reportWorkbookBuffer.value = reportBuffer;
      reportData.value = {
        fileName: filledFileName,
        reportFileName,
        matchedRowCount: result.matchedRowCount,
        matchedItemCount: result.matchedItemCount,
        orderedMoreItems: result.orderedMoreItems,
        orderedLessItems: result.orderedLessItems,
        notFoundItems: result.notFoundItems,
        notOrderedItems: result.notOrderedItems,
      };

      triggerBrowserDownload(result.buffer, result.mimeType, filledFileName);
      window.setTimeout(() => {
        triggerBrowserDownload(
          reportBuffer,
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          reportFileName,
        );
      }, 300);

      reportDialogOpen.value = true;
    } catch (error) {
      $q.notify({
        type: 'negative',
        message: error instanceof Error ? error.message : 'Failed to process WTS Excel file.',
      });
    } finally {
      hideLoading();
      isProcessing.value = false;
    }
  };

  return {
    reportDialogOpen,
    reportData,
    isProcessing,
    processWtsOrderFile,
    downloadReportExcel,
  };
}
