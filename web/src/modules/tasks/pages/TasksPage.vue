<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <TfDrawerSectionTabs
      v-model="activeTab"
      :tabs="pageTabs"
      aria-label="Tasks source"
      class="flex-shrink-0 q-mb-sm"
      data-test="tasks-page-tabs"
    />
    <WorkspaceTasksPanel v-if="activeTab === 'workspace'" />
    <CommonsTasksPanel v-else />
  </q-page>
</template>

<script setup lang="ts">
import { ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfDrawerSectionTabs, { type TfDrawerSectionTab } from 'src/components/ui/TfDrawerSectionTabs.vue';
import { isCommonsTaskNotDone, loadCommonsTasks } from '../commons/loadCommonsTasks';
import CommonsTasksPanel from '../components/CommonsTasksPanel.vue';
import WorkspaceTasksPanel from '../components/WorkspaceTasksPanel.vue';

type TasksPageTab = 'workspace' | 'commons';

const commonsNotDoneCount = loadCommonsTasks().filter(isCommonsTaskNotDone).length;

const pageTabs: readonly TfDrawerSectionTab[] = [
  { name: 'workspace', label: 'Workspace', icon: 'ph ph-clipboard-text' },
  { name: 'commons', label: 'Commons', icon: 'ph ph-map-trifold', count: commonsNotDoneCount },
];

const route = useRoute();
const router = useRouter();

function tabFromRoute(): TasksPageTab {
  return route.query.tab === 'commons' ? 'commons' : 'workspace';
}

const activeTab = ref<TasksPageTab>(tabFromRoute());

watch(
  () => route.query.tab,
  () => {
    activeTab.value = tabFromRoute();
  },
);

watch(activeTab, (tab) => {
  const wantCommons = tab === 'commons';
  const hasCommons = route.query.tab === 'commons';
  if (wantCommons === hasCommons) return;
  const nextQuery = { ...route.query };
  if (wantCommons) nextQuery.tab = 'commons';
  else delete nextQuery.tab;
  void router.replace({ query: nextQuery });
});
</script>