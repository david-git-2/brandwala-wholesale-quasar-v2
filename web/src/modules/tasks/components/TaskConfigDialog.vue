<template>
  <q-dialog v-model="open">
    <q-card flat bordered class="task-config-dialog">
      <q-card-section class="row items-center justify-between q-pb-sm">
        <div class="text-subtitle1 text-weight-bold">Task Projects</div>
        <TfBtn variant="icon" icon="ph ph-x" aria-label="Close" @click="open = false" />
      </q-card-section>

      <q-separator />

      <q-card-section class="q-gutter-sm">
        <div class="row items-center q-gutter-xs">
          <q-input
            v-model="newName"
            outlined
            dense
            hide-bottom-space
            label="Project name"
            class="col"
            @update:model-value="onNewNameInput"
          />
          <q-input
            v-model="newSlug"
            outlined
            dense
            hide-bottom-space
            label="Slug"
            class="col"
            @update:model-value="slugTouched = true"
          />
          <TfBtn
            variant="primary"
            size="md"
            label="Add"
            :disable="!canAdd"
            :loading="createProject.isPending.value"
            @click="onCreate"
          />
        </div>

        <q-list bordered separator class="task-projects-list q-mt-sm">
          <q-item v-if="!projects.length">
            <q-item-section class="text-caption text-grey-7">
              No projects yet. Add one above to organize entries.
            </q-item-section>
          </q-item>

          <q-item v-for="project in projects" :key="project.id">
            <template v-if="editingId === project.id">
              <q-item-section>
                <div class="row items-center q-gutter-xs">
                  <q-input v-model="editName" outlined dense hide-bottom-space class="col" />
                  <q-input v-model="editSlug" outlined dense hide-bottom-space class="col" />
                </div>
              </q-item-section>
              <q-item-section side>
                <div class="row items-center q-gutter-xs">
                  <TfBtn
                    variant="primary"
                    size="sm"
                    label="Save"
                    :disable="!editName.trim() || !editSlug.trim()"
                    :loading="updateProject.isPending.value"
                    @click="onSaveEdit(project.id)"
                  />
                  <TfBtn variant="tertiary" size="sm" label="Cancel" @click="editingId = null" />
                </div>
              </q-item-section>
            </template>

            <template v-else>
              <q-item-section>
                <q-item-label class="text-body2 text-weight-medium">{{ project.name }}</q-item-label>
                <q-item-label caption class="task-project-slug">{{ project.slug }}</q-item-label>
              </q-item-section>
              <q-item-section side>
                <div class="row items-center q-gutter-xs">
                  <TfBtn
                    variant="icon"
                    size="sm"
                    icon="ph ph-pencil-simple"
                    aria-label="Edit project"
                    @click="startEdit(project)"
                  />
                  <TfBtn
                    variant="icon"
                    size="sm"
                    color="negative"
                    icon="ph ph-trash"
                    aria-label="Delete project"
                    @click="askDelete(project)"
                  />
                </div>
              </q-item-section>
            </template>
          </q-item>
        </q-list>
      </q-card-section>
    </q-card>
  </q-dialog>

  <TfConfirmDialog
    v-model="confirmDeleteOpen"
    title="Delete Project"
    :message="`Delete '${deleteTarget?.name ?? ''}'? Existing entries will keep their data with no project assigned.`"
    destructive
    confirm-label="Delete"
    :confirm-loading="deleteProject.isPending.value"
    @confirm="onConfirmDelete"
  />
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import { useTaskProjects } from '../composables/useTaskProjects';
import type { TaskProject } from '../types';

const props = defineProps<{
  modelValue: boolean;
  projects: TaskProject[];
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
}>();

const open = computed({
  get: () => props.modelValue,
  set: (v: boolean) => emit('update:modelValue', v),
});

const { createProject, updateProject, deleteProject } = useTaskProjects();

const newName = ref('');
const newSlug = ref('');
const slugTouched = ref(false);

const editingId = ref<number | null>(null);
const editName = ref('');
const editSlug = ref('');

const confirmDeleteOpen = ref(false);
const deleteTarget = ref<TaskProject | null>(null);

function slugify(value: string): string {
  return value
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

function onNewNameInput(val: string | number | null) {
  if (!slugTouched.value) {
    newSlug.value = slugify(String(val ?? ''));
  }
}

const canAdd = computed(() => newName.value.trim().length > 0 && newSlug.value.trim().length > 0);

async function onCreate() {
  if (!canAdd.value) return;
  await createProject.mutateAsync({
    name: newName.value.trim(),
    slug: newSlug.value.trim(),
  });
  newName.value = '';
  newSlug.value = '';
  slugTouched.value = false;
}

function startEdit(project: TaskProject) {
  editingId.value = project.id;
  editName.value = project.name;
  editSlug.value = project.slug;
}

async function onSaveEdit(projectId: number) {
  if (!editName.value.trim() || !editSlug.value.trim()) return;
  await updateProject.mutateAsync({
    projectId,
    name: editName.value.trim(),
    slug: editSlug.value.trim(),
  });
  editingId.value = null;
}

function askDelete(project: TaskProject) {
  deleteTarget.value = project;
  confirmDeleteOpen.value = true;
}

async function onConfirmDelete() {
  if (!deleteTarget.value) return;
  await deleteProject.mutateAsync(deleteTarget.value.id);
  confirmDeleteOpen.value = false;
  deleteTarget.value = null;
}
</script>

<style scoped lang="scss">
.task-config-dialog {
  width: 520px;
  max-width: 95vw;
  border-radius: var(--tf-radius-sm, 8px);
}

.task-projects-list {
  max-height: 340px;
  overflow-y: auto;
  border-radius: var(--tf-radius-sm, 8px);
}

.task-project-slug {
  font-family: var(--tf-font-mono, monospace);
}
</style>
