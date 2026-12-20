<template>
  <FinanceReportFrame
    layout="document"
    hide-chrome
    :loading="isLoading"
    :error="error ? (error as Error).message : null"
  >
    <CustomerReportV2View
      v-if="header"
      :header="header"
      :bills="bills"
      :orders="orders"
      :deposits="deposits"
      :withdrawals="withdrawals"
      :payments="payments"
      :ledger="ledger"
      :is-recalculating="isRecalculating"
      @recalculate="onRecalculate"
    />
  </FinanceReportFrame>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useQuasar } from 'quasar';
import FinanceReportFrame from '../components/FinanceReportFrame.vue';
import CustomerReportV2View from '../components/customerReport/CustomerReportV2View.vue';
import {
  useCustomerReportHeader,
  useCustomerReportSection,
} from '../composables/useCustomerReportDetail';

const $q = useQuasar();
const route = useRoute();

const customerGroupId = computed(() => {
  const raw = route.params.customerGroupId;
  const n = typeof raw === 'string' ? Number.parseInt(raw, 10) : NaN;
  return Number.isFinite(n) && n > 0 ? n : null;
});

const { header, isLoading, error, isRecalculating, recalculate } =
  useCustomerReportHeader(customerGroupId);
const payments = useCustomerReportSection(customerGroupId, 'payments');
const deposits = useCustomerReportSection(customerGroupId, 'deposits');
const withdrawals = useCustomerReportSection(customerGroupId, 'withdrawals');
const orders = useCustomerReportSection(customerGroupId, 'orders');
const bills = useCustomerReportSection(customerGroupId, 'bills');
const ledger = useCustomerReportSection(customerGroupId, 'ledger');

async function onRecalculate() {
  try {
    await recalculate();
    $q.notify({ type: 'positive', message: 'Customer report recalculated.' });
  } catch (err) {
    $q.notify({
      type: 'negative',
      message: (err as Error).message || 'Failed to recalculate customer report.',
    });
  }
}
</script>
