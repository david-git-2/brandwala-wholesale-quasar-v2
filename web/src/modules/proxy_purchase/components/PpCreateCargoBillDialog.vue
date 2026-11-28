<template>
  <q-dialog :model-value="modelValue" @update:model-value="$emit('update:modelValue', $event)">
    <q-card style="min-width: 360px; max-width: 92vw">
      <q-card-section class="row items-center q-pb-none">
        <div class="text-subtitle1 text-weight-bold">Cargo bill</div>
        <q-space />
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" />
      </q-card-section>
      <q-card-section class="q-pt-sm q-gutter-y-sm">
        <div class="text-caption text-grey-7">{{ shipmentLabel }}</div>
        <q-input v-model.number="amount" outlined dense type="number" min="0" label="Amount *" />
        <q-select
          v-model="currencyCode"
          outlined
          dense
          emit-value
          map-options
          label="Currency"
          :options="currencyOptions"
        />
        <q-input v-model="note" outlined dense type="textarea" autogrow label="Note" />
      </q-card-section>
      <q-card-actions align="right" class="q-pa-md q-pt-none">
        <q-btn flat no-caps label="Cancel" v-close-popup />
        <TfBtn variant="primary" size="md" label="Create" :loading="loading" :disable="!canSubmit" @click="submit" />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import type { PpShipment } from '../types/ppShipment';
import { PP_ORDER_LINE_CURRENCY_OPTIONS } from '../utils/ppOrderLineCurrencies';

const props = defineProps<{
  modelValue: boolean;
  shipment: PpShipment | null;
  loading?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  submit: [payload: { amount: number; currencyCode: string; note: string | null }];
}>();

const amount = ref<number | null>(null);
const currencyCode = ref('BDT');
const note = ref('');

const currencyOptions = PP_ORDER_LINE_CURRENCY_OPTIONS;

const shipmentLabel = computed(() => {
  const s = props.shipment;
  if (!s) return '';
  return `${s.name} · ${s.shipment_code}`;
});

watch(
  () => props.modelValue,
  (open) => {
    if (open) {
      amount.value = null;
      currencyCode.value = 'BDT';
      note.value = '';
    }
  },
);

const canSubmit = computed(() => {
  const a = amount.value;
  return a != null && Number.isFinite(a) && a > 0 && currencyCode.value.trim().length > 0;
});

const submit = () => {
  if (!canSubmit.value || amount.value == null) return;
  emit('submit', {
    amount: amount.value,
    currencyCode: currencyCode.value,
    note: note.value.trim() || null,
  });
};
</script>