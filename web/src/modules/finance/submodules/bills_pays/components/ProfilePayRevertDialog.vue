<template>
  <TfConfirmDialog
    :model-value="modelValue"
    :title="title || 'Revert transaction?'"
    :message="
      description
        || 'The original stays on the list as reverted. A reversal pay will undo the cash movement.'
    "
    destructive
    :confirm-label="confirmLabel || 'Revert'"
    :confirm-loading="loading"
    @update:model-value="$emit('update:modelValue', $event)"
    @confirm="onConfirm"
    @cancel="onCancel"
  >
    <q-input
      v-model="reason"
      class="q-mt-md"
      outlined
      dense
      label="Reason *"
      placeholder="e.g. Wrong FX rate or amount entered"
      type="textarea"
      autogrow
      :error="showReasonError"
      error-message="Please enter a reason before confirming"
      @update:model-value="showReasonError = false"
    />
  </TfConfirmDialog>
</template>

<script setup lang="ts">
import { ref, watch } from 'vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';

const props = defineProps<{
  modelValue: boolean;
  loading?: boolean;
  title?: string;
  description?: string;
  confirmLabel?: string;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  confirm: [reason: string];
}>();

const reason = ref('');
const showReasonError = ref(false);

watch(
  () => props.modelValue,
  (open) => {
    if (open) {
      reason.value = '';
      showReasonError.value = false;
    }
  },
);

const onCancel = () => {
  emit('update:modelValue', false);
};

const onConfirm = () => {
  const trimmed = reason.value.trim();
  if (!trimmed) {
    showReasonError.value = true;
    return;
  }
  emit('confirm', trimmed);
};
</script>
