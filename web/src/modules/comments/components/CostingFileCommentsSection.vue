<script setup lang="ts">
import { COMMENT_ENTITY_TYPE } from '../types/commentEntityTypes';
import CommentPanel from './CommentPanel.vue';

const props = defineProps<{
  costingFileId: number;
  readonly?: boolean;
}>();
</script>

<template>
  <q-card flat class="floating-surface shadow-1 q-mt-md">
    <q-card-section>
      <CommentPanel
        :entity-type="COMMENT_ENTITY_TYPE.costingFile"
        :entity-id="String(props.costingFileId)"
        :readonly="readonly"
      />
    </q-card-section>
  </q-card>
</template>