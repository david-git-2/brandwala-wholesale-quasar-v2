<script setup lang="ts">
import TfBtn from 'src/components/ui/TfBtn.vue';
import CommentPanel from './CommentPanel.vue';

const open = defineModel<boolean>({ default: false });

withDefaults(
  defineProps<{
    entityType: string;
    entityId: string;
    title?: string;
    readonly?: boolean;
  }>(),
  {
    title: 'Comments',
    readonly: false,
  },
);
</script>

<template>
  <q-dialog v-model="open">
    <q-card flat bordered style="width: 520px; max-width: 95vw">
      <q-card-section class="row items-center justify-between q-pb-sm">
        <div class="text-subtitle1 text-weight-bold">{{ title }}</div>
        <TfBtn variant="icon" icon="ph ph-x" aria-label="Close" @click="open = false" />
      </q-card-section>
      <q-separator />
      <q-card-section>
        <CommentPanel
          :entity-type="entityType"
          :entity-id="entityId"
          :readonly="readonly"
        />
      </q-card-section>
    </q-card>
  </q-dialog>
</template>