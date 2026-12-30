<template>
  <q-page class="tf-page">
    <div class="tf-page__stack">
      <AppPageHeader
        title="System Standards"
        :subtitle="`${completedCount} of ${SYSTEM_STANDARDS.length} compliant`"
        dense
      />

      <div class="standards-toolbar">
        <TfCraftTabs
          v-model="selectedStatus"
          :tabs="statusTabs"
          aria-label="Filter standards by status"
        />
        <q-input
          v-model="searchQuery"
          outlined
          dense
          rounded
          clearable
          hide-bottom-space
          placeholder="Search standards..."
          class="standards-toolbar__search"
        >
          <template #prepend>
            <q-icon name="ph ph-magnifying-glass" size="16px" />
          </template>
        </q-input>
      </div>

      <TfEmptyState
        v-if="filteredStandards.length === 0"
        icon="ph ph-shield-check"
        title="No matching standards"
        description="Try another search term or status filter."
      />

      <div v-else class="standards-grid">
        <button
          v-for="item in filteredStandards"
          :key="item.id"
          type="button"
          class="standard-card"
          :class="{ 'standard-card--active': activeStandard?.id === item.id && panelOpen }"
          @click="openDetails(item)"
        >
          <div class="standard-card__top">
            <StandardEmblem
              :svg-key="item.svgKey"
              :tone="item.status === 'completed' ? 'done' : 'progress'"
            />

            <div class="standard-card__title-wrap">
              <span class="standard-card__domain">{{ item.domain }}</span>
              <span class="standard-card__name">{{ item.name }}</span>
            </div>

            <q-icon name="ph ph-caret-right" size="15px" class="standard-card__arrow" />
          </div>

          <div class="standard-card__progress">
            <q-linear-progress
              :value="item.progress / 100"
              :color="item.status === 'completed' ? 'positive' : 'primary'"
              rounded
              size="4px"
              class="col"
            />
            <span
              class="standard-card__pct"
              :class="{ 'standard-card__pct--done': item.status === 'completed' }"
            >
              {{ item.progress }}%
            </span>
          </div>
        </button>
      </div>
    </div>

    <!-- Side Details Panel -->
    <AppResizableOverlayPanel
      v-model="panelOpen"
      side="right"
      :min-width="340"
      :max-width="760"
      :default-width="460"
      storage-key="tf_system_standards_panel_w"
      :aria-label="activeStandard ? `${activeStandard.name} details` : 'Standard details'"
    >
      <div v-if="activeStandard" class="standard-panel column full-height no-wrap">
        <div class="standard-panel__header">
          <div class="row items-center no-wrap q-gutter-x-sm col min-width-0">
            <StandardEmblem
              :svg-key="activeStandard.svgKey"
              :tone="activeStandard.status === 'completed' ? 'done' : 'progress'"
              size="lg"
            />
            <div class="col min-width-0">
              <div class="standard-panel__eyebrow">
                {{ activeStandard.id }} · {{ activeStandard.domain }}
              </div>
              <div class="standard-panel__title ellipsis">
                {{ activeStandard.name }}
              </div>
            </div>
          </div>

          <div class="row items-center no-wrap q-gutter-x-xs">
            <TfStatusBadge
              :status="activeStandard.status"
              :label="activeStandard.statusLabel"
            />
            <TfBtn
              variant="icon"
              icon="ph ph-x"
              aria-label="Close details"
              @click="panelOpen = false"
            />
          </div>
        </div>

        <div class="standard-panel__body col scroll q-pa-md column q-gutter-y-md">
          <p class="standard-panel__summary">{{ activeStandard.summary }}</p>

          <div class="standard-panel__progress-box">
            <div class="row items-center justify-between q-mb-xs">
              <span class="standard-panel__section-label">Completion</span>
              <span class="standard-panel__pct">{{ activeStandard.progress }}%</span>
            </div>
            <q-linear-progress
              :value="activeStandard.progress / 100"
              :color="activeStandard.status === 'completed' ? 'positive' : 'primary'"
              rounded
              size="6px"
            />
            <div v-if="activeStandard.lastUpdated" class="standard-panel__updated q-mt-xs">
              Last updated {{ activeStandard.lastUpdated }}
            </div>
          </div>

          <div class="column q-gutter-y-xs">
            <span class="standard-panel__section-label">
              Checklist ({{ doneCount(activeStandard) }}/{{ activeStandard.checklist.length }})
            </span>
            <div class="standard-panel__checklist">
              <div
                v-for="(step, idx) in activeStandard.checklist"
                :key="idx"
                class="standard-panel__check"
              >
                <q-icon
                  :name="step.done ? 'ph ph-check-circle' : 'ph ph-circle-dashed'"
                  size="16px"
                  :class="step.done ? 'standard-panel__icon--done' : 'standard-panel__icon--pending'"
                />
                <span :class="{ 'standard-panel__label--done': step.done }">
                  {{ step.label }}
                </span>
              </div>
            </div>
          </div>
        </div>
      </div>
    </AppResizableOverlayPanel>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';

import AppPageHeader from 'src/components/ui/AppPageHeader.vue';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfCraftTabs, { type TfCraftTab } from 'src/components/ui/TfCraftTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import StandardEmblem from '../components/StandardEmblem.vue';
import {
  SYSTEM_STANDARDS,
  type StandardComplianceStatus,
  type SystemStandardEntry,
} from '../standardsCatalog';

type StatusFilter = 'all' | StandardComplianceStatus;

const selectedStatus = ref<StatusFilter>('all');
const searchQuery = ref('');
const panelOpen = ref(false);
const activeStandard = ref<SystemStandardEntry | null>(null);

const completedCount = computed(
  () => SYSTEM_STANDARDS.filter((s) => s.status === 'completed').length,
);

const statusTabs = computed<TfCraftTab[]>(() => [
  { name: 'all', label: 'All', icon: 'ph ph-squares-four', count: SYSTEM_STANDARDS.length, color: 'primary' },
  {
    name: 'completed',
    label: 'Compliant',
    icon: 'ph ph-check-circle',
    count: SYSTEM_STANDARDS.filter((s) => s.status === 'completed').length,
    color: 'positive',
  },
  {
    name: 'partial',
    label: 'In Progress',
    icon: 'ph ph-clock',
    count: SYSTEM_STANDARDS.filter((s) => s.status === 'partial').length,
    color: 'warning',
  },
]);

const filteredStandards = computed(() => {
  const q = (searchQuery.value ?? '').trim().toLowerCase();
  return SYSTEM_STANDARDS.filter((item) => {
    if (selectedStatus.value !== 'all' && item.status !== selectedStatus.value) return false;
    if (!q) return true;
    return `${item.id} ${item.name} ${item.domain} ${item.summary}`.toLowerCase().includes(q);
  });
});

function doneCount(item: SystemStandardEntry): number {
  return item.checklist.filter((c) => c.done).length;
}

function openDetails(item: SystemStandardEntry) {
  activeStandard.value = item;
  panelOpen.value = true;
}
</script>

<style scoped>
.standards-toolbar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
  flex-wrap: wrap;
}

.standards-toolbar__search {
  min-width: 220px;
  max-width: 280px;
  flex: 1 1 220px;
}

.standards-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(280px, 1fr));
  gap: 0.75rem;
}

.standard-card {
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  gap: 0.75rem;
  padding: 0.85rem 0.95rem;
  border-radius: 10px;
  background: var(--tf-neutral-surface);
  border: 1px solid var(--tf-neutral-border);
  text-align: left;
  cursor: pointer;
  color: inherit;
  transition: border-color 0.15s ease, background-color 0.15s ease;
}

.standard-card:hover {
  border-color: color-mix(in srgb, var(--tf-brand-accent) 45%, var(--tf-neutral-border));
  background: color-mix(in srgb, var(--tf-theme-primary-soft) 24%, var(--tf-neutral-surface));
}

.standard-card:hover .standard-card__arrow {
  color: var(--tf-brand-accent);
  transform: translateX(2px);
}

.standard-card--active {
  border-color: var(--tf-brand-accent);
  background: color-mix(in srgb, var(--tf-theme-primary-soft) 32%, var(--tf-neutral-surface));
}

.standard-card__top {
  display: flex;
  align-items: center;
  gap: 0.75rem;
}

.standard-card__title-wrap {
  flex: 1 1 auto;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.standard-card__domain {
  font-size: 10.5px;
  font-weight: 700;
  letter-spacing: 0.05em;
  text-transform: uppercase;
  color: var(--tf-neutral-muted);
  line-height: 1.2;
}

.standard-card__name {
  font-size: 13.5px;
  font-weight: 600;
  line-height: 1.3;
  color: var(--tf-neutral-ink);
}

.standard-card__arrow {
  color: var(--tf-neutral-chrome);
  flex-shrink: 0;
  transition: color 0.15s ease, transform 0.15s ease;
}

.standard-card__progress {
  display: flex;
  align-items: center;
  gap: 0.6rem;
}

.standard-card__pct {
  font-family: var(--tf-font-mono);
  font-size: 11.5px;
  font-weight: 600;
  min-width: 34px;
  text-align: right;
  color: var(--tf-neutral-muted);
}

.standard-card__pct--done {
  color: var(--tf-status-done);
}

/* Side Panel */
.standard-panel {
  background: var(--tf-neutral-surface);
  color: var(--tf-neutral-ink);
}

.standard-panel__header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
  padding: 0.9rem 1rem;
  border-bottom: 1px solid var(--tf-neutral-border);
  background: var(--tf-neutral-canvas);
}

.standard-panel__eyebrow {
  font-family: var(--tf-font-mono);
  font-size: 11px;
  font-weight: 600;
  color: var(--tf-neutral-muted);
}

.standard-panel__title {
  font-size: 15px;
  font-weight: 700;
  color: var(--tf-neutral-ink);
}

.standard-panel__summary {
  margin: 0;
  font-size: 13.5px;
  line-height: 1.5;
  color: var(--tf-neutral-ink);
}

.standard-panel__progress-box {
  padding: 0.75rem 0.9rem;
  border-radius: var(--tf-radius-sm);
  background: var(--tf-neutral-canvas);
  border: 1px solid var(--tf-neutral-border);
}

.standard-panel__section-label {
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--tf-neutral-muted);
}

.standard-panel__pct {
  font-family: var(--tf-font-mono);
  font-size: 12.5px;
  font-weight: 700;
  color: var(--tf-neutral-ink);
}

.standard-panel__updated {
  font-family: var(--tf-font-mono);
  font-size: 11px;
  color: var(--tf-neutral-muted);
}

.standard-panel__checklist {
  display: flex;
  flex-direction: column;
  gap: 0.5rem;
  padding: 0.75rem 0.9rem;
  border-radius: var(--tf-radius-sm);
  background: var(--tf-neutral-canvas);
  border: 1px solid var(--tf-neutral-border);
}

.standard-panel__check {
  display: flex;
  align-items: flex-start;
  gap: 0.5rem;
  font-size: 13px;
  line-height: 1.4;
  color: var(--tf-neutral-ink);
}

.standard-panel__icon--done {
  color: var(--tf-status-done);
  flex-shrink: 0;
  margin-top: 2px;
}

.standard-panel__icon--pending {
  color: var(--tf-neutral-muted);
  flex-shrink: 0;
  margin-top: 2px;
}

.standard-panel__label--done {
  color: var(--tf-neutral-muted);
}
</style>
