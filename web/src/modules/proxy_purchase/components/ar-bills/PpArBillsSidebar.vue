<template>
  <div class="q-pr-sm tf-ar-bills__pane tf-ar-bills__list-pane column no-wrap">
    <!-- BUNDLES SECTION (Bundles & Cargo tab) -->
    <q-card v-if="workspaceTab === 'bundles'" flat bordered class="col min-h-0 column no-wrap">
      <div class="row items-center justify-between q-px-sm q-py-xs tf-ar-bills__section-header">
        <div class="row items-center q-gutter-xs">
          <q-icon name="ph ph-paperclip" size="16px" />
          <span class="text-subtitle2">Bundles</span>
          <span class="text-caption tf-ar-bills__muted">({{ bundles.length }})</span>
        </div>
        <TfBtn
          v-if="canCreateBundle"
          variant="secondary"
          size="sm"
          icon="ph ph-plus"
          label="New bundle"
          @click="$emit('create-bundle')"
        />
      </div>
      <q-separator />
      <TfSkeletonRows v-if="bundlesLoading" :rows="4" :cols="1" class="q-pa-xs" />
      <div v-else-if="bundles.length > 0" class="col overflow-auto">
        <q-infinite-scroll
          :offset="80"
          :disable="!hasMoreBundles || fetchingMoreBundles"
          @load="(idx, done) => $emit('load-more-bundles', idx, done)"
        >
          <q-list separator dense>
            <q-item
              v-for="bnd in bundles"
              :key="bnd.id"
              clickable
              :active="activeView === 'bundle' && selectedBundleId === bnd.id"
              active-class="tf-ar-bills__row--active"
              class="tf-ar-bills__bundle-row"
              @click="$emit('select-bundle', bnd.id)"
            >
              <q-item-section class="tf-ar-bills__tree-label">
                <q-item-label class="row items-center no-wrap tf-ar-bills__tree-line">
                  <q-icon name="ph ph-package" size="14px" class="tf-ar-bills__muted shrink-0" />
                  <span class="font-mono text-caption text-weight-medium shrink-0">
                    {{ bnd.bundle_no }}
                  </span>
                  <span
                    v-if="bnd.title && bnd.title !== bnd.bundle_no"
                    class="text-caption tf-ar-bills__muted ellipsis col min-width-0"
                  >
                    · {{ bnd.title }}
                  </span>
                  <span v-else class="col" />
                  <TfStatusBadge
                    class="shrink-0"
                    :status="bnd.status"
                    :label="bnd.status"
                  />
                </q-item-label>
                <q-item-label caption class="row items-center no-wrap tf-ar-bills__tree-bill-meta q-mt-xs">
                  <span class="tf-ar-bills__meta-pill font-mono shrink-0">
                    {{ `${bnd.bill_count} bill${bnd.bill_count === 1 ? '' : 's'}` }}
                  </span>
                  <span
                    v-if="bnd.due_amount > 0"
                    class="tf-ar-bills__kpi-pill tf-ar-bills__kpi-pill--due tf-ar-bills__kpi-pill--sm font-mono shrink-0"
                  >
                    Due {{ bnd.due_amount.toFixed(0) }}
                  </span>
                  <span class="tf-ar-bills__tree-amount font-mono text-caption">
                    {{ bnd.currency_code }} {{ bnd.total_amount.toFixed(0) }}
                  </span>
                </q-item-label>
              </q-item-section>
            </q-item>
          </q-list>
          <template #loading>
            <div class="row justify-center q-py-xs">
              <q-spinner-dots color="primary" size="20px" />
            </div>
          </template>
        </q-infinite-scroll>
      </div>
      <TfEmptyState
        v-else
        icon="ph ph-paperclip"
        title="No bundles yet"
        message="Click &quot;New bundle&quot; above to group AR bills and create cargo bills."
        class="q-pa-md"
      />
    </q-card>

    <!-- STORE ORDERS SECTION (Store Orders & Billing tab) -->
    <q-card v-else flat bordered class="col min-h-0 column no-wrap">
      <div class="row items-center justify-between q-px-sm q-py-xs tf-ar-bills__section-header">
        <div class="row items-center q-gutter-xs">
          <q-icon name="ph ph-storefront" size="16px" />
          <span class="text-subtitle2">Store Orders</span>
          <span class="text-caption tf-ar-bills__muted">({{ totalStoreOrderCount }})</span>
        </div>
      </div>
      <div class="row items-center q-px-sm q-pb-xs q-gutter-xs no-wrap tf-ar-bills__filter-bar">
        <button
          v-for="opt in storeOrderFilterOptions"
          :key="opt.value"
          type="button"
          class="tf-ar-bills__filter-btn"
          :class="{ 'tf-ar-bills__filter-btn--active': storeOrderFilter === opt.value }"
          :data-test="`store-order-filter-${opt.value}`"
          @click="$emit('update:storeOrderFilter', opt.value)"
        >
          {{ opt.label }}
        </button>
      </div>
      <q-separator />
      <TfSkeletonRows
        v-if="storeOrdersLoading"
        :rows="5"
        :cols="1"
        class="q-pa-xs"
      />
      <div v-else-if="ordersByStore.length > 0" class="col overflow-auto">
        <q-infinite-scroll
          :offset="120"
          :disable="!hasMoreStoreOrders || fetchingMoreStoreOrders"
          @load="(idx, done) => $emit('load-more-store-orders', idx, done)"
        >
          <q-list class="tf-ar-bills__tree q-py-xs">
            <div
              v-for="store in ordersByStore"
              :key="store.storeHost"
              class="tf-ar-bills__tree-store"
            >
              <!-- LEVEL 1: STORE -->
              <q-item
                clickable
                dense
                class="tf-ar-bills__tree-store-row"
                @click="$emit('toggle-store', store.storeHost)"
              >
                <q-item-section side class="tf-ar-bills__tree-caret">
                  <q-icon
                    :name="collapsedStores[store.storeHost] ? 'ph ph-caret-right' : 'ph ph-caret-down'"
                    size="14px"
                  />
                </q-item-section>
                <q-item-section class="tf-ar-bills__tree-label">
                  <q-item-label class="row items-center no-wrap tf-ar-bills__tree-line">
                    <span class="text-weight-medium ellipsis col min-width-0">
                      {{ store.storeHost }}
                    </span>
                    <span class="text-caption tf-ar-bills__muted shrink-0 q-pl-xs font-mono">
                      {{ store.orders.length }}
                    </span>
                  </q-item-label>
                </q-item-section>
              </q-item>

              <!-- LEVEL 2: ORDERS UNDER STORE -->
              <div v-show="!collapsedStores[store.storeHost]" class="tf-ar-bills__tree-children">
                <div
                  v-for="grp in store.orders"
                  :key="grp.key"
                  class="tf-ar-bills__tree-order"
                >
                  <q-item
                    clickable
                    dense
                    :active="activeView === 'order' && selectedOrderKey === grp.key"
                    active-class="tf-ar-bills__row--active"
                    class="tf-ar-bills__tree-order-row"
                    @click="$emit('select-order', grp.key)"
                  >
                    <q-item-section
                      side
                      class="tf-ar-bills__tree-caret"
                      @click.stop="grp.bills.length > 0 && $emit('toggle-order', grp.key)"
                    >
                      <q-icon
                        v-if="grp.bills.length > 0"
                        :name="collapsedOrders[grp.key] ? 'ph ph-caret-right' : 'ph ph-caret-down'"
                        size="14px"
                      />
                      <span v-else class="tf-ar-bills__tree-caret-spacer" />
                    </q-item-section>
                    <q-item-section class="tf-ar-bills__tree-label">
                      <q-item-label class="row items-center no-wrap tf-ar-bills__tree-line">
                        <q-icon
                          name="ph ph-shopping-bag"
                          size="14px"
                          class="tf-ar-bills__muted shrink-0"
                        />
                        <span
                          class="font-mono text-caption text-weight-medium ellipsis col min-width-0"
                          :class="grp.orderNo === 'NO_ORDER' ? 'tf-ar-bills__warn-text' : ''"
                        >
                          {{ grp.orderNo === 'NO_ORDER' ? 'No Order #' : `#${grp.orderNo}` }}
                        </span>
                        <TfStatusBadge
                          v-if="
                            grp.bills.length > 0 &&
                            collapsedOrders[grp.key] &&
                            uniqueBillStatuses(grp.bills)[0]
                          "
                          class="shrink-0"
                          :status="uniqueBillStatuses(grp.bills)[0]"
                          :label="uniqueBillStatuses(grp.bills)[0]"
                        />
                        <span
                          v-if="selectableLinesForGroup(grp).length > 0"
                          class="tf-ar-bills__ready-chip shrink-0 font-mono"
                        >
                          {{ `${selectableLinesForGroup(grp).length} ready` }}
                        </span>
                      </q-item-label>
                    </q-item-section>
                  </q-item>

                  <!-- LEVEL 3: BILLS UNDER ORDER -->
                  <div
                    v-if="grp.bills.length > 0 && !collapsedOrders[grp.key]"
                    class="tf-ar-bills__tree-bills"
                  >
                    <q-item
                      v-for="b in grp.bills"
                      :key="b.bill_id"
                      clickable
                      dense
                      :active="activeView === 'bill' && selectedBillId === b.bill_id"
                      active-class="tf-ar-bills__row--active"
                      class="tf-ar-bills__tree-bill-row"
                      @click="$emit('select-bill', b.bill_id, grp.key)"
                    >
                      <q-item-section class="tf-ar-bills__tree-label">
                        <q-item-label class="row items-center no-wrap tf-ar-bills__tree-line">
                          <q-icon
                            name="ph ph-receipt"
                            size="14px"
                            class="tf-ar-bills__muted shrink-0"
                          />
                          <span class="font-mono text-caption text-weight-medium ellipsis col min-width-0">
                            {{ b.invoice_no || `#${b.bill_id}` }}
                          </span>
                        </q-item-label>
                        <q-item-label caption class="row items-center no-wrap tf-ar-bills__tree-bill-meta q-mt-xs">
                          <TfStatusBadge
                            class="shrink-0"
                            :status="b.status"
                            :label="b.status"
                          />
                          <span
                            v-if="b.pp_is_group_charges_bill"
                            class="text-caption tf-ar-bills__muted shrink-0"
                          >
                            Shipping &amp; Tax
                          </span>
                          <span class="tf-ar-bills__tree-amount font-mono text-caption">
                            {{ b.total_amount.toFixed(0) }} BDT
                          </span>
                        </q-item-label>
                        <q-item-label
                          v-if="b.bundles.length > 0"
                          caption
                          class="row items-center wrap tf-ar-bills__tree-bill-bundles q-mt-xs"
                        >
                          <button
                            v-for="bnd in b.bundles"
                            :key="bnd.bundle_id"
                            type="button"
                            data-test="store-order-bill-bundle-chip"
                            class="cursor-pointer font-mono tf-ar-bills__bundle-chip"
                            @click.stop="$emit('select-bundle', bnd.bundle_id)"
                          >
                            <q-icon name="ph ph-package" size="12px" />
                            <span>{{ bnd.bundle_no || `#${bnd.bundle_id}` }}</span>
                            <q-icon name="ph ph-arrow-up-right" size="11px" />
                            <q-tooltip>Open bundle {{ bnd.bundle_no || `#${bnd.bundle_id}` }}</q-tooltip>
                          </button>
                        </q-item-label>
                      </q-item-section>
                    </q-item>
                  </div>
                </div>
              </div>
            </div>
          </q-list>
          <template #loading>
            <div class="row justify-center q-py-sm">
              <q-spinner-dots color="primary" size="24px" />
            </div>
          </template>
        </q-infinite-scroll>
      </div>
      <TfEmptyState
        v-else
        icon="ph ph-package"
        title="No store orders"
        message="No local-warehouse items or AR bills found for this customer."
        class="q-pa-md"
      />
    </q-card>
  </div>
</template>

<script setup lang="ts">
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import type { KernelBillBundleListItem } from 'src/modules/finance/submodules/bills_pays/repositories/billBundleRepository';
import type { PpArStoreOrderGroupFilter } from '../../composables/usePpArBillsPageQuery';
import {
  selectableLinesForGroup,
  uniqueBillStatuses,
  type ArBillsStoreNode,
} from './arBillsTypes';

defineProps<{
  workspaceTab: string | number;
  activeView: 'order' | 'bundle' | 'bill' | null;
  canCreateBundle: boolean;
  bundles: KernelBillBundleListItem[];
  bundlesLoading: boolean;
  hasMoreBundles: boolean;
  fetchingMoreBundles: boolean;
  selectedBundleId: number | null;
  totalStoreOrderCount: number;
  storeOrderFilter: PpArStoreOrderGroupFilter;
  storeOrderFilterOptions: ReadonlyArray<{ value: PpArStoreOrderGroupFilter; label: string }>;
  storeOrdersLoading: boolean;
  ordersByStore: ArBillsStoreNode[];
  hasMoreStoreOrders: boolean;
  fetchingMoreStoreOrders: boolean;
  collapsedStores: Record<string, boolean>;
  collapsedOrders: Record<string, boolean>;
  selectedOrderKey: string | null;
  selectedBillId: number | null;
}>();

defineEmits<{
  (e: 'create-bundle'): void;
  (e: 'select-bundle', bundleId: number): void;
  (e: 'load-more-bundles', index: number, done: (stop?: boolean) => void): void;
  (e: 'update:storeOrderFilter', value: PpArStoreOrderGroupFilter): void;
  (e: 'load-more-store-orders', index: number, done: (stop?: boolean) => void): void;
  (e: 'toggle-store', storeHost: string): void;
  (e: 'toggle-order', orderKey: string): void;
  (e: 'select-order', orderKey: string): void;
  (e: 'select-bill', billId: number, orderKey: string): void;
}>();
</script>
