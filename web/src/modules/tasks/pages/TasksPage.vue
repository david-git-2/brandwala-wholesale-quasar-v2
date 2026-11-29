<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <q-card flat bordered class="q-pa-xs flex-shrink-0 list-toolbar-card">
      <div class="row items-center justify-between no-wrap q-gutter-xs">
        <div class="col-grow">
          <q-input
            v-model="filters.search"
            outlined
            rounded
            dense
            clearable
            debounce="300"
            placeholder="Search entries…"
            hide-bottom-space
          >
            <template #prepend>
              <q-icon name="ph ph-magnifying-glass" size="16px" />
            </template>
          </q-input>
        </div>
        <div class="row items-center no-wrap q-gutter-xs flex-shrink-0">
          <TfBtn
            variant="icon"
            size="md"
            icon="ph ph-funnel"
            aria-label="Group and filter"
            @click="filterSidebarOpen = !filterSidebarOpen"
          >
            <q-tooltip>Group &amp; Filter</q-tooltip>
          </TfBtn>
          <TfBtn
            variant="icon"
            size="md"
            icon="ph ph-gear"
            aria-label="Configure task projects"
            @click="configDialogOpen = true"
          >
            <q-tooltip>Manage Projects</q-tooltip>
          </TfBtn>
          <TfBtn
            v-if="items.length"
            variant="primary"
            size="md"
            icon="ph ph-plus"
            label="New Entry"
            @click="openCreateDrawer"
          />
        </div>
      </div>
    </q-card>

    <div class="col overflow-auto q-mt-sm">
      <TfSkeletonRows v-if="isLoading && !items.length" :rows="8" :cols="4" />

      <TfEmptyState
        v-else-if="!items.length"
        title="No entries yet"
        message="Create your first task, event, or note to get started."
      >
        <TfBtn variant="primary" size="md" icon="ph ph-plus" label="New Entry" @click="openCreateDrawer" />
      </TfEmptyState>

      <div v-else class="column q-gutter-sm">
        <section v-for="group in groupedSections" :key="group.key" class="column q-gutter-xs">
          <div
            v-if="groupBy !== 'none'"
            class="row items-center justify-between q-px-xs text-caption text-weight-medium task-group-header"
          >
            <span>{{ group.label }}</span>
            <span>{{ group.rows.length }}</span>
          </div>

          <q-list bordered separator class="task-list-surface">
            <q-item
              v-for="item in group.rows"
              :key="item.id"
              clickable
              :ripple="false"
              class="task-list-row"
              @click="openEditDrawer(item)"
            >
              <q-item-section side class="q-pr-sm">
                <TaskEntrySignifier
                  :entry-type="item.entry_type"
                  :status="item.status"
                  :disabled="toggleTaskStatus.isPending.value"
                  @toggle="onToggleTask(item)"
                />
              </q-item-section>

              <q-item-section>
                <q-item-label
                  class="text-body2 text-weight-medium"
                  :class="{ 'task-title-done': item.entry_type === 'task' && item.status === 'done' }"
                >
                  {{ item.title }}
                </q-item-label>
                <q-item-label v-if="item.description" caption lines="1">
                  {{ item.description }}
                </q-item-label>
              </q-item-section>

              <q-item-section side>
                <div class="row items-center q-gutter-xs no-wrap">
                  <q-badge v-if="item.project_slug" outline color="primary">
                    {{ projectNameBySlug.get(item.project_slug) ?? item.project_slug }}
                  </q-badge>
                  <span v-if="item.due_date" class="text-caption task-meta-date">
                    {{ item.due_date }}
                  </span>
                  <span v-if="item.assigned_user_ids.length" class="text-caption task-meta-assignees">
                    {{ formatAssignees(item.assigned_user_ids) }}
                  </span>
                  <TfStatusBadge
                    v-if="item.entry_type === 'task' && item.priority"
                    :status="item.priority"
                    size="sm"
                  />
                  <TfStatusBadge
                    v-if="item.entry_type === 'task' && item.status"
                    :status="item.status"
                    size="sm"
                  />
                </div>
              </q-item-section>
            </q-item>
          </q-list>
        </section>

        <div v-if="hasNextPage" class="row justify-center q-py-sm">
          <TfBtn
            variant="secondary"
            size="md"
            label="Load more"
            :loading="isFetchingNextPage"
            @click="fetchNextPage()"
          />
        </div>
      </div>
    </div>

    <FilterSidebar
      v-model="filterSidebarOpen"
      title="Group & Filter"
      storage-key="tasks-filter-sidebar"
    >
      <TaskFiltersBar
        v-model:filters="filters"
        v-model:group-by="groupBy"
        :projects="projects"
        :members="members"
      />
    </FilterSidebar>

    <TaskDetailDrawer
      v-model="drawerOpen"
      :task="selectedTask"
      :projects="projects"
      :members="members"
    />

    <TaskConfigDialog
      v-model="configDialogOpen"
      :projects="projects"
    />
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import FilterSidebar from 'src/components/FilterSidebar.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import TaskConfigDialog from '../components/TaskConfigDialog.vue';
import TaskDetailDrawer from '../components/TaskDetailDrawer.vue';
import TaskEntrySignifier from '../components/TaskEntrySignifier.vue';
import TaskFiltersBar from '../components/TaskFiltersBar.vue';
import { useAppTenantMembers } from '../composables/useAppTenantMembers';
import { useTaskMutations } from '../composables/useTaskMutations';
import { useTaskProjects } from '../composables/useTaskProjects';
import { useTasksQuery } from '../composables/useTasksQuery';
import type { TaskFilters, TaskGroupBy, TaskItem } from '../types';

const filterSidebarOpen = ref(false);

const filters = ref<TaskFilters>({
  entryType: 'all',
  status: 'all',
  priority: 'all',
  assignedUserId: null,
  projectSlug: null,
  search: '',
});

const groupBy = ref<TaskGroupBy>('none');
const drawerOpen = ref(false);
const selectedTask = ref<TaskItem | null>(null);
const configDialogOpen = ref(false);

const { items, isLoading, hasNextPage, isFetchingNextPage, fetchNextPage } = useTasksQuery(filters);
const { toggleTaskStatus } = useTaskMutations();
const { projects } = useTaskProjects();
const { members } = useAppTenantMembers();

const projectNameBySlug = computed(() => {
  const map = new Map<string, string>();
  for (const p of projects.value) map.set(p.slug, p.name);
  return map;
});

const memberLabelById = computed(() => {
  const map = new Map<string, string>();
  for (const m of members.value) {
    map.set(m.user_id, m.name?.trim() || m.email);
  }
  return map;
});

function formatAssignees(userIds: string[]): string {
  const labels = userIds.map((id) => memberLabelById.value.get(id) ?? 'Member');
  if (labels.length <= 2) return labels.join(', ');
  return `${labels.slice(0, 2).join(', ')} +${labels.length - 2}`;
}

const groupedSections = computed(() => {
  if (groupBy.value === 'none') {
    return [{ key: 'all', label: '', rows: items.value }];
  }
  const buckets = new Map<string, { label: string; rows: TaskItem[] }>();
  for (const row of items.value) {
    let key = 'unassigned';
    let label = 'None';
    if (groupBy.value === 'entry_type') {
      key = row.entry_type;
      label = row.entry_type === 'task' ? '• Tasks' : row.entry_type === 'event' ? '○ Events' : '- Notes';
    } else if (groupBy.value === 'status') {
      key = row.status ?? 'none';
      label = row.status ? row.status.replace(/_/g, ' ') : 'No Status';
    } else if (groupBy.value === 'priority') {
      key = row.priority ?? 'none';
      label = row.priority ?? 'No Priority';
    } else if (groupBy.value === 'project_slug') {
      key = row.project_slug ?? 'none';
      label = row.project_slug ? (projectNameBySlug.value.get(row.project_slug) ?? row.project_slug) : 'No Project';
    }
    const existing = buckets.get(key);
    if (existing) existing.rows.push(row);
    else buckets.set(key, { label, rows: [row] });
  }
  return Array.from(buckets.entries()).map(([key, val]) => ({ key, ...val }));
});

function onToggleTask(item: TaskItem) {
  if (item.entry_type !== 'task') return;
  const nextStatus = item.status === 'done' ? 'todo' : 'done';
  toggleTaskStatus.mutate({ taskId: item.id, nextStatus });
}

function openCreateDrawer() {
  selectedTask.value = null;
  drawerOpen.value = true;
}

function openEditDrawer(item: TaskItem) {
  selectedTask.value = item;
  drawerOpen.value = true;
}
</script>

<style scoped lang="scss">
.task-list-surface {
  border-radius: var(--tf-radius-sm, 8px);
  background: var(--tf-neutral-0);
}

.task-group-header {
  color: var(--tf-neutral-600);
  text-transform: capitalize;
}

.task-title-done {
  text-decoration: line-through;
  color: var(--tf-neutral-500);
}

.task-meta-date,
.task-meta-assignees {
  color: var(--tf-neutral-600);
  font-family: var(--tf-font-mono, monospace);
}
</style>
