<template>
  <FilterSidebar
    v-model="open"
    title="Commons task"
    width="560px"
    storage-key="commons-task-detail-panel"
  >
    <template v-if="task">
      <div class="column q-gutter-md">
        <div class="text-h6 text-weight-medium commons-drawer-title">{{ task.title }}</div>

        <div class="row items-center justify-between q-gutter-xs flex-wrap">
          <div class="row items-center q-gutter-xs flex-wrap">
            <q-badge outline color="primary">#{{ task.id }}</q-badge>
            <q-badge outline :color="statusColor">{{ statusLabel }}</q-badge>
            <q-badge outline color="grey-7">{{ task.priority }}</q-badge>
            <q-badge outline color="grey-7">{{ task.tag }}</q-badge>
          </div>
          <TfBtn
            variant="secondary"
            size="sm"
            icon="ph ph-copy"
            label="Copy prompt"
            data-test="commons-detail-copy-prompt"
            @click="copyPrompt"
          />
        </div>

        <div>
          <div class="text-overline text-grey-7">Module</div>
          <div class="text-body2">{{ task.moduleTitle }}</div>
        </div>

        <div>
          <div class="text-overline text-grey-7">Milestone</div>
          <div class="text-body2">{{ task.milestoneTitle }}</div>
        </div>

        <div v-if="descriptionHtml">
          <div class="text-overline text-grey-7">Description</div>
          <div class="commons-markdown text-body2" v-html="descriptionHtml" />
        </div>

        <div v-if="acceptanceHtml">
          <div class="text-overline text-grey-7">Acceptance</div>
          <div class="commons-markdown text-body2" v-html="acceptanceHtml" />
        </div>
      </div>
    </template>
  </FilterSidebar>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import { marked } from 'marked';
import { copyToClipboard, useQuasar } from 'quasar';
import FilterSidebar from 'src/components/FilterSidebar.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import {
  formatCommonsAgentPrompt,
  type CommonsTaskListItem,
} from '../commons/loadCommonsTasks';

const open = defineModel<boolean>({ required: true });
const $q = useQuasar();

const props = defineProps<{
  task: CommonsTaskListItem | null;
}>();

const statusLabel = computed(() => props.task?.status.replace(/_/g, ' ') ?? '');

const statusColor = computed(() => {
  const s = props.task?.status;
  if (s === 'done') return 'positive';
  if (s === 'in_progress') return 'info';
  return 'warning';
});

function renderMarkdown(source: string | null): string {
  if (!source?.trim()) return '';
  return marked.parse(source, { async: false }) as string;
}

const descriptionHtml = computed(() => renderMarkdown(props.task?.description ?? null));
const acceptanceHtml = computed(() => renderMarkdown(props.task?.acceptanceNote ?? null));

async function copyPrompt() {
  if (!props.task) return;
  try {
    await copyToClipboard(formatCommonsAgentPrompt(props.task));
    $q.notify?.({ type: 'positive', message: `Copied prompt for #${props.task.id}`, timeout: 1800 });
  } catch {
    $q.notify?.({ type: 'negative', message: 'Could not copy prompt to clipboard' });
  }
}
</script>

<style scoped lang="scss">
.commons-drawer-title {
  overflow-wrap: anywhere;
}

.commons-markdown :deep(p) {
  margin: 0 0 0.5rem;
}

.commons-markdown :deep(p:last-child) {
  margin-bottom: 0;
}

.commons-markdown :deep(ul),
.commons-markdown :deep(ol) {
  margin: 0.25rem 0 0.5rem;
  padding-left: 1.25rem;
}

.commons-markdown :deep(h2),
.commons-markdown :deep(h3) {
  font-size: 1rem;
  font-weight: 600;
  margin: 0.75rem 0 0.35rem;
}

.commons-markdown :deep(code) {
  font-size: 0.85em;
}
</style>