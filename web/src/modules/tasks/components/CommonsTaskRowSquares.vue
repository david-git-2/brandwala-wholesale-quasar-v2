<template>
  <div class="commons-row-squares row no-wrap items-stretch">
    <p
      class="commons-row-square"
      :class="`commons-row-square--${priorityTone}`"
      :aria-label="`Priority: ${priority}`"
    >
      <span class="commons-row-square__label">{{ priorityShort }}</span>
    </p>
    <p
      class="commons-row-square"
      :class="`commons-row-square--${statusTone}`"
      :aria-label="`Status: ${statusLabel}`"
    >
      <span class="commons-row-square__label">{{ statusShort }}</span>
    </p>
    <p
      class="commons-row-square"
      :class="`commons-row-square--${tagTone}`"
      :aria-label="`Tag: ${tag}`"
    >
      <span class="commons-row-square__label">{{ tagShort }}</span>
    </p>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import { normalizeStatus } from 'src/utils/statusMap';

defineOptions({ name: 'CommonsTaskRowSquares' });

const props = defineProps<{
  status: string;
  priority: string;
  tag: string;
}>();

const statusLabel = computed(() => props.status.replace(/_/g, ' '));

const priorityTone = computed(() => {
  const p = normalizeStatus(props.priority);
  if (p === 'urgent') return 'pri-urgent';
  if (p === 'high') return 'pri-high';
  if (p === 'medium') return 'pri-med';
  return 'pri-low';
});

const statusTone = computed(() => {
  const s = normalizeStatus(props.status);
  if (s === 'done') return 'st-done';
  if (s === 'in_progress') return 'st-doing';
  return 'st-todo';
});

const tagTone = computed(() => {
  const t = normalizeStatus(props.tag);
  if (t === 'bug') return 'tag-bug';
  if (t === 'feature') return 'tag-feature';
  if (t === 'test') return 'tag-test';
  if (t === 'refactor' || t === 'perf') return 'tag-refactor';
  if (t === 'design' || t === 'research') return 'tag-research';
  return 'tag-chore';
});

const priorityShort = computed(() => {
  const p = normalizeStatus(props.priority);
  if (p === 'urgent') return 'Urg';
  if (p === 'high') return 'Hi';
  if (p === 'low') return 'Lo';
  if (p === 'none') return '—';
  return 'Med';
});

const statusShort = computed(() => {
  const s = normalizeStatus(props.status);
  if (s === 'in_progress') return 'Doing';
  if (s === 'done') return 'Done';
  return 'To do';
});

const tagShort = computed(() => {
  const t = normalizeStatus(props.tag);
  if (t === 'feature') return 'Feat';
  if (t === 'refactor') return 'Ref';
  if (t === 'research') return 'Res';
  if (t === 'chore') return 'Chore';
  if (t.length <= 5) return t || '—';
  return t.slice(0, 4);
});
</script>

<style scoped lang="scss">
.commons-row-squares {
  align-self: stretch;
  flex: 1 0 auto;
  min-height: 44px;
  margin: 0;
  --commons-ink: #ffffff;
}

.commons-row-square {
  display: flex;
  align-items: center;
  justify-content: center;
  align-self: stretch;
  width: 64px;
  min-width: 64px;
  padding: 0 6px;
  margin: 0;
  flex-shrink: 0;
  background: var(--commons-chip-bg);
  color: var(--commons-ink);

  &:last-child {
    border-top-right-radius: var(--tf-radius-sm, 8px);
    border-bottom-right-radius: var(--tf-radius-sm, 8px);
  }
}

.commons-row-square__label {
  font-size: 11px;
  font-weight: 700;
  line-height: 1.15;
  text-align: center;
  word-break: break-word;
  text-transform: capitalize;
}

.commons-row-square--pri-low {
  --commons-chip-bg: #475569;
}

.commons-row-square--pri-med {
  --commons-chip-bg: #a16207;
}

.commons-row-square--pri-high {
  --commons-chip-bg: #c2410c;
}

.commons-row-square--pri-urgent {
  --commons-chip-bg: #991b1b;
}

.commons-row-square--st-todo {
  --commons-chip-bg: #1e40af;
}

.commons-row-square--st-doing {
  --commons-chip-bg: #0369a1;
}

.commons-row-square--st-done {
  --commons-chip-bg: #166534;
}

.commons-row-square--tag-bug,
.commons-row-square--tag-feature,
.commons-row-square--tag-test,
.commons-row-square--tag-chore,
.commons-row-square--tag-refactor,
.commons-row-square--tag-research {
  --commons-chip-bg: color-mix(in srgb, var(--tag-accent) 14%, var(--tf-neutral-surface));
  --commons-ink: var(--tf-neutral-ink);
}

:global(body.body--dark) .commons-row-square--tag-bug,
:global(body.body--dark) .commons-row-square--tag-feature,
:global(body.body--dark) .commons-row-square--tag-test,
:global(body.body--dark) .commons-row-square--tag-chore,
:global(body.body--dark) .commons-row-square--tag-refactor,
:global(body.body--dark) .commons-row-square--tag-research {
  --commons-chip-bg: color-mix(in srgb, var(--tag-accent) 20%, var(--tf-neutral-surface));
}

.commons-row-square--tag-bug {
  --tag-accent: var(--tf-error, #b91c1c);
}

.commons-row-square--tag-feature {
  --tag-accent: #0d9488;
}

.commons-row-square--tag-test {
  --tag-accent: #7c3aed;
}

.commons-row-square--tag-chore {
  --tag-accent: #64748b;
}

.commons-row-square--tag-refactor {
  --tag-accent: #d97706;
}

.commons-row-square--tag-research {
  --tag-accent: #0284c7;
}
</style>