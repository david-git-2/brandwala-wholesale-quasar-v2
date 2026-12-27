<template>
  <PpReportListShell
    v-model:search="search"
    v-model:period-mode="periodMode"
    v-model:period-month="periodMonth"
    v-model:period-year="periodYear"
    show-period-filter
    title="Store"
    subtitle="Total due across open AP bills per store, plus paid, extras recovery, and complaint rate for the selected period."
    scope-label="Total due · Month/Year paid"
    row-key="row_key"
    :rows="filteredRows"
    :columns="columns"
    search-placeholder="Search store host or currency..."
    empty-title="No store report rows yet"
    empty-message="Store due & monthly/yearly paid data from pp_report_store_*_snapshot will appear here."
    empty-icon="ph ph-storefront"
  >
    <template #kpis>
      <q-card flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Total Due (All Open)</div>
          <div class="text-subtitle1 text-weight-bold text-negative q-mt-xs">0.00</div>
        </q-card-section>
      </q-card>
      <q-card flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Paid ({{ periodLabel }})</div>
          <div class="text-subtitle1 text-weight-bold text-positive q-mt-xs">0.00</div>
        </q-card-section>
      </q-card>
      <q-card flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Extras Net ({{ periodLabel }})</div>
          <div class="text-subtitle1 text-weight-bold q-mt-xs">0.00</div>
        </q-card-section>
      </q-card>
    </template>
  </PpReportListShell>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import type { QTableColumn } from 'quasar';
import PpReportListShell, { type ReportPeriodMode } from './PpReportListShell.vue';

export interface PpStoreReportRow {
  row_key: string;
  store_host: string;
  currency_code: string;
  total_due: number;
  paid_in_period: number;
  items_paid: number;
  extras_paid: number;
  extras_collected_ar: number;
  net_extras_profit: number;
  complaint_damage_pct: number;
}

const now = new Date();
const search = ref('');
const periodMode = ref<ReportPeriodMode>('month');
const periodMonth = ref(`${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`);
const periodYear = ref(now.getFullYear());

const periodLabel = computed(() =>
  periodMode.value === 'month' ? periodMonth.value : String(periodYear.value),
);

const rows = ref<PpStoreReportRow[]>([]);

const filteredRows = computed(() => {
  const q = search.value.trim().toLowerCase();
  if (!q) return rows.value;
  return rows.value.filter(
    (row) =>
      row.store_host.toLowerCase().includes(q) ||
      row.currency_code.toLowerCase().includes(q),
  );
});

const columns: QTableColumn<PpStoreReportRow>[] = [
  { name: 'store_host', label: 'Store', field: 'store_host', align: 'left', sortable: true },
  { name: 'currency_code', label: 'Ccy', field: 'currency_code', align: 'left', sortable: true },
  { name: 'total_due', label: 'Total Due', field: 'total_due', align: 'right', sortable: true },
  { name: 'paid_in_period', label: 'Paid (Period)', field: 'paid_in_period', align: 'right', sortable: true },
  { name: 'items_paid', label: 'Items Paid', field: 'items_paid', align: 'right', sortable: true },
  { name: 'extras_paid', label: 'Extras Paid', field: 'extras_paid', align: 'right', sortable: true },
  { name: 'extras_collected_ar', label: 'AR Extras', field: 'extras_collected_ar', align: 'right', sortable: true },
  { name: 'net_extras_profit', label: 'Extras Net', field: 'net_extras_profit', align: 'right', sortable: true },
  { name: 'complaint_damage_pct', label: 'Complaint %', field: 'complaint_damage_pct', align: 'right', sortable: true },
];
</script>
