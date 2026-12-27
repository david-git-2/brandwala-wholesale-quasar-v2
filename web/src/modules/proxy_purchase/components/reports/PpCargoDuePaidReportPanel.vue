<template>
  <PpReportListShell
    v-model:search="search"
    v-model:period-mode="periodMode"
    v-model:period-month="periodMonth"
    v-model:period-year="periodYear"
    show-period-filter
    title="Cargo Due & Paid"
    subtitle="Total due per cargo partner across open cargo AP bills, plus paid and weight/AR reconciliation for the selected period."
    scope-label="Total due · Month/Year paid"
    row-key="row_key"
    :rows="filteredRows"
    :columns="columns"
    search-placeholder="Search cargo partner or currency..."
    empty-title="No cargo due & paid rows yet"
    empty-message="Cargo partner due & monthly/yearly paid data from pp_report_cargo_*_snapshot will appear here."
    empty-icon="ph ph-truck"
  >
    <template #kpis>
      <q-card flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Total Cargo Due</div>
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
          <div class="text-caption text-grey-7">Cargo Margin ({{ periodLabel }})</div>
          <div class="text-subtitle1 text-weight-bold q-mt-xs">BDT 0</div>
        </q-card-section>
      </q-card>
    </template>
  </PpReportListShell>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import type { QTableColumn } from 'quasar';
import PpReportListShell, { type ReportPeriodMode } from './PpReportListShell.vue';

export interface PpCargoDuePaidRow {
  row_key: string;
  cargo_partner_name: string;
  currency_code: string;
  shipments_count: number;
  shipped_weight_kg: number;
  billed_weight_kg: number;
  total_due: number;
  paid_in_period: number;
  ap_cargo_bdt: number;
  ar_cargo_bdt: number;
  cargo_margin_bdt: number;
}

const now = new Date();
const search = ref('');
const periodMode = ref<ReportPeriodMode>('month');
const periodMonth = ref(`${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`);
const periodYear = ref(now.getFullYear());

const periodLabel = computed(() =>
  periodMode.value === 'month' ? periodMonth.value : String(periodYear.value),
);

const rows = ref<PpCargoDuePaidRow[]>([]);

const filteredRows = computed(() => {
  const q = search.value.trim().toLowerCase();
  if (!q) return rows.value;
  return rows.value.filter(
    (row) =>
      row.cargo_partner_name.toLowerCase().includes(q) ||
      row.currency_code.toLowerCase().includes(q),
  );
});

const columns: QTableColumn<PpCargoDuePaidRow>[] = [
  { name: 'cargo_partner_name', label: 'Cargo Partner', field: 'cargo_partner_name', align: 'left', sortable: true },
  { name: 'currency_code', label: 'Ccy', field: 'currency_code', align: 'left', sortable: true },
  { name: 'shipments_count', label: 'Shipments', field: 'shipments_count', align: 'right', sortable: true },
  { name: 'shipped_weight_kg', label: 'Weight (kg)', field: 'shipped_weight_kg', align: 'right', sortable: true },
  { name: 'billed_weight_kg', label: 'Billed (kg)', field: 'billed_weight_kg', align: 'right', sortable: true },
  { name: 'total_due', label: 'Total Due', field: 'total_due', align: 'right', sortable: true },
  { name: 'paid_in_period', label: 'Paid (Period)', field: 'paid_in_period', align: 'right', sortable: true },
  { name: 'ap_cargo_bdt', label: 'AP Cargo (BDT)', field: 'ap_cargo_bdt', align: 'right', sortable: true },
  { name: 'ar_cargo_bdt', label: 'AR Cargo (BDT)', field: 'ar_cargo_bdt', align: 'right', sortable: true },
  { name: 'cargo_margin_bdt', label: 'Margin (BDT)', field: 'cargo_margin_bdt', align: 'right', sortable: true },
];
</script>
