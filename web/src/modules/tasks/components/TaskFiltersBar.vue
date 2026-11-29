<template>
  <div class="row items-center q-gutter-xs full-width">
    <q-input
      :model-value="filters.search"
      outlined
      rounded
      dense
      clearable
      debounce="300"
      placeholder="Search entries…"
      class="col-grow"
      style="min-width: 180px"
      hide-bottom-space
      @update:model-value="(val) => updateFilter('search', String(val ?? ''))"
    >
      <template #prepend>
        <q-icon name="ph ph-magnifying-glass" size="16px" />
      </template>
    </q-input>

    <q-select
      :model-value="filters.entryType"
      :options="entryTypeOptions"
      outlined
      dense
      emit-value
      map-options
      hide-bottom-space
      style="min-width: 120px"
      @update:model-value="(val) => updateFilter('entryType', val)"
    />

    <q-select
      :model-value="filters.status"
      :options="statusOptions"
      outlined
      dense
      emit-value
      map-options
      hide-bottom-space
      style="min-width: 130px"
      @update:model-value="(val) => updateFilter('status', val)"
    />

    <q-select
      :model-value="filters.priority"
      :options="priorityOptions"
      outlined
      dense
      emit-value
      map-options
      hide-bottom-space
      style="min-width: 120px"
      @update:model-value="(val) => updateFilter('priority', val)"
    />

    <q-select
      :model-value="filters.assignedUserId"
      :options="memberOptions"
      outlined
      dense
      emit-value
      map-options
      clearable
      hide-bottom-space
      placeholder="Assignee"
      style="min-width: 150px"
      @update:model-value="(val) => updateFilter('assignedUserId', val ?? null)"
    />

    <q-select
      :model-value="filters.projectSlug"
      :options="projectOptions"
      outlined
      dense
      emit-value
      map-options
      clearable
      hide-bottom-space
      placeholder="Project"
      style="min-width: 140px"
      @update:model-value="(val) => updateFilter('projectSlug', val ?? null)"
    />

    <q-select
      :model-value="groupBy"
      :options="groupByOptions"
      outlined
      dense
      emit-value
      map-options
      hide-bottom-space
      style="min-width: 145px"
      @update:model-value="(val) => emit('update:groupBy', val)"
    />

    <TfBtn
      v-if="hasActiveFilters"
      variant="tertiary"
      size="sm"
      icon="ph ph-x"
      label="Reset"
      @click="resetFilters"
    />
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import type {
  AppTenantMember,
  TaskFilters,
  TaskGroupBy,
  TaskProject,
} from '../types';

const props = defineProps<{
  filters: TaskFilters;
  groupBy: TaskGroupBy;
  projects: TaskProject[];
  members: AppTenantMember[];
}>();

const emit = defineEmits<{
  'update:filters': [value: TaskFilters];
  'update:groupBy': [value: TaskGroupBy];
}>();

const entryTypeOptions = [
  { label: 'All Types', value: 'all' },
  { label: '• Task', value: 'task' },
  { label: '○ Event', value: 'event' },
  { label: '- Note', value: 'note' },
];

const statusOptions = [
  { label: 'All Statuses', value: 'all' },
  { label: 'To Do', value: 'todo' },
  { label: 'In Progress', value: 'in_progress' },
  { label: 'Done', value: 'done' },
];

const priorityOptions = [
  { label: 'All Priorities', value: 'all' },
  { label: 'High', value: 'high' },
  { label: 'Medium', value: 'medium' },
  { label: 'Low', value: 'low' },
];

const groupByOptions: { label: string; value: TaskGroupBy }[] = [
  { label: 'Group: None', value: 'none' },
  { label: 'Group: Type', value: 'entry_type' },
  { label: 'Group: Status', value: 'status' },
  { label: 'Group: Priority', value: 'priority' },
  { label: 'Group: Project', value: 'project_slug' },
];

const memberOptions = computed(() => [
  { label: 'All Assignees', value: null },
  ...props.members.map((m) => ({
    label: m.name?.trim() ? `${m.name} (${m.email})` : m.email,
    value: m.user_id,
  })),
]);

const projectOptions = computed(() => [
  { label: 'All Projects', value: null },
  ...props.projects.map((p) => ({
    label: p.name,
    value: p.slug,
  })),
]);

const hasActiveFilters = computed(
  () =>
    props.filters.entryType !== 'all'
    || props.filters.status !== 'all'
    || props.filters.priority !== 'all'
    || props.filters.assignedUserId != null
    || props.filters.projectSlug != null
    || props.filters.search.trim().length > 0,
);

function updateFilter<K extends keyof TaskFilters>(key: K, value: TaskFilters[K]) {
  emit('update:filters', {
    ...props.filters,
    [key]: value,
  });
}

function resetFilters() {
  emit('update:filters', {
    entryType: 'all',
    status: 'all',
    priority: 'all',
    assignedUserId: null,
    projectSlug: null,
    search: '',
  });
}
</script>
