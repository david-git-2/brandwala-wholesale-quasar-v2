<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap">
    <header class="row items-center q-gutter-sm q-pb-sm flex-shrink-0">
      <span class="text-h6 col-auto">Store AP bills</span>
      <q-select
        v-model="selectedStore"
        class="pp-store-ap-bill__store-select"
        dense
        outlined
        options-dense
        clearable
        use-input
        fill-input
        hide-selected
        input-debounce="0"
        label="Select store"
        :options="filteredStoreOptions"
        :loading="filterOptionsQuery.isPending.value"
        @filter="onFilterStores"
      />
      <q-space />
      <span v-if="selectedStore && orderGroups.length" class="text-caption text-grey-7">
        {{ orderGroups.length }} order{{ orderGroups.length === 1 ? '' : 's' }}
      </span>
    </header>

    <TfEmptyState
      v-if="!selectedStore"
      class="col"
      title="Select a store"
      message="Choose a store from the dropdown above to view its order numbers, edit AP bills, and update quantities."
      icon="ph ph-storefront"
    />

    <div v-else-if="isLoadingStoreData" class="col flex flex-center">
      <q-spinner color="primary" size="32px" />
    </div>

    <q-banner
      v-else-if="storeDataError"
      rounded
      dense
      class="bg-negative text-white q-mb-sm"
      role="alert"
    >
      {{ storeDataError }}
    </q-banner>

    <TfEmptyState
      v-else-if="!orderGroups.length"
      class="col"
      title="No order items for this store"
      message="Items from this store will appear here grouped by order number."
      icon="ph ph-receipt"
    />

    <div v-else class="col min-h-0 row no-wrap q-col-gutter-sm">
      <!-- Left Pane: Store Order Numbers -->
      <div class="pp-store-ap-bill__left-pane col-auto column min-h-0">
        <q-card flat bordered class="col min-h-0 column no-wrap">
          <div class="q-px-sm q-py-xs pp-store-ap-bill__pane-header text-caption text-weight-bold">
            Orders ({{ orderGroups.length }})
          </div>
          <div class="col overflow-auto">
            <q-infinite-scroll
              :offset="120"
              :disable="!orderGroupsQuery.hasNextPage.value || orderGroupsQuery.isFetchingNextPage.value"
              @load="onLoadMoreOrderGroups"
            >
              <q-list separator>
                <q-item
                  v-for="group in orderGroups"
                  :key="group.key"
                  clickable
                  :active="selectedOrderKey === group.key"
                  active-class="pp-store-ap-bill__order-item--active"
                  class="pp-store-ap-bill__order-item q-py-xs q-px-sm"
                  @click="selectedOrderKey = group.key"
                >
                  <q-item-section>
                    <div class="row items-center justify-between no-wrap q-gutter-xs">
                      <span class="font-mono text-weight-bold text-body2 ellipsis">
                        {{ group.orderNo ? `#${group.orderNo}` : 'No Order #' }}
                      </span>
                      <q-badge
                        outline
                        :color="group.bill ? billBadgeColor(group.bill.status) : 'grey-7'"
                        :label="group.bill ? group.bill.status : 'No bill'"
                      >
                        <q-tooltip v-if="group.bill">
                          {{ group.bill.invoice_no || `#${group.bill.bill_id}` }}
                        </q-tooltip>
                      </q-badge>
                    </div>
                    <div class="row items-center justify-between no-wrap q-gutter-xs q-mt-xs">
                      <div class="row items-center q-gutter-xs no-wrap min-w-0">
                        <span class="text-caption text-grey-7 text-no-wrap">
                          {{ group.lines.length }} item{{ group.lines.length === 1 ? '' : 's' }}
                        </span>
                        <q-badge
                          v-if="group.unbilledCount > 0 && group.bill"
                          color="warning"
                          text-color="dark"
                          :label="`${group.unbilledCount} new`"
                        />
                        <q-icon
                          v-if="group.summary.warnings.length"
                          name="ph ph-warning"
                          color="warning"
                          size="14px"
                        >
                          <q-tooltip>{{ group.summary.warnings.join(' | ') }}</q-tooltip>
                        </q-icon>
                      </div>
                      <TfStatusBadge
                        :status="group.summary.statusKey"
                        :label="group.summary.label"
                      >
                        <q-tooltip v-if="group.summary.description">
                          {{ group.summary.description }}
                        </q-tooltip>
                      </TfStatusBadge>
                    </div>
                  </q-item-section>
                </q-item>
              </q-list>
              <template #loading>
                <div class="row justify-center q-py-sm">
                  <q-spinner-dots color="primary" size="24px" />
                </div>
              </template>
            </q-infinite-scroll>
          </div>
        </q-card>
      </div>

      <!-- Right Pane: Selected Order & Bill Detail -->
      <div class="col min-w-0 min-h-0 column">
        <TfEmptyState
          v-if="!selectedGroup"
          class="col"
          title="Select an order"
          message="Choose an order number on the left to inspect its items, bill, and quantities."
          icon="ph ph-list-checks"
        />

        <q-card v-else flat bordered class="col min-h-0 column no-wrap">
          <div class="q-pa-sm pp-store-ap-bill__detail-header flex-shrink-0">
            <div class="row items-center justify-between wrap q-gutter-sm">
              <div class="row items-center q-gutter-sm wrap">
                <span class="text-subtitle1 text-weight-bold font-mono">
                  {{ selectedGroup.orderNo ? `Order #${selectedGroup.orderNo}` : 'Unassigned items' }}
                </span>
                <TfStatusBadge
                  :status="selectedGroup.summary.statusKey"
                  :label="selectedGroup.summary.label"
                >
                  <q-tooltip v-if="selectedGroup.summary.description">
                    {{ selectedGroup.summary.description }}
                  </q-tooltip>
                </TfStatusBadge>
                <q-badge
                  v-if="selectedGroup.summary.warnings.length"
                  color="warning"
                  text-color="dark"
                  class="cursor-pointer"
                >
                  <q-icon name="ph ph-warning" size="13px" class="q-mr-xs" />
                  {{ selectedGroup.summary.warnings.length }} qty warning{{
                    selectedGroup.summary.warnings.length === 1 ? '' : 's'
                  }}
                  <q-tooltip>{{ selectedGroup.summary.warnings.join(' | ') }}</q-tooltip>
                </q-badge>
              </div>

              <div class="row items-center q-gutter-xs wrap">
                <template v-if="selectedGroup.bill">
                  <span class="font-mono text-caption text-grey-8">
                    {{ selectedGroup.bill.invoice_no || `#${selectedGroup.bill.bill_id}` }}
                  </span>
                  <q-badge
                    outline
                    :color="billBadgeColor(selectedGroup.bill.status)"
                    :label="selectedGroup.bill.status"
                    class="q-mr-xs"
                  />
                  <TfBtn
                    v-if="selectedGroup.bill.status === 'draft'"
                    variant="primary"
                    size="sm"
                    icon="ph ph-floppy-disk"
                    label="Save"
                    :loading="saveDraftBillMutation.isPending.value"
                    @click="saveDraftBill"
                  />
                  <TfBtn
                    :variant="selectedGroup.bill.status === 'draft' ? 'secondary' : 'primary'"
                    size="sm"
                    icon="ph ph-arrow-square-out"
                    label="Open bill"
                    @click="openBill(selectedGroup.bill.bill_id)"
                  />
                  <TfBtn
                    v-if="selectedGroup.bill.status === 'draft'"
                    variant="danger-trigger"
                    size="sm"
                    icon="ph ph-trash"
                    label="Delete"
                    :disable="deleteBillMutation.isPending.value"
                    @click="
                      openDeleteConfirm(selectedGroup.bill.bill_id, selectedGroup.bill.invoice_no)
                    "
                  />
                </template>
              </div>
            </div>
            <div class="row items-center justify-between wrap q-gutter-sm q-mt-xs">
              <div class="row items-center q-gutter-md text-body2 font-mono">
                <span
                  v-if="
                    selectedGroup.bill?.status === 'draft' ||
                    selectedGroupSubtotal !== selectedGroupTotal
                  "
                  class="text-grey-7"
                >
                  Subtotal: {{ selectedGroupCurrency ? `${selectedGroupCurrency} ` : '' }}{{ selectedGroupSubtotal.toFixed(2) }}
                </span>
                <span class="text-weight-bold">
                  Total: {{ selectedGroupCurrency ? `${selectedGroupCurrency} ` : '' }}{{ selectedGroupTotal.toFixed(2) }}
                </span>
                <q-badge
                  v-if="
                    selectedGroup.bill?.status === 'paid' &&
                    selectedGroup.bill.currency_code !== 'BDT' &&
                    selectedGroup.bill.books_exchange_rate != null &&
                    selectedGroup.bill.books_exchange_rate > 0
                  "
                  outline
                  color="grey-8"
                  class="font-mono"
                  :label="`Rate: 1 ${selectedGroup.bill.currency_code} = ${Number(selectedGroup.bill.books_exchange_rate.toFixed(4))} BDT`"
                />
              </div>
              <q-input
                v-if="selectedGroup.orderNo"
                v-model="billUrlDraft"
                class="pp-store-ap-bill__bill-url-input"
                dense
                outlined
                hide-bottom-space
                label="Bill URL"
                :loading="saveOrderUrlMutation.isPending.value"
                @blur="saveGroupOrderUrl"
                @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
              >
                <template v-if="billUrlDraft.trim()" #append>
                  <q-btn
                    flat
                    dense
                    round
                    size="sm"
                    color="primary"
                    icon="ph ph-arrow-square-out"
                    aria-label="Open bill URL"
                    @click="openPpOrderLineUrl(billUrlDraft.trim())"
                  >
                    <q-tooltip>Open bill URL</q-tooltip>
                  </q-btn>
                </template>
              </q-input>
            </div>
            <div
              v-if="selectedGroup.bill?.status === 'draft'"
              class="row items-center q-gutter-xs q-mt-xs wrap"
            >
              <q-input
                v-model.number="draftShippingFee"
                type="number"
                class="pp-store-ap-bill__fee-input"
                dense
                outlined
                hide-bottom-space
                :min="0"
                step="any"
                input-class="text-right font-mono"
                label="Shipping fee"
                :disable="saveDraftBillMutation.isPending.value"
                @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
              />
              <q-input
                v-model.number="draftTaxFee"
                type="number"
                class="pp-store-ap-bill__fee-input"
                dense
                outlined
                hide-bottom-space
                :min="0"
                step="any"
                input-class="text-right font-mono"
                label="Tax / VAT"
                :disable="saveDraftBillMutation.isPending.value"
                @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
              />
              <q-input
                v-model.number="draftOtherFee"
                type="number"
                class="pp-store-ap-bill__fee-input"
                dense
                outlined
                hide-bottom-space
                :min="0"
                step="any"
                input-class="text-right font-mono"
                label="Other fee"
                :disable="saveDraftBillMutation.isPending.value"
                @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
              />
            </div>
          </div>

          <q-markup-table flat dense class="col scroll pp-store-ap-bill__items-table">
            <thead>
              <tr>
                <th class="text-left">Item</th>
                <th class="text-right">Price</th>
                <th class="text-center">Ordered</th>
                <th class="text-left">Status</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="line in selectedGroup.lines" :key="line.id">
                <td>
                  <div class="row items-center no-wrap q-gutter-sm">
                    <div class="pp-store-ap-bill__thumb shrink-0">
                      <q-img
                        v-if="line.image_url?.trim()"
                        :src="line.image_url"
                        ratio="1"
                        class="pp-store-ap-bill__thumb-img"
                      />
                      <div v-else class="pp-store-ap-bill__thumb-placeholder">
                        <q-icon name="ph ph-image" size="16px" color="grey-6" aria-hidden="true" />
                      </div>
                    </div>
                    <div class="min-width-0">
                      <div class="text-weight-medium pp-store-ap-bill__item-name ellipsis-2-lines">
                        {{ line.product_name || ppOrderLineHostLabel(line.url) }}
                      </div>
                      <div class="row items-center q-gutter-x-xs text-caption text-grey-7 no-wrap">
                        <span class="font-mono">#{{ line.id }}</span>
                        <a
                          v-if="line.url"
                          :href="line.url"
                          target="_blank"
                          rel="noopener noreferrer"
                          class="text-primary ellipsis pp-store-ap-bill__item-url"
                          @click.prevent="openPpOrderLineUrl(line.url)"
                        >
                          {{ line.url }}
                          <q-tooltip>{{ line.url }}</q-tooltip>
                        </a>
                      </div>
                    </div>
                  </div>
                </td>
                <td class="text-right font-mono">
                  {{ line.currency_code || '' }}
                  {{ (ppOrderLineCheckoutWebPrice(line) ?? 0).toFixed(2) }}
                </td>
                <td class="text-center">
                  <div class="row items-center justify-center no-wrap q-gutter-xs">
                    <q-input
                      :model-value="line.placed_qty && line.placed_qty > 0 ? line.placed_qty : line.needed_qty"
                      dense
                      outlined
                      hide-bottom-space
                      type="number"
                      min="0"
                      label="Ordered"
                      class="pp-store-ap-bill__qty-input"
                      aria-label="Ordered qty"
                      @update:model-value="(v) => setLineQtyDraft(line.id, 'placed_qty', v)"
                      @blur="saveLineQty(line, 'placed_qty')"
                      @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
                    />
                  </div>
                </td>
                <td :class="ppPlacementCellClass(lineQtyStatus(line).statusKey)">
                  <div class="column q-gutter-xs">
                    <div class="row items-center q-gutter-xs no-wrap">
                      <TfStatusBadge
                        :status="lineQtyStatus(line).statusKey"
                        :label="lineQtyStatus(line).label"
                      />
                      <q-icon
                        v-if="lineQtyStatus(line).warnings.length"
                        name="ph ph-warning"
                        color="warning"
                        size="15px"
                      >
                        <q-tooltip>{{ lineQtyStatus(line).warnings.join(' | ') }}</q-tooltip>
                      </q-icon>
                    </div>
                    <span class="text-caption text-grey-7">
                      {{ lineQtyStatus(line).description }}
                    </span>
                  </div>
                </td>
              </tr>
            </tbody>
          </q-markup-table>
        </q-card>
      </div>
    </div>

    <TfConfirmDialog
      v-model="deleteConfirmOpen"
      title="Delete draft AP bill"
      :message="deleteConfirmMessage"
      confirm-label="Delete"
      confirm-variant="danger"
      :confirm-loading="deleteBillMutation.isPending.value"
      @confirm="onConfirmDeleteBill"
    />
  </q-page>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { Notify } from 'quasar';
import { useMutation, useQuery, useQueryClient, type InfiniteData } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { usePpStoreApOrderGroupsInfiniteQuery } from '../composables/usePpStoreApBillsQuery';
import {
  ppBillsRepository,
  type PpApBillBundle,
  type PpKernelBillListRow,
  type PpStoreApOrderGroupRow,
} from '../repositories/ppBillsRepository';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import {
  derivePpLineQuantityStatus,
  derivePpOrderQuantitySummary,
  type PpLineQuantityStatus,
} from '../utils/ppOrderLineQuantityStatus';
import { openPpOrderLineUrl, ppOrderLineHostLabel } from '../utils/ppOrderLineUrl';
import { buildPpStaffOrderLineUpdate } from '../utils/ppStaffOrderLineUpdate';
import { ppOrderLineCheckoutWebPrice } from '../utils/ppOrderLineWebPrice';
import { ppPlacementCellClass } from '../utils/ppOrderLineSelectTones';
import '../styles/ppOrderLinePlacementTones.css';

type OrderGroup = {
  key: string;
  orderNo: string | null;
  lines: PpOrderLine[];
  bill: PpKernelBillListRow | null;
  unbilledCount: number;
  summary: PpLineQuantityStatus;
};

type QtyFieldKey =
  | 'cart_qty'
  | 'placed_qty'
  | 'in_flight_qty'
  | 'local_warehouse_qty'
  | 'delivered_qty'
  | 'local_lost_qty'
  | 'local_damaged_qty';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const initialStore =
  typeof route.query.store === 'string' && route.query.store.trim()
    ? route.query.store.trim()
    : null;

const initialOrderKey = (() => {
  if (typeof route.query.order !== 'string') return null;
  const trimmed = route.query.order.trim();
  return trimmed.length > 0 ? trimmed : null;
})();

const selectedStore = ref<string | null>(initialStore);
const storeSearch = ref('');
const selectedOrderKey = ref<string | null>(initialOrderKey);

watch(selectedStore, (store) => {
  if (!store) selectedOrderKey.value = null;
});

watch(
  [selectedStore, selectedOrderKey],
  ([store, orderKey]) => {
    const nextQuery: Record<string, any> = { ...route.query };

    if (store?.trim()) {
      nextQuery.store = store.trim();
    } else {
      delete nextQuery.store;
    }

    if (store?.trim() && orderKey) {
      nextQuery.order = orderKey;
    } else {
      delete nextQuery.order;
    }

    const same =
      (route.query.store ?? undefined) === (nextQuery.store ?? undefined) &&
      (route.query.order ?? undefined) === (nextQuery.order ?? undefined);

    if (!same) {
      void router.replace({ query: nextQuery });
    }
  },
);

const filterOptionsQuery = useQuery({
  queryKey: computed(() => ['pp-store-ap-bill-filter-options', tenantId.value] as const),
  queryFn: () => {
    const id = tenantId.value;
    if (id == null) return Promise.resolve({ customers: [], suppliers: [], url_hosts: [] } as any);
    return ppPurchaseRequestRepository.listStaffOrderLineFilterOptions(id);
  },
  enabled: computed(() => tenantId.value != null),
});

const allStoreOptions = computed(() => filterOptionsQuery.data.value?.url_hosts ?? []);

const filteredStoreOptions = computed(() => {
  const q = storeSearch.value.trim().toLowerCase();
  if (!q) return allStoreOptions.value;
  return allStoreOptions.value.filter((host) => host.toLowerCase().includes(q));
});

const onFilterStores = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    storeSearch.value = val;
  });
};

const orderGroupsQuery = usePpStoreApOrderGroupsInfiniteQuery(tenantId, selectedStore);

const onLoadMoreOrderGroups = async (_index: number, done: (stop?: boolean) => void) => {
  if (!orderGroupsQuery.hasNextPage.value) {
    done(true);
    return;
  }
  try {
    await orderGroupsQuery.fetchNextPage();
  } finally {
    done(!orderGroupsQuery.hasNextPage.value);
  }
};

const orderGroups = computed<OrderGroup[]>(() =>
  orderGroupsQuery.items.value.map((row) => ({
    key: row.order_key,
    orderNo: row.order_no,
    lines: row.lines,
    bill: row.bill,
    unbilledCount: row.lines.filter((l) => l.bill_id == null).length,
    summary: derivePpOrderQuantitySummary(row.lines),
  })),
);

watch(
  orderGroups,
  (groups) => {
    if (!groups.length) {
      selectedOrderKey.value = null;
      return;
    }
    const current = selectedOrderKey.value;
    if (current && groups.some((g) => g.key === current)) {
      return;
    }
    selectedOrderKey.value = groups[0]!.key;
  },
  { immediate: true },
);

const selectedGroup = computed(
  () => orderGroups.value.find((g) => g.key === selectedOrderKey.value) ?? null,
);

type BillUrlUpsertTarget = {
  line: PpOrderLine;
  batchId: number | null;
  originOrderNumber: string;
  placedQty: number;
};

const readGroupOrderUrl = (group: OrderGroup): string => {
  if (!group.orderNo) return '';
  const orderLower = group.orderNo.trim().toLowerCase();
  for (const line of group.lines) {
    for (const batch of line.purchase_batches ?? []) {
      if (
        batch.origin_order_number.trim().toLowerCase() === orderLower &&
        batch.order_url?.trim()
      ) {
        return batch.order_url.trim();
      }
    }
  }
  return '';
};

const findBillUrlUpsertTarget = (group: OrderGroup): BillUrlUpsertTarget | null => {
  if (!group.orderNo) return null;
  const orderLower = group.orderNo.trim().toLowerCase();
  for (const line of group.lines) {
    const match = (line.purchase_batches ?? []).find(
      (b) => b.origin_order_number.trim().toLowerCase() === orderLower,
    );
    if (match) {
      return {
        line,
        batchId: match.id,
        originOrderNumber: match.origin_order_number,
        placedQty: match.placed_qty,
      };
    }
  }
  const line =
    group.lines.find((l) => l.pp_supplier_group_id != null) ?? group.lines[0] ?? null;
  if (!line) return null;
  const placed = Number(line.placed_qty ?? 0);
  const qty = placed > 0 ? placed : Number(line.needed_qty ?? 0);
  if (qty <= 0) return null;
  return {
    line,
    batchId: null,
    originOrderNumber: group.orderNo,
    placedQty: qty,
  };
};

const billUrlDraft = ref('');

watch(
  selectedGroup,
  (group) => {
    billUrlDraft.value = group ? readGroupOrderUrl(group) : '';
  },
  { immediate: true },
);

type StoreOrderGroupsPageData = InfiniteData<{
  data: PpStoreApOrderGroupRow[];
  meta: unknown;
}>;

const patchStoreOrderGroupsCache = (
  tId: number,
  store: string | null,
  mapRow: (row: PpStoreApOrderGroupRow) => PpStoreApOrderGroupRow,
) => {
  queryClient.setQueriesData<StoreOrderGroupsPageData | undefined>(
    { queryKey: ppPurchaseQueryKeys.storeApOrderGroupsPage(tId, store) },
    (prev) => {
      if (!prev) return prev;
      return {
        ...prev,
        pages: prev.pages.map((page) => ({
          ...page,
          data: page.data.map(mapRow),
        })),
      };
    },
  );
};

let latestOrderUrlSeq = 0;

const saveOrderUrlMutation = useMutation({
  mutationFn: async (args: { group: OrderGroup; orderUrl: string | null }) => {
    const id = tenantId.value;
    if (id == null) throw new Error('Missing tenant');
    const target = findBillUrlUpsertTarget(args.group);
    if (!target) throw new Error('No purchase batch for this order');
    const seq = ++latestOrderUrlSeq;
    const store = selectedStore.value;
    const batches = await ppPurchaseRequestRepository.upsertOrderLinePurchaseBatch(id, {
      orderLineId: target.line.id,
      originOrderNumber: target.originOrderNumber,
      placedQty: target.placedQty,
      batchId: target.batchId,
      orderUrl: args.orderUrl,
    });
    return { batches, tId: id, store, targetLineId: target.line.id, seq };
  },
  onSuccess: async ({ batches, tId, store, targetLineId, seq }, variables) => {
    if (seq !== latestOrderUrlSeq) return;
    if (!Array.isArray(batches) || batches.length === 0) {
      // bandwidth-ok: fallback refetch when save returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.storeApOrderGroupsPage(tId, store),
      });
      return;
    }
    billUrlDraft.value = variables.orderUrl?.trim() ?? '';
    patchStoreOrderGroupsCache(tId, store, (row) => ({
      ...row,
      lines: row.lines.map((line) =>
        line.id === targetLineId ? { ...line, purchase_batches: batches } : line,
      ),
    }));
    Notify.create({ type: 'positive', message: 'Bill URL saved' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to save bill URL',
    });
  },
});

const saveGroupOrderUrl = () => {
  const group = selectedGroup.value;
  if (!group?.orderNo || saveOrderUrlMutation.isPending.value) return;
  const trimmed = billUrlDraft.value.trim();
  if (trimmed === readGroupOrderUrl(group)) return;
  saveOrderUrlMutation.mutate({ group, orderUrl: trimmed || null });
};

const isLoadingStoreData = computed(
  () => !orderGroups.value.length && orderGroupsQuery.isPending.value,
);

const storeDataError = computed(() => {
  const err = orderGroupsQuery.error.value;
  if (!err) return null;
  return err instanceof Error ? err.message : 'Failed to load store orders.';
});

const billBadgeColor = (status: string): string => {
  if (status === 'paid') return 'positive';
  if (status === 'issued' || status === 'partial') return 'primary';
  return 'grey-7';
};

const lineQtyStatus = (line: PpOrderLine) => derivePpLineQuantityStatus(line);

// Inline quantity editing
const qtyDrafts = reactive<Record<number, Partial<Record<QtyFieldKey, number>>>>({});

const setLineQtyDraft = (lineId: number, field: QtyFieldKey, val: string | number | null) => {
  const n = val === '' || val == null ? 0 : Number(val);
  const entry = qtyDrafts[lineId] ?? {};
  entry[field] = Number.isFinite(n) && n >= 0 ? n : 0;
  qtyDrafts[lineId] = entry;
};

let latestLineUpdateSeq = 0;

const updateLineMutation = useMutation({
  mutationFn: async (args: { line: PpOrderLine; field: QtyFieldKey; value: number }) => {
    const id = tenantId.value;
    if (id == null) throw new Error('Missing tenant');
    const seq = ++latestLineUpdateSeq;
    const store = selectedStore.value;
    const payload = buildPpStaffOrderLineUpdate(args.line, { [args.field]: args.value });
    const updatedLine = await ppPurchaseRequestRepository.updateLineForStaff(id, payload);
    return { updatedLine, tId: id, store, seq };
  },
  onSuccess: async ({ updatedLine, tId, store, seq }) => {
    if (seq !== latestLineUpdateSeq) return;
    if (!updatedLine || typeof updatedLine !== 'object' || updatedLine.id == null) {
      // bandwidth-ok: fallback refetch when save returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.storeApOrderGroupsPage(tId, store),
      });
      return;
    }
    patchStoreOrderGroupsCache(tId, store, (row) => ({
      ...row,
      lines: row.lines.map((line) =>
        line.id === updatedLine.id
          ? {
              ...line,
              ...updatedLine,
              purchase_batches: updatedLine.purchase_batches ?? line.purchase_batches,
            }
          : line,
      ),
    }));
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to update quantity',
    });
  },
});

const saveLineQty = (line: PpOrderLine, field: QtyFieldKey) => {
  if (updateLineMutation.isPending.value) return;
  const draft = qtyDrafts[line.id]?.[field];
  if (draft === undefined) return;
  const prev = Number(line[field] ?? 0);
  if (draft === prev) return;
  updateLineMutation.mutate({ line, field, value: draft });
};

const normalizeFee = (val: number | null | undefined): number => {
  const n = Number(val ?? 0);
  return Number.isFinite(n) && n >= 0 ? n : 0;
};

const invalidateStoreQueries = async (tId: number | null = tenantId.value) => {
  await Promise.all([
    queryClient.invalidateQueries({
      queryKey: ppPurchaseQueryKeys.configApBills(tId, 'all', 'ap'),
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-store-ap-bill-processing-lines'],
      refetchType: 'none',
    }),
  ]);
};

// Draft bill extra fees (shipping / tax / other)
const selectedDraftBillId = computed(() =>
  selectedGroup.value?.bill?.status === 'draft' ? selectedGroup.value.bill.bill_id : null,
);

const selectedDraftBillQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.editApBill(tenantId.value, selectedDraftBillId.value),
  ),
  queryFn: () => {
    const id = tenantId.value;
    const bId = selectedDraftBillId.value;
    if (id == null || bId == null) throw new Error('Missing bill');
    return ppBillsRepository.getApBill(id, bId);
  },
  enabled: computed(() => tenantId.value != null && selectedDraftBillId.value != null),
});

const draftShippingFee = ref<number | null>(0);
const draftTaxFee = ref<number | null>(0);
const draftOtherFee = ref<number | null>(0);

const roundMoney = (val: number) => Math.round(val * 100) / 100;

const selectedGroupCurrency = computed(() => {
  const group = selectedGroup.value;
  if (!group) return '';
  if (group.bill?.currency_code) return group.bill.currency_code;
  return group.lines.find((l) => l.currency_code)?.currency_code ?? '';
});

const selectedGroupSubtotal = computed(() => {
  const group = selectedGroup.value;
  if (!group) return 0;
  let sum = 0;
  for (const l of group.lines) {
    const rawPlaced = Number(qtyDrafts[l.id]?.placed_qty ?? l.placed_qty ?? 0);
    const qty = rawPlaced > 0 ? rawPlaced : l.needed_qty;
    const unitPrice = Number(ppOrderLineCheckoutWebPrice(l) ?? 0);
    if (Number.isFinite(qty) && Number.isFinite(unitPrice)) {
      sum += qty * unitPrice;
    }
  }
  return roundMoney(sum);
});

const selectedGroupTotal = computed(() => {
  const group = selectedGroup.value;
  if (!group) return 0;
  if (!group.bill) {
    return roundMoney(selectedGroupSubtotal.value);
  }
  if (group.bill.status === 'draft') {
    if (selectedDraftBillQuery.isPending.value) {
      return roundMoney(Number(group.bill.total_amount ?? 0));
    }
    const fees =
      normalizeFee(draftShippingFee.value) +
      normalizeFee(draftTaxFee.value) +
      normalizeFee(draftOtherFee.value);
    return roundMoney(selectedGroupSubtotal.value + fees);
  }
  return roundMoney(Number(group.bill.total_amount ?? 0));
});

watch(
  () => selectedDraftBillQuery.data.value?.bill,
  (bill) => {
    draftShippingFee.value = Number(bill?.shipping_fee ?? 0);
    draftTaxFee.value = Number(bill?.tax_fee ?? 0);
    draftOtherFee.value = Number(bill?.other_fee ?? 0);
  },
  { immediate: true },
);

let latestDraftBillSeq = 0;

const saveDraftBillMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const group = selectedGroup.value;
    const detail = selectedDraftBillQuery.data.value;
    if (id == null || !group?.bill || group.bill.status !== 'draft') {
      throw new Error('Missing draft bill');
    }
    const seq = ++latestDraftBillSeq;
    const store = selectedStore.value;
    const bId = group.bill.bill_id;

    // 1. Flush any dirty inline quantity edits to order lines first.
    const updatedLinesById = new Map<number, PpOrderLine>();
    const qtyFields: QtyFieldKey[] = ['placed_qty'];
    for (const line of group.lines) {
      const draft = qtyDrafts[line.id];
      if (!draft) continue;
      const patch: Partial<Record<QtyFieldKey, number>> = {};
      for (const field of qtyFields) {
        if (draft[field] !== undefined && draft[field] !== Number(line[field] ?? 0)) {
          patch[field] = draft[field];
        }
      }
      if (Object.keys(patch).length > 0) {
        const payload = buildPpStaffOrderLineUpdate(line, patch);
        const updated = await ppPurchaseRequestRepository.updateLineForStaff(id, payload);
        if (updated?.id != null) {
          updatedLinesById.set(updated.id, updated);
        }
      }
    }

    // 2. Update the draft bill with all current order lines, quantities, and fees.
    const quantities: Record<string, number> = {};
    for (const l of group.lines) {
      const rawPlaced = Number(qtyDrafts[l.id]?.placed_qty ?? l.placed_qty ?? 0);
      quantities[String(l.id)] = rawPlaced > 0 ? rawPlaced : l.needed_qty;
    }

    const lineIds = group.lines.map((l) => l.id);
    const currency = detail?.bill.currency_code || group.bill.currency_code;
    const shipping = normalizeFee(draftShippingFee.value);
    const tax = normalizeFee(draftTaxFee.value);
    const other = normalizeFee(draftOtherFee.value);
    const result = await ppBillsRepository.updateApBillDraft(
      id,
      bId,
      lineIds,
      currency,
      detail?.bill.note ?? null,
      detail?.bill.invoice_date ?? null,
      quantities,
      null,
      shipping,
      tax,
      other,
    );
    return { result, tId: id, store, bId, seq, shipping, tax, other, updatedLinesById };
  },
  onSuccess: async ({ result, tId, store, bId, seq, shipping, tax, other, updatedLinesById }) => {
    if (seq !== latestDraftBillSeq) return;
    if (!result || typeof result !== 'object' || result.bill_id == null) {
      await Promise.all([
        // bandwidth-ok: fallback refetch when save returns empty response
        queryClient.invalidateQueries({
          queryKey: ppPurchaseQueryKeys.storeApOrderGroupsPage(tId, store),
        }),
        // bandwidth-ok: fallback refetch when save returns empty response
        queryClient.invalidateQueries({
          queryKey: ppPurchaseQueryKeys.editApBill(tId, bId),
        }),
      ]);
      return;
    }
    patchStoreOrderGroupsCache(tId, store, (row) => {
      const nextLines =
        updatedLinesById.size > 0
          ? row.lines.map((l) => {
              const u = updatedLinesById.get(l.id);
              return u ? { ...l, ...u, purchase_batches: u.purchase_batches ?? l.purchase_batches } : l;
            })
          : row.lines;
      const nextBill =
        row.bill?.bill_id === bId
          ? {
              ...row.bill,
              invoice_no: result.invoice_no ?? row.bill.invoice_no,
              status: result.status ?? row.bill.status,
              total_amount: result.total_amount ?? row.bill.total_amount,
              due_amount: result.due_amount ?? row.bill.due_amount,
            }
          : row.bill;
      return { ...row, lines: nextLines, bill: nextBill };
    });
    queryClient.setQueryData<PpApBillBundle | undefined>(
      ppPurchaseQueryKeys.editApBill(tId, bId),
      (prev) =>
        prev
          ? {
              ...prev,
              bill: {
                ...prev.bill,
                invoice_no: result.invoice_no ?? prev.bill.invoice_no,
                status: result.status ?? prev.bill.status,
                total_amount: result.total_amount ?? prev.bill.total_amount,
                due_amount: result.due_amount ?? prev.bill.due_amount,
                shipping_fee: result.shipping_fee ?? shipping,
                tax_fee: result.tax_fee ?? tax,
                other_fee: result.other_fee ?? other,
              },
              lines:
                updatedLinesById.size > 0
                  ? prev.lines.map((l) => updatedLinesById.get(l.id) ?? l)
                  : prev.lines,
            }
          : prev,
    );
    await invalidateStoreQueries(tId);
    Notify.create({ type: 'positive', message: 'Draft bill saved' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to save draft bill',
    });
  },
});

const saveDraftBill = () => {
  if (saveDraftBillMutation.isPending.value) return;
  saveDraftBillMutation.mutate();
};

// Open / Delete bill
const openBill = (billId: number) => {
  const slug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  const resolved = router.resolve(billDetailRoute(billId, slug));
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};

const deleteConfirmOpen = ref(false);
const pendingDeleteBill = ref<{ id: number; invoiceNo: string | null } | null>(null);

const deleteConfirmMessage = computed(() => {
  const target = pendingDeleteBill.value;
  if (!target) return 'Delete this draft AP bill?';
  const label = target.invoiceNo?.trim() || `#${target.id}`;
  return `Delete draft AP bill ${label}? Linked order lines will become unbilled again.`;
});

const openDeleteConfirm = (billId: number, invoiceNo: string | null) => {
  pendingDeleteBill.value = { id: billId, invoiceNo };
  deleteConfirmOpen.value = true;
};

const deleteBillMutation = useMutation({
  mutationFn: async (billId: number) => {
    const id = tenantId.value;
    if (id == null) throw new Error('Missing tenant');
    await ppBillsRepository.deleteApBillDraft(id, billId);
  },
  onSuccess: async () => {
    deleteConfirmOpen.value = false;
    pendingDeleteBill.value = null;
    await invalidateStoreQueries();
    Notify.create({ type: 'positive', message: 'Draft AP bill deleted' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to delete draft AP bill',
    });
  },
});

const onConfirmDeleteBill = () => {
  const target = pendingDeleteBill.value;
  if (!target) return;
  deleteBillMutation.mutate(target.id);
};
</script>

<style scoped>
.pp-store-ap-bill__store-select {
  min-width: 240px;
}

.pp-store-ap-bill__inline-supplier {
  min-width: 190px;
}

.pp-store-ap-bill__inline-currency {
  min-width: 110px;
}

.pp-store-ap-bill__fee-input {
  width: 115px;
}

.pp-store-ap-bill__bill-url-input {
  min-width: 220px;
  flex: 1 1 260px;
  max-width: 400px;
}

.pp-store-ap-bill__left-pane {
  width: 250px;
  max-width: 34vw;
}

.pp-store-ap-bill__pane-header,
.pp-store-ap-bill__detail-header {
  border-bottom: 1px solid var(--tf-neutral-border);
  background: var(--tf-disabled-bg);
}

.pp-store-ap-bill__order-item--active {
  background: var(--tf-info-soft);
}

.pp-store-ap-bill__item-name {
  max-width: 260px;
}

.pp-store-ap-bill__item-url {
  max-width: 220px;
  text-decoration: none;
}

.pp-store-ap-bill__item-url:hover {
  text-decoration: underline;
}

.pp-store-ap-bill__thumb {
  width: 1in;
  height: 1in;
  border-radius: 6px;
  overflow: hidden;
  border: 1px solid var(--tf-neutral-border);
  background: var(--tf-neutral-surface);
  display: flex;
  align-items: center;
  justify-content: center;
}

.pp-store-ap-bill__thumb-img {
  width: 100%;
  height: 100%;
}

.pp-store-ap-bill__thumb-placeholder {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 100%;
  height: 100%;
}

.pp-store-ap-bill__qty-input {
  width: 64px;
}

.pp-store-ap-bill__qty-input :deep(input) {
  text-align: center;
  font-family: var(--tf-font-mono);
  font-size: 12px;
}

.pp-store-ap-bill__dialog {
  min-width: 360px;
  max-width: 440px;
}
</style>
