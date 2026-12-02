<template>
  <div class="pp-order-line-batches-cell column q-gutter-y-xs full-width" @click.stop>
    <div v-if="!hasSupplier" class="text-caption text-grey-6 text-center">
      Assign supplier first
    </div>

    <template v-else>
      <div
        v-for="batch in batches"
        :key="batch.id"
        class="pp-order-line-batches-cell__row row items-center no-wrap q-gutter-x-xs"
      >
        <q-input
          :model-value="batchDrafts[batch.id]?.origin ?? batch.origin_order_number"
          dense
          borderless
          hide-bottom-space
          placeholder="Order #"
          input-class="excel-cell-input-native"
          class="excel-cell-input col pp-order-line-batches-cell__order-input"
          :disable="disabled || saving"
          aria-label="Store order number"
          @update:model-value="(val) => onDraftOrigin(batch.id, val)"
          @blur="() => saveExistingBatch(batch)"
          @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
        />
        <q-input
          :model-value="batchDrafts[batch.id]?.qty ?? String(batch.placed_qty)"
          type="number"
          min="1"
          step="1"
          dense
          borderless
          hide-bottom-space
          placeholder="Qty"
          input-class="font-mono text-center excel-cell-input-native"
          class="excel-cell-input excel-cell-input--qty-tint pp-order-line-batches-cell__qty-input"
          :disable="disabled || saving"
          aria-label="Batch ordered quantity"
          @update:model-value="(val) => onDraftQty(batch.id, val)"
          @blur="() => saveExistingBatch(batch)"
          @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
        />
        <TfBtn
          v-if="batch.uk_good_received <= 0"
          variant="icon"
          size="sm"
          icon="ph ph-x"
          class="shrink-0"
          :disable="disabled || saving"
          aria-label="Remove order batch"
          @click="emit('delete-batch', batch.id)"
        />
      </div>

      <div
        v-if="addingNew"
        class="pp-order-line-batches-cell__row row items-center no-wrap q-gutter-x-xs"
      >
        <q-input
          v-model="newOrigin"
          dense
          borderless
          hide-bottom-space
          placeholder="Order #"
          autofocus
          input-class="excel-cell-input-native"
          class="excel-cell-input col pp-order-line-batches-cell__order-input"
          :disable="disabled || saving"
          aria-label="New store order number"
          @keydown.enter="submitNewBatch"
          @keydown.esc="cancelAdd"
        />
        <q-input
          v-model="newQty"
          type="number"
          min="1"
          :max="remainingQty > 0 ? remainingQty : undefined"
          step="1"
          dense
          borderless
          hide-bottom-space
          placeholder="Qty"
          input-class="font-mono text-center excel-cell-input-native"
          class="excel-cell-input excel-cell-input--qty-tint pp-order-line-batches-cell__qty-input"
          :disable="disabled || saving"
          aria-label="New batch ordered quantity"
          @keydown.enter="submitNewBatch"
          @keydown.esc="cancelAdd"
        />
        <TfBtn
          variant="icon"
          size="sm"
          icon="ph ph-check"
          color="positive"
          class="shrink-0"
          :disable="disabled || saving || !canSubmitNew"
          aria-label="Save order batch"
          @click="submitNewBatch"
        />
        <TfBtn
          variant="icon"
          size="sm"
          icon="ph ph-x"
          class="shrink-0"
          :disable="saving"
          aria-label="Cancel add order batch"
          @click="cancelAdd"
        />
      </div>

      <TfBtn
        v-if="!addingNew && canAddMore"
        variant="tertiary"
        size="sm"
        icon="ph ph-plus"
        :label="batches.length === 0 ? 'Add order' : 'Add split order'"
        class="self-start pp-order-line-batches-cell__add-btn"
        :disable="disabled || saving"
        @click="startAdd"
      />
    </template>
  </div>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import type { PpPurchaseBatch } from '../../types/ppPurchaseRequest';

const props = withDefaults(
  defineProps<{
    batches: PpPurchaseBatch[];
    neededQty: number;
    hasSupplier: boolean;
    disabled?: boolean;
    saving?: boolean;
  }>(),
  {
    disabled: false,
    saving: false,
  },
);

const emit = defineEmits<{
  'save-batch': [payload: { batchId?: number | null; originOrderNumber: string; placedQty: number }];
  'delete-batch': [batchId: number];
}>();

const batchDrafts = reactive<Record<number, { origin: string; qty: string }>>({});

watch(
  () => props.batches,
  (list) => {
    const activeIds = new Set(list.map((b) => b.id));
    for (const key of Object.keys(batchDrafts)) {
      const id = Number(key);
      if (!activeIds.has(id)) {
        delete batchDrafts[id];
      }
    }
    for (const b of list) {
      batchDrafts[b.id] = {
        origin: b.origin_order_number,
        qty: String(b.placed_qty),
      };
    }
  },
  { immediate: true, deep: true },
);

const totalPlaced = computed(() =>
  props.batches.reduce((sum, b) => sum + (Number.isFinite(b.placed_qty) ? b.placed_qty : 0), 0),
);

const remainingQty = computed(() => Math.max(0, props.neededQty - totalPlaced.value));
const canAddMore = computed(() => remainingQty.value > 0);

const addingNew = ref(false);
const newOrigin = ref('');
const newQty = ref('');

const canSubmitNew = computed(() => {
  const originOk = newOrigin.value.trim().length > 0;
  const qtyNum = Number(newQty.value);
  return originOk && Number.isFinite(qtyNum) && qtyNum > 0;
});

const startAdd = () => {
  newOrigin.value = '';
  newQty.value = remainingQty.value > 0 ? String(remainingQty.value) : '1';
  addingNew.value = true;
};

const cancelAdd = () => {
  addingNew.value = false;
  newOrigin.value = '';
  newQty.value = '';
};

const submitNewBatch = () => {
  if (!canSubmitNew.value) return;
  const qtyNum = Number(newQty.value);
  emit('save-batch', {
    batchId: null,
    originOrderNumber: newOrigin.value.trim(),
    placedQty: qtyNum,
  });
  cancelAdd();
};

const onDraftOrigin = (batchId: number, val: string | number | null) => {
  if (!batchDrafts[batchId]) {
    batchDrafts[batchId] = { origin: '', qty: '0' };
  }
  batchDrafts[batchId].origin = val == null ? '' : String(val);
};

const onDraftQty = (batchId: number, val: string | number | null) => {
  if (!batchDrafts[batchId]) {
    batchDrafts[batchId] = { origin: '', qty: '0' };
  }
  batchDrafts[batchId].qty = val == null ? '' : String(val);
};

const saveExistingBatch = (batch: PpPurchaseBatch) => {
  const draft = batchDrafts[batch.id];
  if (!draft) return;
  const nextOrigin = draft.origin.trim();
  const nextQty = Number(draft.qty);
  if (!nextOrigin || !Number.isFinite(nextQty) || nextQty <= 0) {
    draft.origin = batch.origin_order_number;
    draft.qty = String(batch.placed_qty);
    return;
  }
  if (nextOrigin === batch.origin_order_number && nextQty === batch.placed_qty) {
    return;
  }
  emit('save-batch', {
    batchId: batch.id,
    originOrderNumber: nextOrigin,
    placedQty: nextQty,
  });
};
</script>

<style scoped>
.pp-order-line-batches-cell__row {
  min-width: 0;
  width: 100%;
}

.pp-order-line-batches-cell__order-input {
  min-width: 78px;
}

.pp-order-line-batches-cell__qty-input {
  width: 52px;
  flex: 0 0 52px;
}

.pp-order-line-batches-cell__add-btn {
  padding-left: 4px;
  padding-right: 6px;
  min-height: 24px;
  font-size: 11px;
}
</style>
