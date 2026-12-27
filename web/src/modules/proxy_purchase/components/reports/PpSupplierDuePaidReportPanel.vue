<template>
  <PpReportListShell
    v-model:search="search"
    v-model:period-mode="periodMode"
    v-model:period-month="periodMonth"
    v-model:period-year="periodYear"
    show-period-filter
    title="Supplier Due & Paid"
    subtitle="Total due per supplier across open AP bills, plus paid and extras recovery for the selected period."
    scope-label="Total due · Month/Year paid"
    row-key="row_key"
    :rows="filteredRows"
    :columns="columns"
    search-placeholder="Search supplier name or currency..."
    empty-title="No supplier due & paid rows yet"
    empty-message="Supplier due & monthly/yearly paid data from pp_report_supplier_*_snapshot will appear here."
    empty-icon="ph ph-buildings"
  >
    <template #kpis>
      <q-card flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Total Supplier Due</div>
          <div class="text-subtitle1 text-weight-bold text-negative q-mt-xs">0.00</div>
        </q-card-section>
      </q-card>
      <q-card flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Draft AP Bills</div>
          <div class="text-subtitle1 text-weight-bold text-warning-9 q-mt-xs">0.00</div>
        </q-card-section>
      </q-card>
      <q-card flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Paid ({{ periodLabel }})</div>
          <div class="text-subtitle1 text-weight-bold text-positive q-mt-xs">0.00</div>
        </q-card-section>
      </q-card>
    </template>
  </PpReportListShell>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import type { QTableColumn } from 'quasar';
import PpReportListShell, { type ReportPeriodMode } from './PpReportListShell.vue';

export interface PpSupplierDuePaidRow {
  row_key: string;
  supplier_name: string;
  currency_code: string;
  open_bill_count: number;
  total_due: number;
  draft_amount: number;
  paid_in_period: number;
  items_paid: number;
  extras_paid: number;
  net_extras_profit: number;
}

const now = new Date();
const search = ref('');
const periodMode = ref<ReportPeriodMode>('month');
const periodMonth = ref(`${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`);
const periodYear = ref(now.getFullYear());

const periodLabel = computed(() =>
  periodMode.value === 'month' ? periodMonth.value : String(periodYear.value),
);

const rows = ref<PpSupplierDuePaidRow[]>([]);

const filteredRows = computed(() => {
  const q = search.value.trim().toLowerCase();
  if (!q) return rows.value;
  return rows.value.filter(
    (row) =>
      row.supplier_name.toLowerCase().includes(q) ||
      row.currency_code.toLowerCase().includes(q),
  );
});

const columns: QTableColumn<PpSupplierDuePaidRow>[] = [
  { name: 'supplier_name', label: 'Supplier', field: 'supplier_name', align: 'left', sortable: true },
  { name: 'currency_code', label: 'Ccy', field: 'currency_code', align: 'left', sortable: true },
  { name: 'open_bill_count', label: 'Open Bills', field: 'open_bill_count', align: 'right', sortable: true },
  { name: 'total_due', label: 'Total Due', field: 'total_due', align: 'right', sortable: true },
  { name: 'draft_amount', label: 'Draft', field: 'draft_amount', align: 'right', sortable: true },
  { name: 'paid_in_period', label: 'Paid (Period)', field: 'paid_in_period', align: 'right', sortable: true },
  { name: 'items_paid', label: 'Items Paid', field: 'items_paid', align: 'right', sortable: true },
  { name: 'extras_paid', label: 'Extras Paid', field: 'extras_paid', align: 'right', sortable: true },
  { name: 'net_extras_profit', label: 'Extras Net', field: 'net_extras_profit', align: 'right', sortable: true },
];
</script>
