<script setup lang="ts">
import { COMMENT_ENTITY_TYPE } from '../types/commentEntityTypes';
import RecordCommentsDialog from './RecordCommentsDialog.vue';

const open = defineModel<boolean>({ default: false });

defineProps<{
  orderId: number;
  readonly?: boolean;
}>();
</script>

<template>
  <RecordCommentsDialog
    v-model="open"
    :entity-type="COMMENT_ENTITY_TYPE.shopOrder"
    :entity-id="String(orderId)"
    :readonly="readonly"
  />
</template>