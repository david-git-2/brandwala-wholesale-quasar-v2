<template>
  <q-page class="q-pa-md tf-page">
    <div class="tf-page__stack store-report-container">
      <div class="row items-center justify-between q-gutter-sm wrap">
        <div class="row items-center q-gutter-sm wrap">
          <TfBtn
            variant="icon"
            icon="ph ph-arrow-left"
            aria-label="Go back"
            @click="goBack"
          >
            <q-tooltip>Back to Store Report</q-tooltip>
          </TfBtn>
          <div>
            <div class="row items-center q-gutter-x-sm">
              <h1 class="text-h6 text-weight-bold q-ma-none">{{ storeHost }}</h1>
              <q-badge outline color="primary" :label="`${bills.length} bills`" />
            </div>
            <div class="text-caption store-muted">
              Store order value, paid, due, and AP bills
            </div>
          </div>
        </div>

        <TfBtn
          variant="secondary"
          size="sm"
          icon="ph ph-download-simple"
          label="Export CSV"
          :disable="!filteredBills.length"
          @click="exportCsv"
        />
      </div>

      <TfSkeletonRows v-if="detailQuery.isPending.value" :rows="6" :cols="1" />

      <TfEmptyState
        v-else-if="detailQuery.isError.value || !detail"
        title="Unable to load store report"
        :message="errorMessage"
        icon="ph ph-warning-circle"
      />

      <template v-else>
        <!-- Summary KPI cards per currency -->
        <div v-for="ccy in detail.currency_summaries" :key="ccy.currency_code" class="store-kpi-grid">
          <q-card flat bordered>
            <q-card-section class="q-py-sm q-px-md">
              <div class="text-caption store-muted">Total Order Value ({{ ccy.currency_code }})</div>
              <div class="text-h6 text-weight-bold font-mono q-mt-xs">
                {{ fmtCcy(ccy.currency_code, ccy.total_order_value) }}
              </div>
              <div class="text-caption store-muted q-mt-xs font-mono">
                Items {{ fmtNum(ccy.items_total) }} · Extras {{ fmtNum(ccy.extras_total) }}
              </div>
            </q-card-section>
          </q-card>

          <q-card flat bordered>
            <q-card-section class="q-py-sm q-px-md">
              <div class="text-caption store-muted">Paid ({{ ccy.currency_code }})</div>
              <div class="text-h6 text-weight-bold font-mono text-positive q-mt-xs">
                {{ fmtCcy(ccy.currency_code, ccy.total_paid) }}
              </div>
              <div class="text-caption store-muted q-mt-xs font-mono">
                {{ paidPct(ccy) }}% of order value
              </div>
            </q-card-section>
          </q-card>

          <q-card flat bordered>
            <q-card-section class="q-py-sm q-px-md">
              <div class="text-caption store-muted">Due ({{ ccy.currency_code }})</div>
              <div
                class="text-h6 text-weight-bold font-mono q-mt-xs"
                :class="ccy.total_due > 0 ? 'text-negative' : 'text-positive'"
              >
                {{ fmtCcy(ccy.currency_code, ccy.total_due) }}
              </div>
              <div class="text-caption store-muted q-mt-xs">
                {{ ccy.open_bill_count }} open · {{ ccy.draft_bill_count }} draft · {{ ccy.paid_bill_count }} paid
              </div>
            </q-card-section>
          </q-card>
        </div>

        <!-- Bills table -->
        <q-card flat bordered>
          <q-card-section class="q-pa-sm">
            <div class="row items-center justify-between q-gutter-sm wrap q-mb-sm">
              <q-input
                v-model="search"
                dense
                outlined
                rounded
                clearable
                placeholder="Search invoice #, supplier, or note..."
                style="min-width: 240px"
              >
                <template #prepend>
                  <q-icon name="ph ph-magnifying-glass" />
                </template>
              </q-input>

              <TfDrawerSectionTabs
                v-model="statusFilter"
                :tabs="statusTabs"
                aria-label="Bill status filter"
              />
            </div>

            <q-table
              flat
              bordered
              row-key="bill_id"
              :rows="filteredBills"
              :columns="billColumns"
              :rows-per-page-options="[15, 30, 50]"
              :pagination="{ rowsPerPage: 15 }"
              :table-row-class-fn="() => 'cursor-pointer'"
              @row-click="(_evt, row) => openBill(row as PpStoreReportBill)"
            >
              <template #body-cell-invoice_no="props">
                <q-td :props="props">
                  <span class="font-mono text-weight-medium">
                    {{ props.row.invoice_no || `Bill #${props.row.bill_id}` }}
                  </span>
                </q-td>
              </template>

              <template #body-cell-status="props">
                <q-td :props="props">
                  <TfStatusBadge
                    :status="billStatusBadge(props.row)"
                    :label="props.row.status"
                  />
                </q-td>
              </template>

              <template #no-data>
                <div class="full-width q-py-lg">
                  <TfEmptyState
                    title="No bills found"
                    message="No AP bills match the current filter for this store."
                    icon="ph ph-receipt"
                  />
                </div>
              </template>
            </q-table>
          </q-card-section>
        </q-card>
      </template>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import type { QTableColumn } from 'quasar';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { usePageBreadcrumbs } from 'src/composables/useBreadcrumbs';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  ppBillsRepository,
  type PpStoreReportBill,
  type PpStoreReportCurrencySummary,
} from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

type BillStatusFilter = 'all' | 'due' | 'paid' | 'draft';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();

const tenantId = computed(() => authStore.selectedTenant?.id ?? null);
const storeHost = computed(() => {
  const raw = route.params.storeHost;
  return typeof raw === 'string' && raw.trim() ? raw.trim() : 'unknown';
});

usePageBreadcrumbs(() => [
  { label: 'Proxy Purchase', to: { name: 'proxy-purchase-home-page' } },
  { label: 'Reports', to: { name: 'proxy-purchase-billing-report-page', query: { report: 'store' } } },
  { label: storeHost.value },
]);

const detailQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.storeReportDetail(tenantId.value, storeHost.value)),
  queryFn: () => ppBillsRepository.getStoreReportDetail(tenantId.value!, storeHost.value),
  enabled: computed(() => tenantId.value != null && Boolean(storeHost.value)),
});

const detail = computed(() => detailQuery.data.value ?? null);
const bills = computed(() => detail.value?.bills ?? []);
const errorMessage = computed(() => {
  const err = detailQuery.error.value;
  return err instanceof Error && err.message ? err.message : 'Could not load store report data.';
});

const search = ref('');
const statusFilter = ref<BillStatusFilter>('all');

const statusTabs: { name: BillStatusFilter; label: string }[] = [
  { name: 'all', label: 'All' },
  { name: 'due', label: 'Due' },
  { name: 'paid', label: 'Paid' },
  { name: 'draft', label: 'Draft' },
];

const filteredBills = computed(() => {
  const q = search.value.trim().toLowerCase();
  return bills.value.filter((bill) => {
    if (statusFilter.value === 'draft' && bill.status !== 'draft') return false;
    if (statusFilter.value === 'due' && (bill.status === 'draft' || bill.due_amount <= 0)) {
      return false;
    }
    if (statusFilter.value === 'paid' && (bill.status === 'draft' || bill.due_amount > 0)) {
      return false;
    }
    if (!q) return true;
    return (
      (bill.invoice_no ?? '').toLowerCase().includes(q) ||
      (bill.supplier_name ?? '').toLowerCase().includes(q) ||
      (bill.note ?? '').toLowerCase().includes(q)
    );
  });
});

const fmtNum = (val: number) =>
  Number(val ?? 0).toLocaleString('en-US', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });

const fmtCcy = (ccy: string, val: number) => `${ccy} ${fmtNum(val)}`;

const paidPct = (ccy: PpStoreReportCurrencySummary) => {
  if (ccy.total_order_value <= 0) return '0.0';
  return ((ccy.total_paid / ccy.total_order_value) * 100).toFixed(1);
};

const billStatusBadge = (bill: PpStoreReportBill) => {
  if (bill.status === 'draft') return 'draft';
  if (bill.due_amount <= 0 || bill.status === 'paid') return 'completed';
  if (bill.paid_amount > 0) return 'pending';
  return 'warning';
};

const goBack = () => {
  void router.push({ name: 'proxy-purchase-billing-report-page', query: { report: 'store' } });
};

const openBill = (bill: PpStoreReportBill) => {
  void router.push(billDetailRoute(bill.bill_id));
};

const exportCsv = () => {
  const headers = [
    'Store',
    'Invoice No',
    'Date',
    'Supplier',
    'Status',
    'Currency',
    'Items',
    'Extras',
    'Total',
    'Paid',
    'Due',
  ];
  const lines = [
    headers.join(','),
    ...filteredBills.value.map((b) =>
      [
        storeHost.value,
        b.invoice_no ?? `Bill #${b.bill_id}`,
        b.invoice_date ?? '',
        b.supplier_name ?? '',
        b.status,
        b.currency_code,
        b.items_amount.toFixed(2),
        b.extras_amount.toFixed(2),
        b.total_amount.toFixed(2),
        b.paid_amount.toFixed(2),
        b.due_amount.toFixed(2),
      ]
        .map((cell) => `"${String(cell).replace(/"/g, '""')}"`)
        .join(','),
    ),
  ];
  const blob = new Blob([lines.join('\n')], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `store-report-${storeHost.value}.csv`;
  a.click();
  URL.revokeObjectURL(url);
};

const billColumns: QTableColumn<PpStoreReportBill>[] = [
  { name: 'invoice_no', label: 'Invoice #', field: 'invoice_no', align: 'left', sortable: true },
  {
    name: 'invoice_date',
    label: 'Date',
    field: (r) => r.invoice_date ?? r.created_at?.slice(0, 10) ?? '—',
    align: 'left',
    sortable: true,
  },
  {
    name: 'supplier_name',
    label: 'Supplier',
    field: (r) => r.supplier_name || '—',
    align: 'left',
    sortable: true,
  },
  { name: 'status', label: 'Status', field: 'status', align: 'left', sortable: true },
  { name: 'currency_code', label: 'Ccy', field: 'currency_code', align: 'left', sortable: true },
  {
    name: 'items_amount',
    label: 'Items',
    field: 'items_amount',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: 'font-mono',
  },
  {
    name: 'extras_amount',
    label: 'Extras',
    field: 'extras_amount',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: 'font-mono',
  },
  {
    name: 'total_amount',
    label: 'Total',
    field: 'total_amount',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: 'font-mono text-weight-medium',
  },
  {
    name: 'paid_amount',
    label: 'Paid',
    field: 'paid_amount',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: 'font-mono text-positive',
  },
  {
    name: 'due_amount',
    label: 'Due',
    field: 'due_amount',
    align: 'right',
    sortable: true,
    format: (v) => fmtNum(Number(v ?? 0)),
    classes: (row) => (row.due_amount > 0 ? 'font-mono text-negative text-weight-medium' : 'font-mono'),
  },
];
</script>

<style scoped>
.store-report-container {
  max-width: 1180px;
  margin: 0 auto;
}

.store-muted {
  color: var(--tf-neutral-600);
}

.store-kpi-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
  gap: 12px;
}
</style>
