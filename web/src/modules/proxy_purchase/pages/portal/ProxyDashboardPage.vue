<template>
  <q-page
    class="theme-shop proxy-dashboard-page"
    :class="isCustomerRole ? 'tf-page-fill' : isSupplierRole ? 'q-pa-sm tf-page-fill page-fixed-layout column no-wrap overflow-hidden' : 'tf-page-fill'"
  >
    <div
      class="proxy-dashboard-page__inner"
      :class="{ 'proxy-dashboard-page__inner--supplier column col min-h-0 no-wrap': isSupplierRole }"
    >
      <template v-if="isCustomerRole">
        <header class="proxy-dashboard-page__head row items-center justify-between q-mb-sm q-gutter-sm">
          <TfDrawerSectionTabs
            v-model="activeTab"
            class="col"
            :tabs="tabOptions"
            aria-label="Customer dashboard sections"
          />
          <div class="row items-center no-wrap q-gutter-xs">
            <TfBtn
              variant="secondary"
              size="md"
              label="Report"
              icon="ph ph-chart-bar"
              :to="{ name: 'proxy-report-page' }"
            />
            <TfBtn
              variant="primary"
              size="md"
              label="Add request"
              icon="ph ph-plus"
              :loading="createDraft.isPending.value"
              @click="onAddRequest"
            />
          </div>
        </header>

        <div class="proxy-dashboard-page__filters row items-center justify-between q-mb-sm q-gutter-sm">
          <q-input
            v-model="activeSearch"
            dense
            outlined
            clearable
            debounce="250"
            :placeholder="activeSearchPlaceholder"
            aria-label="Search customer portal items"
            class="proxy-dashboard-page__search"
            data-testid="customer-portal-search"
          >
            <template #prepend>
              <q-icon name="ph ph-magnifying-glass" size="16px" />
            </template>
          </q-input>
          <TfSegmented
            v-model="activeStatusFilter"
            :options="activeStatusOptions"
            aria-label="Filter by status"
            data-testid="customer-portal-status-filter"
          />
        </div>

        <template v-if="activeTab === 'requests'">
          <TfSkeletonRows v-if="requestsQuery.isPending.value" :rows="6" :cols="1" />
          <TfEmptyState
            v-else-if="!requests.length"
            :title="hasActiveCustomerFilter ? 'No matching requests' : 'No requests yet'"
            :message="
              hasActiveCustomerFilter
                ? 'Try changing or clearing your search or status filter.'
                : 'Create a purchase request and add product links for your admin to review.'
            "
            icon="ph ph-folder"
          >
            <TfBtn
              v-if="hasActiveCustomerFilter"
              variant="secondary"
              size="md"
              label="Clear filters"
              class="q-mt-sm"
              data-testid="customer-portal-clear-filters"
              @click="clearActiveCustomerFilters"
            />
            <TfBtn
              v-else
              variant="primary"
              size="md"
              label="Add request"
              icon="ph ph-plus"
              class="q-mt-sm"
              :loading="createDraft.isPending.value"
              @click="onAddRequest"
            />
          </TfEmptyState>
          <q-infinite-scroll
            v-else
            :key="`req-${requestsSearch.trim()}-${requestsStatus}`"
            :offset="250"
            :disable="!requestsQuery.hasNextPage.value || requestsQuery.isFetchingNextPage.value"
            @load="(index, done) => onCustomerLoadMore('requests', index, done)"
          >
            <TfEntityListShell>
              <TfEntityListRow
                v-for="row in requests"
                :key="row.id"
                clickable
                show-chevron
                @click="openRequest(row.id)"
              >
                <template #title>
                  <span class="text-weight-medium">{{ requestLabel(row) }}</span>
                </template>
                <template #meta>
                  <span>{{ formatDate(row.created_at) }}</span>
                  <span v-if="row.line_count > 0"> · {{ row.line_count }} item{{ row.line_count === 1 ? '' : 's' }}</span>
                  <span v-if="progressMeta(row)"> · {{ progressMeta(row) }}</span>
                </template>
                <template #aside>
                  <div class="row items-center no-wrap q-gutter-xs">
                    <TfBtn
                      v-if="row.status === 'draft'"
                      variant="icon"
                      icon="ph ph-trash"
                      color="negative"
                      aria-label="Delete draft request"
                      :loading="deleteDraft.isPending.value && draftRequestId === row.id"
                      @click.stop="confirmDeleteRequest(row.id)"
                    />
                    <TfStatusBadge :status="displayStatus(row)" :label="statusLabel(displayStatus(row))" />
                  </div>
                </template>
              </TfEntityListRow>
            </TfEntityListShell>
            <template v-if="requestsQuery.hasNextPage.value" #loading>
              <div class="row justify-center q-py-sm">
                <q-spinner color="primary" size="24px" />
              </div>
            </template>
          </q-infinite-scroll>
        </template>

        <template v-else-if="activeTab === 'lines'">
          <TfSkeletonRows v-if="orderLinesQuery.isPending.value" :rows="6" :cols="1" />
          <TfEmptyState
            v-else-if="!orderLines.length"
            :title="hasActiveCustomerFilter ? 'No matching order lines' : 'No order lines'"
            :message="
              hasActiveCustomerFilter
                ? 'Try changing or clearing your search or status filter.'
                : 'Add items to a purchase request to see them here.'
            "
            icon="ph ph-link"
          >
            <TfBtn
              v-if="hasActiveCustomerFilter"
              variant="secondary"
              size="md"
              label="Clear filters"
              class="q-mt-sm"
              data-testid="customer-portal-clear-filters"
              @click="clearActiveCustomerFilters"
            />
          </TfEmptyState>
          <q-infinite-scroll
            v-else
            :key="`lines-${linesSearch.trim()}-${linesStatus}`"
            :offset="250"
            :disable="!orderLinesQuery.hasNextPage.value || orderLinesQuery.isFetchingNextPage.value"
            @load="(index, done) => onCustomerLoadMore('lines', index, done)"
          >
            <PpCustomerOrderLineList :lines="orderLines" />
            <template v-if="orderLinesQuery.hasNextPage.value" #loading>
              <div class="row justify-center q-py-sm">
                <q-spinner color="primary" size="24px" />
              </div>
            </template>
          </q-infinite-scroll>
        </template>

        <template v-else>
          <TfSkeletonRows v-if="customerArBillsQuery.isPending.value" :rows="6" :cols="1" />
          <TfEmptyState
            v-else-if="!customerArBills.length"
            :title="hasActiveCustomerFilter ? 'No matching bills' : 'No bundles or bills yet'"
            :message="
              hasActiveCustomerFilter
                ? 'Try changing or clearing your search or status filter.'
                : 'Your packed bundles and AR bills will appear here once your items arrive and are billed.'
            "
            icon="ph ph-receipt"
          >
            <TfBtn
              v-if="hasActiveCustomerFilter"
              variant="secondary"
              size="md"
              label="Clear filters"
              class="q-mt-sm"
              data-testid="customer-portal-clear-filters"
              @click="clearActiveCustomerFilters"
            />
          </TfEmptyState>
          <q-infinite-scroll
            v-else
            :key="`bills-${billsSearch.trim()}-${billsStatus}`"
            :offset="250"
            :disable="!customerArBillsQuery.hasNextPage.value || customerArBillsQuery.isFetchingNextPage.value"
            @load="(index, done) => onCustomerLoadMore('bills', index, done)"
          >
            <TfEntityListShell>
              <TfEntityListRow
                v-for="bill in customerArBills"
                :key="bill.bill_id"
                clickable
                @click="openArBillPrint(bill.bill_id)"
              >
                <template #title>
                  <span class="text-weight-medium">
                    {{ bill.invoice_no || `Bill #${bill.bill_id}` }}
                  </span>
                  <span v-if="bill.kind === 'proxy_purchase_ar_cargo'" class="text-caption text-grey-7 q-ml-xs">
                    (Cargo)
                  </span>
                </template>
                <template #meta>
                  <span v-if="bill.invoice_date">{{ formatDate(bill.invoice_date) }}</span>
                  <span v-if="bill.pp_store_host"> · {{ bill.pp_store_host }}</span>
                  <span v-if="bill.pp_origin_order_number"> · #{{ bill.pp_origin_order_number }}</span>
                  <span v-if="bill.bundles.length">
                    · Bundle: {{ bill.bundles.map((b) => b.bundle_no || `#${b.bundle_id}`).join(', ') }}
                  </span>
                </template>
                <template #aside>
                  <div class="row items-center no-wrap q-gutter-xs">
                    <span class="text-weight-medium">
                      {{ bill.currency_code }} {{ Number(bill.total_amount ?? 0).toLocaleString() }}
                    </span>
                    <TfStatusBadge :status="bill.status" :label="bill.status" />
                    <TfBtn
                      variant="icon"
                      icon="ph ph-printer"
                      aria-label="Print bill"
                      data-testid="customer-bill-print-btn"
                      @click.stop="openArBillPrint(bill.bill_id)"
                    />
                  </div>
                </template>
              </TfEntityListRow>
            </TfEntityListShell>
            <template v-if="customerArBillsQuery.hasNextPage.value" #loading>
              <div class="row justify-center q-py-sm">
                <q-spinner color="primary" size="24px" />
              </div>
            </template>
          </q-infinite-scroll>
        </template>
      </template>

      <template v-else-if="isSupplierRole">
        <header class="proxy-dashboard-page__head row items-center justify-between q-mb-sm q-gutter-sm">
          <div class="col min-width-0 row items-center q-gutter-sm">
            <TfDrawerSectionTabs
              v-model="supplierTab"
              :tabs="supplierTabOptions"
              aria-label="Supplier dashboard sections"
            />
            <span v-if="supplierGroupName" class="text-caption text-grey-7">
              {{ supplierGroupName }}
            </span>
          </div>
          <div class="row items-center no-wrap q-gutter-xs flex-shrink-0">
            <TfBtn
              variant="secondary"
              size="sm"
              label="Report"
              icon="ph ph-chart-bar"
              :to="{ name: 'proxy-report-page' }"
            />
            <q-btn
              flat
              round
              dense
              color="primary"
              icon="ph ph-faders"
              class="flex-shrink-0"
              :ripple="false"
              aria-label="Filter order lines"
              @click="openSupplierLineFilterDrawer"
            >
            <q-badge
              v-if="activeSupplierLineFilterCount > 0"
              color="primary"
              floating
              rounded
              :label="String(activeSupplierLineFilterCount)"
            />
            <q-tooltip>Filter</q-tooltip>
          </q-btn>
          </div>
        </header>
        <PpOriginParcelsPanel
          v-if="supplierTab === 'parcels'"
          supplier-scoped
          :enabled="isSupplierRole && supplierTab === 'parcels'"
        />
        <TfSkeletonRows v-else-if="supplierOrderLinesQuery.isPending.value" :rows="6" :cols="1" />
        <TfEmptyState
          v-else-if="!supplierOrderLines.length"
          :title="activeSupplierLineFilterCount > 0 ? 'No matching order lines' : 'No order lines'"
          :message="
            activeSupplierLineFilterCount > 0
              ? 'Try changing or clearing filters.'
              : 'Lines assigned to your supplier group will appear here after app staff assigns them.'
          "
          icon="ph ph-list-dashes"
        />
        <div v-else class="column no-wrap col min-h-0 min-width-0 q-gutter-y-sm">
          <div
            v-if="selectedSupplierLineIds.size > 0"
            class="row items-center q-gutter-sm"
          >
            <span class="text-caption text-grey-8">{{ selectedSupplierLineIds.size }} selected</span>
            <TfBtn
              variant="primary"
              size="sm"
              label="Place order"
              :disable="!supplierBulkPlaceGate.ok"
              :title="supplierBulkPlaceBlockReason || undefined"
              @click="openBulkPlaceDialog"
            />
          </div>
          <PpSupplierOrderLineList
            class="proxy-dashboard-page__supplier-table col min-h-0"
            :lines="supplierOrderLines"
            :updating-line-id="supplierUpdatingLineId"
            :selected-line-ids="selectedSupplierLineIds"
            :has-more="supplierOrderLinesQuery.hasNextPage.value"
            :loading-more="supplierOrderLinesQuery.isFetchingNextPage.value"
            @update:selected-line-ids="selectedSupplierLineIds = $event"
            @patch="onSupplierPatchLine"
            @load-more="onLoadMoreSupplierOrderLines"
          />
        </div>
        <q-dialog v-model="showBulkPlaceDialog">
          <q-card style="min-width: min(400px, 92vw)">
            <q-card-section class="text-h6">Place order (same store)</q-card-section>
            <q-card-section class="q-gutter-y-sm q-pt-none">
              <q-input
                v-model="bulkPlaceOrigin"
                outlined
                dense
                label="Website order #"
                autofocus
              />
              <q-input v-model="bulkPlacePayment" outlined dense label="Payment reference" />
              <q-input
                v-model.number="bulkPlaceQty"
                outlined
                dense
                type="number"
                min="0"
                step="1"
                clearable
                label="Ordered qty (optional, all lines)"
              />
            </q-card-section>
            <q-card-actions align="right">
              <TfBtn variant="tertiary" label="Cancel" @click="showBulkPlaceDialog = false" />
              <TfBtn
                variant="primary"
                label="Place"
                :loading="bulkPlaceLines.isPending.value"
                :disable="!canConfirmBulkPlace"
                @click="confirmBulkPlace"
              />
            </q-card-actions>
          </q-card>
        </q-dialog>
        <PpSupplierOrderLineFilterDrawer
          v-model="supplierLineFilterDrawerOpen"
          :draft="draftSupplierLineFilters"
          @update:draft="draftSupplierLineFilters = $event"
          @apply="applySupplierLineFilters"
          @reset="resetSupplierLineFilters"
        />
      </template>

      <TfEmptyState
        v-else
        title="Proxy dashboard"
        message="Your account does not have access to this area."
        icon="ph ph-warning"
      />
    </div>

    <TfConfirmDialog
      v-model="showDeleteConfirm"
      title="Delete draft request?"
      message="This cannot be undone. The request and its items will be removed."
      confirm-label="Delete"
      destructive
      :confirm-loading="deleteDraft.isPending.value"
      @confirm="onConfirmDeleteRequest"
      @cancel="draftRequestId = null"
    />
  </q-page>
</template>

<script setup lang="ts">
import { formatAppDate } from 'src/utils/dateTime';
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfEntityListRow from 'src/components/ui/TfEntityListRow.vue';
import TfEntityListShell from 'src/components/ui/TfEntityListShell.vue';
import TfSegmented, { type TfSegmentedOption } from 'src/components/ui/TfSegmented.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import PpCustomerOrderLineList from '../../components/order-lines/PpCustomerOrderLineList.vue';
import PpOriginParcelsPanel from '../../components/PpOriginParcelsPanel.vue';
import PpSupplierOrderLineFilterDrawer from '../../components/order-lines/PpSupplierOrderLineFilterDrawer.vue';
import PpSupplierOrderLineList from '../../components/order-lines/PpSupplierOrderLineList.vue';
import type { PpApBillStatusFilter } from '../../repositories/ppBillsRepository';
import { usePpCustomerArBillsQuery } from '../../composables/usePpCustomerArBillsQuery';
import { usePpCustomerDashboardQuery } from '../../composables/usePpCustomerDashboardQuery';
import { usePpCustomerOrderLinesQuery } from '../../composables/usePpCustomerOrderLinesQuery';
import { usePpSupplierOrderLinesQuery } from '../../composables/usePpSupplierOrderLinesQuery';
import { usePpSupplierOrderLineMutations } from '../../composables/usePpSupplierOrderLineMutations';
import { usePpPurchaseRequestMutations } from '../../composables/usePpPurchaseRequestMutations';
import type {
  PpCustomerOrderLineStatusFilter,
  PpCustomerRequestStatusFilter,
  PpPurchaseRequestListItem,
  PpPurchaseRequestProgressStatus,
  PpSupplierOrderLineUpdatePayload,
} from '../../types/ppPurchaseRequest';
import {
  countActivePpSupplierOrderLineFilters,
  emptyPpSupplierOrderLineListFilters,
  type PpSupplierOrderLineListFilters,
} from '../../types/ppSupplierOrderLineFilters';
import { gatePpSupplierBulkPlace } from '../../utils/ppSupplierBulkPlace';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();

type DashboardTab = 'requests' | 'lines' | 'bills';

const activeTab = ref<DashboardTab>('requests');
const showDeleteConfirm = ref(false);

const tabOptions = [
  { name: 'requests', label: 'Requests' },
  { name: 'lines', label: 'Order lines' },
  { name: 'bills', label: 'Bundles & Bills' },
];

type SupplierTab = 'lines' | 'parcels';
const supplierTab = ref<SupplierTab>('lines');
const supplierTabOptions = [
  { name: 'lines', label: 'Assigned order lines' },
  { name: 'parcels', label: 'UK Receiving' },
];

const isCustomerRole = computed(() => {
  const role = authStore.matchedRole;
  return role === 'proxy_customer_admin' || role === 'proxy_customer_staff';
});

const isSupplierRole = computed(() => {
  const role = authStore.matchedRole;
  return role === 'proxy_supplier_admin' || role === 'proxy_supplier_staff';
});

const supplierOrderLinesQueryEnabled = computed(() => isSupplierRole.value);
const appliedSupplierLineFilters = ref<PpSupplierOrderLineListFilters>(
  emptyPpSupplierOrderLineListFilters(),
);
const draftSupplierLineFilters = ref<PpSupplierOrderLineListFilters>(
  emptyPpSupplierOrderLineListFilters(),
);
const supplierLineFilterDrawerOpen = ref(false);

const activeSupplierLineFilterCount = computed(() =>
  countActivePpSupplierOrderLineFilters(appliedSupplierLineFilters.value),
);

const applySupplierLineFilters = () => {
  appliedSupplierLineFilters.value = { ...draftSupplierLineFilters.value };
};

const resetSupplierLineFilters = () => {
  draftSupplierLineFilters.value = emptyPpSupplierOrderLineListFilters();
  appliedSupplierLineFilters.value = emptyPpSupplierOrderLineListFilters();
};

const openSupplierLineFilterDrawer = () => {
  draftSupplierLineFilters.value = { ...appliedSupplierLineFilters.value };
  supplierLineFilterDrawerOpen.value = true;
};

const supplierOrderLinesQuery = usePpSupplierOrderLinesQuery(
  supplierOrderLinesQueryEnabled,
  appliedSupplierLineFilters,
);
const supplierOrderLines = computed(() => supplierOrderLinesQuery.items.value);

function onLoadMoreSupplierOrderLines() {
  if (
    supplierOrderLinesQuery.hasNextPage.value
    && !supplierOrderLinesQuery.isFetchingNextPage.value
  ) {
    void supplierOrderLinesQuery.fetchNextPage();
  }
}

const supplierGroupName = computed(() => authStore.customerGroup?.name?.trim() || null);

const { updateLine: updateSupplierLine, bulkPlace: bulkPlaceLines } =
  usePpSupplierOrderLineMutations();
const supplierUpdatingLineId = ref<number | null>(null);
const selectedSupplierLineIds = ref<Set<number>>(new Set());
const showBulkPlaceDialog = ref(false);
const bulkPlaceOrigin = ref('');
const bulkPlacePayment = ref('');
const bulkPlaceQty = ref<number | null>(null);

const selectedSupplierLines = computed(() =>
  supplierOrderLines.value.filter((l) => selectedSupplierLineIds.value.has(l.id)),
);

const supplierBulkPlaceGate = computed(() => gatePpSupplierBulkPlace(selectedSupplierLines.value));

const supplierBulkPlaceBlockReason = computed(() =>
  supplierBulkPlaceGate.value.ok ? '' : supplierBulkPlaceGate.value.reason,
);

const canConfirmBulkPlace = computed(
  () =>
    bulkPlaceOrigin.value.trim().length > 0 &&
    bulkPlacePayment.value.trim().length > 0 &&
    supplierBulkPlaceGate.value.ok,
);

const openBulkPlaceDialog = () => {
  bulkPlaceOrigin.value = '';
  bulkPlacePayment.value = '';
  bulkPlaceQty.value = null;
  showBulkPlaceDialog.value = true;
};

const confirmBulkPlace = async () => {
  if (!canConfirmBulkPlace.value) return;
  const lineIds = [...selectedSupplierLineIds.value];
  try {
    await bulkPlaceLines.mutateAsync({
      lineIds,
      originOrderNumber: bulkPlaceOrigin.value.trim(),
      paymentRef: bulkPlacePayment.value.trim(),
      placedQty: bulkPlaceQty.value,
    });
    showBulkPlaceDialog.value = false;
    selectedSupplierLineIds.value = new Set();
  } catch {
    /* notified */
  }
};

const onSupplierPatchLine = async (payload: PpSupplierOrderLineUpdatePayload) => {
  supplierUpdatingLineId.value = payload.lineId;
  try {
    await updateSupplierLine.mutateAsync(payload);
  } finally {
    supplierUpdatingLineId.value = null;
  }
};

const requestsSearch = ref('');
const requestsStatus = ref<PpCustomerRequestStatusFilter>('all');
const linesSearch = ref('');
const linesStatus = ref<PpCustomerOrderLineStatusFilter>('all');
const billsSearch = ref('');
const billsStatus = ref<PpApBillStatusFilter>('all');

const requestStatusOptions: TfSegmentedOption[] = [
  { label: 'All', value: 'all' },
  { label: 'Draft', value: 'draft' },
  { label: 'Requested', value: 'requested' },
  { label: 'Processing', value: 'processing' },
  { label: 'Done', value: 'done' },
  { label: 'Cancelled', value: 'cancelled' },
];

const lineStatusOptions: TfSegmentedOption[] = [
  { label: 'All', value: 'all' },
  { label: 'Draft', value: 'draft' },
  { label: 'Requested', value: 'requested' },
  { label: 'Processing', value: 'processing' },
  { label: 'Done', value: 'done' },
  { label: 'Cancelled', value: 'cancelled' },
];

const billStatusOptions: TfSegmentedOption[] = [
  { label: 'All', value: 'all' },
  { label: 'Draft', value: 'draft' },
  { label: 'Issued', value: 'issued' },
  { label: 'Paid', value: 'paid' },
];

const activeSearch = computed<string>({
  get: () => {
    if (activeTab.value === 'requests') return requestsSearch.value;
    if (activeTab.value === 'lines') return linesSearch.value;
    return billsSearch.value;
  },
  set: (val) => {
    const next = val ?? '';
    if (activeTab.value === 'requests') requestsSearch.value = next;
    else if (activeTab.value === 'lines') linesSearch.value = next;
    else billsSearch.value = next;
  },
});

const activeStatusFilter = computed<string>({
  get: () => {
    if (activeTab.value === 'requests') return requestsStatus.value;
    if (activeTab.value === 'lines') return linesStatus.value;
    return billsStatus.value;
  },
  set: (val) => {
    if (activeTab.value === 'requests') {
      requestsStatus.value = val as PpCustomerRequestStatusFilter;
    } else if (activeTab.value === 'lines') {
      linesStatus.value = val as PpCustomerOrderLineStatusFilter;
    } else {
      billsStatus.value = val as PpApBillStatusFilter;
    }
  },
});

const activeStatusOptions = computed<TfSegmentedOption[]>(() => {
  if (activeTab.value === 'requests') return requestStatusOptions;
  if (activeTab.value === 'lines') return lineStatusOptions;
  return billStatusOptions;
});

const activeSearchPlaceholder = computed(() => {
  if (activeTab.value === 'requests') return 'Search request # or product link...';
  if (activeTab.value === 'lines') return 'Search product link or request #...';
  return 'Search bill #, order #, store, or bundle...';
});

const hasActiveCustomerFilter = computed(
  () => activeSearch.value.trim().length > 0 || activeStatusFilter.value !== 'all',
);

const clearActiveCustomerFilters = () => {
  activeSearch.value = '';
  activeStatusFilter.value = 'all';
};

const customerRequestsQueryEnabled = computed(
  () => isCustomerRole.value && activeTab.value === 'requests',
);

const customerOrderLinesQueryEnabled = computed(
  () => isCustomerRole.value && activeTab.value === 'lines',
);

const customerArBillsQueryEnabled = computed(
  () => isCustomerRole.value && activeTab.value === 'bills',
);

const requestsQuery = usePpCustomerDashboardQuery(
  customerRequestsQueryEnabled,
  requestsSearch,
  requestsStatus,
);
const requests = computed(() => requestsQuery.items.value);

const orderLinesQuery = usePpCustomerOrderLinesQuery(
  customerOrderLinesQueryEnabled,
  linesSearch,
  linesStatus,
);
const orderLines = computed(() => orderLinesQuery.items.value);

const draftRequestId = ref<number | null>(null);
const { createDraft, deleteDraft } = usePpPurchaseRequestMutations(draftRequestId);

const requestLabel = (row: PpPurchaseRequestListItem) =>
  row.request_number?.trim() || `Request #${row.id}`;

const displayStatus = (row: PpPurchaseRequestListItem): PpPurchaseRequestProgressStatus =>
  row.progress_status ?? row.status;

const statusLabel = (status: PpPurchaseRequestProgressStatus) => {
  switch (status) {
    case 'requested':
      return 'Requested';
    case 'processing':
      return 'Processing';
    case 'done':
      return 'Done';
    case 'cancelled':
      return 'Cancelled';
    default:
      return 'Draft';
  }
};

const progressMeta = (row: PpPurchaseRequestListItem): string => {
  const s = row.line_summary;
  if (!s || row.line_count <= 0) return '';
  if (s.done > 0) return `${s.done}/${row.line_count} done`;
  if (s.processing > 0) return `${s.processing}/${row.line_count} in progress`;
  if (s.cancelled > 0) return `${s.cancelled}/${row.line_count} cancelled`;
  return '';
};

const formatDate = (value: string) => formatAppDate(value, '—');

const customerArBillsQuery = usePpCustomerArBillsQuery(
  customerArBillsQueryEnabled,
  billsSearch,
  billsStatus,
);

const customerArBills = computed(() => customerArBillsQuery.items.value);

const onCustomerLoadMore = async (
  tab: DashboardTab,
  _index: number,
  done: (stop?: boolean) => void,
) => {
  const query =
    tab === 'requests'
      ? requestsQuery
      : tab === 'lines'
        ? orderLinesQuery
        : customerArBillsQuery;
  if (!query.hasNextPage.value) {
    done(true);
    return;
  }
  try {
    await query.fetchNextPage();
  } finally {
    done(!query.hasNextPage.value);
  }
};

const onAddRequest = async () => {
  const created = await createDraft.mutateAsync();
  const tenantSlug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : '';
  await router.push({
    name: 'proxy-purchase-request-page',
    params: { tenantSlug, requestId: String(created.id) },
  });
};

const openRequest = (requestId: number) => {
  const tenantSlug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : '';
  void router.push({
    name: 'proxy-purchase-request-page',
    params: { tenantSlug, requestId: String(requestId) },
  });
};

const openArBillPrint = (billId: number) => {
  const tenantSlug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : '';
  void router.push({
    name: 'proxy-portal-ar-bill-print-page',
    params: { tenantSlug, billId: String(billId) },
  });
};

const confirmDeleteRequest = (requestId: number) => {
  draftRequestId.value = requestId;
  showDeleteConfirm.value = true;
};

const onConfirmDeleteRequest = async () => {
  try {
    await deleteDraft.mutateAsync();
    showDeleteConfirm.value = false;
    draftRequestId.value = null;
  } catch {
    /* error toast handled in mutation */
  }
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

.flex-shrink-0 {
  flex-shrink: 0;
}

.proxy-dashboard-page__inner {
  width: 100%;
  max-width: 1200px;
  margin-inline: auto;
  padding: 0 0.25rem 1rem;
}

.proxy-dashboard-page__head {
  flex-wrap: wrap;
  flex-shrink: 0;
}

.proxy-dashboard-page__filters {
  flex-wrap: wrap;
}

.proxy-dashboard-page__search {
  min-width: min(260px, 100%);
  flex: 1 1 260px;
  max-width: 380px;
}

.proxy-dashboard-page__inner--supplier {
  flex: 1 1 0%;
  min-width: 0;
  min-height: 0;
  width: 100%;
  max-width: none;
  margin-inline: 0;
  padding: 0 0 0.5rem;
}

.proxy-dashboard-page__supplier-table {
  min-width: 0;
  min-height: 0;
  flex: 1 1 0%;
}
</style>