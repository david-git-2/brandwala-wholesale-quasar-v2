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

    <div class="col task-list-scroll q-mt-sm">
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
              <q-item-section side top class="q-pr-sm">
                <TaskEntrySignifier
                  :entry-type="item.entry_type"
                  :status="item.status"
                  :disabled="toggleTaskStatus.isPending.value"
                  @toggle="onToggleTask(item)"
                />
              </q-item-section>

              <q-item-section class="task-row-main">
                <q-item-label
                  class="text-body2 text-weight-medium task-row-title"
                  :class="{ 'task-title-done': item.entry_type === 'task' && item.status === 'done' }"
                >
                  {{ item.title }}
                </q-item-label>

                <div class="row items-center wrap q-gutter-xs q-mt-xs">
                  <button
                    v-if="item.entry_type === 'task'"
                    type="button"
                    class="task-inline-trigger"
                    @click.stop
                  >
                    <TfStatusBadge :status="item.status ?? 'todo'" />
                    <q-menu auto-close>
                      <q-list dense style="min-width: 140px">
                        <q-item
                          v-for="opt in statusOptions"
                          :key="opt.value"
                          clickable
                          :active="item.status === opt.value"
                          @click="onChangeStatus(item, opt.value)"
                        >
                          <q-item-section>{{ opt.label }}</q-item-section>
                        </q-item>
                      </q-list>
                    </q-menu>
                  </button>

                  <button
                    v-if="item.entry_type === 'task'"
                    type="button"
                    class="task-inline-trigger"
                    @click.stop
                  >
                    <TfStatusBadge :status="item.priority ?? 'medium'" />
                    <q-menu auto-close>
                      <q-list dense style="min-width: 140px">
                        <q-item
                          v-for="opt in priorityOptions"
                          :key="opt.value"
                          clickable
                          :active="item.priority === opt.value"
                          @click="onChangePriority(item, opt.value)"
                        >
                          <q-item-section>{{ opt.label }}</q-item-section>
                        </q-item>
                      </q-list>
                    </q-menu>
                  </button>

                  <button
                    type="button"
                    class="task-inline-trigger"
                    @click.stop
                  >
                    <q-badge
                      v-if="item.project_slug"
                      outline
                      color="primary"
                      class="task-project-badge"
                    >
                      {{ projectNameBySlug.get(item.project_slug) ?? item.project_slug }}
                    </q-badge>
                    <q-badge
                      v-else
                      outline
                      color="grey-6"
                      class="task-project-badge task-project-badge--empty"
                    >
                      No Project
                    </q-badge>
                    <q-menu auto-close>
                      <q-list dense style="min-width: 160px">
                        <q-item
                          clickable
                          :active="!item.project_slug"
                          @click="onChangeProject(item, null)"
                        >
                          <q-item-section class="text-grey-7">None</q-item-section>
                        </q-item>
                        <q-item
                          v-for="project in projects"
                          :key="project.id"
                          clickable
                          :active="item.project_slug === project.slug"
                          @click="onChangeProject(item, project.slug)"
                        >
                          <q-item-section>{{ project.name }}</q-item-section>
                        </q-item>
                      </q-list>
                    </q-menu>
                  </button>
                </div>
              </q-item-section>

              <q-item-section
                v-if="item.assigned_user_ids.length || item.due_date"
                side
                top
                class="task-row-right"
              >
                <div class="column items-end q-gutter-y-xs">
                  <span v-if="item.assigned_user_ids.length" class="text-caption task-meta-assignees">
                    {{ formatAssignees(item.assigned_user_ids) }}
                  </span>
                  <span v-if="item.due_date" class="text-caption task-meta-date">
                    {{ item.due_date }}
                  </span>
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
import type {
  TaskFilters,
  TaskGroupBy,
  TaskItem,
  TaskPriority,
  TaskStatus,
} from '../types';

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
const { toggleTaskStatus, updateTask } = useTaskMutations();
const { projects } = useTaskProjects();
const { members } = useAppTenantMembers();

const statusOptions: Array<{ label: string; value: TaskStatus }> = [
  { label: 'To Do', value: 'todo' },
  { label: 'In Progress', value: 'in_progress' },
  { label: 'Done', value: 'done' },
];

const priorityOptions: Array<{ label: string; value: TaskPriority }> = [
  { label: 'High', value: 'high' },
  { label: 'Medium', value: 'medium' },
  { label: 'Low', value: 'low' },
];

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

function onChangeStatus(item: TaskItem, status: TaskStatus) {
  if (item.status === status) return;
  updateTask.mutate({ taskId: item.id, status });
}

function onChangePriority(item: TaskItem, priority: TaskPriority) {
  if (item.priority === priority) return;
  updateTask.mutate({ taskId: item.id, priority });
}

function onChangeProject(item: TaskItem, projectSlug: string | null) {
  if ((item.project_slug ?? null) === projectSlug) return;
  if (projectSlug) {
    updateTask.mutate({ taskId: item.id, projectSlug });
  } else {
    updateTask.mutate({ taskId: item.id, clearProjectSlug: true });
  }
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
.task-list-scroll {
  overflow-y: auto;
  overflow-x: hidden;
}

.task-list-surface {
  border-radius: var(--tf-radius-sm, 8px);
  background: var(--tf-neutral-0);
  max-width: 100%;
  overflow-x: hidden;
}

.task-list-row {
  max-width: 100%;
}

.task-row-main {
  min-width: 0;
  max-width: 100%;
}

.task-row-title {
  white-space: normal;
  overflow-wrap: anywhere;
}

.task-row-right {
  max-width: 140px;
  flex-shrink: 0;
}

.task-inline-trigger {
  display: inline-flex;
  align-items: center;
  padding: 0;
  border: 0;
  background: transparent;
  cursor: pointer;
  max-width: 100%;
}

.task-project-badge {
  max-width: 100%;
  overflow: hidden;
  text-overflow: ellipsis;
}

.task-project-badge--empty {
  opacity: 0.75;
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
  max-width: 100%;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
</style>
