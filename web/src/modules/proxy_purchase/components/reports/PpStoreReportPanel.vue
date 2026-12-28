<template>
  <PpReportListShell
    v-model:search="search"
    v-model:period-mode="periodMode"
    v-model:period-month="periodMonth"
    v-model:period-year="periodYear"
    show-period-filter
    clickable-rows
    title="Store"
    subtitle="Order value, paid, and due per store across AP bills. Click a store to view its bills."
    scope-label="All AP bills · Month/Year paid"
    row-key="row_key"
    :rows="filteredRows"
    :columns="columns"
    :loading="storeListQuery.isPending.value"
    search-placeholder="Search store host or currency..."
    empty-title="No store bills yet"
    empty-message="Stores with proxy purchase AP bills will appear here."
    empty-icon="ph ph-storefront"
    @row-click="openStoreDetail"
  >
    <template #kpis>
      <q-card v-for="ccy in currencyTotals" :key="ccy.currency_code" flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">
            {{ ccy.currency_code }} · Order Value
          </div>
          <div class="text-subtitle1 text-weight-bold font-mono q-mt-xs">
            {{ fmtCcy(ccy.currency_code, ccy.total_order_value) }}
          </div>
          <div class="text-caption text-grey-7">
            <span class="text-positive">Paid {{ fmtNum(ccy.total_paid) }}</span>
            <span> · </span>
            <span :class="ccy.total_due > 0 ? 'text-negative text-weight-medium' : ''">
              Due {{ fmtNum(ccy.total_due) }}
            </span>
          </div>
        </q-card-section>
      </q-card>

      <q-card v-if="!currencyTotals.length" flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Total Due</div>
          <div class="text-subtitle1 text-weight-bold font-mono q-mt-xs">0.00</div>
        </q-card-section>
      </q-card>

      <q-card v-if="currencyTotals.length" flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Paid ({{ periodLabel }})</div>
          <div
            v-for="ccy in currencyTotals"
            :key="`period-${ccy.currency_code}`"
            class="text-subtitle2 text-weight-bold text-positive font-mono q-mt-xs"
          >
            {{ fmtCcy(ccy.currency_code, ccy.paid_in_period) }}
          </div>
        </q-card-section>
      </q-card>
    </template>
  </PpReportListShell>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed, ref } from 'vue';
import { useRouter } from 'vue-router';
import type { QTableColumn } from 'quasar';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppBillsRepository, type PpStoreReportRow } from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';
import PpReportListShell, { type ReportPeriodMode } from './PpReportListShell.vue';

const router = useRouter();
const authStore = useAuthStore();
const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

const now = new Date();
const search = ref('');
const periodMode = ref<ReportPeriodMode>('month');
const periodMonth = ref(`${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`);
const periodYear = ref(now.getFullYear());

const periodLabel = computed(() =>
  periodMode.value === 'month' ? periodMonth.value : String(periodYear.value),
);

const storeListQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.storeReportList(
      tenantId.value,
      periodMode.value,
      periodMonth.value,
      periodYear.value,
    ),
  ),
  queryFn: () =>
    ppBillsRepository.getStoreReportList(tenantId.value!, {
      periodMode: periodMode.value,
      periodMonth: periodMonth.value,
      periodYear: periodYear.value,
    }),
  enabled: computed(() => tenantId.value != null),
});

const rows = computed(() => storeListQuery.data.value ?? []);

const filteredRows = computed(() => {
  const q = search.value.trim().toLowerCase();
  if (!q) return rows.value;
  return rows.value.filter(
    (row) =>
      row.store_host.toLowerCase().includes(q) ||
      row.currency_code.toLowerCase().includes(q),
  );
});

const currencyTotals = computed(() => {
  const map = new Map<
    string,
    {
      currency_code: string;
      total_order_value: number;
      total_paid: number;
      total_due: number;
      paid_in_period: number;
    }
  >();
  for (const row of filteredRows.value) {
    const existing = map.get(row.currency_code) ?? {
      currency_code: row.currency_code,
      total_order_value: 0,
      total_paid: 0,
      total_due: 0,
      paid_in_period: 0,
    };
    existing.total_order_value += row.total_order_value;
    existing.total_paid += row.total_paid;
    existing.total_due += row.total_due;
    existing.paid_in_period += row.paid_in_period;
    map.set(row.currency_code, existing);
  }
  return Array.from(map.values());
});

const fmtNum = (val: number) =>
  Number(val ?? 0).toLocaleString('en-US', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });

const fmtCcy = (ccy: string, val: number) => `${ccy} ${fmtNum(val)}`;

const openStoreDetail = (row: PpStoreReportRow) => {
  void router.push({
    name: 'proxy-purchase-store-report-detail-page',
    params: { storeHost: row.store_host },
  });
};

const columns: QTableColumn<PpStoreReportRow>[] = [
  {
    name: 'store_host',
    label: 'Store',
    field: 'store_host',
    align: 'left',
    sortable: true,
    classes: 'text-weight-medium',
  },
  { name: 'currency_code', label: 'Ccy', field: 'currency_code', align: 'left', sortable: true },
  { name: 'bill_count', label: 'Bills', field: 'bill_count', align: 'right', sortable: true },
  {
    name: 'total_order_value',
    label: 'Order Value',
    field: 'total_order_value',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: 'font-mono text-weight-medium',
  },
  {
    name: 'items_total',
    label: 'Items',
    field: 'items_total',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: 'font-mono',
  },
  {
    name: 'extras_total',
    label: 'Extras',
    field: 'extras_total',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: 'font-mono',
  },
  {
    name: 'total_paid',
    label: 'Paid',
    field: 'total_paid',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: 'font-mono text-positive',
  },
  {
    name: 'total_due',
    label: 'Due',
    field: 'total_due',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: (row) => (row.total_due > 0 ? 'font-mono text-negative text-weight-medium' : 'font-mono'),
  },
  {
    name: 'paid_in_period',
    label: 'Paid (Period)',
    field: 'paid_in_period',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: 'font-mono',
  },
];
</script>
