<template>
  <div class="wf-entities column q-gutter-sm">
    <TfCraftTabs
      v-model="activeEntity"
      :tabs="entityTabs"
      aria-label="Dashboard entities"
      count-visibility="positive"
    />

    <section class="wf-entity-card">
      <div
        v-for="row in currentTab.rows"
        :key="row.id"
        class="wf-entity-row row items-center justify-between no-wrap q-px-md q-py-sm"
      >
        <div class="min-width-0 col q-pr-sm">
          <div class="row items-center q-gutter-x-xs no-wrap">
            <span class="wf-entity-code">{{ row.code }}</span>
            <span class="wf-entity-title ellipsis">{{ row.title }}</span>
          </div>
          <div class="text-caption wf-entity-muted ellipsis">{{ row.subtitle }}</div>
        </div>

        <div class="row items-center no-wrap q-gutter-x-sm shrink-0">
          <span class="wf-entity-meta">{{ row.meta }}</span>
          <span class="wf-entity-pill" :class="`wf-entity-pill--${row.tone}`">
            {{ row.status }}
          </span>
        </div>
      </div>
    </section>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import TfCraftTabs, { type TfCraftTab } from 'src/components/ui/TfCraftTabs.vue';
import {
  DASHBOARD_ENTITY_TABS,
  type DashboardEntityTabKey,
} from '../data/layoutWireframeMock';

const activeEntity = ref<DashboardEntityTabKey>('orders');

const entityTabs = computed<readonly TfCraftTab[]>(() =>
  DASHBOARD_ENTITY_TABS.map((tab) => ({
    name: tab.key,
    label: tab.label,
    icon: tab.icon,
    count: tab.rows.length,
  })),
);

const currentTab = computed(
  () =>
    DASHBOARD_ENTITY_TABS.find((tab) => tab.key === activeEntity.value) ??
    DASHBOARD_ENTITY_TABS[0]!,
);
</script>

<style scoped>
.wf-entity-card {
  border-radius: var(--tf-radius-md, 10px);
  border: 1px solid var(--tf-neutral-border);
  background: var(--tf-neutral-surface);
  overflow: hidden;
}

.wf-entity-row {
  border-bottom: 1px solid var(--tf-neutral-border);
}

.wf-entity-row:last-child {
  border-bottom: none;
}

.wf-entity-code {
  font-family: var(--tf-font-mono);
  font-size: 11px;
  font-weight: 600;
  color: var(--tf-neutral-muted);
  flex-shrink: 0;
}

.wf-entity-title {
  font-size: 13px;
  font-weight: 600;
  color: var(--tf-neutral-ink);
}

.wf-entity-muted {
  color: var(--tf-neutral-muted);
}

.wf-entity-meta {
  font-family: var(--tf-font-mono);
  font-size: 12.5px;
  font-weight: 700;
  color: var(--tf-neutral-ink);
}

.wf-entity-pill {
  font-size: 10.5px;
  font-weight: 600;
  padding: 1px 7px;
  border-radius: var(--tf-radius-sm, 8px);
  border: 1px solid var(--tf-neutral-border);
}

.wf-entity-pill--neutral {
  background: var(--tf-neutral-canvas);
  color: var(--tf-neutral-muted);
}

.wf-entity-pill--success {
  background: var(--tf-success-soft, var(--tf-status-progress-soft));
  color: var(--tf-neutral-ink);
}

.wf-entity-pill--warning {
  background: var(--tf-warning-soft);
  color: var(--tf-neutral-ink);
}

.wf-entity-pill--error {
  background: var(--tf-error-soft);
  color: var(--tf-neutral-ink);
}

.wf-entity-pill--info {
  background: var(--tf-info-soft, var(--tf-theme-primary-soft));
  color: var(--tf-neutral-ink);
}
</style>
