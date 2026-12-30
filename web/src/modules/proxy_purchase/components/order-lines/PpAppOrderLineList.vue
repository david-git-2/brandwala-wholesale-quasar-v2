<template>
  <div class="pp-app-order-line-table column no-wrap col min-h-0">
    <div
      v-if="selectedIds.length > 0"
      class="pp-app-order-line-table__bulk column q-gutter-y-xs q-mb-sm shrink-0"
    >
      <div class="row items-center justify-between wrap q-gutter-xs">
        <span class="text-body2 text-weight-medium">{{ selectedIds.length }} selected</span>
        <TfBtn
          variant="danger"
          size="md"
          icon="ph ph-trash"
          label="Delete selected"
          :disable="bulkPending"
          @click="emit('delete-selected', selectedIds.slice())"
        />
      </div>
      <div class="row items-center wrap q-gutter-sm">
        <q-select
          v-model="bulkSupplierDraft"
          class="pp-app-order-line-table__bulk-select"
          dense
          outlined
          options-dense
          emit-value
          map-options
          clearable
          label="Supplier"
          :options="supplierOptions"
          :loading="supplierGroupsQuery.isPending.value"
          :disable="bulkPending"
          @update:model-value="bulkSupplierTouched = true"
        />
        <q-select
          v-model="bulkCurrencyDraft"
          class="pp-app-order-line-table__bulk-select"
          dense
          outlined
          options-dense
          emit-value
          map-options
          clearable
          label="Currency"
          :options="currencyOptions"
          :disable="bulkPending"
          @update:model-value="bulkCurrencyTouched = true"
        />
        <q-checkbox
          v-model="bulkSetPlacedFromNeeded"
          dense
          :disable="bulkPending"
          label="Ordered = qty"
        />
        <TfBtn
          variant="primary"
          size="sm"
          icon="ph ph-lightning"
          label="Bulk update"
          :disable="bulkPending || !bulkPatchHasChanges"
          :loading="bulkPending"
          @click="applyBulkUpdate"
        />
        <TfBtn
          variant="secondary"
          size="sm"
          icon="ph ph-package"
          label="Add Order &amp; Package"
          :disable="bulkPending"
          @click="bulkOrderParcelOpen = true"
        />
        <TfBtn
          variant="primary"
          size="sm"
          color="positive"
          icon="ph ph-check"
          :label="
            selectedPendingParcelCount > 0
              ? `Mark arrived (${selectedPendingParcelCount})`
              : 'Mark arrived'
          "
          :disable="bulkPending || selectedPendingParcelCount === 0"
          :loading="bulkPending"
          @click="emit('mark-selected-arrived', selectedPendingReceivePayloads)"
        />
      </div>
    </div>

    <PpBulkOrderParcelDialog
      v-model="bulkOrderParcelOpen"
      :lines="selectedLines"
      :saving="bulkPending"
      @submit="onBulkOrderParcelSubmit"
    />

    <div class="pp-app-order-line-table__card column col min-h-0 no-wrap overflow-hidden">
      <div
        ref="tableScrollRef"
        class="pp-app-order-line-table__scroll col min-h-0 hide-native-scrollbar"
      >
        <div class="pp-app-order-line-table__sheet">
          <div class="pp-app-order-line-table__head pp-app-order-line-table__grid" aria-hidden="true">
            <span class="text-center">
              <q-checkbox
                dense
                :model-value="allSelected"
                :indeterminate="someSelected && !allSelected"
                aria-label="Select all lines"
                @update:model-value="toggleAll"
              />
            </span>
            <span class="pp-app-order-line-table__head-product">Product</span>
            <span class="pp-app-order-line-table__head-text">Description</span>
            <span class="text-center">Store</span>
            <span class="text-center">Supplier</span>
            <span class="text-center">Need</span>
            <span class="text-center">Cart</span>
            <span class="text-center">Orders &amp; Parcels</span>
            <span class="text-center">Links</span>
            <span class="text-center">Cust Price</span>
            <span class="text-center">Web Price</span>
            <span class="text-center">Cur</span>
            <span class="text-center">Customer</span>
            <span class="text-center">Status</span>
            <span class="text-center">Bill</span>
          </div>
          <template v-for="block in lineBlocks" :key="block.key">
            <div
              v-if="showGroupHeaders && block.label"
              class="pp-app-order-line-table__group-head"
            >
              {{ block.label }}
            </div>
            <div
              v-for="line in block.lines"
              :key="line.id"
              :data-order-line-id="line.id"
              class="pp-app-order-line-table__body-row"
              :class="{ 'pp-app-order-line-table__body-row--selected': selectedSet.has(line.id) }"
            >
              <PpAppOrderLineRow
                :line="line"
                :selected="selectedSet.has(line.id)"
                :updating="updatingLineId === line.id"
                :supplier-options="supplierOptions"
                :shipment-options="shipmentOptions"
                :shipments-by-id="shipmentsById"
                :supplier-loading="supplierGroupsQuery.isPending.value"
                :shipment-loading="shipmentsQuery.isPending.value"
                @edit="emit('edit', $event)"
                @patch="emit('patch', $event)"
                @toggle-select="onToggleSelect"
              />
            </div>
          </template>
          <div
            v-if="hasMore || loadingMore"
            ref="loadMoreSentinelRef"
            class="row items-center justify-center q-py-sm"
          >
            <q-spinner-dots v-if="loadingMore" size="24px" color="primary" />
          </div>
        </div>
      </div>
      <ExcelTableScrollFooter
        ref="scrollFooterRef"
        class="pp-app-order-line-table__scroll-footer shrink-0"
        :get-scroll-container="getTableScrollContainer"
      />
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue';
import '../../styles/ppOrderLinePlacementTones.css';
import ExcelTableScrollFooter from 'src/components/ui/ExcelTableScrollFooter.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { usePpPeopleGroupsQuery } from '../../composables/usePpPeopleGroupsQuery';
import { usePpShipmentsQuery } from '../../composables/usePpShipmentsQuery';
import { buildPpShipmentSelectOptions } from '../../types/ppShipment';
import type { PpAppOrderLineGroupBy } from '../../types/ppAppOrderLineFilters';
import type {
  PpOrderLine,
  PpStaffOrderLineUpdatePayload,
} from '../../types/ppPurchaseRequest';
import { ppOrderLineHostLabel } from '../../utils/ppOrderLineUrl';
import { PP_ORDER_LINE_CURRENCY_OPTIONS } from '../../utils/ppOrderLineCurrencies';
import type { PpStaffOrderLineBulkPatch } from '../../types/ppPurchaseRequest';
import type { PpShipment } from '../../types/ppShipment';
import PpAppOrderLineRow from './PpAppOrderLineRow.vue';
import PpBulkOrderParcelDialog from './PpBulkOrderParcelDialog.vue';

const props = withDefaults(
  defineProps<{
    lines: PpOrderLine[];
    updatingLineId?: number | null;
    groupBy?: PpAppOrderLineGroupBy;
    bulkPending?: boolean;
    hasMore?: boolean;
    loadingMore?: boolean;
  }>(),
  {
    updatingLineId: null,
    groupBy: 'none',
    bulkPending: false,
    hasMore: false,
    loadingMore: false,
  },
);

type LineBlock = { key: string; label: string; lines: PpOrderLine[] };

const showGroupHeaders = computed(() => props.groupBy === 'store_url');

const lineBlocks = computed((): LineBlock[] => {
  if (props.groupBy !== 'store_url') {
    return [{ key: '__all', label: '', lines: props.lines }];
  }
  const map = new Map<string, PpOrderLine[]>();
  for (const line of props.lines) {
    const label = ppOrderLineHostLabel(line.url) || 'Unknown store';
    const bucket = map.get(label) ?? [];
    bucket.push(line);
    map.set(label, bucket);
  }
  return [...map.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([label, lines]) => ({
      key: label,
      label,
      lines,
    }));
});

const emit = defineEmits<{
  edit: [line: PpOrderLine];
  patch: [payload: PpStaffOrderLineUpdatePayload];
  'delete-selected': [lineIds: number[]];
  'bulk-update': [payload: { ids: number[]; patch: PpStaffOrderLineBulkPatch }];
  'bulk-order-parcel': [
    payload: {
      lines: PpOrderLine[];
      originOrderNumber: string | null;
      orderUrl: string | null;
      trackingNumber: string | null;
      trackingUrl: string | null;
      dispatchedAt: string | null;
      estimatedArrivalAt: string | null;
    },
  ];
  'mark-selected-arrived': [
    payloads: Array<{
      parcelId: number;
      batchId: number;
      receivedQty: number;
      itemCondition: 'good';
    }>,
  ];
  'load-more': [];
}>();

const loadMoreSentinelRef = ref<HTMLElement | null>(null);
let scrollObserver: IntersectionObserver | null = null;

function setupScrollObserver() {
  scrollObserver?.disconnect();
  scrollObserver = null;
  if (!loadMoreSentinelRef.value || typeof IntersectionObserver === 'undefined') return;
  scrollObserver = new IntersectionObserver(
    (entries) => {
      if (entries.some((e) => e.isIntersecting) && props.hasMore && !props.loadingMore) {
        emit('load-more');
      }
    },
    { root: tableScrollRef.value, rootMargin: '200px' },
  );
  scrollObserver.observe(loadMoreSentinelRef.value);
}

watch(
  [loadMoreSentinelRef, () => props.hasMore],
  () => {
    setupScrollObserver();
  },
  { flush: 'post' },
);

onBeforeUnmount(() => {
  scrollObserver?.disconnect();
  scrollObserver = null;
});

const selectedIds = ref<number[]>([]);
const bulkSupplierDraft = ref<number | null>(null);
const bulkSupplierTouched = ref(false);
const bulkSetPlacedFromNeeded = ref(false);
const bulkCurrencyDraft = ref<string | null>(null);
const bulkCurrencyTouched = ref(false);
const currencyOptions = PP_ORDER_LINE_CURRENCY_OPTIONS;
const selectedSet = computed(() => new Set(selectedIds.value));
const selectedLines = computed(() =>
  props.lines.filter((line) => selectedSet.value.has(line.id)),
);
const selectedPendingReceivePayloads = computed(() => {
  const payloads: Array<{
    parcelId: number;
    batchId: number;
    receivedQty: number;
    itemCondition: 'good';
  }> = [];
  for (const line of selectedLines.value) {
    for (const batch of line.purchase_batches ?? []) {
      for (const parcel of batch.parcels ?? []) {
        if (parcel.status !== 'pending') continue;
        payloads.push({
          parcelId: parcel.id,
          batchId: batch.id,
          receivedQty: Math.max(1, parcel.allocated_qty || batch.placed_qty || 1),
          itemCondition: 'good',
        });
      }
    }
  }
  return payloads;
});
const selectedPendingParcelCount = computed(() => selectedPendingReceivePayloads.value.length);
const bulkOrderParcelOpen = ref(false);
const tableScrollRef = ref<HTMLElement | null>(null);
const scrollFooterRef = ref<InstanceType<typeof ExcelTableScrollFooter> | null>(null);

const getTableScrollContainer = () => tableScrollRef.value;

const supplierType = ref<'supplier'>('supplier');
const supplierGroupsQuery = usePpPeopleGroupsQuery(supplierType);
const shipmentsQuery = usePpShipmentsQuery();

const supplierOptions = computed(() => [
  { label: 'None', value: null as number | null },
  ...(supplierGroupsQuery.data.value ?? []).map((g) => ({
    label: g.name,
    value: g.id as number | null,
  })),
]);

const shipmentOptions = computed(() =>
  buildPpShipmentSelectOptions(shipmentsQuery.data.value ?? []),
);

const shipmentsById = computed(() => {
  const map = new Map<number, PpShipment>();
  for (const s of shipmentsQuery.data.value ?? []) {
    map.set(s.id, s);
  }
  return map;
});

const allSelected = computed(
  () => props.lines.length > 0 && props.lines.every((line) => selectedSet.value.has(line.id)),
);

const someSelected = computed(() =>
  props.lines.some((line) => selectedSet.value.has(line.id)),
);

watch(
  () => props.lines.map((line) => line.id).join(','),
  () => {
    const valid = new Set(props.lines.map((line) => line.id));
    selectedIds.value = selectedIds.value.filter((id) => valid.has(id));
    requestAnimationFrame(() => scrollFooterRef.value?.updateThumb?.());
  },
);

const onToggleSelect = (lineId: number, selected: boolean) => {
  if (selected) {
    if (!selectedIds.value.includes(lineId)) selectedIds.value = [...selectedIds.value, lineId];
    return;
  }
  selectedIds.value = selectedIds.value.filter((id) => id !== lineId);
};

const toggleAll = (value: boolean | null) => {
  if (value) {
    selectedIds.value = props.lines.map((line) => line.id);
    return;
  }
  selectedIds.value = [];
};

const resetBulkDrafts = () => {
  bulkSupplierDraft.value = null;
  bulkSupplierTouched.value = false;
  bulkSetPlacedFromNeeded.value = false;
  bulkCurrencyDraft.value = null;
  bulkCurrencyTouched.value = false;
};

const bulkPatchDraft = computed((): PpStaffOrderLineBulkPatch => {
  const patch: PpStaffOrderLineBulkPatch = {};
  if (bulkSupplierTouched.value) {
    patch.pp_supplier_group_id = bulkSupplierDraft.value;
  }
  if (bulkSetPlacedFromNeeded.value) {
    patch.set_placed_qty_from_needed = true;
  }
  if (bulkCurrencyTouched.value) {
    patch.currency_code = bulkCurrencyDraft.value;
  }
  return patch;
});

const bulkPatchHasChanges = computed(() => Object.keys(bulkPatchDraft.value).length > 0);

watch(
  () => selectedIds.value.length,
  (count) => {
    if (count === 0) resetBulkDrafts();
  },
);

const selectedIdSlice = () => selectedIds.value.slice();

const applyBulkUpdate = () => {
  if (!bulkPatchHasChanges.value) return;
  emit('bulk-update', {
    ids: selectedIdSlice(),
    patch: { ...bulkPatchDraft.value },
  });
};

const onBulkOrderParcelSubmit = (payload: {
  originOrderNumber: string | null;
  orderUrl: string | null;
  trackingNumber: string | null;
  trackingUrl: string | null;
  dispatchedAt: string | null;
  estimatedArrivalAt: string | null;
}) => {
  if (selectedLines.value.length === 0) return;
  emit('bulk-order-parcel', {
    lines: selectedLines.value,
    ...payload,
  });
};

watch(
  () => props.bulkPending,
  (pending, prev) => {
    if (prev && !pending) {
      bulkOrderParcelOpen.value = false;
    }
  },
);

defineExpose({
  clearSelection: () => {
    selectedIds.value = [];
    resetBulkDrafts();
  },
  selectAndScrollToLine: async (lineId: number) => {
    selectedIds.value = [lineId];
    await nextTick();
    const container = getTableScrollContainer();
    const rowEl =
      container?.querySelector<HTMLElement>(`[data-order-line-id="${lineId}"]`) ??
      document.querySelector<HTMLElement>(`[data-order-line-id="${lineId}"]`);
    rowEl?.scrollIntoView({ behavior: 'smooth', block: 'center' });
  },
});
</script>

<style scoped>
.pp-app-order-line-table {
  flex: 1 1 0%;
  min-width: 0;
  min-height: 0;
}

.pp-app-order-line-table__scroll {
  flex: 1 1 0%;
  width: 100%;
  max-width: 100%;
  min-width: 0;
  min-height: 0;
  overflow-x: auto;
  overflow-y: auto;
  -webkit-overflow-scrolling: touch;
}

.hide-native-scrollbar {
  scrollbar-width: none;
  -ms-overflow-style: none;
}

.hide-native-scrollbar::-webkit-scrollbar {
  display: none;
  width: 0;
  height: 0;
}

.pp-app-order-line-table__bulk {
  flex-shrink: 0;
  padding: 0.5rem 0.65rem;
  border: 1px solid var(--tf-neutral-border);
  border-radius: 8px;
  background: var(--tf-neutral-surface);
}

.pp-app-order-line-table__bulk-select {
  min-width: 9.5rem;
  max-width: 11rem;
}

.pp-app-order-line-table__card {
  flex: 1 1 0%;
  min-height: 0;
  border: 1px solid var(--tf-neutral-border);
  border-radius: 10px;
  background: var(--tf-neutral-surface);
}

.pp-app-order-line-table__sheet {
  min-width: 2440px;
}

.pp-app-order-line-table__scroll-footer {
  flex-shrink: 0;
  border-top: 1px solid var(--tf-neutral-border);
  border-radius: 0 0 10px 10px;
}

.pp-app-order-line-table__grid {
  display: grid;
  grid-template-columns:
    2.5rem
    minmax(12rem, 1.8fr)
    minmax(11rem, 1.2fr)
    minmax(6.5rem, 0.65fr)
    minmax(7.5rem, 0.8fr)
    4.25rem
    4.25rem
    minmax(25rem, 2.2fr)
    minmax(15.5rem, 1.1fr)
    5.25rem
    5.25rem
    minmax(3.5rem, 0.5fr)
    minmax(6.5rem, 0.72fr)
    minmax(11.5rem, 1.15fr)
    minmax(12.5rem, 1.25fr);
  align-items: stretch;
}

.pp-app-order-line-table__head {
  position: sticky;
  top: 0;
  z-index: 2;
  background: var(--tf-disabled-bg);
  border-bottom: 1px solid var(--tf-neutral-border);
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--tf-neutral-muted);
}

.pp-app-order-line-table__head > span:nth-child(1) {
  position: sticky;
  left: 0;
  z-index: 3;
  background: var(--tf-disabled-bg);
}

.pp-app-order-line-table__head > span:nth-child(2) {
  position: sticky;
  left: 2.5rem;
  z-index: 3;
  background: var(--tf-disabled-bg);
}

.pp-app-order-line-table__head > span {
  padding: 0.5rem;
  border-right: 1px solid var(--tf-neutral-border);
  text-align: center;
}

.pp-app-order-line-table__head-product,
.pp-app-order-line-table__head-text {
  text-align: left;
}

.pp-app-order-line-table__head > span:last-child {
  border-right: none;
}

.pp-app-order-line-table__body-row {
  border-bottom: 1px solid var(--tf-neutral-border);
  background: transparent;
}

.pp-app-order-line-table__body-row:last-child {
  border-bottom: none;
}

.pp-app-order-line-table__body-row:hover :deep(.pp-app-order-line-row),
.pp-app-order-line-table__body-row--selected :deep(.pp-app-order-line-row) {
  box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--tf-neutral-ink) 18%, transparent);
}

.pp-app-order-line-table__group-head {
  position: sticky;
  top: 2.25rem;
  z-index: 1;
  padding: 0.4rem 0.75rem;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--tf-neutral-muted);
  background: color-mix(in srgb, var(--tf-disabled-bg) 92%, var(--tf-neutral-surface));
  border-bottom: 1px solid var(--tf-neutral-border);
}

.pp-app-order-line-table__body-row--selected :deep(.pp-app-order-line-row) {
  box-shadow: inset 0 0 0 2px color-mix(in srgb, var(--q-primary) 45%, transparent);
}
</style>