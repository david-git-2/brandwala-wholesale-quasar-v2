<template>
  <div class="column col no-wrap overflow-hidden">
    <q-card flat bordered class="q-pa-xs flex-shrink-0 list-toolbar-card">
      <div class="row items-center justify-between no-wrap q-gutter-xs">
        <q-checkbox
          v-if="items.length"
          :model-value="allSelected"
          dense
          aria-label="Select all entries"
          data-test="tasks-select-all"
          @update:model-value="onToggleSelectAll"
        >
          <q-tooltip>Select all</q-tooltip>
        </q-checkbox>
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
            :variant="isMeFilter ? 'secondary' : 'tertiary'"
            size="sm"
            icon="ph ph-user"
            label="Me"
            :disable="!currentUserId"
            data-test="tasks-filter-me"
            aria-label="Show tasks assigned to me"
            @click="toggleMeFilter"
          >
            <q-tooltip>Assigned to me</q-tooltip>
          </TfBtn>
          <TfBtn
            :variant="filters.overdue ? 'secondary' : 'tertiary'"
            size="sm"
            icon="ph ph-warning"
            label="Overdue"
            data-test="tasks-filter-overdue"
            aria-label="Show overdue tasks"
            @click="filters.overdue = !filters.overdue"
          >
            <q-tooltip>Due before today, not done</q-tooltip>
          </TfBtn>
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
            v-if="selectedIds.length"
            variant="danger"
            size="md"
            icon="ph ph-trash"
            :label="selectedDoneIds.length ? `Delete (${selectedDoneIds.length})` : 'Delete'"
            :disable="selectedDoneIds.length === 0 || isDeleting"
            :loading="isDeleting"
            data-test="tasks-bulk-delete"
            @click="onRequestBulkDelete"
          >
            <q-tooltip v-if="selectedDoneIds.length === 0">
              Only done tasks can be deleted
            </q-tooltip>
          </TfBtn>
          <TfBtn
            v-if="items.length"
            variant="primary"
            size="md"
            icon="ph ph-plus"
            label="New Entry"
            data-test="tasks-new-entry"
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
              class="task-list-row items-stretch"
              @click="openEditDrawer(item)"
            >
              <q-item-section side class="q-pr-sm q-py-sm">
                <div class="row items-center no-wrap q-gutter-xs" @click.stop>
                  <q-checkbox
                    v-model="selectedIds"
                    :val="item.id"
                    dense
                    :aria-label="`Select ${item.title}`"
                    data-test="task-row-checkbox"
                  />
                  <TaskEntrySignifier
                    :entry-type="item.entry_type"
                    :status="item.status"
                    :disabled="toggleTaskStatus.isPending.value"
                    @toggle="onToggleTask(item)"
                  />
                </div>
              </q-item-section>

              <q-item-section class="task-row-main q-py-sm">
                <q-item-label
                  class="text-body2 text-weight-medium task-row-title"
                  :class="{ 'task-title-done': item.entry_type === 'task' && item.status === 'done' }"
                >
                  {{ item.title }}
                </q-item-label>

                <div class="row items-center no-wrap q-mt-xs q-gutter-sm task-row-meta" @click.stop>
                  <button type="button" class="task-inline-trigger" @click.stop>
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

                  <div
                    v-if="item.assigned_user_ids.length"
                    class="row items-center task-assignee-avatars"
                  >
                    <q-avatar
                      v-for="(uid, idx) in item.assigned_user_ids"
                      :key="uid"
                      size="22px"
                      class="task-assignee-avatar"
                      :class="{ 'task-assignee-avatar--overlap': idx > 0 }"
                      :color="'primary'"
                      text-color="white"
                    >
                      {{ assigneeInitial(uid) }}
                      <q-tooltip>{{ assigneeLabel(uid) }}</q-tooltip>
                    </q-avatar>
                  </div>
                </div>
              </q-item-section>

              <q-item-section
                v-if="isDoneTask(item)"
                side
                class="q-py-sm q-pr-xs q-pl-xs"
                @click.stop
              >
                <TfBtn
                  variant="icon"
                  size="sm"
                  color="negative"
                  icon="ph ph-trash"
                  :aria-label="`Delete ${item.title}`"
                  :disable="isDeleting"
                  data-test="task-row-delete"
                  @click.stop="onRequestSingleDelete(item)"
                >
                  <q-tooltip>Delete</q-tooltip>
                </TfBtn>
              </q-item-section>

              <q-item-section
                v-if="showRowSquares(item)"
                side
                class="task-row-squares-section"
              >
                <TaskRowSquares
                  :item="item"
                  :status-options="statusOptions"
                  :priority-options="priorityOptions"
                  :disabled="updateTask.isPending.value"
                  @change-status="onChangeStatus(item, $event)"
                  @change-priority="onChangePriority(item, $event)"
                  @change-due-date="onChangeDueDate(item, $event)"
                />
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

    <TfConfirmDialog
      v-model="confirmDeleteOpen"
      :title="pendingDeleteIds.length === 1 ? 'Delete Task' : 'Delete Done Tasks'"
      :message="
        pendingDeleteIds.length === 1
          ? 'Are you sure you want to delete this done task?'
          : `Are you sure you want to delete ${pendingDeleteIds.length} done tasks?`
      "
      destructive
      confirm-label="Delete"
      :confirm-loading="isDeleting"
      @confirm="onConfirmDelete"
    />
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import FilterSidebar from 'src/components/FilterSidebar.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TaskConfigDialog from './TaskConfigDialog.vue';
import TaskDetailDrawer from './TaskDetailDrawer.vue';
import TaskEntrySignifier from './TaskEntrySignifier.vue';
import TaskFiltersBar from './TaskFiltersBar.vue';
import TaskRowSquares from './TaskRowSquares.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useAppTenantMembers } from '../composables/useAppTenantMembers';
import { useTaskMutations } from '../composables/useTaskMutations';
import { useTaskProjects } from '../composables/useTaskProjects';
import { useTasksQuery } from '../composables/useTasksQuery';
import { useWorkspaceUrlFilters } from '../composables/useTasksUrlFilters';
import type {
  TaskFilters,
  TaskGroupBy,
  TaskItem,
  TaskPriority,
  TaskStatus,
} from '../types';

defineOptions({ name: 'WorkspaceTasksPanel' });

const filterSidebarOpen = ref(false);

const authStore = useAuthStore();
const currentUserId = computed(() => authStore.user?.id?.trim() || '');

const filters = ref<TaskFilters>({
  entryType: 'all',
  status: 'all',
  priority: 'all',
  assignedUserId: null,
  projectSlug: null,
  search: '',
  overdue: false,
});

const isMeFilter = computed(
  () => Boolean(currentUserId.value) && filters.value.assignedUserId === currentUserId.value,
);

function toggleMeFilter() {
  if (!currentUserId.value) return;
  filters.value.assignedUserId = isMeFilter.value ? null : currentUserId.value;
}

const groupBy = ref<TaskGroupBy>('none');
useWorkspaceUrlFilters(filters, groupBy);
const drawerOpen = ref(false);
const selectedTask = ref<TaskItem | null>(null);
const configDialogOpen = ref(false);
const selectedIds = ref<number[]>([]);
const pendingDeleteIds = ref<number[]>([]);
const confirmDeleteOpen = ref(false);

const { items, isLoading, hasNextPage, isFetchingNextPage, fetchNextPage } = useTasksQuery(filters);
const { toggleTaskStatus, updateTask, softDeleteTask, bulkSoftDeleteTasks } = useTaskMutations();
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

function assigneeLabel(userId: string): string {
  return memberLabelById.value.get(userId) ?? 'Member';
}

function assigneeInitial(userId: string): string {
  const label = assigneeLabel(userId).trim();
  return (label.charAt(0) || '?').toUpperCase();
}

function isDoneTask(item: TaskItem): boolean {
  return item.entry_type === 'task' && item.status === 'done';
}

const selectedDoneIds = computed(() => {
  const selectedSet = new Set(selectedIds.value);
  return items.value
    .filter((item) => selectedSet.has(item.id) && isDoneTask(item))
    .map((item) => item.id);
});

const allSelected = computed<boolean | null>(() => {
  if (!items.value.length || selectedIds.value.length === 0) return false;
  const selectedSet = new Set(selectedIds.value);
  const every = items.value.every((item) => selectedSet.has(item.id));
  if (every) return true;
  return items.value.some((item) => selectedSet.has(item.id)) ? null : false;
});

const isDeleting = computed(
  () => softDeleteTask.isPending.value || bulkSoftDeleteTasks.isPending.value,
);

function onToggleSelectAll(val: boolean | null) {
  selectedIds.value = val ? items.value.map((item) => item.id) : [];
}

function onRequestSingleDelete(item: TaskItem) {
  if (!isDoneTask(item)) return;
  pendingDeleteIds.value = [item.id];
  confirmDeleteOpen.value = true;
}

function onRequestBulkDelete() {
  if (!selectedDoneIds.value.length) return;
  pendingDeleteIds.value = [...selectedDoneIds.value];
  confirmDeleteOpen.value = true;
}

async function onConfirmDelete() {
  const ids = [...pendingDeleteIds.value];
  if (!ids.length) return;
  if (ids.length === 1) {
    await softDeleteTask.mutateAsync(ids[0]!);
  } else {
    await bulkSoftDeleteTasks.mutateAsync(ids);
  }
  const deletedSet = new Set(ids);
  selectedIds.value = selectedIds.value.filter((id) => !deletedSet.has(id));
  pendingDeleteIds.value = [];
  confirmDeleteOpen.value = false;
}

function showRowSquares(item: TaskItem): boolean {
  return item.entry_type === 'task' || item.entry_type === 'event';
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

function onChangeDueDate(item: TaskItem, dueDate: string | null) {
  if ((item.due_date ?? null) === dueDate) return;
  if (dueDate) {
    updateTask.mutate({ taskId: item.id, dueDate });
  } else {
    updateTask.mutate({ taskId: item.id, clearDueDate: true });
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
  padding-top: 0;
  padding-bottom: 0;
  padding-right: 0;
}

.task-row-main {
  min-width: 0;
  max-width: 100%;
}

.task-row-title {
  white-space: normal;
  overflow-wrap: anywhere;
}

.task-row-squares-section {
  padding: 0 !important;
  align-self: stretch;
  flex-shrink: 0;
}

.task-row-meta {
  min-width: 0;
}

.task-assignee-avatars {
  flex-shrink: 0;
}

.task-assignee-avatar {
  font-size: 11px;
  font-weight: 700;
}

.task-assignee-avatar--overlap {
  margin-left: -6px;
  box-shadow: 0 0 0 1px var(--tf-neutral-0);
}

.task-inline-trigger {
  display: inline-flex;
  align-items: center;
  padding: 0;
  border: 0;
  background: transparent;
  cursor: pointer;
  min-width: 0;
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
</style>