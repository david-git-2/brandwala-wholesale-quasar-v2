<template>
  <div class="column col no-wrap overflow-hidden">
    <q-card flat bordered class="q-pa-xs flex-shrink-0 list-toolbar-card">
      <div class="row items-center no-wrap q-gutter-xs">
        <div class="col-grow">
          <q-input
            v-model="filters.search"
            outlined
            rounded
            dense
            clearable
            debounce="200"
            placeholder="Search Commons tasks…"
            hide-bottom-space
            data-test="commons-tasks-search"
          >
            <template #prepend>
              <q-icon name="ph ph-magnifying-glass" size="16px" />
            </template>
          </q-input>
        </div>
        <TfBtn
          variant="icon"
          size="md"
          icon="ph ph-funnel"
          aria-label="Filter Commons tasks"
          data-test="commons-tasks-filter-toggle"
          @click="filterSidebarOpen = !filterSidebarOpen"
        >
          <q-tooltip>Filter</q-tooltip>
        </TfBtn>
      </div>
      <div
        class="row no-wrap q-gutter-xs q-pt-xs overflow-auto"
        data-test="commons-task-summary"
      >
        <div
          v-for="chip in summaryChips"
          :key="chip.key"
          class="commons-summary-chip"
          :class="`commons-summary-chip--${chip.tone}`"
          :data-test="`commons-summary-${chip.key}`"
        >
          <span class="commons-summary-chip__count">{{ chip.count }}</span>
          <span class="commons-summary-chip__label">{{ chip.label }}</span>
        </div>
      </div>
    </q-card>

    <div class="col task-list-scroll q-mt-sm">
      <TfEmptyState
        v-if="!filteredItems.length"
        title="No Commons tasks match"
        message="Try changing filters or search."
      />

      <q-list v-else bordered separator class="task-list-surface">
        <q-item
          v-for="item in filteredItems"
          :key="item.id"
          clickable
          :ripple="false"
          class="commons-list-row items-stretch"
          :data-test="`commons-task-row-${item.id}`"
          @click="openDetail(item)"
        >
          <q-item-section class="commons-row-main q-py-sm">
            <q-item-label class="text-body2 text-weight-medium commons-row-title">
              <span class="text-grey-7">#{{ item.id }}</span>
              {{ item.title }}
            </q-item-label>
          </q-item-section>
          <q-item-section side class="commons-row-actions">
            <TfBtn
              variant="icon"
              size="sm"
              icon="ph ph-copy"
              :aria-label="`Copy prompt for task #${item.id}`"
              :data-test="`commons-row-copy-${item.id}`"
              @click.stop="copyPrompt(item)"
            >
              <q-tooltip>Copy agent prompt</q-tooltip>
            </TfBtn>
          </q-item-section>
          <q-item-section side class="commons-row-squares-section">
            <CommonsTaskRowSquares
              :status="item.status"
              :priority="item.priority"
              :tag="item.tag"
            />
          </q-item-section>
        </q-item>
      </q-list>
    </div>

    <FilterSidebar
      v-model="filterSidebarOpen"
      title="Commons filters"
      storage-key="commons-tasks-filter-sidebar"
    >
      <div class="column q-gutter-md">
        <q-select
          v-model="filters.status"
          :options="statusOptions"
          outlined
          dense
          emit-value
          map-options
          hide-bottom-space
          label="Status"
          data-test="commons-filter-status"
        />
        <q-select
          v-model="filters.priority"
          :options="priorityOptions"
          outlined
          dense
          emit-value
          map-options
          hide-bottom-space
          label="Priority"
        />
        <q-select
          v-model="filters.tag"
          :options="tagOptions"
          outlined
          dense
          emit-value
          map-options
          hide-bottom-space
          label="Tag"
        />
        <q-select
          v-model="filters.moduleTitle"
          :options="moduleOptions"
          outlined
          dense
          emit-value
          map-options
          hide-bottom-space
          label="Module"
        />
        <q-select
          v-model="filters.milestoneTitle"
          :options="milestoneOptions"
          outlined
          dense
          emit-value
          map-options
          hide-bottom-space
          label="Milestone"
        />
      </div>
    </FilterSidebar>

    <CommonsTaskDetailDrawer v-model="drawerOpen" :task="selectedTask" />
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { copyToClipboard, useQuasar } from 'quasar';
import FilterSidebar from 'src/components/FilterSidebar.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import CommonsTaskDetailDrawer from './CommonsTaskDetailDrawer.vue';
import CommonsTaskRowSquares from './CommonsTaskRowSquares.vue';
import {
  formatCommonsAgentPrompt,
  loadCommonsTasks,
  matchesCommonsFilters,
  type CommonsTaskFilters,
  type CommonsTaskListItem,
} from '../commons/loadCommonsTasks';

defineOptions({ name: 'CommonsTasksPanel' });

const $q = useQuasar();
const allItems = loadCommonsTasks();

const filterSidebarOpen = ref(false);
const drawerOpen = ref(false);
const selectedTask = ref<CommonsTaskListItem | null>(null);

const filters = ref<CommonsTaskFilters>({
  search: '',
  status: 'open',
  priority: 'all',
  tag: 'all',
  moduleTitle: 'all',
  milestoneTitle: 'all',
});

const statusOptions = [
  { label: 'Open (to do + in progress)', value: 'open' },
  { label: 'All statuses', value: 'all' },
  { label: 'To do', value: 'todo' },
  { label: 'In progress', value: 'in_progress' },
  { label: 'Done', value: 'done' },
] as const;

function distinctSorted(values: string[]): Array<{ label: string; value: string }> {
  return [...new Set(values)]
    .filter(Boolean)
    .sort((a, b) => a.localeCompare(b))
    .map((value) => ({ label: value, value }));
}

const priorityOptions = computed(() => [
  { label: 'All priorities', value: 'all' },
  ...distinctSorted(allItems.map((i) => i.priority)),
]);

const tagOptions = computed(() => [
  { label: 'All tags', value: 'all' },
  ...distinctSorted(allItems.map((i) => i.tag)),
]);

const moduleOptions = computed(() => [
  { label: 'All modules', value: 'all' },
  ...distinctSorted(allItems.map((i) => i.moduleTitle)),
]);

const milestoneOptions = computed(() => [
  { label: 'All milestones', value: 'all' },
  ...distinctSorted(allItems.map((i) => i.milestoneTitle)),
]);

const filteredItems = computed(() =>
  allItems.filter((item) => matchesCommonsFilters(item, filters.value)),
);

const TAG_ORDER = [
  'feature',
  'bug',
  'test',
  'refactor',
  'perf',
  'docs',
  'chore',
  'design',
  'research',
] as const;

function summaryTone(tag: string): string {
  if (tag === 'bug') return 'bug';
  if (tag === 'feature') return 'feature';
  if (tag === 'test') return 'test';
  if (tag === 'refactor' || tag === 'perf') return 'refactor';
  if (tag === 'design' || tag === 'research') return 'research';
  return 'chore';
}

function summaryLabel(tag: string): string {
  if (tag === 'perf') return 'Perf';
  if (tag === 'docs') return 'Docs';
  return tag.charAt(0).toUpperCase() + tag.slice(1);
}

const summaryChips = computed(() => {
  const counts = new Map<string, number>();
  for (const item of allItems) {
    const tag = item.tag.trim().toLowerCase() || 'other';
    counts.set(tag, (counts.get(tag) ?? 0) + 1);
  }
  const known = TAG_ORDER.filter((tag) => counts.has(tag));
  const extra = [...counts.keys()]
    .filter((tag) => !TAG_ORDER.includes(tag as (typeof TAG_ORDER)[number]))
    .sort((a, b) => a.localeCompare(b));
  const tags = [...known, ...extra];
  return [
    { key: 'total', label: 'Tasks', count: allItems.length, tone: 'total' },
    ...tags.map((tag) => ({
      key: tag,
      label: summaryLabel(tag),
      count: counts.get(tag) ?? 0,
      tone: summaryTone(tag),
    })),
  ];
});

function openDetail(item: CommonsTaskListItem) {
  selectedTask.value = item;
  drawerOpen.value = true;
}

async function copyPrompt(item: CommonsTaskListItem) {
  try {
    await copyToClipboard(formatCommonsAgentPrompt(item));
    $q.notify?.({ type: 'positive', message: `Copied prompt for #${item.id}`, timeout: 1800 });
  } catch {
    $q.notify?.({ type: 'negative', message: 'Could not copy prompt to clipboard' });
  }
}
</script>

<style scoped lang="scss">
.task-list-scroll {
  overflow-y: auto;
  overflow-x: hidden;
}

.task-list-surface {
  border-radius: var(--tf-radius-sm, 8px);
  background: var(--tf-neutral-0);
}

.commons-list-row {
  max-width: 100%;
  padding-top: 0;
  padding-bottom: 0;
  padding-right: 0;
}

.commons-row-main {
  min-width: 0;
}

.commons-row-title {
  overflow-wrap: anywhere;
}

.commons-row-actions {
  padding-right: 4px;
}

.commons-row-squares-section {
  padding: 0 !important;
  align-self: stretch;
  flex-shrink: 0;
}

.commons-summary-chip {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  min-width: 72px;
  padding: 6px 10px;
  border-radius: var(--tf-radius-sm, 8px);
  color: var(--tf-neutral-ink);
  background: color-mix(in srgb, var(--tag-accent) 14%, var(--tf-neutral-surface));
  border: 1px solid color-mix(in srgb, var(--tag-accent) 26%, transparent);
  flex-shrink: 0;
}

:global(body.body--dark) .commons-summary-chip {
  background: color-mix(in srgb, var(--tag-accent) 20%, var(--tf-neutral-surface));
  border-color: color-mix(in srgb, var(--tag-accent) 34%, transparent);
}

.commons-summary-chip__count {
  font-size: 16px;
  font-weight: 700;
  line-height: 1.1;
}

.commons-summary-chip__label {
  font-size: 11px;
  font-weight: 600;
}

.commons-summary-chip--total {
  --tag-accent: #64748b;
  background: var(--tf-neutral-surface);
  border-color: var(--tf-neutral-border, rgba(148, 163, 184, 0.35));
}

.commons-summary-chip--feature {
  --tag-accent: #0d9488;
}

.commons-summary-chip--bug {
  --tag-accent: var(--tf-error, #b91c1c);
}

.commons-summary-chip--test {
  --tag-accent: #7c3aed;
}

.commons-summary-chip--refactor {
  --tag-accent: #d97706;
}

.commons-summary-chip--research {
  --tag-accent: #0284c7;
}

.commons-summary-chip--chore {
  --tag-accent: #64748b;
}
</style>