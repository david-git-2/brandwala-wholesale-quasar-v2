<template>
  <FinanceReportFrame
    layout="document"
    :loading="isLoading"
    :error="error ? (error as Error).message : null"
    @refresh="() => refetch()"
  >
    <template #filters>
      <div class="row items-center justify-between full-width q-gutter-sm">
        <TfBtn
          variant="tertiary"
          size="sm"
          icon="ph ph-arrow-left"
          label="Back"
          :to="listRoute"
        />
      </div>
    </template>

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
import { storeToRefs } from 'pinia';
import FinanceReportFrame from '../components/FinanceReportFrame.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import ShipmentReportV2View from '../components/shipmentReport/ShipmentReportV2View.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useShipmentReportDetail } from '../composables/useShipmentReportDetail';
import type { UpdateShipmentReportDatesInput } from '../types/shipmentReportDetailTypes';

const $q = useQuasar();
const route = useRoute();
const authStore = useAuthStore();
const { tenantSlug } = storeToRefs(authStore);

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
  refetch,
} = useShipmentReportDetail(shipmentId);

const listRoute = computed(
  () => `/${tenantSlug.value || 'tenant'}/app/finance/reports/shipment-report`,
);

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
