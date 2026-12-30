<template>
  <q-dialog :model-value="modelValue" @update:model-value="$emit('update:modelValue', $event)">
    <q-card style="min-width: 360px; max-width: 92vw">
      <q-card-section class="row items-center q-pb-none">
        <div class="text-subtitle1 text-weight-bold">Create group</div>
        <q-space />
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" aria-label="Close" />
      </q-card-section>

      <q-card-section class="q-pt-sm q-gutter-y-sm">
        <q-input
          v-model="name"
          outlined
          dense
          hide-bottom-space
          label="Group name *"
          autofocus
          @keyup.enter="submit"
        />
        <q-select
          v-model="type"
          outlined
          dense
          hide-bottom-space
          emit-value
          map-options
          label="Type *"
          :options="typeOptions"
        />
        <q-input
          v-if="type === 'customer'"
          v-model.number="profitRate"
          type="number"
          min="0"
          step="0.5"
          outlined
          dense
          hide-bottom-space
          label="Profit rate (%)"
          suffix="%"
        />
      </q-card-section>

      <q-card-actions align="right" class="q-pt-none q-pa-md">
        <q-btn flat no-caps label="Cancel" :ripple="false" v-close-popup />
        <TfBtn
          variant="primary"
          size="md"
          label="Create"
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
import type { PpPeopleGroupType } from '../types/ppPeople';

const props = defineProps<{
  modelValue: boolean;
  defaultType: PpPeopleGroupType;
  loading?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  submit: [payload: { name: string; type: PpPeopleGroupType; profitRate?: number }];
}>();

const name = ref('');
const type = ref<PpPeopleGroupType>('customer');
const profitRate = ref<number>(8);

const typeOptions = [
  { label: 'Customer', value: 'customer' as const },
  { label: 'Supplier', value: 'supplier' as const },
  { label: 'Cargo', value: 'cargo' as const },
];

watch(
  () => props.modelValue,
  (open) => {
    if (open) {
      name.value = '';
      type.value = props.defaultType;
      profitRate.value = 8;
    }
  },
);

const canSubmit = computed(() => {
  if (!name.value.trim().length) return false;
  if (type.value === 'customer') {
    const rate = Number(profitRate.value);
    return Number.isFinite(rate) && rate >= 0;
  }
  return true;
});

const submit = () => {
  if (!canSubmit.value) return;
  emit('submit', {
    name: name.value.trim(),
    type: type.value,
    ...(type.value === 'customer' ? { profitRate: Number(profitRate.value) } : {}),
  });
};
</script>