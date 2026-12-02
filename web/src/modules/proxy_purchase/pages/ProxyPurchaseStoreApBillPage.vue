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
      message="Choose a store from the dropdown above to view its order numbers, generate AP bills, and update quantities."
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
          <q-list separator class="col scroll">
            <q-item
              v-for="group in orderGroups"
              :key="group.key"
              clickable
              :active="selectedOrderKey === group.key"
              active-class="pp-store-ap-bill__order-item--active"
              class="pp-store-ap-bill__order-item q-py-sm"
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
                    :label="
                      group.bill
                        ? `${group.bill.invoice_no || `#${group.bill.bill_id}`} · ${group.bill.status}`
                        : 'No bill'
                    "
                  />
                </div>
                <div class="row items-center q-gutter-xs q-mt-xs wrap">
                  <span class="text-caption text-grey-7">
                    {{ group.lines.length }} item{{ group.lines.length === 1 ? '' : 's' }}
                  </span>
                  <q-badge
                    v-if="group.unbilledCount > 0 && group.bill"
                    color="warning"
                    text-color="dark"
                    :label="`${group.unbilledCount} new`"
                  />
                  <TfStatusBadge
                    :status="group.summary.statusKey"
                    :label="group.summary.label"
                  />
                  <q-icon
                    v-if="group.summary.warnings.length"
                    name="ph ph-warning"
                    color="warning"
                    size="15px"
                  >
                    <q-tooltip>{{ group.summary.warnings.join(' | ') }}</q-tooltip>
                  </q-icon>
                </div>
                <div class="text-caption text-grey-7 q-mt-xs ellipsis">
                  {{ group.summary.description }}
                </div>
                <div class="row items-center justify-end q-gutter-xs q-mt-xs" @click.stop>
                  <TfBtn
                    v-if="!group.bill && group.orderNo"
                    variant="primary"
                    size="sm"
                    icon="ph ph-plus"
                    label="Generate"
                    @click="openGenerateDialog(group)"
                  />
                  <TfBtn
                    v-else-if="group.bill && group.bill.status === 'draft' && group.unbilledCount > 0"
                    variant="secondary"
                    size="sm"
                    icon="ph ph-arrows-clockwise"
                    label="Update"
                    :loading="syncBillMutation.isPending.value && syncingBillId === group.bill.bill_id"
                    @click="syncBill(group.bill.bill_id)"
                  />
                  <TfBtn
                    v-else-if="group.bill"
                    variant="ghost"
                    size="sm"
                    icon="ph ph-arrow-right"
                    label="Open"
                    @click="selectedOrderKey = group.key"
                  />
                </div>
              </q-item-section>
            </q-item>
          </q-list>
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
                />
                <span class="text-caption text-grey-7">
                  {{ selectedGroup.summary.description }}
                </span>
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
                <template v-if="!selectedGroup.bill && selectedGroup.orderNo">
                  <q-select
                    v-model="inlineSupplierId"
                    class="pp-store-ap-bill__inline-supplier"
                    dense
                    outlined
                    hide-bottom-space
                    options-dense
                    emit-value
                    map-options
                    clearable
                    label="Supplier"
                    :options="supplierOptions"
                    :loading="suppliersQuery.isPending.value"
                  />
                  <q-select
                    v-model="inlineCurrency"
                    class="pp-store-ap-bill__inline-currency"
                    dense
                    outlined
                    hide-bottom-space
                    options-dense
                    emit-value
                    map-options
                    label="Currency"
                    :options="currencyOptions"
                  />
                  <q-input
                    v-model.number="inlineShippingFee"
                    type="number"
                    class="pp-store-ap-bill__fee-input"
                    dense
                    outlined
                    hide-bottom-space
                    :min="0"
                    step="any"
                    input-class="text-right font-mono"
                    label="Shipping fee"
                  />
                  <q-input
                    v-model.number="inlineTaxFee"
                    type="number"
                    class="pp-store-ap-bill__fee-input"
                    dense
                    outlined
                    hide-bottom-space
                    :min="0"
                    step="any"
                    input-class="text-right font-mono"
                    label="Tax / VAT"
                  />
                  <q-input
                    v-model.number="inlineOtherFee"
                    type="number"
                    class="pp-store-ap-bill__fee-input"
                    dense
                    outlined
                    hide-bottom-space
                    :min="0"
                    step="any"
                    input-class="text-right font-mono"
                    label="Other fee"
                  />
                  <TfBtn
                    variant="primary"
                    size="sm"
                    icon="ph ph-plus"
                    label="Generate bill"
                    :disable="inlineSupplierId == null"
                    :loading="generateBillMutation.isPending.value"
                    @click="generateInlineBill(selectedGroup)"
                  />
                </template>
                <template v-if="selectedGroup.bill">
                  <span class="font-mono text-caption text-weight-medium q-mr-xs">
                    {{ selectedGroup.bill.invoice_no || `#${selectedGroup.bill.bill_id}` }} ·
                    {{ selectedGroup.bill.currency_code }}
                    {{ selectedGroup.bill.total_amount.toFixed(2) }}
                    ({{ selectedGroup.bill.status }})
                  </span>
                  <TfBtn
                    v-if="selectedGroup.bill.status === 'draft' && selectedGroup.unbilledCount > 0"
                    variant="secondary"
                    size="sm"
                    icon="ph ph-arrows-clockwise"
                    label="Update draft"
                    :loading="
                      syncBillMutation.isPending.value && syncingBillId === selectedGroup.bill.bill_id
                    "
                    @click="syncBill(selectedGroup.bill.bill_id)"
                  />
                  <TfBtn
                    v-if="selectedGroup.bill.status === 'draft'"
                    variant="ghost"
                    size="sm"
                    icon="ph ph-pencil-simple"
                    label="Edit bill"
                    @click="editApBill(selectedGroup.bill.bill_id)"
                  />
                  <TfBtn
                    variant="ghost"
                    size="sm"
                    icon="ph ph-arrow-square-out"
                    label="Open"
                    @click="openBill(selectedGroup.bill.bill_id)"
                  />
                  <TfBtn
                    v-if="selectedGroup.bill.status === 'draft'"
                    variant="ghost"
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
            <div class="row items-center q-gutter-md q-mt-xs text-body2 text-weight-bold font-mono">
              <span>
                Subtotal: {{ selectedGroupCurrency ? `${selectedGroupCurrency} ` : '' }}{{ selectedGroupSubtotal.toFixed(2) }}
              </span>
              <span>
                Total: {{ selectedGroupCurrency ? `${selectedGroupCurrency} ` : '' }}{{ selectedGroupTotal.toFixed(2) }}
              </span>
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
                :disable="saveFeesMutation.isPending.value"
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
                :disable="saveFeesMutation.isPending.value"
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
                :disable="saveFeesMutation.isPending.value"
                @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
              />
              <TfBtn
                variant="secondary"
                size="sm"
                icon="ph ph-floppy-disk"
                label="Save fees"
                :disable="!draftFeesDirty"
                :loading="saveFeesMutation.isPending.value"
                @click="saveDraftFees"
              />
            </div>
          </div>

          <q-markup-table flat dense class="col scroll pp-store-ap-bill__items-table">
            <thead>
              <tr>
                <th class="text-left">Item</th>
                <th class="text-right">Price</th>
                <th class="text-center">Ordered</th>
                <th class="text-center">UK (Recv / Ref / Lost)</th>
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
                      <div class="text-caption text-grey-7 font-mono">
                        #{{ line.id }}
                      </div>
                    </div>
                  </div>
                </td>
                <td class="text-right font-mono">
                  {{ line.currency_code || '' }}
                  {{ (line.web_purchase_price ?? line.unit_price ?? 0).toFixed(2) }}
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
                <td class="text-center">
                  <div class="row items-center justify-center no-wrap q-gutter-xs">
                    <q-input
                      :model-value="line.received_qty ?? 0"
                      dense
                      outlined
                      hide-bottom-space
                      type="number"
                      min="0"
                      label="Recv"
                      class="pp-store-ap-bill__qty-input"
                      aria-label="UK received qty"
                      @update:model-value="(v) => setLineQtyDraft(line.id, 'received_qty', v)"
                      @blur="saveLineQty(line, 'received_qty')"
                      @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
                    />
                    <q-input
                      :model-value="line.uk_refund_qty ?? 0"
                      dense
                      outlined
                      hide-bottom-space
                      type="number"
                      min="0"
                      label="Ref"
                      class="pp-store-ap-bill__qty-input"
                      aria-label="UK refund qty"
                      @update:model-value="(v) => setLineQtyDraft(line.id, 'uk_refund_qty', v)"
                      @blur="saveLineQty(line, 'uk_refund_qty')"
                      @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
                    />
                    <q-input
                      :model-value="line.uk_lost_qty ?? 0"
                      dense
                      outlined
                      hide-bottom-space
                      type="number"
                      min="0"
                      label="Lost"
                      class="pp-store-ap-bill__qty-input"
                      aria-label="UK lost qty"
                      @update:model-value="(v) => setLineQtyDraft(line.id, 'uk_lost_qty', v)"
                      @blur="saveLineQty(line, 'uk_lost_qty')"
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

    <!-- Generate Bill: Supplier Picker Dialog -->
    <q-dialog v-model="generateDialogOpen">
      <q-card class="pp-store-ap-bill__dialog">
        <q-card-section class="row items-center q-pb-none">
          <div class="text-subtitle1 text-weight-bold">
            Generate AP bill — Order #{{ generateTarget?.orderNo }}
          </div>
          <q-space />
          <TfBtn variant="icon" size="sm" icon="ph ph-x" @click="generateDialogOpen = false" />
        </q-card-section>
        <q-card-section class="column q-gutter-sm">
          <p class="text-caption text-grey-7 q-ma-none">
            Select the supplier for this order. It will be applied to all
            {{ generateTarget?.lines.length ?? 0 }} item(s) in Order #{{ generateTarget?.orderNo }}.
          </p>
          <q-select
            v-model="generateSupplierId"
            outlined
            dense
            hide-bottom-space
            emit-value
            map-options
            label="Supplier"
            :options="supplierOptions"
            :loading="suppliersQuery.isPending.value"
          />
          <q-select
            v-model="generateCurrency"
            outlined
            dense
            hide-bottom-space
            emit-value
            map-options
            label="Bill currency"
            :options="currencyOptions"
          />
          <div class="row q-col-gutter-xs">
            <div class="col-4">
              <q-input
                v-model.number="generateShippingFee"
                type="number"
                outlined
                dense
                hide-bottom-space
                :min="0"
                step="any"
                input-class="text-right font-mono"
                label="Shipping fee"
              />
            </div>
            <div class="col-4">
              <q-input
                v-model.number="generateTaxFee"
                type="number"
                outlined
                dense
                hide-bottom-space
                :min="0"
                step="any"
                input-class="text-right font-mono"
                label="Tax / VAT"
              />
            </div>
            <div class="col-4">
              <q-input
                v-model.number="generateOtherFee"
                type="number"
                outlined
                dense
                hide-bottom-space
                :min="0"
                step="any"
                input-class="text-right font-mono"
                label="Other fee"
              />
            </div>
          </div>
        </q-card-section>
        <q-card-actions align="right" class="q-px-md q-pb-md">
          <TfBtn variant="tertiary" size="md" label="Cancel" @click="generateDialogOpen = false" />
          <TfBtn
            variant="primary"
            size="md"
            label="Generate draft bill"
            :disable="generateSupplierId == null"
            :loading="generateBillMutation.isPending.value"
            @click="onConfirmGenerateBill"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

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
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { usePpPeopleGroupsQuery } from '../composables/usePpPeopleGroupsQuery';
import { ppBillsRepository, type PpKernelBillListRow } from '../repositories/ppBillsRepository';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { PP_ORDER_LINE_CURRENCY_OPTIONS } from '../utils/ppOrderLineCurrencies';
import {
  derivePpLineQuantityStatus,
  derivePpOrderQuantitySummary,
  type PpLineQuantityStatus,
} from '../utils/ppOrderLineQuantityStatus';
import { ppOrderLineHostLabel } from '../utils/ppOrderLineUrl';
import { buildPpStaffOrderLineUpdate } from '../utils/ppStaffOrderLineUpdate';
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
  | 'received_qty'
  | 'uk_refund_qty'
  | 'uk_lost_qty'
  | 'in_flight_qty'
  | 'local_warehouse_qty'
  | 'delivered_qty'
  | 'local_lost_qty'
  | 'local_damaged_qty';

const UNASSIGNED_ORDER_KEY = '__unassigned__';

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

const selectedStore = ref<string | null>(initialStore);
const storeSearch = ref('');
const selectedOrderKey = ref<string | null>(null);

const filterOptionsQuery = useQuery({
  queryKey: computed(() => ['pp-store-ap-bill-filter-options', tenantId.value] as const),
  queryFn: () => {
    const id = tenantId.value;
    if (id == null) return Promise.resolve({ customers: [], suppliers: [], url_hosts: [] });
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

const supplierType = ref<'supplier'>('supplier');
const suppliersQuery = usePpPeopleGroupsQuery(supplierType);
const supplierOptions = computed(() =>
  (suppliersQuery.data.value ?? []).map((g) => ({ label: g.name, value: g.id })),
);
const currencyOptions = PP_ORDER_LINE_CURRENCY_OPTIONS;

const billsQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.configApBills(tenantId.value, 'all', 'ap')),
  queryFn: () => {
    const id = tenantId.value;
    if (id == null) return Promise.resolve([]);
    return ppBillsRepository.listProxyPurchaseApBills(id, {
      limit: 200,
      statusFilter: 'all',
      sideFilter: 'ap',
    });
  },
  enabled: computed(() => tenantId.value != null && selectedStore.value != null),
});

const storeLinesQuery = useQuery({
  queryKey: computed(
    () => ['pp-store-ap-bill-store-lines', tenantId.value, selectedStore.value] as const,
  ),
  queryFn: () => {
    const id = tenantId.value;
    const store = selectedStore.value;
    if (id == null || !store) return Promise.resolve([] as PpOrderLine[]);
    return ppPurchaseRequestRepository.listLinesForStaff(id, { url_hosts: [store] });
  },
  enabled: computed(() => tenantId.value != null && selectedStore.value != null),
});

const orderGroups = computed<OrderGroup[]>(() => {
  const store = selectedStore.value?.toLowerCase() ?? '';
  if (!store) return [];
  const lines = storeLinesQuery.data.value ?? [];
  const bills = (billsQuery.data.value ?? []).filter(
    (b) => (b.store_host ?? '').toLowerCase() === store,
  );

  const byOrder = new Map<string, PpOrderLine[]>();
  for (const line of lines) {
    const orderNo = line.origin_order_number?.trim() || '';
    const key = orderNo || UNASSIGNED_ORDER_KEY;
    const bucket = byOrder.get(key) ?? [];
    bucket.push(line);
    byOrder.set(key, bucket);
  }

  const out: OrderGroup[] = [];
  for (const [key, groupLines] of byOrder.entries()) {
    const orderNo = key === UNASSIGNED_ORDER_KEY ? null : key;
    const bill =
      (orderNo
        ? bills.find((b) => (b.origin_order_number?.trim() || '') === orderNo)
        : null) ??
      bills.find((b) => groupLines.some((l) => l.bill_id === b.bill_id)) ??
      null;
    const unbilledCount = groupLines.filter((l) => l.bill_id == null).length;
    out.push({
      key,
      orderNo,
      lines: groupLines,
      bill,
      unbilledCount,
      summary: derivePpOrderQuantitySummary(groupLines),
    });
  }

  out.sort((a, b) => {
    if (a.orderNo == null && b.orderNo != null) return 1;
    if (a.orderNo != null && b.orderNo == null) return -1;
    return (b.orderNo ?? '').localeCompare(a.orderNo ?? '');
  });
  return out;
});

watch(
  orderGroups,
  (groups) => {
    if (!groups.length) {
      selectedOrderKey.value = null;
      return;
    }
    if (!selectedOrderKey.value || !groups.some((g) => g.key === selectedOrderKey.value)) {
      selectedOrderKey.value = groups[0]!.key;
    }
  },
  { immediate: true },
);

const selectedGroup = computed(
  () => orderGroups.value.find((g) => g.key === selectedOrderKey.value) ?? null,
);

const isLoadingStoreData = computed(
  () =>
    !orderGroups.value.length &&
    (billsQuery.isPending.value ||
      billsQuery.isFetching.value ||
      storeLinesQuery.isPending.value ||
      storeLinesQuery.isFetching.value),
);

const storeDataError = computed(() => {
  const err = billsQuery.error.value ?? storeLinesQuery.error.value;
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

const updateLineMutation = useMutation({
  mutationFn: async (args: { line: PpOrderLine; field: QtyFieldKey; value: number }) => {
    const id = tenantId.value;
    if (id == null) throw new Error('Missing tenant');
    const payload = buildPpStaffOrderLineUpdate(args.line, { [args.field]: args.value });
    return ppPurchaseRequestRepository.updateLineForStaff(id, payload);
  },
  onSuccess: async () => {
    await queryClient.invalidateQueries({
      queryKey: ['pp-store-ap-bill-store-lines', tenantId.value, selectedStore.value],
    });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to update quantity',
    });
  },
});

const saveLineQty = (line: PpOrderLine, field: QtyFieldKey) => {
  const draft = qtyDrafts[line.id]?.[field];
  if (draft === undefined) return;
  const prev = Number(line[field] ?? 0);
  if (draft === prev) return;
  updateLineMutation.mutate({ line, field, value: draft });
};

// Generate bill (inline supplier or dialog)
const inlineSupplierId = ref<number | null>(null);
const inlineCurrency = ref('');
const inlineShippingFee = ref<number | null>(0);
const inlineTaxFee = ref<number | null>(0);
const inlineOtherFee = ref<number | null>(0);
const generateDialogOpen = ref(false);
const generateTarget = ref<OrderGroup | null>(null);
const generateSupplierId = ref<number | null>(null);
const generateCurrency = ref('');
const generateShippingFee = ref<number | null>(0);
const generateTaxFee = ref<number | null>(0);
const generateOtherFee = ref<number | null>(0);

const normalizeFee = (val: number | null | undefined): number => {
  const n = Number(val ?? 0);
  return Number.isFinite(n) && n >= 0 ? n : 0;
};

watch(
  selectedGroup,
  (group) => {
    if (!group) {
      inlineSupplierId.value = null;
      inlineCurrency.value = '';
      inlineShippingFee.value = 0;
      inlineTaxFee.value = 0;
      inlineOtherFee.value = 0;
      return;
    }
    const existingSupplier = group.lines.find((l) => l.pp_supplier_group_id != null)
      ?.pp_supplier_group_id;
    inlineSupplierId.value = existingSupplier ?? null;
    inlineCurrency.value =
      group.lines.find((l) => l.currency_code)?.currency_code ?? '';
    inlineShippingFee.value = 0;
    inlineTaxFee.value = 0;
    inlineOtherFee.value = 0;
  },
  { immediate: true },
);

const generateInlineBill = (group: OrderGroup) => {
  if (inlineSupplierId.value == null) return;
  generateTarget.value = group;
  generateSupplierId.value = inlineSupplierId.value;
  generateCurrency.value = inlineCurrency.value;
  generateShippingFee.value = normalizeFee(inlineShippingFee.value);
  generateTaxFee.value = normalizeFee(inlineTaxFee.value);
  generateOtherFee.value = normalizeFee(inlineOtherFee.value);
  generateBillMutation.mutate();
};

const openGenerateDialog = (group: OrderGroup) => {
  generateTarget.value = group;
  const existingSupplier = group.lines.find((l) => l.pp_supplier_group_id != null)
    ?.pp_supplier_group_id;
  generateSupplierId.value = existingSupplier ?? null;
  generateCurrency.value =
    group.lines.find((l) => l.currency_code)?.currency_code ?? '';
  generateShippingFee.value = 0;
  generateTaxFee.value = 0;
  generateOtherFee.value = 0;
  generateDialogOpen.value = true;
};

const invalidateStoreQueries = async () => {
  await Promise.all([
    queryClient.invalidateQueries({
      queryKey: ppPurchaseQueryKeys.configApBills(tenantId.value, 'all', 'ap'),
    }),
    queryClient.invalidateQueries({ queryKey: ['pp-store-ap-bill-store-lines'] }),
    queryClient.invalidateQueries({ queryKey: ['pp-store-ap-bill-processing-lines'] }),
  ]);
};

const generateBillMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const group = generateTarget.value;
    const supplierId = generateSupplierId.value;
    if (id == null || !group || !group.orderNo || supplierId == null) {
      throw new Error('Missing order or supplier');
    }
    const missingPrice = group.lines.some(
      (l) => (l.web_purchase_price ?? l.unit_price ?? 0) <= 0,
    );
    if (missingPrice) {
      throw new Error('MISSING_PRICE');
    }
    const quantities: Record<string, number> = {};
    for (const l of group.lines) {
      const rawPlaced = Number(qtyDrafts[l.id]?.placed_qty ?? l.placed_qty ?? 0);
      quantities[String(l.id)] = rawPlaced > 0 ? rawPlaced : l.needed_qty;
    }
    return ppBillsRepository.createApBillFromLines(
      id,
      group.lines.map((l) => l.id),
      generateCurrency.value,
      null,
      quantities,
      null,
      normalizeFee(generateShippingFee.value),
      normalizeFee(generateTaxFee.value),
      normalizeFee(generateOtherFee.value),
      group.orderNo,
      supplierId,
    );
  },
  onSuccess: async () => {
    generateDialogOpen.value = false;
    await invalidateStoreQueries();
    Notify.create({ type: 'positive', message: 'Draft AP bill generated' });
  },
  onError: (err: unknown) => {
    if (err instanceof Error && err.message === 'MISSING_PRICE' && selectedStore.value) {
      generateDialogOpen.value = false;
      void router.push({
        name: 'proxy-purchase-store-ap-bill-create-page',
        query: { store: selectedStore.value },
      });
      Notify.create({
        type: 'warning',
        message: 'Some items have no price; please enter prices on the create page.',
      });
      return;
    }
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to generate bill',
    });
  },
});

const onConfirmGenerateBill = () => {
  generateBillMutation.mutate();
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
  if (!group.bill && group.orderNo && inlineCurrency.value) return inlineCurrency.value;
  return group.lines.find((l) => l.currency_code)?.currency_code ?? '';
});

const selectedGroupSubtotal = computed(() => {
  const group = selectedGroup.value;
  if (!group) return 0;
  let sum = 0;
  for (const l of group.lines) {
    const rawPlaced = Number(qtyDrafts[l.id]?.placed_qty ?? l.placed_qty ?? 0);
    const qty = rawPlaced > 0 ? rawPlaced : l.needed_qty;
    const unitPrice = Number(l.web_purchase_price ?? l.unit_price ?? 0);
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
    const fees = group.orderNo
      ? normalizeFee(inlineShippingFee.value) +
        normalizeFee(inlineTaxFee.value) +
        normalizeFee(inlineOtherFee.value)
      : 0;
    return roundMoney(selectedGroupSubtotal.value + fees);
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

const draftFeesDirty = computed(() => {
  const bill = selectedDraftBillQuery.data.value?.bill;
  if (!bill) return false;
  return (
    normalizeFee(draftShippingFee.value) !== Number(bill.shipping_fee ?? 0) ||
    normalizeFee(draftTaxFee.value) !== Number(bill.tax_fee ?? 0) ||
    normalizeFee(draftOtherFee.value) !== Number(bill.other_fee ?? 0)
  );
});

const saveFeesMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const detail = selectedDraftBillQuery.data.value;
    if (id == null || !detail) throw new Error('Missing draft bill');
    const lineIds = detail.lines.map((l) => l.id);
    return ppBillsRepository.updateApBillDraft(
      id,
      detail.bill.bill_id,
      lineIds,
      detail.bill.currency_code,
      detail.bill.note,
      detail.bill.invoice_date,
      null,
      null,
      normalizeFee(draftShippingFee.value),
      normalizeFee(draftTaxFee.value),
      normalizeFee(draftOtherFee.value),
    );
  },
  onSuccess: async () => {
    await Promise.all([
      invalidateStoreQueries(),
      queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.editApBill(tenantId.value, selectedDraftBillId.value),
      }),
    ]);
    Notify.create({ type: 'positive', message: 'Draft bill fees saved' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to save draft bill fees',
    });
  },
});

const saveDraftFees = () => {
  if (!draftFeesDirty.value) return;
  saveFeesMutation.mutate();
};

// Sync draft bill with newly added order lines
const syncingBillId = ref<number | null>(null);
const syncBillMutation = useMutation({
  mutationFn: async (billId: number) => {
    const id = tenantId.value;
    if (id == null) throw new Error('Missing tenant');
    syncingBillId.value = billId;
    await ppBillsRepository.syncApBillDraftFromOrder(id, billId);
  },
  onSuccess: async () => {
    syncingBillId.value = null;
    await invalidateStoreQueries();
    Notify.create({ type: 'positive', message: 'Draft bill updated with latest order items' });
  },
  onError: (err: unknown) => {
    syncingBillId.value = null;
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to update draft bill',
    });
  },
});

const syncBill = (billId: number) => {
  syncBillMutation.mutate(billId);
};

// Open / Edit / Delete bill
const openBill = (billId: number) => {
  const slug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  const resolved = router.resolve(billDetailRoute(billId, slug));
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};

const editApBill = (billId: number) => {
  void router.push({
    name: 'proxy-purchase-store-ap-bill-edit-page',
    params: { billId: String(billId) },
    query: selectedStore.value ? { store: selectedStore.value } : undefined,
  });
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

.pp-store-ap-bill__left-pane {
  width: 340px;
  max-width: 38vw;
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
