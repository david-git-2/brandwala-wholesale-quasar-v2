<template>
  <AppResizableOverlayPanel
    :model-value="modelValue"
    storage-key="preorder_costing.bulk-paste-weights-width"
    :default-width="field === 'both' ? 760 : 640"
    :min-width="400"
    :max-width="1040"
    :aria-label="`Bulk edit ${fieldLabel}`"
    @update:model-value="emit('update:modelValue', $event)"
  >
    <div class="bulk-paste-overlay column no-wrap full-height">
      <div
        class="bulk-paste-overlay__header row items-center justify-between q-px-md q-pt-md q-pb-sm shrink-0"
      >
        <div class="row items-center q-gutter-x-sm min-width-0">
          <q-avatar color="primary" text-color="white" icon="ph ph-scales" size="32px" />
          <div class="min-width-0">
            <div class="text-subtitle1 text-weight-bold">Bulk Edit {{ fieldLabel }}</div>
            <div class="text-caption text-grey-7">
              Type weights directly or click a cell and paste from Excel / Google Sheets.
            </div>
          </div>
        </div>
        <q-btn
          icon="ph ph-x"
          flat
          round
          dense
          color="grey-6"
          aria-label="Close"
          :disable="loading"
          @click="closeDialog"
        />
      </div>

      <div class="bulk-paste-overlay__body col q-px-md q-py-md overflow-auto">
        <div class="bulk-paste-grid-wrap" @paste.capture="onGridPaste">
          <table class="bulk-paste-grid">
            <thead>
              <tr>
                <th class="bulk-paste-grid__sl">SL</th>
                <th>
                  <div class="row items-center no-wrap q-gutter-x-xs">
                    <span>Item</span>
                    <q-btn
                      flat
                      round
                      dense
                      size="xs"
                      icon="ph ph-copy"
                      color="grey-7"
                      :disable="rows.length === 0"
                      @click.stop="copyAllNames"
                      aria-label="Copy all names"
                    >
                      <q-tooltip>Copy all names</q-tooltip>
                    </q-btn>
                  </div>
                </th>
                <th v-if="showProductWeight" class="bulk-paste-grid__val">
                  Product Weight (g/ml)
                </th>
                <th v-if="showPackageWeight" class="bulk-paste-grid__val">
                  Package Weight (g/ml)
                </th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="(row, rowIdx) in rows" :key="row.id">
                <td class="bulk-paste-grid__sl text-grey-7">{{ rowIdx + 1 }}</td>
                <td class="bulk-paste-grid__name" :title="row.name">{{ row.name || '—' }}</td>
                <td v-if="showProductWeight">
                  <input
                    v-model="row.productWeight"
                    class="bulk-paste-cell bulk-paste-cell--value"
                    :data-weight-row="rowIdx"
                    data-weight-col="productWeight"
                    @focus="onCellFocus(rowIdx, 'productWeight')"
                  />
                </td>
                <td v-if="showPackageWeight">
                  <input
                    v-model="row.packageWeight"
                    class="bulk-paste-cell bulk-paste-cell--value"
                    :data-weight-row="rowIdx"
                    data-weight-col="packageWeight"
                    @focus="onCellFocus(rowIdx, 'packageWeight')"
                  />
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>

      <div
        class="bulk-paste-overlay__footer row items-center justify-between q-gutter-sm q-pa-md shrink-0"
      >
        <div class="text-caption text-grey-7">
          {{ validUpdates.length }} of {{ rows.length }} item(s) modified
        </div>
        <div class="row items-center q-gutter-sm">
          <TfBtn variant="tertiary" label="Cancel" :disable="loading" @click="closeDialog" />
          <TfBtn
            variant="primary"
            icon="ph ph-check"
            label="Save Weights"
            :loading="loading"
            :disable="loading || validUpdates.length === 0"
            @click="onApply"
          />
        </div>
      </div>
    </div>
  </AppResizableOverlayPanel>
</template>

<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue';
import { copyToClipboard } from 'quasar';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { showSuccessNotification, showWarningNotification } from 'src/utils/appFeedback';
import type { CostingFileItem } from '../types';

export type PreorderWeightBulkField = 'productWeight' | 'packageWeight' | 'both';

export interface PreorderWeightBulkUpdate {
  id: number;
  productWeight?: number | null;
  packageWeight?: number | null;
}

interface BulkWeightRow {
  id: number;
  name: string;
  productWeight: string;
  packageWeight: string;
  initialProductWeight: number | null;
  initialPackageWeight: number | null;
}

const props = defineProps<{
  modelValue: boolean;
  field: PreorderWeightBulkField;
  items: CostingFileItem[];
  loading?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  apply: [updates: PreorderWeightBulkUpdate[]];
}>();

const rows = ref<BulkWeightRow[]>([]);
const focusedRow = ref(0);
const focusedCol = ref<'productWeight' | 'packageWeight'>('productWeight');

const showProductWeight = computed(
  () => props.field === 'both' || props.field === 'productWeight',
);
const showPackageWeight = computed(
  () => props.field === 'both' || props.field === 'packageWeight',
);

const fieldLabel = computed(() => {
  if (props.field === 'productWeight') return 'Product Weight (g/ml)';
  if (props.field === 'packageWeight') return 'Package Weight (g/ml)';
  return 'Weights';
});

const syncRows = () => {
  rows.value = props.items.map((item) => ({
    id: item.id,
    name: item.name ?? '',
    productWeight: item.product_weight == null ? '' : String(item.product_weight),
    packageWeight: item.package_weight == null ? '' : String(item.package_weight),
    initialProductWeight: item.product_weight ?? null,
    initialPackageWeight: item.package_weight ?? null,
  }));
  focusedRow.value = 0;
  focusedCol.value = props.field === 'packageWeight' ? 'packageWeight' : 'productWeight';
};

watch(
  () => [props.modelValue, props.field, props.items] as const,
  ([open]) => {
    if (open) {
      syncRows();
      void nextTick(() => {
        const col = props.field === 'packageWeight' ? 'packageWeight' : 'productWeight';
        const el = document.querySelector(
          `.bulk-paste-cell[data-weight-row="0"][data-weight-col="${col}"]`,
        ) as HTMLInputElement | null;
        el?.focus();
        el?.select();
      });
    }
  },
);

const onCellFocus = (rowIdx: number, col: 'productWeight' | 'packageWeight') => {
  focusedRow.value = rowIdx;
  focusedCol.value = col;
};

const looksLikeHeader = (cols: string[]) => {
  const joined = cols.join(' ').toLowerCase();
  return (
    joined.includes('weight') ||
    joined.includes('product wt') ||
    joined.includes('package wt') ||
    joined.includes('item') ||
    joined === 'sl'
  );
};

const onGridPaste = (event: ClipboardEvent) => {
  const text = event.clipboardData?.getData('text/plain');
  if (!text) return;
  event.preventDefault();

  let pasted = text
    .split(/\r?\n/)
    .map((line) => line.split('\t').map((cell) => cell.trim()))
    .filter((cols) => cols.some((cell) => cell !== ''));

  if (pasted.length === 0) return;
  if (pasted[0] && looksLikeHeader(pasted[0])) {
    pasted = pasted.slice(1);
  }
  if (pasted.length === 0) return;

  const startRow = focusedRow.value;
  const nextRows = [...rows.value];

  pasted.forEach((cols, offset) => {
    const idx = startRow + offset;
    const target = nextRows[idx];
    if (!target) return;

    if (props.field === 'both' && focusedCol.value === 'productWeight' && cols.length >= 2) {
      target.productWeight = cols[0] ?? '';
      target.packageWeight = cols[1] ?? '';
      return;
    }

    const val = cols.length === 1 ? cols[0] : (cols[cols.length - 1] ?? '');
    if (val !== undefined) {
      target[focusedCol.value] = val;
    }
  });

  rows.value = nextRows;
};

const parseWeight = (raw: string): { value: number | null; valid: boolean } => {
  const trimmed = raw.trim();
  if (!trimmed) return { value: null, valid: true };
  const cleaned = trimmed.replace(/[^0-9.-]/g, '');
  if (!cleaned) return { value: null, valid: false };
  const num = Number(cleaned);
  if (!Number.isFinite(num) || num < 0) return { value: null, valid: false };
  return { value: Math.round(num), valid: true };
};

const validUpdates = computed<PreorderWeightBulkUpdate[]>(() => {
  const updates: PreorderWeightBulkUpdate[] = [];
  for (const row of rows.value) {
    const update: PreorderWeightBulkUpdate = { id: row.id };
    let changed = false;

    if (showProductWeight.value) {
      const parsed = parseWeight(row.productWeight);
      if (parsed.valid && parsed.value !== row.initialProductWeight) {
        update.productWeight = parsed.value;
        changed = true;
      }
    }

    if (showPackageWeight.value) {
      const parsed = parseWeight(row.packageWeight);
      if (parsed.valid && parsed.value !== row.initialPackageWeight) {
        update.packageWeight = parsed.value;
        changed = true;
      }
    }

    if (changed) {
      updates.push(update);
    }
  }
  return updates;
});

const closeDialog = () => {
  if (props.loading) return;
  emit('update:modelValue', false);
};

const copyAllNames = () => {
  const names = rows.value.map((r) => r.name.trim()).filter((n) => n.length > 0);
  if (names.length === 0) {
    showWarningNotification('No product names to copy.');
    return;
  }
  void copyToClipboard(names.join('\n')).then(() => {
    showSuccessNotification(`Copied ${names.length} product name${names.length === 1 ? '' : 's'}.`);
  });
};

const onApply = () => {
  if (props.loading || validUpdates.value.length === 0) return;
  emit('apply', validUpdates.value);
};
</script>

<style scoped>
.bulk-paste-overlay {
  background: var(--tf-surface, #fff);
}

.bulk-paste-overlay__header {
  border-bottom: 1px solid var(--tf-border, rgba(128, 128, 128, 0.2));
}

.bulk-paste-overlay__footer {
  border-top: 1px solid var(--tf-border, rgba(128, 128, 128, 0.2));
}

.bulk-paste-grid-wrap {
  border: 1px solid var(--tf-border, rgba(128, 128, 128, 0.25));
  border-radius: 6px;
  overflow: hidden;
}

.bulk-paste-grid {
  width: 100%;
  border-collapse: collapse;
  font-size: 13px;
}

.bulk-paste-grid th,
.bulk-paste-grid td {
  border-bottom: 1px solid var(--tf-border, rgba(128, 128, 128, 0.16));
  border-right: 1px solid var(--tf-border, rgba(128, 128, 128, 0.16));
  padding: 4px 8px;
}

.bulk-paste-grid th {
  background: var(--tf-surface-subtle, rgba(128, 128, 128, 0.08));
  text-align: left;
  font-weight: 600;
}

.bulk-paste-grid td:last-child,
.bulk-paste-grid th:last-child {
  border-right: none;
}

.bulk-paste-grid__sl {
  width: 48px;
  text-align: center !important;
}

.bulk-paste-grid__name {
  max-width: 260px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.bulk-paste-grid__val {
  width: 165px;
}

.bulk-paste-cell {
  width: 100%;
  border: none;
  outline: none;
  background: transparent;
  color: inherit;
  padding: 4px 6px;
  font-family: var(--tf-font-mono, monospace);
  text-align: right;
}

.bulk-paste-cell:focus {
  background: rgba(25, 118, 210, 0.08);
  border-radius: 4px;
}
</style>
