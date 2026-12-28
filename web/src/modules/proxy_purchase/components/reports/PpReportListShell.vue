<template>
  <div class="column no-wrap full-width full-height report-shell">
    <!-- Header bar -->
    <div
      v-if="title || showPeriodFilter"
      class="row items-center justify-between q-gutter-sm wrap flex-shrink-0"
    >
      <div v-if="title" class="row items-center q-gutter-sm wrap">
        <div>
          <div class="text-subtitle1 text-weight-semibold">{{ title }}</div>
          <div v-if="subtitle" class="text-caption text-grey-7">{{ subtitle }}</div>
        </div>
        <q-badge v-if="scopeLabel" outline color="primary" :label="scopeLabel" />
      </div>

      <div v-if="showPeriodFilter" class="row items-center q-gutter-xs wrap">
        <q-btn-toggle
          :model-value="periodMode"
          dense
          no-caps
          unelevated
          toggle-color="primary"
          color="grey-3"
          text-color="dark"
          :options="[
            { label: 'Month', value: 'month' },
            { label: 'Year', value: 'year' },
          ]"
          aria-label="Paid period granularity"
          @update:model-value="emit('update:periodMode', $event)"
        />
        <q-input
          v-if="periodMode === 'month'"
          :model-value="periodMonth"
          type="month"
          dense
          outlined
          aria-label="Select month"
          style="width: 155px"
          @update:model-value="emit('update:periodMonth', String($event ?? ''))"
        />
        <q-select
          v-else
          :model-value="periodYear"
          :options="yearOptions"
          dense
          outlined
          aria-label="Select year"
          style="width: 105px"
          @update:model-value="emit('update:periodYear', Number($event))"
        />
      </div>
    </div>

    <!-- KPI Strip -->
    <div v-if="$slots.kpis" class="kpi-strip flex-shrink-0">
      <slot name="kpis" />
    </div>

    <!-- Search & Filters -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <q-input
        :model-value="search"
        dense
        outlined
        clearable
        :placeholder="searchPlaceholder"
        style="min-width: 240px"
        @update:model-value="emit('update:search', String($event ?? ''))"
      >
        <template #prepend>
          <q-icon name="ph ph-magnifying-glass" />
        </template>
      </q-input>

      <div v-if="$slots.filters" class="row items-center q-gutter-sm wrap">
        <slot name="filters" />
      </div>
    </div>

    <!-- Report List Table -->
    <q-table
      flat
      bordered
      :row-key="rowKey"
      class="col report-table"
      :rows="rows"
      :columns="columns"
      :loading="loading"
      :table-row-class-fn="clickableRows ? () => 'cursor-pointer' : undefined"
      :virtual-scroll="infiniteScroll"
      :virtual-scroll-item-size="48"
      :rows-per-page-options="infiniteScroll ? [0] : [10, 25, 50]"
      :pagination="infiniteScroll ? { rowsPerPage: 0 } : { rowsPerPage: 25 }"
      :hide-bottom="infiniteScroll"
      @row-click="(_evt, row) => emit('row-click', row as T)"
      @virtual-scroll="onVirtualScroll"
    >
      <template v-if="infiniteScroll && loadingMore" #bottom-row>
        <q-tr>
          <q-td :colspan="columns.length" class="text-center q-py-sm">
            <q-spinner-dots color="primary" size="20px" />
          </q-td>
        </q-tr>
      </template>
      <template #no-data>
        <div class="full-width q-py-lg">
          <TfEmptyState
            :title="emptyTitle"
            :message="emptyMessage"
            :icon="emptyIcon"
          />
        </div>
      </template>
    </q-table>
  </div>
</template>

<script setup lang="ts" generic="T extends Record<string, any>">
import { computed } from 'vue';
import type { QTableColumn } from 'quasar';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';

export type ReportPeriodMode = 'month' | 'year';

const props = withDefaults(
  defineProps<{
    title?: string;
    subtitle?: string;
    scopeLabel?: string;
    rows: readonly T[];
    columns: QTableColumn<T>[];
    rowKey: string;
    search: string;
    searchPlaceholder?: string;
    loading?: boolean;
    clickableRows?: boolean;
    infiniteScroll?: boolean;
    hasMore?: boolean;
    loadingMore?: boolean;
    showPeriodFilter?: boolean;
    periodMode?: ReportPeriodMode;
    periodMonth?: string;
    periodYear?: number;
    emptyTitle?: string;
    emptyMessage?: string;
    emptyIcon?: string;
  }>(),
  {
    title: '',
    subtitle: '',
    scopeLabel: '',
    searchPlaceholder: 'Search...',
    loading: false,
    clickableRows: false,
    infiniteScroll: false,
    hasMore: false,
    loadingMore: false,
    showPeriodFilter: false,
    periodMode: 'month',
    periodMonth: '',
    periodYear: new Date().getFullYear(),
    emptyTitle: 'No report rows yet',
    emptyMessage: 'Snapshot data will appear here once connected.',
    emptyIcon: 'ph ph-chart-bar',
  },
);

const emit = defineEmits<{
  (e: 'update:search', value: string): void;
  (e: 'update:periodMode', value: ReportPeriodMode): void;
  (e: 'update:periodMonth', value: string): void;
  (e: 'update:periodYear', value: number): void;
  (e: 'load-more'): void;
  (e: 'row-click', row: T): void;
}>();

function onVirtualScroll(details: { to: number }) {
  if (!props.infiniteScroll || !props.hasMore || props.loadingMore) return;
  if (details.to >= props.rows.length - 3) {
    emit('load-more');
  }
}

const yearOptions = computed(() => {
  const current = new Date().getFullYear();
  return [current, current - 1, current - 2, current - 3];
});
</script>

<style scoped>
.report-shell {
  gap: 10px;
  min-width: 0;
  min-height: 0;
}

.kpi-strip {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(170px, 220px));
  gap: 8px;
}

@media (max-width: 599px) {
  .kpi-strip {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
}

.report-table {
  min-height: 240px;
  height: 100%;
  display: flex;
  flex-direction: column;
}

.report-table :deep(.q-table__middle) {
  flex: 1 1 auto;
  min-height: 0;
}

.report-table :deep(thead tr th) {
  position: sticky;
  top: 0;
  z-index: 1;
  background: var(--q-light, #ffffff);
}

:global(body.body--dark) .report-table :deep(thead tr th) {
  background: var(--q-dark, #1d1d1d);
}
</style>
