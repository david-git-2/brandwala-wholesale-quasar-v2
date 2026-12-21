<template>
  <FinanceReportFrame
    layout="document"
    hide-chrome
    :loading="isLoading"
    :error="error ? (error as Error).message : null"
  >
    <ShipmentReportV2View
      v-if="!isLoading && summary"
      :summary="summary"
      :detail="detail"
      :is-detail-loading="isDetailLoading"
      :is-recalculating="isRecalculating"
      :is-saving-dates="isSavingDates"
      :is-downloading-pdf="isDownloadingPdf"
      @recalculate="onRecalculate"
      @save-dates="onSaveDates"
      @download-all-bills-pdf="onDownloadAllBillsPdf"
    />
  </FinanceReportFrame>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useQuasar } from 'quasar';
import { billsRepository } from 'src/modules/finance/submodules/bills_pays/repositories/billsRepository';
import FinanceReportFrame from '../components/FinanceReportFrame.vue';
import ShipmentReportV2View from '../components/shipmentReport/ShipmentReportV2View.vue';
import { useShipmentReportDetail } from '../composables/useShipmentReportDetail';
import { downloadShipmentReportAllBillsPdf } from '../utils/buildShipmentReportAllBillsPdf';
import type { UpdateShipmentReportDatesInput } from '../types/shipmentReportDetailTypes';

const $q = useQuasar();
const route = useRoute();
const isDownloadingPdf = ref(false);

const shipmentId = computed(() => {
  const raw = route.params.shipmentId;
  const n = typeof raw === 'string' ? Number.parseInt(raw, 10) : NaN;
  return Number.isFinite(n) && n > 0 ? n : null;
});

const {
  summary,
  detail,
  isLoading,
  isDetailLoading,
  error,
  isRecalculating,
  isSavingDates,
  recalculate,
  saveDates,
} = useShipmentReportDetail(shipmentId);

async function onRecalculate() {
  try {
    await recalculate();
    $q.notify({ type: 'positive', message: 'Shipment report recalculated.' });
  } catch (err) {
    $q.notify({ type: 'negative', message: (err as Error).message || 'Failed to recalculate.' });
  }
}

async function onSaveDates(input: UpdateShipmentReportDatesInput) {
  try {
    await saveDates(input);
    $q.notify({ type: 'positive', message: 'Shipment dates updated.' });
  } catch (err) {
    $q.notify({ type: 'negative', message: (err as Error).message || 'Failed to save dates.' });
  }
}

async function onDownloadAllBillsPdf() {
  if (!summary.value || !detail.value || isDownloadingPdf.value) return;
  const tenantId = summary.value.snapshot.tenant_id;
  if (!tenantId) {
    $q.notify({ type: 'negative', message: 'No active workspace selected.' });
    return;
  }

  isDownloadingPdf.value = true;
  try {
    const orderedIds = [
      ...(detail.value.customer_bills ?? []).map((b) => b.id),
      ...(detail.value.ap_bills ?? []).map((b) => b.id),
      ...(detail.value.vendor_credit_notes ?? []).map((b) => b.id),
    ];
    const uniqueIds = [...new Set(orderedIds.filter((id) => id > 0))];
    const { bundles } = await billsRepository.getBillDetailBundles({
      tenantId,
      billIds: uniqueIds,
    });
    const byId = new Map(bundles.map((b) => [b.bill.id, b]));
    const orderedBundles = uniqueIds
      .map((id) => byId.get(id))
      .filter((b): b is NonNullable<typeof b> => Boolean(b));

    await downloadShipmentReportAllBillsPdf({
      summary: summary.value,
      detail: detail.value,
      bundles: orderedBundles,
    });
  } catch (err) {
    $q.notify({ type: 'negative', message: (err as Error).message || 'Failed to generate PDF.' });
  } finally {
    isDownloadingPdf.value = false;
  }
}
</script>
