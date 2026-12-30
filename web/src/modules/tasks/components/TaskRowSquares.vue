<template>
  <div class="task-row-squares row no-wrap items-stretch">
    <button
      v-if="item.entry_type === 'task'"
      type="button"
      class="task-row-square task-row-square--priority"
      :class="`task-row-square--${priorityTone}`"
      :disabled="disabled"
      :aria-label="`Priority: ${priorityLabel}. Change priority`"
      @click.stop
    >
      <span class="task-row-square__label">{{ priorityShort }}</span>
      <q-menu auto-close>
        <q-list dense style="min-width: 140px">
          <q-item
            v-for="opt in priorityOptions"
            :key="opt.value"
            clickable
            :active="item.priority === opt.value"
            @click="emit('change-priority', opt.value)"
          >
            <q-item-section>{{ opt.label }}</q-item-section>
          </q-item>
        </q-list>
      </q-menu>
    </button>

    <button
      v-if="item.entry_type === 'task'"
      type="button"
      class="task-row-square task-row-square--status"
      :class="`task-row-square--${statusTone}`"
      :disabled="disabled"
      :aria-label="`Status: ${statusLabel}. Change status`"
      @click.stop
    >
      <span class="task-row-square__label">{{ statusShort }}</span>
      <q-menu auto-close>
        <q-list dense style="min-width: 140px">
          <q-item
            v-for="opt in statusOptions"
            :key="opt.value"
            clickable
            :active="item.status === opt.value"
            @click="emit('change-status', opt.value)"
          >
            <q-item-section>{{ opt.label }}</q-item-section>
          </q-item>
        </q-list>
      </q-menu>
    </button>

    <button
      v-if="showDueSquare"
      type="button"
      class="task-row-square task-row-square--due"
      :class="`task-row-square--${dueTone}`"
      :disabled="disabled"
      :aria-label="dueAriaLabel"
      @click.stop
    >
      <span class="task-row-square__label">{{ daysLabel }}</span>
      <q-tooltip v-if="item.due_date">{{ dueTooltip }}</q-tooltip>
      <q-menu auto-close>
        <q-date
          :model-value="item.due_date ?? ''"
          mask="YYYY-MM-DD"
          @update:model-value="onDuePicked"
        >
          <div class="row items-center justify-between q-px-sm q-pb-sm">
            <q-btn
              v-close-popup
              flat
              dense
              label="Clear"
              color="grey-7"
              @click="emit('change-due-date', null)"
            />
            <q-btn v-close-popup flat dense label="Close" color="primary" />
          </div>
        </q-date>
      </q-menu>
    </button>
  </div>
</template>

<script setup lang="ts">
import { formatAppDate } from 'src/utils/dateTime';
import { computed } from 'vue';
import { normalizeStatus } from 'src/utils/statusMap';
import type { TaskItem, TaskPriority, TaskStatus } from '../types';

const props = withDefaults(
  defineProps<{
    item: TaskItem;
    statusOptions: Array<{ label: string; value: TaskStatus }>;
    priorityOptions: Array<{ label: string; value: TaskPriority }>;
    disabled?: boolean;
  }>(),
  { disabled: false },
);

const emit = defineEmits<{
  'change-status': [TaskStatus];
  'change-priority': [TaskPriority];
  'change-due-date': [string | null];
}>();

const priorityTone = computed(() => {
  const p = normalizeStatus(props.item.priority ?? 'medium');
  if (p === 'urgent') return 'pri-urgent';
  if (p === 'high') return 'pri-high';
  if (p === 'low') return 'pri-low';
  return 'pri-med';
});

const statusTone = computed(() => {
  const s = normalizeStatus(props.item.status ?? 'todo');
  if (s === 'done') return 'st-done';
  if (s === 'in_progress') return 'st-doing';
  return 'st-todo';
});

const priorityLabel = computed(() => {
  const p = props.item.priority ?? 'medium';
  return props.priorityOptions.find((o) => o.value === p)?.label ?? p;
});

const statusLabel = computed(() => {
  const s = props.item.status ?? 'todo';
  return props.statusOptions.find((o) => o.value === s)?.label ?? s;
});

const priorityShort = computed(() => {
  const p = props.item.priority ?? 'medium';
  if (p === 'high') return 'Hi';
  if (p === 'low') return 'Lo';
  return 'Med';
});

const statusShort = computed(() => {
  const s = props.item.status ?? 'todo';
  if (s === 'in_progress') return 'Doing';
  if (s === 'done') return 'Done';
  return 'To do';
});

const showDueSquare = computed(
  () => props.item.entry_type === 'task' || props.item.entry_type === 'event',
);

const remainingDays = computed((): number | null => {
  const raw = props.item.due_date;
  if (!raw) return null;
  const due = parseYmdStart(raw);
  if (!due) return null;
  const today = startOfToday();
  const ms = due.getTime() - today.getTime();
  return Math.round(ms / (24 * 60 * 60 * 1000));
});

const daysLabel = computed(() => {
  const d = remainingDays.value;
  if (d === null) return '—';
  return `${d}d`;
});

const dueTone = computed(() => {
  const d = remainingDays.value;
  if (d === null) return 'due-none';
  if (d < 0) return 'due-overdue';
  if (d <= 2) return 'due-soon';
  return 'due-upcoming';
});

const dueTooltip = computed(() => {
  const raw = props.item.due_date;
  if (!raw) return '';
  const d = parseYmdStart(raw);
  if (!d) return raw;
  return formatAppDate(d, '');
});

const dueAriaLabel = computed(() => {
  if (!props.item.due_date) return 'No due date. Set due date';
  return `Remaining days: ${daysLabel.value}. Due ${dueTooltip.value}`;
});

function parseYmdStart(ymd: string): Date | null {
  const parts = ymd.split('-').map(Number);
  if (parts.length !== 3 || parts.some((n) => Number.isNaN(n))) return null;
  const [y, m, d] = parts;
  return new Date(y, m - 1, d);
}

function startOfToday(): Date {
  const now = new Date();
  return new Date(now.getFullYear(), now.getMonth(), now.getDate());
}

function onDuePicked(value: string | null) {
  emit('change-due-date', value || null);
}
</script>

<style scoped lang="scss">
.task-row-squares {
  align-self: stretch;
  flex: 1 0 auto;
  min-height: 44px;
  --task-chip-ink: #ffffff;
}

.task-row-square {
  display: flex;
  align-items: center;
  justify-content: center;
  align-self: stretch;
  width: 64px;
  min-width: 64px;
  padding: 0 6px;
  border: 0;
  cursor: pointer;
  flex-shrink: 0;
  background: var(--task-chip-bg);
  color: var(--task-chip-ink);

  &:disabled {
    opacity: 0.6;
    cursor: not-allowed;
  }

  &:last-child {
    border-top-right-radius: var(--tf-radius-sm, 8px);
    border-bottom-right-radius: var(--tf-radius-sm, 8px);
  }
}

.task-row-square__label {
  font-size: 11px;
  font-weight: 700;
  line-height: 1.15;
  text-align: center;
  color: var(--task-chip-ink);
  word-break: break-word;
}

.task-row-square--pri-low {
  --task-chip-bg: #475569;
}
.task-row-square--pri-med {
  --task-chip-bg: #a16207;
}
.task-row-square--pri-high {
  --task-chip-bg: #c2410c;
}
.task-row-square--pri-urgent {
  --task-chip-bg: #7f1d1d;
}

.task-row-square--st-todo {
  --task-chip-bg: #1e3a5f;
}
.task-row-square--st-doing {
  --task-chip-bg: #0369a1;
}
.task-row-square--st-done {
  --task-chip-bg: #15803d;
}

.task-row-square--due-none {
  --task-chip-bg: #3e4c59;
}
.task-row-square--due-upcoming {
  --task-chip-bg: #1b6b63;
}
.task-row-square--due-soon {
  --task-chip-bg: #8a5a2b;
}
.task-row-square--due-overdue {
  --task-chip-bg: #9c383c;
}
</style>