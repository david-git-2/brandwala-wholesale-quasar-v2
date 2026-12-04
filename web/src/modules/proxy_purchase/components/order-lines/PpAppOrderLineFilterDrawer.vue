<template>
  <FilterSidebar v-model="isOpen" title="Filters">
    <div class="column q-gutter-y-md">
      <q-select
        :model-value="draftGroupBy"
        :options="groupByOptions"
        outlined
        dense
        label="Group by"
        emit-value
        map-options
        @update:model-value="emit('update:draftGroupBy', $event)"
      />

      <div>
        <div class="text-caption text-grey-7 q-mb-xs">Stage</div>
        <div class="row q-gutter-xs pp-app-line-filter-drawer__chip-row">
          <q-chip
            v-for="opt in PP_APP_ORDER_LINE_STAGE_OPTIONS"
            :key="opt.value"
            clickable
            dense
            :color="isStageSelected(opt.value) ? 'primary' : undefined"
            :text-color="isStageSelected(opt.value) ? 'white' : undefined"
            :outline="!isStageSelected(opt.value)"
            @click="toggleStage(opt.value)"
          >
            {{ opt.label }}
          </q-chip>
        </div>
      </div>

      <div>
        <div class="text-caption text-grey-7 q-mb-xs">Status</div>
        <div class="row q-gutter-xs pp-app-line-filter-drawer__chip-row">
          <q-chip
            v-for="opt in PP_APP_ORDER_LINE_STATUS_OPTIONS"
            :key="opt.value"
            clickable
            dense
            :color="isStatusSelected(opt.value) ? 'primary' : undefined"
            :text-color="isStatusSelected(opt.value) ? 'white' : undefined"
            :outline="!isStatusSelected(opt.value)"
            @click="toggleStatus(opt.value)"
          >
            {{ opt.label }}
          </q-chip>
        </div>
      </div>

      <q-input
        :model-value="draft.order_number"
        outlined
        dense
        clearable
        label="Order ID"
        @update:model-value="patchDraft({ order_number: String($event ?? '') })"
      />
      <q-input
        :model-value="draft.tracking_number"
        outlined
        dense
        clearable
        label="Package / Tracking ID"
        @update:model-value="patchDraft({ tracking_number: String($event ?? '') })"
      />

      <q-select
        :model-value="draft.pp_customer_group_id"
        @update:model-value="patchDraft({ pp_customer_group_id: $event })"
        :options="customerGroupOptions"
        outlined
        dense
        label="Customer group"
        emit-value
        map-options
        clearable
        :loading="loading"
      />
      <q-select
        :model-value="draft.purchase_request_id"
        @update:model-value="patchDraft({ purchase_request_id: $event })"
        :options="purchaseRequestOptions"
        outlined
        dense
        label="Request"
        emit-value
        map-options
        clearable
        :loading="loading"
      />
      <q-select
        :model-value="draft.pp_supplier_group_id"
        @update:model-value="patchDraft({ pp_supplier_group_id: $event })"
        :options="supplierGroupOptions"
        outlined
        dense
        label="Supplier"
        emit-value
        map-options
        clearable
        :loading="loading"
      />
      <q-select
        :model-value="draft.shipment_id"
        @update:model-value="patchDraft({ shipment_id: $event })"
        :options="shipmentOptions"
        outlined
        dense
        label="Shipment"
        emit-value
        map-options
        clearable
        :loading="loading"
      />

      <h3 class="text-caption text-grey-7 q-ma-none q-mb-xs">Billing</h3>
      <q-toggle
        :model-value="draft.unbilled_ap"
        dense
        label="Unbilled AP (remaining qty)"
        @update:model-value="patchDraft({ unbilled_ap: $event })"
      />
      <q-toggle
        :model-value="draft.unbilled_ar"
        dense
        label="Unbilled AR (local good remaining)"
        @update:model-value="patchDraft({ unbilled_ar: $event })"
      />

      <q-expansion-item
        dense
        switch-toggle-side
        expand-separator
        class="pp-app-line-filter-drawer__store-hosts"
        :label="storeUrlExpansionLabel"
        header-class="q-px-none"
        :default-opened="draft.url_hosts.length > 0"
      >
        <q-linear-progress v-if="loading" indeterminate color="primary" class="q-mb-sm" />
        <div
          v-else-if="!urlHostList.length"
          class="text-caption text-grey-6 q-py-sm"
        >
          No store URLs on order lines yet.
        </div>
        <q-list v-else dense class="pp-app-line-filter-drawer__host-list">
          <q-item
            v-for="host in urlHostList"
            :key="host"
            tag="label"
            dense
            class="q-px-none"
            clickable
          >
            <q-item-section side class="q-pr-sm">
              <q-checkbox
                dense
                :model-value="isUrlHostSelected(host)"
                @update:model-value="setUrlHostSelected(host, $event)"
              />
            </q-item-section>
            <q-item-section class="pp-app-line-filter-drawer__host-label">
              {{ host }}
            </q-item-section>
          </q-item>
        </q-list>
      </q-expansion-item>
    </div>

    <template #footer>
      <div class="row justify-end q-gutter-x-sm">
        <q-btn flat no-caps label="Reset" color="grey-7" @click="onReset" />
        <q-btn unelevated no-caps label="Apply filters" color="primary" @click="onApply" />
      </div>
    </template>
  </FilterSidebar>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import FilterSidebar from 'src/components/FilterSidebar.vue';
import type { PpOrderLineStatus } from '../../types/ppPurchaseRequest';
import {
  normalizePpAppOrderLineUrlHosts,
  PP_APP_ORDER_LINE_STAGE_OPTIONS,
  PP_APP_ORDER_LINE_STATUS_OPTIONS,
  type PpAppOrderLineGroupBy,
  type PpAppOrderLineListFilters,
  type PpAppOrderLineStageFilter,
  ppAppOrderLineRequestFilterLabel,
  type PpAppOrderLineStaffFilterOptions,
} from '../../types/ppAppOrderLineFilters';

const props = defineProps<{
  modelValue: boolean;
  draft: PpAppOrderLineListFilters;
  draftGroupBy: PpAppOrderLineGroupBy;
  filterOptions: PpAppOrderLineStaffFilterOptions | undefined;
  loading?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  'update:draft': [value: PpAppOrderLineListFilters];
  'update:draftGroupBy': [value: PpAppOrderLineGroupBy];
  apply: [];
  reset: [];
}>();

const groupByOptions = [
  { label: 'None', value: 'none' as const },
  { label: 'Store URL', value: 'store_url' as const },
];

const isOpen = computed({
  get: () => props.modelValue,
  set: (value: boolean) => emit('update:modelValue', value),
});

const draft = computed(() => props.draft);

const patchDraft = (patch: Partial<PpAppOrderLineListFilters>) => {
  emit('update:draft', { ...props.draft, ...patch });
};

const selectedStages = computed(() => new Set(props.draft.stages));

const isStageSelected = (stage: PpAppOrderLineStageFilter) => selectedStages.value.has(stage);

const toggleStage = (stage: PpAppOrderLineStageFilter) => {
  const next = new Set(props.draft.stages);
  if (next.has(stage)) {
    next.delete(stage);
  } else {
    next.add(stage);
  }
  patchDraft({ stages: [...next] });
};

const selectedStatuses = computed(() => new Set(props.draft.statuses));

const isStatusSelected = (status: PpOrderLineStatus) => selectedStatuses.value.has(status);

const toggleStatus = (status: PpOrderLineStatus) => {
  const next = new Set(props.draft.statuses);
  if (next.has(status)) {
    next.delete(status);
  } else {
    next.add(status);
  }
  patchDraft({ statuses: [...next] });
};

const customerGroupOptions = computed(() =>
  (props.filterOptions?.customer_groups ?? []).map((g) => ({
    label: g.name,
    value: g.id,
  })),
);

const purchaseRequestOptions = computed(() =>
  (props.filterOptions?.purchase_requests ?? []).map((r) => {
    const base = ppAppOrderLineRequestFilterLabel(r);
    const group = r.people_group_name?.trim();
    return {
      label: group ? `${base} · ${group}` : base,
      value: r.id,
    };
  }),
);

const supplierGroupOptions = computed(() =>
  (props.filterOptions?.supplier_groups ?? []).map((g) => ({
    label: g.name,
    value: g.id,
  })),
);

const shipmentOptions = computed(() =>
  (props.filterOptions?.shipments ?? []).map((s) => ({
    label: s.name?.trim() || s.shipment_code?.trim() || `#${s.id}`,
    value: s.id,
  })),
);

const urlHostList = computed(() => {
  const hosts = [...(props.filterOptions?.url_hosts ?? [])];
  hosts.sort((a, b) => a.localeCompare(b));
  return hosts;
});

const selectedUrlHosts = computed(() => new Set(normalizePpAppOrderLineUrlHosts(props.draft.url_hosts)));

const isUrlHostSelected = (host: string) => selectedUrlHosts.value.has(host.trim().toLowerCase());

const setUrlHostSelected = (host: string, selected: boolean) => {
  const key = host.trim().toLowerCase();
  const next = new Set(selectedUrlHosts.value);
  if (selected) {
    next.add(key);
  } else {
    next.delete(key);
  }
  patchDraft({ url_hosts: [...next] });
};

const storeUrlExpansionLabel = computed(() => {
  const total = urlHostList.value.length;
  const selected = props.draft.url_hosts.length;
  if (total === 0) return 'Store URL';
  if (selected === 0) return `Store URL (${total})`;
  return `Store URL (${selected} selected)`;
});

const onApply = () => {
  emit('apply');
  isOpen.value = false;
};

const onReset = () => {
  emit('reset');
};
</script>

<style scoped>
.pp-app-line-filter-drawer__chip-row {
  flex-wrap: wrap;
}

.pp-app-line-filter-drawer__store-hosts {
  border: 1px solid var(--tf-neutral-border);
  border-radius: 8px;
}

.pp-app-line-filter-drawer__store-hosts :deep(.q-item) {
  min-height: 36px;
}

.pp-app-line-filter-drawer__host-list {
  max-height: 220px;
  overflow-y: auto;
}

.pp-app-line-filter-drawer__host-label {
  word-break: break-all;
  font-size: 12px;
}
</style>