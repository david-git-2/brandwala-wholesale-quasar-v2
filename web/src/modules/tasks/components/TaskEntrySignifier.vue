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
  width: 28px;
  height: 28px;
  border-radius: var(--tf-radius-sm, 8px);
  font-family: var(--tf-font-mono, monospace);
  font-size: 22px;
  font-weight: 700;
  line-height: 1;
  color: #d2042d;
  background: transparent;
  border: 0;
  padding: 0;
  flex-shrink: 0;
}

:global(.body--dark) .task-signifier {
  color: #fb7185;
}

.task-signifier--interactive {
  cursor: pointer;

  &:hover:not(:disabled) {
    background: var(--tf-neutral-100, rgba(0, 0, 0, 0.05));
    color: #b00326;
  }

  &:disabled {
    opacity: 0.5;
    cursor: not-allowed;
  }
}

.task-signifier--done {
  opacity: 0.75;
}
</style>
