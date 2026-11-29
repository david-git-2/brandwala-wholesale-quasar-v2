<template>
  <button
    v-if="entryType === 'task'"
    type="button"
    class="task-signifier task-signifier--interactive"
    :class="{ 'task-signifier--done': isDone }"
    :disabled="disabled"
    :aria-label="isDone ? 'Mark task as to do' : 'Mark task as done'"
    @click.stop="emit('toggle')"
  >
    <q-tooltip>{{ isDone ? 'Mark as to do' : 'Mark as done' }}</q-tooltip>
    {{ signifier }}
  </button>
  <span
    v-else
    class="task-signifier"
    :aria-label="entryType === 'event' ? 'Event' : 'Note'"
  >
    {{ signifier }}
  </span>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import type { EntryType, TaskStatus } from '../types';

const props = withDefaults(
  defineProps<{
    entryType: EntryType;
    status?: TaskStatus | null;
    disabled?: boolean;
  }>(),
  {
    status: null,
    disabled: false,
  },
);

const emit = defineEmits<{
  toggle: [];
}>();

const isDone = computed(() => props.entryType === 'task' && props.status === 'done');

const signifier = computed(() => {
  if (props.entryType === 'event') return '○';
  if (props.entryType === 'note') return '-';
  return isDone.value ? '×' : '•';
});
</script>

<style scoped lang="scss">
.task-signifier {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 24px;
  height: 24px;
  border-radius: var(--tf-radius-sm, 8px);
  font-family: var(--tf-font-mono, monospace);
  font-size: 16px;
  font-weight: 700;
  line-height: 1;
  color: var(--tf-neutral-700, currentColor);
  background: transparent;
  border: 0;
  padding: 0;
  flex-shrink: 0;
}

.task-signifier--interactive {
  cursor: pointer;

  &:hover:not(:disabled) {
    background: var(--tf-neutral-100, rgba(0, 0, 0, 0.05));
    color: var(--tf-theme-primary, currentColor);
  }

  &:disabled {
    opacity: 0.5;
    cursor: not-allowed;
  }
}

.task-signifier--done {
  color: var(--tf-success, currentColor);
}
</style>
