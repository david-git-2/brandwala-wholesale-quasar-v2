<template>
  <div class="column no-wrap full-width full-height cargo-report">
    <!-- Row 1: Title, Inline Summary & Period Controls -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <div class="row items-center q-gutter-sm wrap">
        <div class="row items-center q-gutter-xs">
          <span class="text-subtitle1 text-weight-bold">Cargo Due & Paid</span>
          <span class="pp-pill">All Cargo AP bills</span>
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
          <span class="text-caption pp-muted">
            {{ periodLabel }}:
            <strong class="font-mono text-positive">{{ fmtNum(ccy.paid_in_period) }}</strong>
          </span>
        </div>

        <span v-if="rows.length" class="text-caption pp-muted font-mono">
          Margin (BDT):
          <strong :class="totalMarginBdt >= 0 ? 'text-positive' : 'text-negative'">
            {{ totalMarginBdt >= 0 ? '+' : '' }}{{ fmtBdt(totalMarginBdt) }}
          </strong>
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

        <q-select
          v-if="periodMode === 'month'"
          v-model="periodMonth"
          :options="monthOptions"
          dense
          outlined
          hide-bottom-space
          aria-label="Select month"
          style="width: 124px"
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
          placeholder="Search cargo partner or currency..."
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
        v-if="filteredPartners.length"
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
        <div class="pp-tree-grid__label">Cargo Partner / Shipment Bill</div>
        <div class="pp-tree-grid__num">Weight (kg)</div>
        <div class="pp-tree-grid__num">Total</div>
        <div class="pp-tree-grid__num">Paid</div>
        <div class="pp-tree-grid__num">Due</div>
        <div class="pp-tree-grid__action" />
      </div>

      <div v-if="cargoListQuery.isPending.value" class="q-pa-md">
        <TfSkeletonRows :rows="5" :cols="1" />
      </div>

      <div v-else-if="cargoListQuery.isError.value" class="q-pa-lg">
        <TfEmptyState
          title="Failed to load cargo report"
          message="Could not fetch cargo AP bills. Please try again."
          icon="ph ph-warning"
        />
      </div>

      <div v-else-if="!filteredPartners.length" class="q-pa-lg">
        <TfEmptyState
          title="No cargo AP bills yet"
          message="Cargo partners with proxy purchase cargo AP bills will appear here."
          icon="ph ph-truck"
        />
      </div>

      <div v-else class="col scroll pp-tree-body">
        <div
          v-for="partner in filteredPartners"
          :key="partner.row_key"
          class="pp-branch"
        >
          <!-- Level 1: Cargo Partner Root -->
          <div
            class="pp-tree-grid pp-partner-root cursor-pointer"
            :class="{ 'pp-partner-root--expanded': isExpanded(partner.row_key) }"
            @click="togglePartner(partner.row_key)"
          >
            <div class="pp-tree-grid__label row items-center no-wrap q-gutter-x-xs min-w-0">
              <span class="pp-git-node pp-git-node--partner shrink-0" />
              <q-icon
                :name="isExpanded(partner.row_key) ? 'ph ph-caret-down' : 'ph ph-caret-right'"
                size="14px"
                class="pp-muted shrink-0"
              />
              <span class="text-body2 text-weight-bold ellipsis">
                {{ partner.cargo_partner_name }}
              </span>
              <span class="pp-ccy-pill shrink-0">{{ partner.currency_code }}</span>
              <span class="text-caption pp-muted shrink-0">
                {{ partner.bill_count }} {{ partner.bill_count === 1 ? 'bill' : 'bills' }}
              </span>
              <span
                v-if="partner.claim_debit_balance > 0"
                class="pp-claim-pill shrink-0"
              >
                Claim credit {{ fmtNum(partner.claim_debit_balance) }}
                <q-tooltip>Open cargo claim debit balance available to offset future AP bills</q-tooltip>
              </span>
              <span
                v-if="partner.paid_in_period > 0"
                class="text-caption text-positive font-mono shrink-0 gt-xs"
              >
                · {{ periodLabel }}: {{ fmtNum(partner.paid_in_period) }}
              </span>
            </div>

            <div class="pp-tree-grid__num font-mono">
              <span>{{ fmtNum(partner.shipped_weight_kg) }}</span>
              <span v-if="partner.billed_weight_kg > 0" class="text-caption pp-muted q-ml-xs gt-sm">
                / {{ fmtNum(partner.billed_weight_kg) }}
                <q-tooltip>Shipped kg / AR Billed kg</q-tooltip>
              </span>
            </div>
            <div class="pp-tree-grid__num font-mono text-weight-bold">
              {{ fmtNum(partner.total_billed) }}
            </div>
            <div class="pp-tree-grid__num font-mono text-positive text-weight-medium">
              {{ fmtNum(partner.total_paid) }}
            </div>
            <div
              class="pp-tree-grid__num font-mono"
              :class="partner.total_due > 0 ? 'text-negative text-weight-bold' : 'pp-muted'"
            >
              {{ fmtNum(partner.total_due) }}
            </div>
            <div class="pp-tree-grid__action">
              <TfBtn
                variant="icon"
                size="sm"
                icon="ph ph-info"
                aria-label="Partner margin summary"
                @click.stop="notifyPartnerMargin(partner)"
              >
                <q-tooltip>
                  AP Cargo: BDT {{ fmtBdt(partner.ap_cargo_bdt) }} · AR Cargo: BDT {{ fmtBdt(partner.ar_cargo_bdt) }}
                </q-tooltip>
              </TfBtn>
            </div>
          </div>

          <!-- Level 2: Expanded Cargo AP Bills -->
          <PpCargoReportBillsBranch
            v-if="isExpanded(partner.row_key) && tenantId != null"
            :tenant-id="tenantId"
            :cargo-group-id="partner.pp_cargo_group_id"
            :cargo-partner-name="partner.cargo_partner_name"
            :currency-code="partner.currency_code"
            :status-filter="billStatusFilter"
            :search="search"
          />
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed, ref } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import { useNotify } from 'src/composables/useNotify';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppBillsRepository, type PpCargoReportRow } from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';
import PpCargoReportBillsBranch, {
  type CargoBillStatusFilter,
} from './PpCargoReportBillsBranch.vue';
import type { ReportPeriodMode } from './PpReportListShell.vue';

const authStore = useAuthStore();
const notify = useNotify();
const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

const now = new Date();
const search = ref('');
const billStatusFilter = ref<CargoBillStatusFilter>('all');
const periodMode = ref<ReportPeriodMode>('month');
const periodMonth = ref(`${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`);
const periodYear = ref(now.getFullYear());
const expandedPartners = ref<Record<string, boolean>>({});

const monthOptions = computed(() => {
  const opts: string[] = [];
  const d = new Date(now.getFullYear(), now.getMonth(), 1);
  for (let i = 0; i < 18; i += 1) {
    opts.push(`${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`);
    d.setMonth(d.getMonth() - 1);
  }
  return opts;
});

const yearOptions = computed(() => {
  const current = now.getFullYear();
  return [current, current - 1, current - 2, current - 3];
});

const billStatusOptions: { label: string; value: CargoBillStatusFilter }[] = [
  { label: 'All bills', value: 'all' },
  { label: 'Due', value: 'due' },
  { label: 'Paid', value: 'paid' },
  { label: 'Draft', value: 'draft' },
];

const periodLabel = computed(() =>
  periodMode.value === 'month' ? periodMonth.value : String(periodYear.value),
);

const cargoListQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.cargoReportList(
      tenantId.value,
      periodMode.value,
      periodMonth.value,
      periodYear.value,
    ),
  ),
  queryFn: () =>
    ppBillsRepository.getCargoReportList(tenantId.value!, {
      periodMode: periodMode.value,
      periodMonth: periodMonth.value,
      periodYear: periodYear.value,
    }),
  enabled: computed(() => tenantId.value != null),
});

const rows = computed(() => cargoListQuery.data.value ?? []);

const filteredPartners = computed(() => {
  const q = search.value.trim().toLowerCase();
  return rows.value.filter((p) => {
    if (billStatusFilter.value === 'due' && p.open_bill_count <= 0) return false;
    if (billStatusFilter.value === 'draft' && p.draft_bill_count <= 0) return false;
    if (billStatusFilter.value === 'paid' && p.bill_count - p.open_bill_count - p.draft_bill_count <= 0) {
      return false;
    }
    if (!q) return true;
    return (
      p.cargo_partner_name.toLowerCase().includes(q) ||
      p.currency_code.toLowerCase().includes(q)
    );
  });
});

const currencyTotals = computed(() => {
  const byCcy = new Map<
    string,
    { currency_code: string; total_billed: number; total_paid: number; total_due: number; paid_in_period: number }
  >();
  for (const p of rows.value) {
    const entry = byCcy.get(p.currency_code) ?? {
      currency_code: p.currency_code,
      total_billed: 0,
      total_paid: 0,
      total_due: 0,
      paid_in_period: 0,
    };
    entry.total_billed += p.total_billed;
    entry.total_paid += p.total_paid;
    entry.total_due += p.total_due;
    entry.paid_in_period += p.paid_in_period;
    byCcy.set(p.currency_code, entry);
  }
  return Array.from(byCcy.values());
});

const totalMarginBdt = computed(() =>
  rows.value.reduce((sum, p) => sum + p.cargo_margin_bdt, 0),
);

const isExpanded = (key: string) => Boolean(expandedPartners.value[key]);

const allExpanded = computed(
  () =>
    filteredPartners.value.length > 0 &&
    filteredPartners.value.every((p) => Boolean(expandedPartners.value[p.row_key])),
);

const togglePartner = (key: string) => {
  expandedPartners.value = {
    ...expandedPartners.value,
    [key]: !expandedPartners.value[key],
  };
};

const toggleAll = () => {
  const next = !allExpanded.value;
  const updated: Record<string, boolean> = { ...expandedPartners.value };
  for (const p of filteredPartners.value) {
    updated[p.row_key] = next;
  }
  expandedPartners.value = updated;
};

const fmtNum = (val: number): string =>
  val.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

const fmtBdt = (val: number): string =>
  val.toLocaleString('en-US', { minimumFractionDigits: 0, maximumFractionDigits: 0 });

const notifyPartnerMargin = (partner: PpCargoReportRow) => {
  notify.info(
    `${partner.cargo_partner_name}: AR BDT ${fmtBdt(partner.ar_cargo_bdt)} · AP BDT ${fmtBdt(partner.ap_cargo_bdt)} · Margin BDT ${fmtBdt(partner.cargo_margin_bdt)}`,
  );
};
</script>

<style scoped>
.cargo-report {
  gap: 10px;
  min-width: 0;
  min-height: 0;
}

:deep(.pp-muted) {
  color: var(--tf-neutral-500, #64748b);
}

:deep(.pp-pill) {
  font-size: 11px;
  font-weight: 500;
  padding: 2px 7px;
  border-radius: var(--tf-radius-sm, 6px);
  background: var(--tf-neutral-100, #f1f5f9);
  color: var(--tf-neutral-700, #334155);
}

:global(body.body--dark) :deep(.pp-pill) {
  background: var(--tf-neutral-800, #1e293b);
  color: var(--tf-neutral-300, #cbd5e1);
}

.pp-summary-strip {
  padding: 2px 8px;
  border-radius: var(--tf-radius-sm, 6px);
  border: 1px solid var(--tf-neutral-200, #e2e8f0);
}

:global(body.body--dark) .pp-summary-strip {
  border-color: var(--tf-neutral-700, #334155);
}

.pp-ccy-pill {
  font-size: 10.5px;
  font-weight: 600;
  font-family: var(--tf-font-mono, monospace);
  padding: 1px 6px;
  border-radius: 4px;
  background: var(--tf-info-soft, #dbeafe);
  color: var(--tf-info, #1d4ed8);
}

.pp-claim-pill {
  font-size: 10.5px;
  font-weight: 600;
  padding: 1px 6px;
  border-radius: 4px;
  background: var(--tf-warning-soft, #fef3c7);
  color: var(--tf-warning, #b45309);
}

.pp-segmented {
  display: inline-flex;
  border: 1px solid var(--tf-neutral-300, #cbd5e1);
  border-radius: var(--tf-radius-sm, 6px);
  overflow: hidden;
}

:global(body.body--dark) .pp-segmented {
  border-color: var(--tf-neutral-700, #334155);
}

.pp-segmented__btn {
  border: none;
  background: transparent;
  padding: 4px 10px;
  font-size: 12px;
  cursor: pointer;
  color: var(--tf-neutral-600, #475569);
}

:global(body.body--dark) .pp-segmented__btn {
  color: var(--tf-neutral-300, #cbd5e1);
}

.pp-segmented__btn--active {
  font-weight: 600;
  background: var(--q-primary);
  color: #ffffff;
}

.pp-tree-container {
  border: 1px solid var(--tf-neutral-200, #e2e8f0);
  border-radius: var(--tf-radius-sm, 6px);
}

:global(body.body--dark) .pp-tree-container {
  border-color: var(--tf-neutral-700, #334155);
}

.pp-tree-body {
  padding: 4px 8px 8px;
}

.pp-branch {
  border-bottom: 1px solid var(--tf-neutral-100, #f1f5f9);
  padding: 2px 0;
}

:global(body.body--dark) .pp-branch {
  border-bottom-color: var(--tf-neutral-800, #1e293b);
}

.pp-branch:last-child {
  border-bottom: none;
}

:deep(.pp-tree-grid) {
  display: grid;
  grid-template-columns: minmax(260px, 1fr) 118px 104px 100px 100px 32px;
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

.pp-tree-header {
  padding: 7px 16px 7px 14px;
  font-size: 11px;
  font-weight: 600;
  text-transform: uppercase;
  letter-spacing: 0.04em;
  color: var(--tf-neutral-500, #64748b);
  background: var(--tf-neutral-50, #f8fafc);
  border-bottom: 1px solid var(--tf-neutral-200, #e2e8f0);
}

:global(body.body--dark) .pp-tree-header {
  color: var(--tf-neutral-400, #94a3b8);
  background: var(--tf-neutral-800, #1e293b);
  border-bottom-color: var(--tf-neutral-700, #334155);
}

.pp-partner-root {
  min-height: 40px;
  padding: 5px 8px 5px 6px;
  border-radius: 5px;
  transition: background-color 0.12s ease;
}

.pp-partner-root:hover {
  background: var(--tf-neutral-50, #f8fafc);
}

:global(body.body--dark) .pp-partner-root:hover {
  background: var(--tf-neutral-800, #1e293b);
}

.pp-partner-root--expanded {
  background: var(--tf-info-soft, #eff6ff);
}

:global(body.body--dark) .pp-partner-root--expanded {
  background: rgba(37, 99, 235, 0.16);
}

:deep(.pp-git-branch) {
  margin-left: 16px;
  padding-left: 12px;
  border-left: 2px solid var(--tf-neutral-200, #e2e8f0);
}

:global(body.body--dark) :deep(.pp-git-branch) {
  border-left-color: var(--tf-neutral-700, #334155);
}

:deep(.pp-git-bill-row) {
  min-height: 34px;
  padding: 3px 8px;
  border-radius: 4px;
}

:deep(.pp-git-bill-row:hover) {
  background: var(--tf-neutral-50, #f8fafc);
}

:global(body.body--dark) :deep(.pp-git-bill-row:hover) {
  background: var(--tf-neutral-800, #1e293b);
}

:deep(.pp-row-hover-action) {
  opacity: 0;
  transition: opacity 0.12s ease;
}

:deep(.pp-git-bill-row:hover .pp-row-hover-action) {
  opacity: 1;
}

:deep(.pp-git-node) {
  display: inline-block;
  border-radius: 50%;
}

.pp-git-node--partner {
  width: 10px;
  height: 10px;
  background: var(--q-primary);
}

:deep(.pp-git-node--bill) {
  width: 8px;
  height: 8px;
}

:deep(.pp-git-node--paid) {
  background: var(--tf-success, #16a34a);
}

:deep(.pp-git-node--due) {
  background: var(--tf-error, #dc2626);
}

:deep(.pp-git-node--draft) {
  background: var(--tf-neutral-400, #94a3b8);
}
</style>
