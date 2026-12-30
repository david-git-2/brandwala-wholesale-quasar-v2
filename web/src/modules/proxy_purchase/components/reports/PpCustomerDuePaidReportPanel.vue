<template>
  <div class="column no-wrap full-width full-height customer-report">
    <!-- Row 1: Title, Inline Summary & Period Controls -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <div class="row items-center q-gutter-sm wrap">
        <div class="row items-center q-gutter-xs">
          <span class="text-subtitle1 text-weight-bold">Customer &amp; AR Bills</span>
          <span class="pp-pill">All Customer AR bills</span>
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
          placeholder="Search customer name or currency..."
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
        v-if="filteredCustomers.length"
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
        <div class="pp-tree-grid__label">Customer / AR Bill</div>
        <div class="pp-tree-grid__meta">Scope · Date</div>
        <div class="pp-tree-grid__num">Total</div>
        <div class="pp-tree-grid__num">Paid</div>
        <div class="pp-tree-grid__num">Due</div>
        <div class="pp-tree-grid__action" />
      </div>

      <div v-if="customerListQuery.isPending.value" class="q-pa-md">
        <TfSkeletonRows :rows="5" :cols="1" />
      </div>

      <div v-else-if="customerListQuery.isError.value" class="q-pa-lg">
        <TfEmptyState
          title="Failed to load customer report"
          message="Could not fetch customer AR bills. Please try again."
          icon="ph ph-warning"
        />
      </div>

      <div v-else-if="!filteredCustomers.length" class="q-pa-lg">
        <TfEmptyState
          title="No customer AR bills yet"
          message="Customers with proxy purchase AR bills will appear here."
          icon="ph ph-users"
        />
      </div>

      <div v-else class="col scroll pp-tree-body">
        <div
          v-for="customer in filteredCustomers"
          :key="customer.row_key"
          class="pp-branch"
        >
          <!-- Level 1: Customer Root -->
          <div
            class="pp-tree-grid pp-tree-root cursor-pointer"
            :class="{ 'pp-tree-root--expanded': isExpanded(customer.row_key) }"
            @click="toggleCustomer(customer.row_key)"
          >
            <div class="pp-tree-grid__label row items-center no-wrap q-gutter-x-xs min-w-0">
              <span class="pp-git-node pp-git-node--root shrink-0" />
              <q-icon
                :name="isExpanded(customer.row_key) ? 'ph ph-caret-down' : 'ph ph-caret-right'"
                size="14px"
                class="pp-muted shrink-0"
              />
              <span class="text-body2 text-weight-bold ellipsis">
                {{ customer.customer_name }}
              </span>
              <span class="pp-ccy-pill shrink-0">{{ customer.currency_code }}</span>
              <span class="text-caption pp-muted shrink-0">
                {{ customer.bill_count }} {{ customer.bill_count === 1 ? 'bill' : 'bills' }}
              </span>
              <span v-if="customer.draft_amount > 0" class="pp-draft-pill shrink-0 gt-xs">
                Draft {{ fmtNum(customer.draft_amount) }}
              </span>
              <span
                v-if="customer.paid_in_period > 0"
                class="text-caption text-positive font-mono shrink-0 gt-xs"
              >
                · {{ periodLabel }}: {{ fmtNum(customer.paid_in_period) }}
              </span>
            </div>

            <div class="pp-tree-grid__meta text-caption pp-muted pp-nowrap">
              Items {{ fmtNum(customer.items_total) }}
              <span v-if="customer.store_charges_total > 0">
                · Store {{ fmtNum(customer.store_charges_total) }}
              </span>
              <span v-if="customer.cargo_total > 0">
                · Cargo {{ fmtNum(customer.cargo_total) }}
              </span>
            </div>
            <div class="pp-tree-grid__num font-mono text-weight-bold">
              {{ fmtNum(customer.total_billed) }}
            </div>
            <div
              class="pp-tree-grid__num font-mono"
              :class="customer.total_paid > 0 ? 'text-positive text-weight-medium' : 'pp-muted-faint'"
            >
              {{ customer.total_paid > 0 ? fmtNum(customer.total_paid) : '—' }}
            </div>
            <div
              class="pp-tree-grid__num font-mono"
              :class="customer.total_due > 0 ? 'text-negative text-weight-bold' : 'pp-muted-faint'"
            >
              {{ customer.total_due > 0 ? fmtNum(customer.total_due) : '—' }}
            </div>
            <div class="pp-tree-grid__action">
              <TfBtn
                variant="icon"
                size="sm"
                icon="ph ph-info"
                aria-label="Customer bill counts"
                @click.stop="notifyCustomerSummary(customer)"
              >
                <q-tooltip>
                  Open due bills: {{ customer.open_bill_count }} · Draft bills: {{ customer.draft_bill_count }}
                </q-tooltip>
              </TfBtn>
            </div>
          </div>

          <!-- Level 2: Expanded Customer AR Bills -->
          <PpCustomerReportBillsBranch
            v-if="isExpanded(customer.row_key) && tenantId != null"
            :tenant-id="tenantId"
            :customer-group-id="customer.pp_customer_group_id"
            :customer-name="customer.customer_name"
            :currency-code="customer.currency_code"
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
  type PpCustomerReportRow,
} from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';
import PpCustomerReportBillsBranch, {
  type CustomerBillStatusFilter,
} from './PpCustomerReportBillsBranch.vue';
import type { ReportPeriodMode } from './PpReportListShell.vue';

const authStore = useAuthStore();
const notify = useNotify();
const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

const now = new Date();
const search = ref('');
const billStatusFilter = ref<CustomerBillStatusFilter>('all');
const periodMode = ref<ReportPeriodMode>('month');
const periodMonth = ref(`${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`);
const periodYear = ref(now.getFullYear());
const expandedCustomers = ref<Record<string, boolean>>({});

const yearOptions = computed(() => {
  const current = now.getFullYear();
  return [current, current - 1, current - 2, current - 3];
});

const billStatusOptions: { label: string; value: CustomerBillStatusFilter }[] = [
  { label: 'All bills', value: 'all' },
  { label: 'Due', value: 'due' },
  { label: 'Paid', value: 'paid' },
  { label: 'Draft', value: 'draft' },
];

const periodLabel = computed(() =>
  periodMode.value === 'month' ? periodMonth.value : String(periodYear.value),
);

const customerListQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.customerReportList(
      tenantId.value,
      periodMode.value,
      periodMonth.value,
      periodYear.value,
    ),
  ),
  queryFn: () =>
    ppBillsRepository.getCustomerReportList(tenantId.value!, {
      periodMode: periodMode.value,
      periodMonth: periodMonth.value,
      periodYear: periodYear.value,
    }),
  enabled: computed(() => tenantId.value != null),
});

const rows = computed(() => customerListQuery.data.value ?? []);

const filteredCustomers = computed(() => {
  const q = search.value.trim().toLowerCase();
  return rows.value.filter((c) => {
    if (billStatusFilter.value === 'due' && c.open_bill_count <= 0) return false;
    if (billStatusFilter.value === 'draft' && c.draft_bill_count <= 0) return false;
    if (
      billStatusFilter.value === 'paid' &&
      c.bill_count - c.open_bill_count - c.draft_bill_count <= 0
    ) {
      return false;
    }
    if (!q) return true;
    return (
      c.customer_name.toLowerCase().includes(q) ||
      c.currency_code.toLowerCase().includes(q)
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
  for (const c of rows.value) {
    const entry = byCcy.get(c.currency_code) ?? {
      currency_code: c.currency_code,
      total_billed: 0,
      total_paid: 0,
      total_due: 0,
      draft_amount: 0,
      paid_in_period: 0,
    };
    entry.total_billed += c.total_billed;
    entry.total_paid += c.total_paid;
    entry.total_due += c.total_due;
    entry.draft_amount += c.draft_amount;
    entry.paid_in_period += c.paid_in_period;
    byCcy.set(c.currency_code, entry);
  }
  return Array.from(byCcy.values());
});

const isExpanded = (key: string) => Boolean(expandedCustomers.value[key]);

const allExpanded = computed(
  () =>
    filteredCustomers.value.length > 0 &&
    filteredCustomers.value.every((c) => Boolean(expandedCustomers.value[c.row_key])),
);

const toggleCustomer = (key: string) => {
  expandedCustomers.value = {
    ...expandedCustomers.value,
    [key]: !expandedCustomers.value[key],
  };
};

const toggleAll = () => {
  const next = !allExpanded.value;
  const updated: Record<string, boolean> = { ...expandedCustomers.value };
  for (const c of filteredCustomers.value) {
    updated[c.row_key] = next;
  }
  expandedCustomers.value = updated;
};

const fmtNum = (val: number): string =>
  val.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

const notifyCustomerSummary = (customer: PpCustomerReportRow) => {
  notify.info(
    `${customer.customer_name}: ${customer.bill_count} bills (${customer.open_bill_count} open due, ${customer.draft_bill_count} draft)`,
  );
};
</script>

<style scoped>
.customer-report {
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
