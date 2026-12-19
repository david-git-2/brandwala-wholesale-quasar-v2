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
      @recalculate="onRecalculate"
      @save-dates="onSaveDates"
    />
  </FinanceReportFrame>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useQuasar } from 'quasar';
import FinanceReportFrame from '../components/FinanceReportFrame.vue';
import ShipmentReportV2View from '../components/shipmentReport/ShipmentReportV2View.vue';
import { useShipmentReportDetail } from '../composables/useShipmentReportDetail';
import type { UpdateShipmentReportDatesInput } from '../types/shipmentReportDetailTypes';

const $q = useQuasar();
const route = useRoute();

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
</script>
