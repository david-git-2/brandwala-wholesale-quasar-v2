<template>
  <q-dialog :model-value="modelValue" @update:model-value="$emit('update:modelValue', $event)">
    <q-card class="pp-add-shipment-dialog" style="min-width: 400px; max-width: 92vw">
      <q-card-section class="row items-center q-pb-none">
        <div class="text-subtitle1 text-weight-bold">Add to shipment</div>
        <q-space />
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" />
      </q-card-section>

      <q-card-section class="q-pt-sm q-gutter-y-sm">
        <q-select
          v-model="shipmentId"
          outlined
          dense
          emit-value
          map-options
          options-dense
          label="Shipment *"
          :options="shipmentOptions"
          :loading="shipmentsLoading"
        />
        <div v-for="entry in lineEntries" :key="entry.lineId" class="row items-center q-gutter-sm">
          <div class="col text-caption ellipsis">#{{ entry.lineId }}</div>
          <q-input
            v-model.number="entry.qty"
            class="col-4"
            type="number"
            dense
            outlined
            min="0"
            :max="entry.maxQty"
            label="Qty"
          />
          <span class="col text-caption text-grey-7">max {{ entry.maxQty }}</span>
        </div>
      </q-card-section>

      <q-card-actions align="right" class="q-pt-none q-pa-md">
        <q-btn flat no-caps label="Cancel" :ripple="false" v-close-popup />
        <TfBtn
          variant="primary"
          size="md"
          label="Add"
          :loading="loading"
          :disable="!canSubmit"
          @click="submit"
        />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import type { PpShipmentSelectOption } from '../types/ppShipment';
import { ppOrderLineRemainingShipQty } from '../utils/ppShipmentAllocations';

const props = defineProps<{
  modelValue: boolean;
  lines: PpOrderLine[];
  shipmentOptions: PpShipmentSelectOption[];
  shipmentsLoading?: boolean;
  loading?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  submit: [payload: { shipmentId: number; allocations: { order_line_id: number; qty: number }[] }];
}>();

const shipmentId = ref<number | null>(null);
const lineEntries = ref<{ lineId: number; qty: number; maxQty: number }[]>([]);

watch(
  () => props.modelValue,
  (open) => {
    if (!open) return;
    shipmentId.value = null;
    lineEntries.value = props.lines.map((line) => {
      const maxQty = ppOrderLineRemainingShipQty(line);
      return { lineId: line.id, qty: maxQty > 0 ? maxQty : 0, maxQty };
    });
  },
);

const canSubmit = computed(() => {
  if (shipmentId.value == null) return false;
  return lineEntries.value.some((e) => e.qty > 0 && e.qty <= e.maxQty);
});

const submit = () => {
  if (!canSubmit.value || shipmentId.value == null) return;
  const allocations = lineEntries.value
    .filter((e) => e.qty > 0)
    .map((e) => ({ order_line_id: e.lineId, qty: e.qty }));
  emit('submit', { shipmentId: shipmentId.value, allocations });
};
</script>