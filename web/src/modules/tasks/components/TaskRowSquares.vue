<template>
  <div class="task-row-squares row no-wrap items-stretch">
    <button
      v-if="item.entry_type === 'task'"
      type="button"
      class="task-row-square task-row-square--priority"
      :class="`task-row-square--${priorityGroup}`"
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
      :class="`task-row-square--${statusGroupName}`"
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
      :class="`task-row-square--${dueGroup}`"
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
import { date } from 'quasar';
import { computed } from 'vue';
import { statusGroup, type TfStatusGroup } from 'src/utils/statusMap';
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

const priorityGroup = computed(() => statusGroup(props.item.priority ?? 'medium'));
const statusGroupName = computed(() => statusGroup(props.item.status ?? 'todo'));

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

const dueGroup = computed((): TfStatusGroup => {
  const d = remainingDays.value;
  if (d === null) return 'wait';
  if (d < 0) return 'bad';
  if (d <= 2) return 'attention';
  return 'progress';
});

const dueTooltip = computed(() => {
  const raw = props.item.due_date;
  if (!raw) return '';
  const d = parseYmdStart(raw);
  if (!d) return raw;
  return date.formatDate(d, 'MMMM DD. YYYY');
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
  flex-shrink: 0;
  height: 100%;
  min-height: 44px;
}

.task-row-square {
  display: flex;
  align-items: center;
  justify-content: center;
  align-self: stretch;
  height: 100%;
  width: auto;
  min-width: 44px;
  aspect-ratio: 1;
  padding: 0 4px;
  border: 0;
  cursor: pointer;
  flex-shrink: 0;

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
  color: var(--tf-status-ink);
  word-break: break-word;
}

.task-row-square--wait {
  --tf-status-color: var(--tf-status-wait);
  --tf-status-soft: var(--tf-status-wait-soft);
  --tf-status-ink: var(--tf-neutral-muted);
  background: var(--tf-status-soft);
}
.task-row-square--attention {
  --tf-status-color: var(--tf-status-attention);
  --tf-status-soft: var(--tf-status-attention-soft);
  --tf-status-ink: var(--tf-neutral-ink);
  background: var(--tf-status-soft);
}
.task-row-square--progress {
  --tf-status-color: var(--tf-status-progress);
  --tf-status-soft: var(--tf-status-progress-soft);
  --tf-status-ink: var(--tf-neutral-ink);
  background: var(--tf-status-soft);
}
.task-row-square--done {
  --tf-status-color: var(--tf-status-done);
  --tf-status-soft: var(--tf-status-done-soft);
  --tf-status-ink: var(--tf-neutral-ink);
  background: var(--tf-status-soft);
}
.task-row-square--bad {
  --tf-status-color: var(--tf-status-bad);
  --tf-status-soft: var(--tf-status-bad-soft);
  --tf-status-ink: var(--tf-neutral-ink);
  background: var(--tf-status-soft);
}
</style>