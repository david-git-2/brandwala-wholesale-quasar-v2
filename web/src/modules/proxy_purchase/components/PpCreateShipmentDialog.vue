<template>
  <q-dialog :model-value="modelValue" @update:model-value="$emit('update:modelValue', $event)">
    <q-card style="min-width: 360px; max-width: 92vw">
      <q-card-section class="row items-center q-pb-none">
        <div class="text-subtitle1 text-weight-bold">Add shipment</div>
        <q-space />
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" aria-label="Close" />
      </q-card-section>

      <q-card-section class="q-pt-sm q-gutter-y-sm">
        <q-input
          v-model="name"
          outlined
          dense
          hide-bottom-space
          label="Shipment name *"
          autofocus
          @keyup.enter="submit"
        />
        <q-select
          v-model="cargoGroupId"
          outlined
          dense
          emit-value
          map-options
          clearable
          label="Cargo group"
          :options="cargoOptions"
          :loading="cargoGroupsLoading"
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
import { usePpPeopleGroupsQuery } from '../composables/usePpPeopleGroupsQuery';
import type { PpPeopleGroupType } from '../types/ppPeople';

const props = defineProps<{
  modelValue: boolean;
  loading?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  submit: [payload: { name: string; pp_cargo_group_id?: number | null }];
}>();

const cargoTab = ref<PpPeopleGroupType>('cargo');
const cargoGroupsQuery = usePpPeopleGroupsQuery(cargoTab);

const name = ref('');
const cargoGroupId = ref<number | null>(null);

const cargoOptions = computed(() =>
  (cargoGroupsQuery.data.value ?? []).map((g) => ({ label: g.name, value: g.id })),
);
const cargoGroupsLoading = computed(() => cargoGroupsQuery.isPending.value);

watch(
  () => props.modelValue,
  (open) => {
    if (open) {
      name.value = '';
      cargoGroupId.value = null;
    }
  },
);

const canSubmit = computed(() => name.value.trim().length > 0 && !props.loading);

const submit = () => {
  if (!canSubmit.value) return;
  emit('submit', { name: name.value.trim(), pp_cargo_group_id: cargoGroupId.value });
};
</script>