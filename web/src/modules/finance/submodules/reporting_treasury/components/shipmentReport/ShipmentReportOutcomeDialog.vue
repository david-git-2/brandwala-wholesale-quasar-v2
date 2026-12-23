<template>
  <AppResizableOverlayPanel
    :model-value="modelValue"
    side="right"
    :default-width="760"
    :min-width="460"
    storage-key="shipment-report-outcome-panel-width"
    aria-label="Receive outcome breakdown"
    @update:model-value="(val) => emit('update:modelValue', val)"
  >
    <div class="outcome-panel column no-wrap full-height overflow-hidden">
      <!-- Header -->
      <div class="outcome-dialog__header row items-center justify-between q-px-md q-py-sm shrink-0">
        <div class="row items-center q-gutter-x-sm min-w-0">
          <q-avatar size="32px" color="negative" text-color="white" icon="ph ph-warning-octagon" font-size="18px" />
          <div class="min-w-0">
            <div class="text-subtitle2 text-weight-bold ellipsis">
              Receive Outcome Breakdown
            </div>
            <div class="text-caption muted-text ellipsis">
              {{ shipmentName || `Shipment #${shipmentId}` }} · Missing, Damaged &amp; Other
            </div>
          </div>
        </div>
        <div class="row items-center q-gutter-x-xs shrink-0">
          <TfBtn
            variant="secondary"
            size="sm"
            icon="ph ph-microsoft-excel-logo"
            label="Excel"
            :loading="isExportingExcel"
            :disable="filteredItems.length === 0 || isLoading"
            @click="onDownloadExcel"
          />
          <q-btn
            flat
            round
            dense
            icon="ph ph-arrows-clockwise"
            :loading="isFetching"
            aria-label="Refresh outcome breakdown"
            @click="() => refetch()"
          />
          <q-btn
            flat
            round
            dense
            icon="ph ph-x"
            aria-label="Close"
            @click="emit('update:modelValue', false)"
          />
        </div>
      </div>

      <!-- Loading -->
      <div v-if="isLoading" class="col column items-center justify-center q-pa-lg">
        <q-spinner color="primary" size="2.5em" />
        <div class="text-caption muted-text q-mt-sm">Loading outcome breakdown...</div>
      </div>

      <!-- Error -->
      <div v-else-if="error" class="col column items-center justify-center q-pa-lg text-negative">
        <q-icon name="ph ph-warning-circle" size="2.5em" />
        <div class="text-body2 text-weight-bold q-mt-sm">Failed to load outcome breakdown</div>
        <div class="text-caption">{{ (error as Error).message }}</div>
      </div>

      <!-- Content -->
      <div v-else class="col column no-wrap overflow-hidden">
        <!-- Summary Filter Strip (Money & Quantity prominent) -->
        <div class="outcome-summary-grid q-px-md q-pt-md q-pb-sm shrink-0">
          <button
            type="button"
            class="summary-tile"
            :class="{ 'summary-tile--active': reasonFilter === 'all' }"
            @click="reasonFilter = 'all'"
          >
            <div class="row items-center justify-between">
              <span class="summary-tile__label">All ({{ items.length }})</span>
            </div>
            <div class="summary-tile__cost font-mono">{{ fmtBdt(summary.total_cost_bdt) }}</div>
            <div class="summary-tile__qty font-mono">{{ summary.total_qty }} pcs</div>
          </button>

          <button
            type="button"
            class="summary-tile"
            :class="{ 'summary-tile--active': reasonFilter === 'missing' }"
            @click="reasonFilter = 'missing'"
          >
            <div class="row items-center justify-between">
              <span class="summary-tile__label text-negative">Missing ({{ countByReason('missing') }})</span>
            </div>
            <div class="summary-tile__cost font-mono text-negative">{{ fmtBdt(summary.missing_cost_bdt) }}</div>
            <div class="summary-tile__qty font-mono">{{ summary.missing_qty }} pcs</div>
          </button>

          <button
            type="button"
            class="summary-tile"
            :class="{ 'summary-tile--active': reasonFilter === 'damaged' }"
            @click="reasonFilter = 'damaged'"
          >
            <div class="row items-center justify-between">
              <span class="summary-tile__label text-warning">Damaged ({{ countByReason('damaged') }})</span>
            </div>
            <div class="summary-tile__cost font-mono text-warning">{{ fmtBdt(summary.damaged_cost_bdt) }}</div>
            <div class="summary-tile__qty font-mono">{{ summary.damaged_qty }} pcs</div>
          </button>

          <button
            type="button"
            class="summary-tile"
            :class="{ 'summary-tile--active': reasonFilter === 'other' }"
            @click="reasonFilter = 'other'"
          >
            <div class="row items-center justify-between">
              <span class="summary-tile__label">Other ({{ countByReason('other') }})</span>
            </div>
            <div class="summary-tile__cost font-mono">{{ fmtBdt(summary.other_cost_bdt) }}</div>
            <div class="summary-tile__qty font-mono">{{ summary.other_qty }} pcs</div>
          </button>
        </div>

        <!-- Search Bar -->
        <div class="q-px-md q-pb-sm shrink-0">
          <q-input
            v-model="searchQuery"
            outlined
            dense
            hide-bottom-space
            rounded
            clearable
            placeholder="Search item name, SKU, barcode, or note..."
          >
            <template #prepend>
              <q-icon name="ph ph-magnifying-glass" size="14px" />
            </template>
          </q-input>
        </div>

        <!-- Items List -->
        <div class="col scroll q-px-md q-pb-md">
          <div v-if="filteredItems.length === 0" class="text-center muted-text q-py-xl">
            No items found for this filter.
          </div>

          <div v-else class="column q-gutter-y-sm">
            <div v-for="item in filteredItems" :key="item.outcome_id" class="outcome-item-card">
              <div class="outcome-item-row">
                <!-- Left: Thumbnail + Product Info + Reason -->
                <div class="row items-start no-wrap q-gutter-x-sm min-w-0 col">
                  <div class="outcome-thumb shrink-0">
                    <img
                      v-if="item.image_url && !brokenImages[item.outcome_id]"
                      :src="item.image_url"
                      :alt="item.name"
                      class="outcome-thumb__img"
                      @error="markImageBroken(item.outcome_id)"
                    />
                    <q-icon v-else name="ph ph-package" size="22px" class="muted-text" />
                  </div>

                  <div class="col min-w-0">
                    <div class="text-body2 text-weight-bold ellipsis-2-lines">{{ item.name }}</div>
                    <div class="text-caption muted-text font-mono q-mt-xs">
                      <span v-if="item.product_code">{{ item.product_code }}</span>
                      <span v-if="item.product_code && item.barcode"> · </span>
                      <span v-if="item.barcode">{{ item.barcode }}</span>
                      <span v-if="!item.product_code && !item.barcode">Item #{{ item.shipment_item_id }}</span>
                    </div>

                    <div class="row items-center q-gutter-x-xs q-mt-xs wrap">
                      <span class="reason-pill" :class="`reason-pill--${item.reason}`">
                        {{ formatOutcomeReason(item.reason) }}
                      </span>
                      <span class="kind-pill">
                        {{ formatOutcomeKind(item.kind) }}
                      </span>
                    </div>

                    <div v-if="item.description || item.batch_label" class="text-caption muted-text q-mt-xs">
                      <span v-if="item.batch_label" class="font-mono q-mr-sm">[{{ item.batch_label }}]</span>
                      <span v-if="item.description">{{ item.description }}</span>
                    </div>
                  </div>
                </div>

                <!-- Right: Hero Money & Quantity -->
                <div class="outcome-item-figures shrink-0 text-right">
                  <div class="figure-cost font-mono text-negative">
                    {{ fmtBdt(item.total_cost_bdt) }}
                  </div>
                  <div class="figure-qty font-mono">
                    <strong>{{ item.quantity }} pcs</strong>
                    <span class="muted-text text-caption"> / {{ item.ordered_quantity.toLocaleString() }}</span>
                  </div>
                  <div class="figure-unit font-mono muted-text">
                    {{ fmtBdtDec(item.landed_cost_bdt) }}/pc
                    <template v-if="item.purchase_price > 0">
                      · {{ foreignCurrency ? `${foreignCurrency} ` : '' }}{{ Number(item.purchase_price).toFixed(2) }}
                    </template>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>

        <!-- Footer Totals -->
        <div class="outcome-dialog__footer row items-center justify-between q-px-md q-py-sm shrink-0">
          <div class="text-caption muted-text">
            {{ filteredItems.length }} of {{ items.length }} entries
          </div>
          <div class="row items-center q-gutter-x-lg font-mono">
            <div class="text-body2">
              <span class="muted-text q-mr-xs">Qty:</span>
              <strong class="text-subtitle1 text-weight-bold">{{ filteredTotals.qty }} pcs</strong>
            </div>
            <div class="text-body2">
              <span class="muted-text q-mr-xs">Total:</span>
              <strong class="text-subtitle1 text-weight-bold text-negative">{{ fmtBdt(filteredTotals.costBdt) }}</strong>
            </div>
          </div>
        </div>
      </div>
    </div>
  </AppResizableOverlayPanel>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue';
import { useQuasar } from 'quasar';
import { useQuery } from '@tanstack/vue-query';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import {
  formatOutcomeKind,
  formatOutcomeReason,
} from 'src/modules/procurement_stock/constants/shipmentOutcomeLabels';
import { shipmentReportDetailRepository } from '../../repositories/shipmentReportDetailRepository';
import { downloadShipmentOutcomeExcel } from '../../utils/buildShipmentOutcomeExcelWorkbook';
import type { ShipmentReportOutcomeBreakdownItem } from '../../types/shipmentReportDetailTypes';

type ReasonFilter = 'all' | 'missing' | 'damaged' | 'other';

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    tenantId: number;
    shipmentId: number;
    shipmentName?: string;
    foreignCurrency?: string | null;
    initialReason?: ReasonFilter;
  }>(),
  {
    shipmentName: '',
    foreignCurrency: null,
    initialReason: 'all',
  },
);

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
}>();

const $q = useQuasar();
const reasonFilter = ref<ReasonFilter>(props.initialReason);
const searchQuery = ref('');
const isExportingExcel = ref(false);
const brokenImages = reactive<Record<number, boolean>>({});

async function onDownloadExcel() {
  if (isExportingExcel.value || filteredItems.value.length === 0) return;
  isExportingExcel.value = true;
  try {
    await downloadShipmentOutcomeExcel({
      shipmentName: props.shipmentName || `Shipment-${props.shipmentId}`,
      foreignCurrency: props.foreignCurrency,
      items: filteredItems.value,
    });
  } catch (err) {
    $q.notify({
      type: 'negative',
      message: (err as Error).message || 'Failed to export Excel workbook.',
    });
  } finally {
    isExportingExcel.value = false;
  }
}

function markImageBroken(outcomeId: number) {
  brokenImages[outcomeId] = true;
}

watch(
  () => [props.modelValue, props.initialReason] as const,
  ([open, initial]) => {
    if (open) {
      reasonFilter.value = initial ?? 'all';
      searchQuery.value = '';
    }
  },
);

const { data, isLoading, isFetching, error, refetch } = useQuery({
  queryKey: computed(() => ['shipmentReportOutcomeBreakdown', props.tenantId, props.shipmentId]),
  queryFn: () => shipmentReportDetailRepository.fetchOutcomeBreakdown(props.tenantId, props.shipmentId),
  enabled: computed(() => props.modelValue && props.tenantId > 0 && props.shipmentId > 0),
  staleTime: 30_000,
});

const summary = computed(
  () =>
    data.value?.summary ?? {
      missing_qty: 0,
      damaged_qty: 0,
      other_qty: 0,
      total_qty: 0,
      missing_cost_bdt: 0,
      damaged_cost_bdt: 0,
      other_cost_bdt: 0,
      total_cost_bdt: 0,
    },
);

const items = computed<ShipmentReportOutcomeBreakdownItem[]>(() => data.value?.items ?? []);

function countByReason(reason: 'missing' | 'damaged' | 'other'): number {
  return items.value.filter((item) => item.reason === reason).length;
}

const filteredItems = computed(() => {
  const q = searchQuery.value.trim().toLowerCase();
  return items.value.filter((item) => {
    if (reasonFilter.value !== 'all' && item.reason !== reasonFilter.value) {
      return false;
    }
    if (!q) return true;
    return (
      item.name.toLowerCase().includes(q) ||
      (item.product_code ?? '').toLowerCase().includes(q) ||
      (item.barcode ?? '').toLowerCase().includes(q) ||
      (item.batch_label ?? '').toLowerCase().includes(q) ||
      (item.description ?? '').toLowerCase().includes(q)
    );
  });
});

const filteredTotals = computed(() =>
  filteredItems.value.reduce(
    (acc, item) => {
      acc.qty += Number(item.quantity || 0);
      acc.costBdt += Number(item.total_cost_bdt || 0);
      return acc;
    },
    { qty: 0, costBdt: 0 },
  ),
);

function fmtBdt(n: number | null | undefined): string {
  return `৳${Math.round(Number(n ?? 0)).toLocaleString()}`;
}

function fmtBdtDec(n: number | null | undefined): string {
  return `৳${Number(n ?? 0).toLocaleString(undefined, {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })}`;
}
</script>

<style scoped>
.outcome-panel {
  background: var(--tf-neutral-surface, #ffffff);
  color: var(--tf-neutral-text, inherit);
}

.outcome-dialog__header {
  border-bottom: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.08));
  background: var(--tf-neutral-subtle, rgba(0, 0, 0, 0.02));
}

.outcome-dialog__footer {
  border-top: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.08));
  background: var(--tf-neutral-subtle, rgba(0, 0, 0, 0.02));
}

.outcome-summary-grid {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 8px;
}

@media (max-width: 560px) {
  .outcome-summary-grid {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
}

.summary-tile {
  text-align: left;
  padding: 10px 12px;
  border-radius: 10px;
  border: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.1));
  background: var(--tf-neutral-subtle, rgba(0, 0, 0, 0.02));
  cursor: pointer;
  transition: border-color 0.15s ease, background 0.15s ease;
}

.summary-tile--active {
  border-color: var(--q-primary);
  background: var(--tf-primary-soft, rgba(25, 118, 210, 0.08));
}

.summary-tile__label {
  font-size: 11px;
  font-weight: 700;
  text-transform: uppercase;
  letter-spacing: 0.03em;
  opacity: 0.85;
}

.summary-tile__cost {
  font-size: 18px;
  font-weight: 800;
  line-height: 1.25;
  margin-top: 4px;
}

.summary-tile__qty {
  font-size: 13px;
  font-weight: 600;
  opacity: 0.78;
  margin-top: 2px;
}

.outcome-item-card {
  padding: 12px 14px;
  border-radius: 10px;
  border: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.1));
  background: var(--tf-neutral-surface, #ffffff);
}

.outcome-item-row {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16px;
}

.outcome-item-figures {
  min-width: 130px;
  padding-left: 12px;
  border-left: 1px dashed var(--tf-neutral-border, rgba(0, 0, 0, 0.1));
}

.figure-cost {
  font-size: 18px;
  font-weight: 800;
  line-height: 1.2;
}

.figure-qty {
  font-size: 14px;
  margin-top: 4px;
}

.figure-unit {
  font-size: 11.5px;
  margin-top: 4px;
}

.outcome-thumb {
  width: 48px;
  height: 48px;
  border-radius: 8px;
  border: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.08));
  background: var(--tf-neutral-subtle, rgba(0, 0, 0, 0.03));
  display: flex;
  align-items: center;
  justify-content: center;
  overflow: hidden;
}

.outcome-thumb__img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.reason-pill {
  font-size: 11px;
  font-weight: 600;
  padding: 2px 8px;
  border-radius: 999px;
}

.reason-pill--missing {
  background: var(--tf-negative-soft, rgba(211, 47, 47, 0.12));
  color: var(--q-negative);
}

.reason-pill--damaged {
  background: var(--tf-attention-soft, rgba(245, 124, 0, 0.14));
  color: var(--q-warning);
}

.reason-pill--other {
  background: var(--tf-neutral-subtle, rgba(0, 0, 0, 0.06));
}

.kind-pill {
  font-size: 11px;
  padding: 2px 8px;
  border-radius: 999px;
  border: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.12));
  opacity: 0.8;
}

.muted-text {
  opacity: 0.7;
}

.font-mono {
  font-variant-numeric: tabular-nums;
}
</style>
