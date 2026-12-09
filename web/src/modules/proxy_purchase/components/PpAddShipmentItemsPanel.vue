<template>
  <div class="pp-add-shipment-items-panel q-pt-sm">
    <div class="row items-center justify-between q-pb-sm q-gutter-sm">
      <span class="text-caption pp-add-shipment-items__muted">
        {{ selectedCount }} item{{ selectedCount === 1 ? '' : 's' }} selected
      </span>
      <div class="row items-center q-gutter-sm">
        <TfBtn variant="tertiary" size="sm" label="Cancel" @click="$emit('cancel')" />
        <TfBtn
          variant="primary"
          size="sm"
          label="Add selected"
          :loading="submitting"
          :disable="!canSubmit"
          @click="onSubmit"
        />
      </div>
    </div>

    <div class="row items-center q-gutter-sm q-pb-sm">
      <q-checkbox
        v-if="filteredLines.length > 0"
        dense
        :model-value="allVisibleSelected"
        :indeterminate="someVisibleSelected"
        aria-label="Select all visible items"
        @update:model-value="toggleSelectAllVisible"
      />
      <q-input
        v-model="search"
        class="col"
        outlined
        dense
        clearable
        placeholder="Search UK warehouse items by product, request #, customer, or URL..."
        aria-label="Search eligible items"
      >
        <template #prepend>
          <q-icon name="ph ph-magnifying-glass" size="16px" />
        </template>
      </q-input>
    </div>

    <TfSkeletonRows v-if="loading" :rows="4" :cols="1" class="q-py-sm" />

    <TfEmptyState
      v-else-if="filteredLines.length === 0"
      icon="ph ph-package"
      title="No eligible items"
      :message="
        mergedLines.length === 0
          ? 'No UK warehouse items have remaining quantity to ship.'
          : 'No items match your search.'
      "
      class="q-py-md"
    />

    <q-list v-else separator class="pp-add-shipment-items__list overflow-auto">
      <q-item
        v-for="line in filteredLines"
        :key="line.id"
        class="q-px-none"
        :class="{ 'pp-add-shipment-items__row--selected': isSelected(line.id) }"
      >
        <q-item-section side>
          <q-checkbox
            dense
            :model-value="isSelected(line.id)"
            aria-label="Select item"
            @update:model-value="() => toggleSelection(line)"
          />
        </q-item-section>
        <q-item-section v-if="line.image_url" avatar>
          <q-avatar square size="96px" class="rounded-borders">
            <img :src="line.image_url" alt="" style="object-fit: cover" />
          </q-avatar>
        </q-item-section>
        <q-item-section>
          <q-item-label class="text-weight-medium ellipsis">
            {{ lineTitle(line) }}
          </q-item-label>
          <q-item-label caption class="pp-add-shipment-items__muted ellipsis">
            <template v-if="line.request_number">{{ line.request_number }}</template>
            <template v-if="line.customer_group_name">
              {{ line.request_number ? ' · ' : '' }}{{ line.customer_group_name }}
            </template>
            <span v-if="isExistingLine(line.id)" class="text-primary">
              · In this shipment
            </span>
            <span v-else-if="partialShipMessage(line)" class="text-warning">
              · {{ partialShipMessage(line) }}
            </span>
          </q-item-label>
        </q-item-section>
        <q-item-section side>
          <div class="row items-center no-wrap q-gutter-sm">
            <span class="text-caption pp-add-shipment-items__muted font-mono">
              UK {{ maxQtyForLine(line) }}
            </span>
            <q-input
              :model-value="getQty(line)"
              type="number"
              dense
              outlined
              class="pp-add-shipment-items__qty"
              input-class="text-right font-mono"
              :min="0"
              :max="maxQtyForLine(line)"
              step="any"
              aria-label="Quantity to pack on this shipment"
              @update:model-value="(val) => setQty(line, val)"
            />
          </div>
        </q-item-section>
      </q-item>
    </q-list>
  </div>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import type { PpShipmentLineAllocation } from '../repositories/ppShipmentRepository';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import {
  ppOrderLineAllocatableCap,
  ppOrderLineQtyOnShipment,
  ppOrderLineRemainingUkReadyQty,
  ppOrderLineShippedQty,
} from '../utils/ppShipmentAllocations';

export type PpAddShipmentItemsSubmitPayload = {
  additions: PpShipmentLineAllocation[];
  updates: PpShipmentLineAllocation[];
  removals: number[];
};

const props = defineProps<{
  shipmentId: number;
  existingLines: PpOrderLine[];
  lines: PpOrderLine[];
  loading?: boolean;
  submitting?: boolean;
}>();

const emit = defineEmits<{
  cancel: [];
  submit: [payload: PpAddShipmentItemsSubmitPayload];
}>();

const search = ref('');
const selectedIds = ref<number[]>([]);
const qtyByLineId = ref<Record<number, number>>({});

const existingLineMap = computed(() => {
  const map = new Map<number, PpOrderLine>();
  for (const line of props.existingLines) {
    map.set(line.id, line);
  }
  return map;
});

const isExistingLine = (lineId: number): boolean => existingLineMap.value.has(lineId);

const mergedLines = computed(() => {
  const seen = new Set<number>();
  const out: PpOrderLine[] = [];
  for (const line of props.existingLines) {
    if (!seen.has(line.id)) {
      seen.add(line.id);
      out.push(line);
    }
  }
  for (const line of props.lines) {
    if (!seen.has(line.id)) {
      seen.add(line.id);
      out.push(line);
    }
  }
  return out;
});

const maxQtyForLine = (line: PpOrderLine): number => {
  const onThis = ppOrderLineQtyOnShipment(line, props.shipmentId);
  return onThis + ppOrderLineRemainingUkReadyQty(line);
};

const defaultQtyForLine = (line: PpOrderLine): number => {
  const onThis = ppOrderLineQtyOnShipment(line, props.shipmentId);
  return onThis > 0 ? onThis : ppOrderLineRemainingUkReadyQty(line);
};

watch(
  [() => props.shipmentId, () => props.existingLines, () => props.lines],
  ([, existing]) => {
    const existingIds = existing.map((l) => l.id);
    const currentSelected = new Set(selectedIds.value);
    for (const id of existingIds) {
      currentSelected.add(id);
    }
    selectedIds.value = Array.from(currentSelected);

    const nextQty = { ...qtyByLineId.value };
    for (const line of mergedLines.value) {
      const fallback = defaultQtyForLine(line);
      if (nextQty[line.id] == null || (nextQty[line.id] === 0 && fallback > 0)) {
        nextQty[line.id] = fallback;
      }
    }
    qtyByLineId.value = nextQty;
  },
  { immediate: true },
);

const lineTitle = (line: PpOrderLine): string =>
  line.product_name?.trim() || line.description?.trim() || line.url || `#${line.id}`;

const partialShipMessage = (line: PpOrderLine): string | null => {
  const shipped = ppOrderLineShippedQty(line);
  if (shipped <= 0) return null;
  const cap = ppOrderLineAllocatableCap(line);
  return `${shipped} of ${cap} already in shipments`;
};

const filteredLines = computed(() => {
  const term = search.value.trim().toLowerCase();
  if (!term) return mergedLines.value;
  return mergedLines.value.filter((line) => {
    const hay = [
      line.product_name,
      line.description,
      line.request_number,
      line.customer_group_name,
      line.url,
      `#${line.id}`,
    ]
      .filter(Boolean)
      .join(' ')
      .toLowerCase();
    return hay.includes(term);
  });
});

const selectedSet = computed(() => new Set(selectedIds.value));
const isSelected = (lineId: number): boolean => selectedSet.value.has(lineId);

const toggleSelection = (line: PpOrderLine) => {
  if (selectedSet.value.has(line.id)) {
    selectedIds.value = selectedIds.value.filter((id) => id !== line.id);
  } else {
    selectedIds.value = [...selectedIds.value, line.id];
    if (qtyByLineId.value[line.id] == null || qtyByLineId.value[line.id]! <= 0) {
      qtyByLineId.value = {
        ...qtyByLineId.value,
        [line.id]: defaultQtyForLine(line),
      };
    }
  }
};

const allVisibleSelected = computed(
  () =>
    filteredLines.value.length > 0 &&
    filteredLines.value.every((line) => selectedSet.value.has(line.id)),
);

const someVisibleSelected = computed(
  () =>
    !allVisibleSelected.value &&
    filteredLines.value.some((line) => selectedSet.value.has(line.id)),
);

const toggleSelectAllVisible = () => {
  const visible = filteredLines.value;
  if (allVisibleSelected.value) {
    const visibleSet = new Set(visible.map((l) => l.id));
    selectedIds.value = selectedIds.value.filter((id) => !visibleSet.has(id));
    return;
  }
  const next = new Set(selectedIds.value);
  const nextQty = { ...qtyByLineId.value };
  for (const line of visible) {
    next.add(line.id);
    if (nextQty[line.id] == null || nextQty[line.id]! <= 0) {
      nextQty[line.id] = defaultQtyForLine(line);
    }
  }
  selectedIds.value = Array.from(next);
  qtyByLineId.value = nextQty;
};

const getQty = (line: PpOrderLine): number =>
  qtyByLineId.value[line.id] ?? defaultQtyForLine(line);

const setQty = (line: PpOrderLine, raw: string | number | null) => {
  const parsed = Number(raw);
  const max = maxQtyForLine(line);
  const clamped = Number.isFinite(parsed) ? Math.max(0, Math.min(max, parsed)) : 0;
  qtyByLineId.value = { ...qtyByLineId.value, [line.id]: clamped };
  if (clamped > 0 && !selectedSet.value.has(line.id)) {
    selectedIds.value = [...selectedIds.value, line.id];
  }
};

const submitPayload = computed<PpAddShipmentItemsSubmitPayload>(() => {
  const additions: PpShipmentLineAllocation[] = [];
  const updates: PpShipmentLineAllocation[] = [];
  const removals: number[] = [];

  for (const line of mergedLines.value) {
    const wasExisting = existingLineMap.value.has(line.id);
    const checked = selectedSet.value.has(line.id);
    const qty = getQty(line);
    const max = maxQtyForLine(line);

    if (wasExisting) {
      const savedQty = ppOrderLineQtyOnShipment(line, props.shipmentId);
      if (!checked || qty <= 0) {
        removals.push(line.id);
      } else if (qty <= max && qty !== savedQty) {
        updates.push({ order_line_id: line.id, qty });
      }
    } else if (checked && qty > 0 && qty <= max) {
      additions.push({ order_line_id: line.id, qty });
    }
  }

  return { additions, updates, removals };
});

const selectedCount = computed(() =>
  mergedLines.value.filter((l) => selectedSet.value.has(l.id) && getQty(l) > 0).length,
);

const hasChanges = computed(() => {
  const p = submitPayload.value;
  return p.additions.length > 0 || p.updates.length > 0 || p.removals.length > 0;
});

const canSubmit = computed(() => hasChanges.value && !props.submitting);

const onSubmit = () => {
  if (!canSubmit.value) return;
  emit('submit', submitPayload.value);
};
</script>

<style scoped>
.pp-add-shipment-items-panel {
  width: 100%;
}

.pp-add-shipment-items__list {
  max-height: 360px;
}

.pp-add-shipment-items__muted {
  color: var(--tf-text-muted, rgba(128, 128, 128, 0.85));
}

.pp-add-shipment-items__qty {
  width: 76px;
}

.pp-add-shipment-items__row--selected {
  background: rgba(var(--q-primary-rgb, 25, 118, 210), 0.08);
}
</style>
