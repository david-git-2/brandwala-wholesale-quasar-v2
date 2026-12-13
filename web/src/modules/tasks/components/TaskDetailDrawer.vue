<template>
  <FilterSidebar
    v-model="open"
    :title="task ? 'Edit Entry' : 'New Entry'"
    width="560px"
    storage-key="tasks-detail-panel"
  >
    <template #header>
      <q-btn-toggle
        v-model="form.entryType"
        dense
        no-caps
        unelevated
        :ripple="false"
        toggle-color="primary"
        color="grey-2"
        text-color="grey-9"
        :options="entryTypeOptions"
      />
    </template>

    <div class="column q-gutter-y-md">
      <!-- 1. title -->
      <q-input
        v-model="form.title"
        outlined
        dense
        hide-bottom-space
        label="Title *"
        placeholder="What needs to be tracked?"
        autofocus
      />

      <div v-if="task" class="text-caption task-creator-meta">
        Created by <span class="text-weight-medium">{{ creatorLabel }}</span>
      </div>

      <!-- 3. metadata -->
      <div class="row q-col-gutter-sm">
        <div v-if="form.entryType !== 'note'" class="col-12 col-sm-6">
          <q-input
            v-model="form.dueDate"
            outlined
            dense
            clearable
            hide-bottom-space
            mask="####-##-##"
            :label="form.entryType === 'event' ? 'Event Date' : 'Due Date'"
          >
            <template #append>
              <q-icon name="ph ph-calendar" class="cursor-pointer">
                <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                  <q-date v-model="form.dueDate" mask="YYYY-MM-DD">
                    <div class="row items-center justify-end">
                      <q-btn v-close-popup label="Close" color="primary" flat />
                    </div>
                  </q-date>
                </q-popup-proxy>
              </q-icon>
            </template>
          </q-input>
        </div>

        <div class="col-12 col-sm-6">
          <q-select
            v-model="form.projectSlug"
            :options="projectOptions"
            outlined
            dense
            emit-value
            map-options
            clearable
            hide-bottom-space
            label="Project"
          />
        </div>

        <div v-if="form.entryType === 'task'" class="col-12 col-sm-6">
          <q-select
            v-model="form.status"
            :options="statusOptions"
            outlined
            dense
            emit-value
            map-options
            hide-bottom-space
            label="Status"
          />
        </div>

        <div v-if="form.entryType === 'task'" class="col-12 col-sm-6">
          <q-select
            v-model="form.priority"
            :options="priorityOptions"
            outlined
            dense
            emit-value
            map-options
            hide-bottom-space
            label="Priority"
          />
        </div>

        <div class="col-12">
          <q-select
            v-model="form.assignedUserIds"
            :options="memberOptions"
            outlined
            dense
            multiple
            use-chips
            emit-value
            map-options
            hide-bottom-space
            label="Assignees"
          >
            <template #selected-item="scope">
              <q-chip
                removable
                dense
                :tabindex="scope.tabindex"
                @remove="scope.removeAtIndex(scope.index)"
              >
                {{ memberNameById.get(scope.opt.value) ?? scope.opt.label }}
              </q-chip>
            </template>
          </q-select>
        </div>
      </div>

      <!-- 4. description -->
      <q-input
        v-model="form.description"
        outlined
        dense
        hide-bottom-space
        type="textarea"
        autogrow
        :input-style="{ minHeight: '84px' }"
        label="Description"
        placeholder="Optional details or notes…"
      />
    </div>

    <template #footer>
      <div class="row items-center justify-between full-width">
        <div class="row items-center q-gutter-xs">
          <TfBtn
            v-if="canDelete"
            variant="icon"
            size="md"
            color="negative"
            icon="ph ph-trash"
            aria-label="Delete entry"
            :disable="isSaving || softDeleteTask.isPending.value"
            @click="confirmDeleteOpen = true"
          >
            <q-tooltip>Delete</q-tooltip>
          </TfBtn>
          <TfBtn
            v-if="task && form.entryType !== 'note'"
            variant="tertiary"
            size="md"
            icon="ph ph-chat-circle-text"
            label="Comments"
            @click="commentsDialogOpen = true"
          />
        </div>
        <div class="row items-center q-gutter-sm">
          <TfBtn variant="tertiary" size="md" label="Cancel" @click="open = false" />
          <TfBtn
            variant="primary"
            size="md"
            :label="task ? 'Save' : 'Create'"
            :disable="!canSave"
            :loading="isSaving"
            @click="onSave"
          />
        </div>
      </div>
    </template>
  </FilterSidebar>

  <q-dialog v-if="task && form.entryType !== 'note'" v-model="commentsDialogOpen">
    <q-card flat bordered style="width: 520px; max-width: 95vw">
      <q-card-section class="row items-center justify-between q-pb-sm">
        <div class="text-subtitle1 text-weight-bold">Comments</div>
        <TfBtn variant="icon" icon="ph ph-x" aria-label="Close" @click="commentsDialogOpen = false" />
      </q-card-section>
      <q-separator />
      <q-card-section>
        <CommentPanel
          entity-type="task"
          :entity-id="String(task.id)"
          :readonly="!canWriteAppComments"
        />
      </q-card-section>
    </q-card>
  </q-dialog>

  <TfConfirmDialog
    v-model="confirmDeleteOpen"
    title="Delete Entry"
    message="Are you sure you want to delete this entry?"
    destructive
    confirm-label="Delete"
    :confirm-loading="softDeleteTask.isPending.value"
    @confirm="onConfirmDelete"
  />
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue';
import FilterSidebar from 'src/components/FilterSidebar.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import CommentPanel from 'src/modules/comments/components/CommentPanel.vue';
import { useCanWriteAppTenantComments } from 'src/modules/comments/composables/useCanWriteAppTenantComments';
import { useTaskMutations } from '../composables/useTaskMutations';
import type {
  AppTenantMember,
  EntryType,
  TaskItem,
  TaskPriority,
  TaskProject,
  TaskStatus,
} from '../types';

const props = defineProps<{
  modelValue: boolean;
  task: TaskItem | null;
  projects: TaskProject[];
  members: AppTenantMember[];
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
}>();

const open = computed({
  get: () => props.modelValue,
  set: (v: boolean) => emit('update:modelValue', v),
});

const canWriteAppComments = useCanWriteAppTenantComments();
const { createTask, updateTask, softDeleteTask } = useTaskMutations();
const confirmDeleteOpen = ref(false);
const commentsDialogOpen = ref(false);

const form = reactive<{
  entryType: EntryType;
  title: string;
  description: string;
  dueDate: string | null;
  projectSlug: string | null;
  status: TaskStatus;
  priority: TaskPriority;
  assignedUserIds: string[];
}>({
  entryType: 'task',
  title: '',
  description: '',
  dueDate: null,
  projectSlug: null,
  status: 'todo',
  priority: 'medium',
  assignedUserIds: [],
});

watch(
  () => [props.modelValue, props.task] as const,
  ([isOpen, currentTask]) => {
    if (!isOpen) return;
    if (currentTask) {
      form.entryType = currentTask.entry_type;
      form.title = currentTask.title;
      form.description = currentTask.description ?? '';
      form.dueDate = currentTask.due_date;
      form.projectSlug = currentTask.project_slug;
      form.status = currentTask.status ?? 'todo';
      form.priority = currentTask.priority ?? 'medium';
      form.assignedUserIds = [...currentTask.assigned_user_ids];
    } else {
      form.entryType = 'task';
      form.title = '';
      form.description = '';
      form.dueDate = null;
      form.projectSlug = null;
      form.status = 'todo';
      form.priority = 'medium';
      form.assignedUserIds = [];
    }
  },
  { immediate: true },
);

const entryTypeOptions = [
  { label: '• Task', value: 'task' },
  { label: '○ Event', value: 'event' },
  { label: '- Note', value: 'note' },
];

const statusOptions = [
  { label: 'To Do', value: 'todo' },
  { label: 'In Progress', value: 'in_progress' },
  { label: 'Done', value: 'done' },
];

const priorityOptions = [
  { label: 'Low', value: 'low' },
  { label: 'Medium', value: 'medium' },
  { label: 'High', value: 'high' },
];

const projectOptions = computed(() =>
  props.projects.map((p) => ({ label: p.name, value: p.slug })),
);

const memberNameById = computed(() => {
  const map = new Map<string, string>();
  for (const m of props.members) {
    map.set(m.user_id, m.name?.trim() || m.email);
  }
  return map;
});

const creatorLabel = computed(() => {
  if (!props.task) return '';
  return memberNameById.value.get(props.task.created_by_user_id) ?? props.task.created_by;
});

const memberOptions = computed(() =>
  props.members.map((m) => ({
    label: m.name?.trim() ? `${m.name} (${m.email})` : m.email,
    value: m.user_id,
  })),
);

const canSave = computed(() => form.title.trim().length > 0);
const isSaving = computed(() => createTask.isPending.value || updateTask.isPending.value);
const canDelete = computed(
  () => props.task?.entry_type === 'task' && props.task.status === 'done',
);

async function onSave() {
  const title = form.title.trim();
  if (!title) return;
  const description = form.description.trim() || null;

  if (props.task) {
    await updateTask.mutateAsync({
      taskId: props.task.id,
      entryType: form.entryType,
      title,
      description,
      status: form.entryType === 'task' ? form.status : null,
      priority: form.entryType === 'task' ? form.priority : null,
      dueDate: form.dueDate || null,
      projectSlug: form.projectSlug || null,
      assignedUserIds: form.assignedUserIds,
      clearDescription: description === null,
      clearDueDate: !form.dueDate,
      clearProjectSlug: !form.projectSlug,
    });
  } else {
    await createTask.mutateAsync({
      entryType: form.entryType,
      title,
      description,
      status: form.entryType === 'task' ? form.status : null,
      priority: form.entryType === 'task' ? form.priority : null,
      dueDate: form.dueDate || null,
      projectSlug: form.projectSlug || null,
      assignedUserIds: form.assignedUserIds,
    });
  }

  open.value = false;
}

async function onConfirmDelete() {
  if (!canDelete.value || !props.task) return;
  await softDeleteTask.mutateAsync(props.task.id);
  confirmDeleteOpen.value = false;
  open.value = false;
}
</script>
