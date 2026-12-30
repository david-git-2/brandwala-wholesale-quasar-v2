<template>
  <q-page class="q-pa-sm tf-page-fill page-fixed-layout column no-wrap overflow-hidden">
    <header class="column q-pb-sm flex-shrink-0 q-gutter-y-xs">
      <div class="row items-center no-wrap q-gutter-x-xs">
        <TfDrawerSectionTabs
          v-model="activeTab"
          class="col min-width-0"
          :tabs="tabOptions"
          aria-label="Proxy purchase sections"
        />
        <q-chip
          v-if="activeTab === 'lines' && activeRequestFilterLabel"
          dense
          removable
          color="primary"
          text-color="white"
          class="flex-shrink-0"
          :aria-label="`Clear filter: ${activeRequestFilterLabel}`"
          @remove="clearRequestLineFilter"
        >
          {{ activeRequestFilterLabel }}
        </q-chip>
        <TfBtn
          v-if="activeTab === 'lines' && filteredRequestId != null"
          variant="secondary"
          size="sm"
          label="Add item"
          icon="ph ph-plus"
          class="flex-shrink-0"
          aria-label="Add item to filtered request"
          :loading="addLine.isPending.value && addItemRequestId === filteredRequestId"
          @click="openAddItemForFilteredRequest"
        />
        <TfBtn
          v-if="activeTab === 'lines' && filteredRequestId != null"
          variant="secondary"
          size="sm"
          label="Import Excel"
          icon="ph ph-file-xls"
          class="flex-shrink-0"
          aria-label="Import order lines from Excel"
          :loading="importLines.isPending.value"
          @click="openImportExcelForFilteredRequest"
        />
        <q-btn
          v-if="activeTab === 'lines'"
          flat
          round
          dense
          color="primary"
          icon="ph ph-arrows-clockwise"
          class="flex-shrink-0"
          :ripple="false"
          :loading="orderLinesQuery.isFetching.value"
          aria-label="Refresh order lines"
          @click="refreshOrderLines"
        >
          <q-tooltip>Refresh</q-tooltip>
        </q-btn>
        <q-btn
          v-if="activeTab === 'lines'"
          flat
          round
          dense
          color="primary"
          icon="ph ph-faders"
          class="flex-shrink-0"
          :ripple="false"
          aria-label="Filter and group order lines"
          @click="openLineFilterDrawer"
        >
          <q-badge
            v-if="lineListViewBadgeCount > 0"
            color="primary"
            floating
            rounded
            :label="String(lineListViewBadgeCount)"
          />
          <q-tooltip>Filter &amp; group</q-tooltip>
        </q-btn>
        <q-btn
          flat
          round
          dense
          color="primary"
          icon="ph ph-users-three"
          class="flex-shrink-0"
          :ripple="false"
          aria-label="People"
          :to="{ name: 'proxy-purchase-config-page' }"
        >
          <q-tooltip>People</q-tooltip>
        </q-btn>
      </div>
      <div v-if="activeTab === 'requests'" class="row items-center q-gutter-xs">
        <TfBtn
          variant="primary"
          size="md"
          icon="ph ph-plus"
          label="New request"
          @click="openCreateRequestDialog"
        />
      </div>
    </header>

    <div class="col min-h-0 row no-wrap">
      <div
        class="col min-w-0 min-h-0"
        :class="activeTab === 'lines' || activeTab === 'parcels' ? 'column no-wrap overflow-hidden' : 'overflow-auto'"
      >
      <template v-if="activeTab === 'requests'">
        <TfSkeletonRows v-if="requestsQuery.isPending.value" :rows="6" :cols="1" />
        <TfEmptyState
          v-else-if="!requests.length"
          title="No requests yet"
          message="Customer purchase requests will appear here after they are submitted."
          icon="ph ph-folder"
        />
        <TfEntityListShell v-else>
          <TfEntityListRow
            v-for="row in requests"
            :key="row.id"
            clickable
            show-chevron
            @click="viewLinesForRequest(row)"
          >
            <template #title>
              <span class="text-weight-medium">{{ requestLabel(row) }}</span>
              <q-chip
                v-for="host in row.store_hosts"
                :key="host"
                dense
                outline
                color="primary"
                :label="host"
              />
            </template>
            <template #meta>
              <span>{{ row.people_group_name }}</span>
              <span> · {{ formatDate(row.created_at) }}</span>
              <span v-if="row.line_count > 0">
                · {{ row.line_count }} item{{ row.line_count === 1 ? '' : 's' }}
              </span>
            </template>
            <template #aside>
              <div class="row items-center no-wrap q-gutter-xs">
                <PpGeneralInstructionMenuBtn
                  :instructions="row.bucket_instructions"
                  :request-label="requestLabel(row)"
                />
                <TfBtn
                  variant="secondary"
                  size="sm"
                  label="Add item"
                  icon="ph ph-plus"
                  aria-label="Add item to request"
                  :loading="addLine.isPending.value && addItemRequestId === row.id"
                  @click.stop="openAddItemForRequest(row)"
                />
                <TfStatusBadge :status="displayStatus(row)" :label="statusLabel(displayStatus(row))" />
              </div>
            </template>
          </TfEntityListRow>
        </TfEntityListShell>
        <div v-if="requestsQuery.hasNextPage.value" class="row justify-center q-py-sm">
          <TfBtn
            variant="secondary"
            size="md"
            label="Load more"
            :loading="requestsQuery.isFetchingNextPage.value"
            @click="requestsQuery.fetchNextPage()"
          />
        </div>
      </template>

      <template v-else-if="activeTab === 'parcels'">
        <PpOriginParcelsPanel persist-query :enabled="activeTab === 'parcels'" />
      </template>

      <template v-else>
        <div class="column no-wrap col min-h-0">
          <div
            v-if="appliedLineFilters.order_line_id != null"
            class="row items-center q-gutter-xs q-mb-xs shrink-0"
          >
            <q-chip
              dense
              removable
              outline
              color="primary"
              class="font-mono"
              :label="`Order Line PP-${appliedLineFilters.order_line_id}`"
              @remove="clearOrderLineIdFilter"
            />
          </div>
          <TfSkeletonRows v-if="orderLinesQuery.isPending.value" :rows="6" :cols="1" />
          <TfEmptyState
            v-else-if="!orderLines.length"
            :title="activeLineFilterCount > 0 ? 'No matching order lines' : 'No order lines'"
            :message="
              activeLineFilterCount > 0
                ? 'Try changing or clearing filters.'
                : 'Order lines from customer requests will appear here.'
            "
            icon="ph ph-link"
          />
          <PpAppOrderLineList
            v-else
            ref="orderLineListRef"
            class="col min-h-0"
            :lines="orderLines"
            :group-by="lineGroupBy"
            :updating-line-id="updatingLineId"
            :bulk-pending="bulkLinePending"
            :has-more="orderLinesQuery.hasNextPage.value"
            :loading-more="orderLinesQuery.isFetchingNextPage.value"
            @load-more="onLoadMoreOrderLines"
            @edit="startEditLine"
            @patch="onPatchLine"
            @delete-selected="confirmDeleteSelected"
            @bulk-update="onBulkUpdate"
            @bulk-order-parcel="onBulkOrderParcel"
            @mark-selected-arrived="onMarkSelectedArrived"
            @create-bill="onCreateBillFromSelection"
            @create-ar-bill="onCreateArBillFromSelection"
          />
        </div>
      </template>

    <PpAppOrderLineFilterDrawer
      v-model="lineFilterDrawerOpen"
      :draft="draftLineFilters"
      :draft-group-by="draftLineGroupBy"
      :filter-options="lineFilterOptionsQuery.data.value"
      :loading="lineFilterOptionsQuery.isPending.value"
      @update:draft="draftLineFilters = $event"
      @update:draft-group-by="draftLineGroupBy = $event"
      @apply="applyLineFilters"
      @reset="resetLineFilters"
    />
      </div>
      <TfActionRail
        v-if="activeTab === 'lines'"
        :items="linesActionRailItems"
        aria-label="Order lines quick actions"
      />
    </div>

    <PpAppEditOrderLineDialog
      v-model="showAddItemDialog"
      add-mode
      :loading="addLine.isPending.value"
      @create="onAddItemDialogSubmit"
    />
    <PpImportOrderLinesExcelDialog
      v-model="showImportExcelDialog"
      :request-label="activeRequestFilterLabel"
      :loading="importLines.isPending.value"
      @import="onImportExcelSubmit"
    />
    <PpAppEditOrderLineDialog
      v-model="showLineDialog"
      :edit-line="editingLine"
      :loading="updateLine.isPending.value"
      :deleting="deleteLines.isPending.value"
      @submit="onLineDialogSubmit"
      @delete="onLineDialogDelete"
    />

    <TfConfirmDialog
      v-model="showDeleteSelectedConfirm"
      title="Remove selected items?"
      :message="deleteSelectedMessage"
      confirm-label="Remove"
      destructive
      :confirm-loading="deleteLines.isPending.value"
      @confirm="onConfirmDeleteSelected"
      @cancel="pendingDeleteIds = []"
    />

    <q-dialog v-model="showCreateRequestDialog">
      <q-card style="min-width: 360px; max-width: 92vw">
        <q-card-section>
          <div class="text-h6">Create request for customer</div>
          <div class="text-caption text-grey-7">
            Create a purchase request on behalf of a customer group.
          </div>
        </q-card-section>
        <q-card-section>
          <q-select
            v-model="newRequestCustomerGroupId"
            dense
            outlined
            options-dense
            use-input
            input-debounce="0"
            emit-value
            map-options
            label="Customer group"
            :options="filteredCustomerGroupOptions"
            :loading="customerGroupsQuery.isPending.value"
            @filter="onFilterNewRequestCustomers"
          />
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="tertiary" label="Cancel" @click="showCreateRequestDialog = false" />
          <TfBtn
            variant="primary"
            label="Create request"
            :disable="newRequestCustomerGroupId == null"
            :loading="createRequestMutation.isPending.value"
            @click="onCreateRequestSubmit"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>
    <PpUkComplaintDrawer
      v-model="complaintsDrawerOpen"
      :tenant-id="Number(staffTenantId ?? 0)"
    />
  </q-page>
</template>

<script setup lang="ts">
import { formatAppDate } from 'src/utils/dateTime';
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppPeopleRepository } from '../repositories/ppPeopleRepository';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPeopleQueryKeys } from '../shared/queryKeys/ppPeopleQueryKeys';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfEntityListRow from 'src/components/ui/TfEntityListRow.vue';
import TfEntityListShell from 'src/components/ui/TfEntityListShell.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfActionRail, { type TfActionRailItem } from 'src/components/ui/TfActionRail.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import PpGeneralInstructionMenuBtn from '../components/PpGeneralInstructionMenuBtn.vue';
import PpAppEditOrderLineDialog from '../components/PpAppEditOrderLineDialog.vue';
import PpImportOrderLinesExcelDialog from '../components/PpImportOrderLinesExcelDialog.vue';
import PpAppOrderLineFilterDrawer from '../components/order-lines/PpAppOrderLineFilterDrawer.vue';
import PpAppOrderLineList from '../components/order-lines/PpAppOrderLineList.vue';
import PpOriginParcelsPanel from '../components/PpOriginParcelsPanel.vue';
import { usePpStaffOrderLineFilterOptionsQuery } from '../composables/usePpStaffOrderLineFilterOptionsQuery';
import { usePpStaffOrderLineMutations } from '../composables/usePpStaffOrderLineMutations';
import type { PpOrderLineExcelImportItem } from '../utils/ppOrderLineExcel';
import { usePpStaffOrderLinesQuery } from '../composables/usePpStaffOrderLinesQuery';
import { usePpStaffRequestsQuery } from '../composables/usePpStaffRequestsQuery';
import {
  countActivePpAppOrderLineFilters,
  emptyPpAppOrderLineListFilters,
  filterPpOrderLines,
  PP_APP_ORDER_LINE_FILTER_QUERY_KEYS,
  ppAppOrderLineFiltersFromQuery,
  ppAppOrderLineFiltersToQuery,
  ppAppOrderLineRequestFilterLabel,
  serializePpAppOrderLineListFilters,
  type PpAppOrderLineGroupBy,
  type PpAppOrderLineListFilters,
} from '../types/ppAppOrderLineFilters';
import type {
  PpOrderLine,
  PpPurchaseRequestStaffListItem,
  PpPurchaseRequestStatus,
  PpStaffOrderLineBulkPatch,
  PpStaffOrderLineUpdatePayload,
  PpStaffOrderLineWritePayload,
} from '../types/ppPurchaseRequest';

type DashboardTab = 'lines' | 'requests' | 'parcels';

const DASHBOARD_TABS = ['lines', 'requests', 'parcels'] as const satisfies readonly DashboardTab[];

const isDashboardTab = (value: string): value is DashboardTab =>
  (DASHBOARD_TABS as readonly string[]).includes(value);

const route = useRoute();
const router = useRouter();

const tabFromQuery = (): DashboardTab => {
  const raw = route.query.tab;
  return typeof raw === 'string' && isDashboardTab(raw) ? raw : 'lines';
};

const filtersFromQuery = () => ppAppOrderLineFiltersFromQuery(route.query);

const activeTab = ref<DashboardTab>(tabFromQuery());
const initialLineFilters = filtersFromQuery();

const tabQueryValue = (tab: DashboardTab): string | undefined =>
  tab === 'lines' ? undefined : tab;

const tabOptions = [
  { name: 'lines', label: 'Order lines' },
  { name: 'requests', label: 'Requests' },
  { name: 'parcels', label: 'UK Parcels' },
];

const staffRequestsQueryEnabled = computed(() => activeTab.value === 'requests');
const staffOrderLinesQueryEnabled = computed(() => activeTab.value === 'lines');

const requestsQuery = usePpStaffRequestsQuery(staffRequestsQueryEnabled);
const requests = computed(() => requestsQuery.items.value);

const appliedLineFilters = ref<PpAppOrderLineListFilters>({ ...initialLineFilters.filters });
const draftLineFilters = ref<PpAppOrderLineListFilters>({ ...initialLineFilters.filters });
const draftLineGroupBy = ref<PpAppOrderLineGroupBy>(initialLineFilters.groupBy);
const lineFilterDrawerOpen = ref(false);
const openManualInNewTab = () => {
  const href = router.resolve({ name: 'proxy-purchase-manual-page' }).href;
  window.open(href, '_blank', 'noopener,noreferrer');
};
const lineGroupBy = ref<PpAppOrderLineGroupBy>(initialLineFilters.groupBy);
const activeRequestFilterLabel = ref<string | null>(
  initialLineFilters.filters.purchase_request_id != null
    ? `Request #${initialLineFilters.filters.purchase_request_id}`
    : null,
);

const syncStateFromQuery = () => {
  const nextTab = tabFromQuery();
  if (activeTab.value !== nextTab) {
    activeTab.value = nextTab;
  }
  const parsed = filtersFromQuery();
  if (
    serializePpAppOrderLineListFilters(appliedLineFilters.value) !==
      serializePpAppOrderLineListFilters(parsed.filters) ||
    lineGroupBy.value !== parsed.groupBy
  ) {
    appliedLineFilters.value = parsed.filters;
    draftLineFilters.value = { ...parsed.filters };
    lineGroupBy.value = parsed.groupBy;
    draftLineGroupBy.value = parsed.groupBy;
  }
};

const writeFiltersToQuery = () => {
  const nextQuery: Record<string, any> = { ...route.query };
  for (const key of PP_APP_ORDER_LINE_FILTER_QUERY_KEYS) {
    delete nextQuery[key];
  }
  delete nextQuery.tab;
  const filterQuery = ppAppOrderLineFiltersToQuery(appliedLineFilters.value, lineGroupBy.value);
  for (const [key, value] of Object.entries(filterQuery)) {
    if (value != null && value !== '') {
      nextQuery[key] = value;
    }
  }
  const tab = tabQueryValue(activeTab.value);
  if (tab) {
    nextQuery.tab = tab;
  }

  const same = Object.keys({ ...route.query, ...nextQuery }).every((key) => {
    const a = route.query[key];
    const b = nextQuery[key];
    const av = Array.isArray(a) ? a[0] : a;
    const bv = Array.isArray(b) ? b[0] : b;
    return (av ?? undefined) === (bv ?? undefined);
  });
  if (!same) {
    void router.replace({
      name: route.name ?? 'proxy-purchase-home-page',
      query: nextQuery,
    });
  }
};

watch(() => route.query, syncStateFromQuery);
watch([appliedLineFilters, lineGroupBy, activeTab], writeFiltersToQuery, { deep: true });

const lineFilterOptionsQueryEnabled = computed(
  () => activeTab.value === 'lines' || lineFilterDrawerOpen.value,
);
const lineFilterOptionsQuery = usePpStaffOrderLineFilterOptionsQuery(lineFilterOptionsQueryEnabled);

const orderLinesQuery = usePpStaffOrderLinesQuery(staffOrderLinesQueryEnabled, appliedLineFilters);
const orderLines = computed(() =>
  filterPpOrderLines(orderLinesQuery.items.value, appliedLineFilters.value),
);

function onLoadMoreOrderLines() {
  if (orderLinesQuery.hasNextPage.value && !orderLinesQuery.isFetchingNextPage.value) {
    void orderLinesQuery.fetchNextPage();
  }
}

const refreshOrderLines = () => {
  void orderLinesQuery.refetch();
  void lineFilterOptionsQuery.refetch();
};

const activeLineFilterCount = computed(() => countActivePpAppOrderLineFilters(appliedLineFilters.value));

const filteredRequestId = computed(() => appliedLineFilters.value.purchase_request_id);

const lineListViewBadgeCount = computed(
  () => activeLineFilterCount.value + (lineGroupBy.value === 'store_url' ? 1 : 0),
);

const openLineFilterDrawer = () => {
  draftLineFilters.value = { ...appliedLineFilters.value };
  draftLineGroupBy.value = lineGroupBy.value;
  lineFilterDrawerOpen.value = true;
};

const purchaseRequestFilterLabel = (id: number | null): string | null => {
  if (id == null) return null;
  const match = lineFilterOptionsQuery.data.value?.purchase_requests?.find((r) => r.id === id);
  if (match) return ppAppOrderLineRequestFilterLabel(match);
  return `Request #${id}`;
};

watch(
  [() => appliedLineFilters.value.purchase_request_id, () => lineFilterOptionsQuery.data.value],
  ([requestId]) => {
    activeRequestFilterLabel.value = purchaseRequestFilterLabel(requestId);
  },
);

const applyLineFilters = () => {
  appliedLineFilters.value = { ...draftLineFilters.value };
  lineGroupBy.value = draftLineGroupBy.value;
  activeRequestFilterLabel.value = purchaseRequestFilterLabel(
    appliedLineFilters.value.purchase_request_id,
  );
};

const resetLineFilters = () => {
  draftLineFilters.value = emptyPpAppOrderLineListFilters();
  draftLineGroupBy.value = 'none';
  appliedLineFilters.value = emptyPpAppOrderLineListFilters();
  lineGroupBy.value = 'none';
  activeRequestFilterLabel.value = null;
};

const clearRequestLineFilter = () => {
  activeRequestFilterLabel.value = null;
  appliedLineFilters.value = {
    ...appliedLineFilters.value,
    purchase_request_id: null,
  };
  draftLineFilters.value = {
    ...draftLineFilters.value,
    purchase_request_id: null,
  };
};

const viewLinesForRequest = (row: PpPurchaseRequestStaffListItem) => {
  activeRequestFilterLabel.value = requestLabel(row);
  draftLineFilters.value = {
    ...emptyPpAppOrderLineListFilters(),
    purchase_request_id: row.id,
  };
  appliedLineFilters.value = {
    ...emptyPpAppOrderLineListFilters(),
    purchase_request_id: row.id,
  };
  lineGroupBy.value = 'none';
  draftLineGroupBy.value = 'none';
  activeTab.value = 'lines';
};

const {
  addLine,
  importLines,
  updateLine,
  updateLines,
  deleteLines,
  bulkAddOrderAndParcel,
  receiveParcels,
} = usePpStaffOrderLineMutations();

const bulkLinePending = computed(
  () =>
    updateLines.isPending.value ||
    deleteLines.isPending.value ||
    bulkAddOrderAndParcel.isPending.value ||
    receiveParcels.isPending.value,
);

const showAddItemDialog = ref(false);
const addItemRequestId = ref<number | null>(null);
const showImportExcelDialog = ref(false);
const importExcelRequestId = ref<number | null>(null);

const openAddItemForRequest = (row: PpPurchaseRequestStaffListItem) => {
  addItemRequestId.value = row.id;
  showAddItemDialog.value = true;
};

const openAddItemForFilteredRequest = () => {
  const id = filteredRequestId.value;
  if (id == null) return;
  addItemRequestId.value = id;
  showAddItemDialog.value = true;
};

const openImportExcelForFilteredRequest = () => {
  const id = filteredRequestId.value;
  if (id == null) return;
  importExcelRequestId.value = id;
  showImportExcelDialog.value = true;
};

const onAddItemDialogSubmit = async (payload: PpStaffOrderLineWritePayload) => {
  const requestId = addItemRequestId.value;
  if (requestId == null) return;
  await addLine.mutateAsync({ requestId, line: payload });
  showAddItemDialog.value = false;
  addItemRequestId.value = null;
};

const onImportExcelSubmit = async (items: PpOrderLineExcelImportItem[]) => {
  const requestId = importExcelRequestId.value;
  if (requestId == null || items.length === 0) return;
  await importLines.mutateAsync({ requestId, items });
  showImportExcelDialog.value = false;
  importExcelRequestId.value = null;
};

const orderLineListRef = ref<{
  clearSelection: () => void;
  selectAndScrollToLine: (lineId: number) => void | Promise<void>;
} | null>(null);
const showLineDialog = ref(false);
const editingLine = ref<PpOrderLine | null>(null);
const updatingLineId = ref<number | null>(null);
const showDeleteSelectedConfirm = ref(false);
const pendingDeleteIds = ref<number[]>([]);

const deleteSelectedMessage = computed(() => {
  const count = pendingDeleteIds.value.length;
  return count === 1
    ? 'This order line will be removed.'
    : `${count} order lines will be removed.`;
});

const startEditLine = (line: PpOrderLine) => {
  editingLine.value = line;
  showLineDialog.value = true;
};

const clearOrderLineIdFilter = () => {
  appliedLineFilters.value = { ...appliedLineFilters.value, order_line_id: null };
  draftLineFilters.value = { ...draftLineFilters.value, order_line_id: null };
  orderLineListRef.value?.clearSelection();
};

watch(
  [
    () => appliedLineFilters.value.order_line_id,
    () => orderLinesQuery.items.value,
    () => orderLinesQuery.hasNextPage.value,
    () => orderLinesQuery.isFetchingNextPage.value,
  ],
  ([targetId, items, hasNext, isFetchingNext]) => {
    if (targetId == null) return;
    if (activeTab.value !== 'lines') {
      activeTab.value = 'lines';
    }
    const found = items.find((l) => l.id === targetId);
    if (found) {
      void orderLineListRef.value?.selectAndScrollToLine(found.id);
    } else if (hasNext && !isFetchingNext) {
      void orderLinesQuery.fetchNextPage();
    }
  },
  { immediate: true },
);

const onPatchLine = async (payload: PpStaffOrderLineUpdatePayload) => {
  updatingLineId.value = payload.lineId;
  try {
    await updateLine.mutateAsync(payload);
  } finally {
    updatingLineId.value = null;
  }
};

const onLineDialogSubmit = async (payload: PpStaffOrderLineUpdatePayload) => {
  await updateLine.mutateAsync(payload);
  showLineDialog.value = false;
  editingLine.value = null;
};

const onLineDialogDelete = (lineId: number) => {
  showLineDialog.value = false;
  editingLine.value = null;
  confirmDeleteSelected([lineId]);
};

const confirmDeleteSelected = (lineIds: number[]) => {
  pendingDeleteIds.value = lineIds;
  showDeleteSelectedConfirm.value = true;
};

const onConfirmDeleteSelected = async () => {
  const ids = pendingDeleteIds.value;
  if (ids.length === 0) return;
  await deleteLines.mutateAsync(ids);
  showDeleteSelectedConfirm.value = false;
  pendingDeleteIds.value = [];
  orderLineListRef.value?.clearSelection();
};

const onBulkUpdate = async (payload: { ids: number[]; patch: PpStaffOrderLineBulkPatch }) => {
  if (payload.ids.length === 0) return;
  await updateLines.mutateAsync({ lineIds: payload.ids, patch: payload.patch });
  orderLineListRef.value?.clearSelection();
};

const onBulkOrderParcel = async (payload: {
  lines: PpOrderLine[];
  originOrderNumber: string | null;
  orderUrl: string | null;
  trackingNumber: string | null;
  trackingUrl: string | null;
  dispatchedAt: string | null;
  estimatedArrivalAt: string | null;
}) => {
  if (payload.lines.length === 0) return;
  await bulkAddOrderAndParcel.mutateAsync(payload);
  orderLineListRef.value?.clearSelection();
};

const onMarkSelectedArrived = async (
  payloads: Array<{
    parcelId: number;
    batchId: number;
    receivedQty: number;
    itemCondition: 'good';
  }>,
) => {
  if (payloads.length === 0) return;
  await receiveParcels.mutateAsync(payloads);
  orderLineListRef.value?.clearSelection();
};

const onCreateBillFromSelection = (lineIds: number[]) => {
  if (lineIds.length === 0) return;
  void router.push({
    name: 'proxy-purchase-store-ap-bill-create-page',
    query: { ids: lineIds.join(',') },
  });
};

const onCreateArBillFromSelection = () => {
  void router.push({ name: 'proxy-purchase-ar-bills-page' });
};

const requestLabel = (row: PpPurchaseRequestStaffListItem) =>
  row.request_number?.trim() || `Request #${row.id}`;

const displayStatus = (row: PpPurchaseRequestStaffListItem) =>
  row.progress_status ?? row.status;

const statusLabel = (status: PpPurchaseRequestStaffListItem['progress_status'] | PpPurchaseRequestStatus) => {
  switch (status) {
    case 'processing':
      return 'Processing';
    case 'done':
      return 'Done';
    case 'cancelled':
      return 'Cancelled';
    case 'draft':
      return 'Draft';
    default:
      return 'Requested';
  }
};

const formatDate = (value: string) => formatAppDate(value, '—');

const authStore = useAuthStore();
const queryClient = useQueryClient();
import PpUkComplaintDrawer from '../components/PpUkComplaintDrawer.vue';
const complaintsDrawerOpen = ref(false);

const STORE_AP_BILL_SVG =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 3h11a1 1 0 0 1 1 1v16l-2.5-1.5L11 20l-2.5-1.5L6 20l-2-1.5V4a1 1 0 0 1 1-1Z"/><path d="M7.5 8h5"/><path d="M7.5 12h4"/><path d="M16 14h5m0 0-2-2m2 2-2 2"/></svg>';

const AR_BILLS_SVG =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M5 3h11a1 1 0 0 1 1 1v16l-2.5-1.5L12 20l-2.5-1.5L7 20l-2-1.5V4a1 1 0 0 1 1-1Z"/><path d="M8.5 8h5"/><path d="M8.5 12h3"/><path d="M21 14h-5m0 0 2-2m-2 2 2 2"/></svg>';

const linesActionRailItems = computed<TfActionRailItem[]>(() => [
  {
    id: 'excel',
    label: 'Excel',
    ariaLabel: 'Export orders to Excel',
    icon: 'ph ph-file-xls',
    color: 'positive',
    to: { name: 'proxy-purchase-order-excel-export-page' },
  },
  {
    id: 'shipments',
    label: 'Shipments',
    icon: 'ph ph-package',
    color: 'warning',
    to: { name: 'proxy-purchase-shipments-page' },
  },
  {
    id: 'store-ap-bill',
    label: 'Store AP bill',
    svg: STORE_AP_BILL_SVG,
    color: 'primary',
    separatorBefore: true,
    to: { name: 'proxy-purchase-store-ap-bill-page' },
  },
  {
    id: 'ar-bills',
    label: 'AR bills',
    svg: AR_BILLS_SVG,
    color: 'positive',
    to: { name: 'proxy-purchase-ar-bills-page' },
  },
  {
    id: 'billing-report',
    label: 'Billing & Profit Report',
    ariaLabel: 'Billing & Profit Report',
    icon: 'ph ph-chart-bar',
    color: 'accent',
    to: { name: 'proxy-purchase-billing-report-page' },
  },
  {
    id: 'uk-complaints',
    label: 'UK Complaints',
    icon: 'ph ph-warning-circle',
    color: 'negative',
    position: 'bottom',
    active: complaintsDrawerOpen.value,
    onClick: () => {
      complaintsDrawerOpen.value = true;
    },
  },
  {
    id: 'manual',
    label: 'Manual',
    ariaLabel: 'Open operating manual in new tab',
    icon: 'ph ph-book-open',
    color: 'info',
    position: 'bottom',
    onClick: openManualInNewTab,
  },
]);

const staffTenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const showCreateRequestDialog = ref(false);
const newRequestCustomerGroupId = ref<number | null>(null);
const newRequestCustomerSearch = ref('');

const customerGroupsQuery = useQuery({
  queryKey: computed(() => ppPeopleQueryKeys.groups(staffTenantId.value ?? 0, 'customer')),
  queryFn: async () => {
    const id = staffTenantId.value;
    if (id == null) return [];
    return ppPeopleRepository.listGroups(id, 'customer');
  },
  enabled: computed(() => showCreateRequestDialog.value && staffTenantId.value != null),
});

const allCustomerGroupOptions = computed(() =>
  (customerGroupsQuery.data.value ?? []).map((g) => ({
    label: g.name,
    value: g.id,
  })),
);

const filteredCustomerGroupOptions = computed(() => {
  const needle = newRequestCustomerSearch.value.trim().toLowerCase();
  if (!needle) return allCustomerGroupOptions.value;
  return allCustomerGroupOptions.value.filter((o) => o.label.toLowerCase().includes(needle));
});

const onFilterNewRequestCustomers = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    newRequestCustomerSearch.value = val;
  });
};

const openCreateRequestDialog = () => {
  newRequestCustomerGroupId.value = null;
  newRequestCustomerSearch.value = '';
  showCreateRequestDialog.value = true;
};

const createRequestMutation = useMutation({
  mutationFn: async () => {
    const tid = staffTenantId.value;
    const custId = newRequestCustomerGroupId.value;
    if (tid == null || custId == null) throw new Error('Customer group is required.');
    return ppPurchaseRequestRepository.createRequestForCustomerStaff(tid, custId);
  },
  onSuccess: async (created) => {
    showCreateRequestDialog.value = false;
    showSuccessNotification(
      `Created request ${created.request_number || `#${created.id}`} for ${created.people_group_name}.`,
    );
    await queryClient.invalidateQueries({
      queryKey: ppPurchaseQueryKeys.staffRequests(staffTenantId.value),
    });
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not create request.');
  },
});

const onCreateRequestSubmit = () => {
  if (newRequestCustomerGroupId.value == null) return;
  createRequestMutation.mutate();
};
</script>

<style scoped>
.page-fixed-layout {
  height: calc(100vh - 55px);
  max-height: calc(100vh - 55px);
  min-height: 0 !important;
  max-width: 100%;
  overflow: hidden;
}

.min-h-0 {
  min-height: 0;
}

.min-w-0 {
  min-width: 0;
}

.flex-shrink-0 {
  flex-shrink: 0;
}
</style>
