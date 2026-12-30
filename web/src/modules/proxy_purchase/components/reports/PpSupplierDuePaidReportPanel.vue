<template>
  <div class="column no-wrap full-width full-height supplier-report">
    <!-- Row 1: Title, Inline Summary & Period Controls -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <div class="row items-center q-gutter-sm wrap">
        <div class="row items-center q-gutter-xs">
          <span class="text-subtitle1 text-weight-bold">Supplier Due & Paid</span>
          <span class="pp-pill">All Supplier AP bills</span>
        </div>

        <div
          v-for="ccy in currencyTotals"
          :key="ccy.currency_code"
          class="row items-center q-gutter-x-sm wrap pp-summary-strip"
        >
          <span class="pp-ccy-pill">{{ ccy.currency_code }}</span>
          <span class="text-caption">
            Billed <strong class="font-mono text-body2">{{ fmtNum(ccy.total_billed) }}</strong>
          </span>
          <span class="text-caption text-positive">
            Paid <strong class="font-mono">{{ fmtNum(ccy.total_paid) }}</strong>
          </span>
          <span
            class="text-caption"
            :class="ccy.total_due > 0 ? 'text-negative' : 'pp-muted'"
          >
            Due <strong class="font-mono">{{ fmtNum(ccy.total_due) }}</strong>
          </span>
          <span v-if="ccy.draft_amount > 0" class="text-caption pp-muted">
            Draft <strong class="font-mono">{{ fmtNum(ccy.draft_amount) }}</strong>
          </span>
          <span class="text-caption pp-muted">
            {{ periodLabel }}:
            <strong class="font-mono text-positive">{{ fmtNum(ccy.paid_in_period) }}</strong>
          </span>
        </div>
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
          hide-bottom-space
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
          hide-bottom-space
          aria-label="Select year"
          style="width: 96px"
        />
      </div>
    </div>

    <!-- Row 2: Search, Status Filter & Expand All -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <div class="row items-center q-gutter-sm wrap">
        <q-input
          v-model="search"
          dense
          outlined
          hide-bottom-space
          clearable
          debounce="250"
          placeholder="Search supplier name or currency..."
          style="min-width: 240px"
        >
          <template #prepend>
            <q-icon name="ph ph-magnifying-glass" />
          </template>
        </q-input>

        <div class="pp-segmented" role="group" aria-label="Filter bills by status">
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

      <TfBtn
        v-if="filteredSuppliers.length"
        variant="tertiary"
        size="sm"
        :icon="allExpanded ? 'ph ph-arrows-in-line-vertical' : 'ph ph-arrows-out-line-vertical'"
        :label="allExpanded ? 'Collapse all' : 'Expand all'"
        @click="toggleAll"
      />
    </div>

    <!-- Cardless Git-Tree Table -->
    <div class="col column no-wrap overflow-hidden pp-tree-container">
      <div class="pp-tree-grid pp-tree-header flex-shrink-0">
        <div class="pp-tree-grid__label">Supplier / AP Bill</div>
        <div class="pp-tree-grid__meta">Store · Date</div>
        <div class="pp-tree-grid__num">Total</div>
        <div class="pp-tree-grid__num">Paid</div>
        <div class="pp-tree-grid__num">Due</div>
        <div class="pp-tree-grid__action" />
      </div>

      <div v-if="supplierListQuery.isPending.value" class="q-pa-md">
        <TfSkeletonRows :rows="5" :cols="1" />
      </div>

      <div v-else-if="supplierListQuery.isError.value" class="q-pa-lg">
        <TfEmptyState
          title="Failed to load supplier report"
          message="Could not fetch supplier AP bills. Please try again."
          icon="ph ph-warning"
        />
      </div>

      <div v-else-if="!filteredSuppliers.length" class="q-pa-lg">
        <TfEmptyState
          title="No supplier AP bills yet"
          message="Suppliers with proxy purchase AP bills will appear here."
          icon="ph ph-buildings"
        />
      </div>

      <div v-else class="col scroll pp-tree-body">
        <div
          v-for="supplier in filteredSuppliers"
          :key="supplier.row_key"
          class="pp-branch"
        >
          <!-- Level 1: Supplier Root -->
          <div
            class="pp-tree-grid pp-tree-root cursor-pointer"
            :class="{ 'pp-tree-root--expanded': isExpanded(supplier.row_key) }"
            @click="toggleSupplier(supplier.row_key)"
          >
            <div class="pp-tree-grid__label row items-center no-wrap q-gutter-x-xs min-w-0">
              <span class="pp-git-node pp-git-node--root shrink-0" />
              <q-icon
                :name="isExpanded(supplier.row_key) ? 'ph ph-caret-down' : 'ph ph-caret-right'"
                size="14px"
                class="pp-muted shrink-0"
              />
              <span class="text-body2 text-weight-bold ellipsis">
                {{ supplier.supplier_name }}
              </span>
              <span class="pp-ccy-pill shrink-0">{{ supplier.currency_code }}</span>
              <span class="text-caption pp-muted shrink-0">
                {{ supplier.bill_count }} {{ supplier.bill_count === 1 ? 'bill' : 'bills' }}
              </span>
              <span v-if="supplier.draft_amount > 0" class="pp-draft-pill shrink-0 gt-xs">
                Draft {{ fmtNum(supplier.draft_amount) }}
              </span>
              <span
                v-if="supplier.paid_in_period > 0"
                class="text-caption text-positive font-mono shrink-0 gt-xs"
              >
                · {{ periodLabel }}: {{ fmtNum(supplier.paid_in_period) }}
              </span>
            </div>

            <div class="pp-tree-grid__meta text-caption pp-muted pp-nowrap">
              Items {{ fmtNum(supplier.items_total) }}
              <span v-if="supplier.extras_total > 0"> · +{{ fmtNum(supplier.extras_total) }} extras</span>
            </div>
            <div class="pp-tree-grid__num font-mono text-weight-bold">
              {{ fmtNum(supplier.total_billed) }}
            </div>
            <div
              class="pp-tree-grid__num font-mono"
              :class="supplier.total_paid > 0 ? 'text-positive text-weight-medium' : 'pp-muted-faint'"
            >
              {{ supplier.total_paid > 0 ? fmtNum(supplier.total_paid) : '—' }}
            </div>
            <div
              class="pp-tree-grid__num font-mono"
              :class="supplier.total_due > 0 ? 'text-negative text-weight-bold' : 'pp-muted-faint'"
            >
              {{ supplier.total_due > 0 ? fmtNum(supplier.total_due) : '—' }}
            </div>
            <div class="pp-tree-grid__action">
              <TfBtn
                variant="icon"
                size="sm"
                icon="ph ph-info"
                aria-label="Supplier bill counts"
                @click.stop="notifySupplierSummary(supplier)"
              >
                <q-tooltip>
                  Open due bills: {{ supplier.open_bill_count }} · Draft bills: {{ supplier.draft_bill_count }}
                </q-tooltip>
              </TfBtn>
            </div>
          </div>

          <!-- Level 2: Expanded Supplier AP Bills -->
          <PpSupplierReportBillsBranch
            v-if="isExpanded(supplier.row_key) && tenantId != null"
            :tenant-id="tenantId"
            :supplier-group-id="supplier.pp_supplier_group_id"
            :supplier-name="supplier.supplier_name"
            :currency-code="supplier.currency_code"
            :status-filter="billStatusFilter"
            :search="search"
          />
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import '../../styles/ppReportTree.css';
import { useQuery } from '@tanstack/vue-query';
import { computed, ref } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import { useNotify } from 'src/composables/useNotify';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  ppBillsRepository,
  type PpSupplierReportRow,
} from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';
import type { ReportPeriodMode } from './PpReportListShell.vue';
import PpSupplierReportBillsBranch, {
  type SupplierBillStatusFilter,
} from './PpSupplierReportBillsBranch.vue';

const authStore = useAuthStore();
const notify = useNotify();
const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

const now = new Date();
const search = ref('');
const billStatusFilter = ref<SupplierBillStatusFilter>('all');
const periodMode = ref<ReportPeriodMode>('month');
const periodMonth = ref(`${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`);
const periodYear = ref(now.getFullYear());
const expandedSuppliers = ref<Record<string, boolean>>({});

const yearOptions = computed(() => {
  const current = now.getFullYear();
  return [current, current - 1, current - 2, current - 3];
});

const billStatusOptions: { label: string; value: SupplierBillStatusFilter }[] = [
  { label: 'All bills', value: 'all' },
  { label: 'Due', value: 'due' },
  { label: 'Paid', value: 'paid' },
  { label: 'Draft', value: 'draft' },
];

const periodLabel = computed(() =>
  periodMode.value === 'month' ? periodMonth.value : String(periodYear.value),
);

const supplierListQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.supplierReportList(
      tenantId.value,
      periodMode.value,
      periodMonth.value,
      periodYear.value,
    ),
  ),
  queryFn: () =>
    ppBillsRepository.getSupplierReportList(tenantId.value!, {
      periodMode: periodMode.value,
      periodMonth: periodMonth.value,
      periodYear: periodYear.value,
    }),
  enabled: computed(() => tenantId.value != null),
});

const rows = computed(() => supplierListQuery.data.value ?? []);

const filteredSuppliers = computed(() => {
  const q = search.value.trim().toLowerCase();
  return rows.value.filter((s) => {
    if (billStatusFilter.value === 'due' && s.open_bill_count <= 0) return false;
    if (billStatusFilter.value === 'draft' && s.draft_bill_count <= 0) return false;
    if (
      billStatusFilter.value === 'paid' &&
      s.bill_count - s.open_bill_count - s.draft_bill_count <= 0
    ) {
      return false;
    }
    if (!q) return true;
    return (
      s.supplier_name.toLowerCase().includes(q) ||
      s.currency_code.toLowerCase().includes(q)
    );
  });
});

const currencyTotals = computed(() => {
  const byCcy = new Map<
    string,
    {
      currency_code: string;
      total_billed: number;
      total_paid: number;
      total_due: number;
      draft_amount: number;
      paid_in_period: number;
    }
  >();
  for (const s of rows.value) {
    const entry = byCcy.get(s.currency_code) ?? {
      currency_code: s.currency_code,
      total_billed: 0,
      total_paid: 0,
      total_due: 0,
      draft_amount: 0,
      paid_in_period: 0,
    };
    entry.total_billed += s.total_billed;
    entry.total_paid += s.total_paid;
    entry.total_due += s.total_due;
    entry.draft_amount += s.draft_amount;
    entry.paid_in_period += s.paid_in_period;
    byCcy.set(s.currency_code, entry);
  }
  return Array.from(byCcy.values());
});

const isExpanded = (key: string) => Boolean(expandedSuppliers.value[key]);

const allExpanded = computed(
  () =>
    filteredSuppliers.value.length > 0 &&
    filteredSuppliers.value.every((s) => Boolean(expandedSuppliers.value[s.row_key])),
);

const toggleSupplier = (key: string) => {
  expandedSuppliers.value = {
    ...expandedSuppliers.value,
    [key]: !expandedSuppliers.value[key],
  };
};

const toggleAll = () => {
  const next = !allExpanded.value;
  const updated: Record<string, boolean> = { ...expandedSuppliers.value };
  for (const s of filteredSuppliers.value) {
    updated[s.row_key] = next;
  }
  expandedSuppliers.value = updated;
};

const fmtNum = (val: number): string =>
  val.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

const notifySupplierSummary = (supplier: PpSupplierReportRow) => {
  notify.info(
    `${supplier.supplier_name}: ${supplier.bill_count} bills (${supplier.open_bill_count} open due, ${supplier.draft_bill_count} draft)`,
  );
};
</script>

<style scoped>
.supplier-report {
  gap: 10px;
  min-width: 0;
  min-height: 0;
}

:deep(.pp-tree-grid) {
  display: grid;
  grid-template-columns: minmax(250px, 1.3fr) minmax(170px, 0.9fr) 104px 104px 104px 32px;
  align-items: center;
  gap: 12px;
}

:deep(.pp-tree-grid__label),
:deep(.pp-tree-grid__meta) {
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
</style>
