<template>
  <div class="column no-wrap full-width full-height report-shell">
    <!-- Row 1: Title, Inline Summary & Period Controls -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <div class="row items-center q-gutter-sm wrap">
        <div class="row items-center q-gutter-xs">
          <span class="text-subtitle1 text-weight-bold">Store</span>
          <span class="pp-scope-pill">All AP bills</span>
        </div>

        <div
          v-for="ccy in currencyTotals"
          :key="ccy.currency_code"
          class="pp-inline-summary row items-center q-gutter-x-sm wrap"
        >
          <span class="pp-ccy-pill">{{ ccy.currency_code }}</span>
          <span class="text-caption">
            Order <strong class="font-mono text-body2">{{ fmtNum(ccy.total_order_value) }}</strong>
          </span>
          <span class="text-caption text-positive">
            Paid <strong class="font-mono">{{ fmtNum(ccy.total_paid) }}</strong>
          </span>
          <span
            class="text-caption"
            :class="ccy.total_due > 0 ? 'text-negative' : 'text-grey-6'"
          >
            Due <strong class="font-mono">{{ fmtNum(ccy.total_due) }}</strong>
          </span>
          <span class="text-caption text-grey-7">
            {{ periodLabel }}: <strong class="font-mono text-positive">{{ fmtNum(ccy.paid_in_period) }}</strong>
          </span>
        </div>

        <span v-if="!currencyTotals.length" class="text-caption text-grey-6 font-mono">
          Total Due 0.00
        </span>
      </div>

      <div class="row items-center q-gutter-xs wrap">
        <div class="pp-segmented" role="group" aria-label="Paid period granularity">
          <button
            type="button"
            class="pp-segmented__btn"
            :class="{ 'pp-segmented__btn--active': periodMode === 'month' }"
            @click="periodMode = 'month'"
          >
            Month
          </button>
          <button
            type="button"
            class="pp-segmented__btn"
            :class="{ 'pp-segmented__btn--active': periodMode === 'year' }"
            @click="periodMode = 'year'"
          >
            Year
          </button>
        </div>

        <q-input
          v-if="periodMode === 'month'"
          :model-value="periodMonth"
          :type="'month' as never"
          dense
          outlined
          aria-label="Select month"
          style="width: 150px"
          @update:model-value="periodMonth = String($event ?? '')"
        />
        <q-select
          v-else
          v-model="periodYear"
          :options="yearOptions"
          dense
          outlined
          aria-label="Select year"
          style="width: 96px"
        />
      </div>
    </div>

    <!-- Row 2: Search, Soft Status Filter & Expand All -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <div class="row items-center q-gutter-sm wrap">
        <q-input
          v-model="search"
          dense
          outlined
          clearable
          placeholder="Search store host or currency..."
          style="min-width: 230px"
        >
          <template #prepend>
            <q-icon name="ph ph-magnifying-glass" />
          </template>
        </q-input>

        <div class="pp-segmented" role="group" aria-label="Filter expanded bills by status">
          <button
            v-for="opt in billStatusOptions"
            :key="opt.value"
            type="button"
            class="pp-segmented__btn"
            :class="{ 'pp-segmented__btn--active': billStatusFilter === opt.value }"
            @click="billStatusFilter = opt.value"
          >
            {{ opt.label }}
          </button>
        </div>
      </div>

      <q-btn
        v-if="filteredRows.length"
        flat
        dense
        no-caps
        size="sm"
        color="primary"
        :icon="allStoresExpanded ? 'ph ph-arrows-in-line-vertical' : 'ph ph-arrows-out-line-vertical'"
        :label="allStoresExpanded ? 'Collapse all' : 'Expand all'"
        @click="toggleAllStores"
      />
    </div>

    <!-- Cardless Git-Tree Table -->
    <div class="col column no-wrap overflow-hidden pp-store-tree-container">
      <!-- Column Header -->
      <div class="pp-tree-grid pp-tree-header flex-shrink-0">
        <div class="pp-tree-grid__label">Store / Bill</div>
        <div class="pp-tree-grid__num">Total</div>
        <div class="pp-tree-grid__num">Paid</div>
        <div class="pp-tree-grid__num">Due</div>
        <div class="pp-tree-grid__action" />
      </div>

      <div v-if="storeListQuery.isPending.value" class="q-pa-md">
        <TfSkeletonRows :rows="6" :cols="1" />
      </div>

      <div v-else-if="!filteredRows.length" class="q-pa-lg">
        <TfEmptyState
          title="No store bills yet"
          message="Stores with proxy purchase AP bills will appear here."
          icon="ph ph-storefront"
        />
      </div>

      <div v-else class="col scroll pp-store-tree-body">
        <div
          v-for="row in filteredRows"
          :key="row.row_key"
          class="pp-store-branch"
        >
          <!-- Level 1: Store Root Node -->
          <div
            class="pp-tree-grid pp-store-root cursor-pointer"
            :class="{ 'pp-store-root--expanded': isStoreExpanded(row.row_key) }"
            @click="toggleStore(row.row_key)"
          >
            <div class="pp-tree-grid__label row items-center no-wrap q-gutter-x-xs min-w-0">
              <span class="pp-git-node pp-git-node--store shrink-0" />
              <q-icon
                :name="isStoreExpanded(row.row_key) ? 'ph ph-caret-down' : 'ph ph-caret-right'"
                size="14px"
                class="text-grey-7 shrink-0"
              />
              <span class="text-body2 text-weight-bold ellipsis">{{ row.store_host }}</span>
              <span class="pp-ccy-pill shrink-0">{{ row.currency_code }}</span>
              <span class="text-caption text-grey-6 shrink-0">
                {{ row.bill_count }} {{ row.bill_count === 1 ? 'bill' : 'bills' }}
              </span>
              <span
                v-if="row.paid_in_period > 0"
                class="text-caption text-positive font-mono shrink-0 gt-xs"
              >
                · {{ periodLabel }}: {{ fmtNum(row.paid_in_period) }}
              </span>
            </div>

            <div class="pp-tree-grid__num font-mono text-weight-bold">
              {{ fmtNum(row.total_order_value) }}
            </div>
            <div class="pp-tree-grid__num font-mono text-positive text-weight-medium">
              {{ fmtNum(row.total_paid) }}
            </div>
            <div
              class="pp-tree-grid__num font-mono"
              :class="row.total_due > 0 ? 'text-negative text-weight-bold' : 'text-grey-6'"
            >
              {{ fmtNum(row.total_due) }}
            </div>
            <div class="pp-tree-grid__action">
              <q-btn
                size="xs"
                flat
                round
                dense
                icon="ph ph-arrow-square-out"
                class="pp-row-hover-action"
                aria-label="Open store detail page"
                @click.stop="openStoreDetail(row)"
              >
                <q-tooltip>Open store report page</q-tooltip>
              </q-btn>
            </div>
          </div>

          <!-- Level 2: Bills Branch -->
          <PpStoreReportBillsBranch
            v-if="isStoreExpanded(row.row_key) && tenantId != null"
            :tenant-id="tenantId"
            :store-host="row.store_host"
            :currency-code="row.currency_code"
            :status-filter="billStatusFilter"
          />
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed, ref } from 'vue';
import { useRouter } from 'vue-router';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppBillsRepository, type PpStoreReportRow } from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';
import type { ReportPeriodMode } from './PpReportListShell.vue';
import PpStoreReportBillsBranch, {
  type StoreBillStatusFilter,
} from './PpStoreReportBillsBranch.vue';

const router = useRouter();
const authStore = useAuthStore();
const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

const now = new Date();
const search = ref('');
const billStatusFilter = ref<StoreBillStatusFilter>('all');
const periodMode = ref<ReportPeriodMode>('month');
const periodMonth = ref(`${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`);
const periodYear = ref(now.getFullYear());
const expandedStores = ref<Record<string, boolean>>({});

const billStatusOptions: { label: string; value: StoreBillStatusFilter }[] = [
  { label: 'All bills', value: 'all' },
  { label: 'Due', value: 'due' },
  { label: 'Paid', value: 'paid' },
  { label: 'Draft', value: 'draft' },
];

const yearOptions = computed(() => {
  const current = new Date().getFullYear();
  return [current, current - 1, current - 2, current - 3];
});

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

const isStoreExpanded = (rowKey: string) => Boolean(expandedStores.value[rowKey]);

const allStoresExpanded = computed(
  () =>
    filteredRows.value.length > 0 &&
    filteredRows.value.every((r) => Boolean(expandedStores.value[r.row_key])),
);

const toggleStore = (rowKey: string) => {
  expandedStores.value = {
    ...expandedStores.value,
    [rowKey]: !expandedStores.value[rowKey],
  };
};

const toggleAllStores = () => {
  const next = !allStoresExpanded.value;
  const updated: Record<string, boolean> = { ...expandedStores.value };
  for (const row of filteredRows.value) {
    updated[row.row_key] = next;
  }
  expandedStores.value = updated;
};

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

const openStoreDetail = (row: PpStoreReportRow) => {
  void router.push({
    name: 'proxy-purchase-store-report-detail-page',
    params: { storeHost: row.store_host },
  });
};
</script>

<style scoped>
.report-shell {
  gap: 8px;
  min-width: 0;
  min-height: 0;
}

.pp-scope-pill {
  font-size: 11px;
  font-weight: 500;
  padding: 2px 8px;
  border-radius: 999px;
  background: #f1f5f9;
  border: 1px solid #cbd5e1;
  color: #475569;
}

:global(body.body--dark) .pp-scope-pill {
  background: #1e293b;
  border-color: #334155;
  color: #cbd5e1;
}

.pp-inline-summary {
  padding: 4px 10px;
  border-radius: 6px;
  background: #f8fafc;
  border: 1px solid #e2e8f0;
}

:global(body.body--dark) .pp-inline-summary {
  background: #1e293b;
  border-color: #334155;
}

.pp-segmented {
  display: inline-flex;
  align-items: center;
  padding: 2px;
  border-radius: 6px;
  background: #f1f5f9;
  border: 1px solid #e2e8f0;
  gap: 2px;
}

:global(body.body--dark) .pp-segmented {
  background: #0f172a;
  border-color: #334155;
}

.pp-segmented__btn {
  border: none;
  background: transparent;
  color: #475569;
  font-size: 12px;
  font-weight: 500;
  padding: 4px 10px;
  border-radius: 4px;
  cursor: pointer;
  transition: background-color 0.12s ease, color 0.12s ease;
}

:global(body.body--dark) .pp-segmented__btn {
  color: #94a3b8;
}

.pp-segmented__btn:hover {
  color: #0f172a;
}

:global(body.body--dark) .pp-segmented__btn:hover {
  color: #f8fafc;
}

.pp-segmented__btn--active {
  font-weight: 600;
  background: #2563eb;
  color: #ffffff;
}

.pp-segmented__btn--active:hover {
  color: #ffffff;
}

.pp-store-tree-container {
  border: 1px solid #e2e8f0;
  border-radius: 6px;
}

:global(body.body--dark) .pp-store-tree-container {
  border-color: #334155;
}

.pp-store-tree-body {
  padding: 4px 8px 8px;
}

.pp-store-branch {
  border-bottom: 1px solid #f1f5f9;
  padding: 2px 0;
}

:global(body.body--dark) .pp-store-branch {
  border-bottom-color: #1e293b;
}

.pp-store-branch:last-child {
  border-bottom: none;
}

:deep(.pp-tree-grid) {
  display: grid;
  grid-template-columns: minmax(260px, 1fr) 108px 104px 104px 30px;
  align-items: center;
  gap: 10px;
}

:deep(.pp-tree-grid__label) {
  min-width: 0;
}

:deep(.pp-tree-grid__num) {
  text-align: right;
  font-size: 13px;
  white-space: nowrap;
}

:deep(.pp-tree-grid__action) {
  display: flex;
  justify-content: flex-end;
}

:deep(.pp-row-hover-action) {
  opacity: 0;
  transition: opacity 0.12s ease;
}

.pp-tree-header {
  padding: 7px 16px 7px 14px;
  font-size: 11px;
  font-weight: 600;
  text-transform: uppercase;
  letter-spacing: 0.04em;
  color: #64748b;
  background: #f8fafc;
  border-bottom: 1px solid #e2e8f0;
}

:global(body.body--dark) .pp-tree-header {
  color: #94a3b8;
  background: #1e293b;
  border-bottom-color: #334155;
}

.pp-store-root {
  min-height: 40px;
  padding: 5px 8px 5px 6px;
  border-radius: 5px;
  transition: background-color 0.12s ease;
}

.pp-store-root:hover {
  background: #f8fafc;
}

:global(body.body--dark) .pp-store-root:hover {
  background: #1e293b;
}

.pp-store-root:hover :deep(.pp-row-hover-action) {
  opacity: 1;
}

.pp-store-root--expanded {
  background: #eff6ff;
}

:global(body.body--dark) .pp-store-root--expanded {
  background: #172554;
}

.pp-git-node--store {
  width: 10px;
  height: 10px;
  border-radius: 50%;
  background: #2563eb;
  display: inline-block;
}

.pp-ccy-pill {
  font-size: 10.5px;
  font-weight: 600;
  font-family: monospace;
  padding: 1px 6px;
  border-radius: 4px;
  background: #dbeafe;
  color: #1d4ed8;
}

:global(body.body--dark) .pp-ccy-pill {
  background: #1e3a8a;
  color: #bfdbfe;
}
</style>
