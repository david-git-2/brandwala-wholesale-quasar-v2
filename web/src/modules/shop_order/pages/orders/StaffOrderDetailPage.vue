<template>
  <q-page
    :class="isCatalogShop && currentOrder
      ? 'staff-order-detail-page staff-order-detail-page--catalog column no-wrap'
      : 'q-pa-md staff-order-detail-page'"
    :style="isCatalogShop && currentOrder ? 'height: calc(100vh - 55px); overflow: hidden' : undefined"
  >
    <!-- Loading Skeleton -->
    <StaffOrderDetailSkeleton v-if="isLoading" :variant="skeletonVariant" />

    <!-- Error State -->
    <div v-else-if="isError" class="column items-center justify-center q-pa-xl text-center">
      <q-icon name="ph ph-warning-circle" size="48px" color="negative" class="q-mb-sm" />
      <div class="text-h6 text-grey-8">{{ error?.message || 'Failed to load order details.' }}</div>
      <q-btn flat color="primary" label="Go Back to Orders" class="q-mt-md" @click="goBack" />
    </div>

    <template v-else-if="currentOrder">
      <!-- VENDOR CATALOG S1 — PBC V2 layout -->
      <template v-if="isCatalogShop">
        <div class="staff-order-catalog-top shrink-0 bg-white border-bottom shadow-xs q-px-md q-py-xs">
          <CatalogOrderWorkflowBar
            :order="currentOrder"
            :items="orderItems"
            :is-loading="isLoading"
            :visible-columns="catalogVisibleColumns"
            :can-download-excel="canDownloadCatalogExcel"
            :can-fill-wts-excel="hasWtsProducts"
            :can-copy-to-pbc="true"
            :copying-to-pbc="isCopyingCatalogToPbc"
            @copy-to-pbc="handleCopyCatalogToPbc"
            :updating="isCatalogWorkflowUpdating"
            :target-status="catalogTargetUpdatingStatus"
            :is-refreshing="isReloadingOrder"
            @update:visible-columns="onCatalogVisibleColumnsUpdate"
            @download-excel="handleCatalogDownloadExcel"
            @fill-wts-excel="openWtsFilePicker"
            @refresh="reloadOrderDetails"
            @open-settings="openCatalogSettings"
            @open-bulk-paste="openCatalogBulkPaste"
            @open-comments="orderCommentsOpen = true"
            @update-status="onCatalogWorkflowStatusClick"
          />
        </div>

        <CatalogOrderItemsTable
          ref="catalogItemsTableRef"
          class="col overflow-hidden"
          :order="currentOrder"
          :items="orderItems"
          :currency-symbol="currencySymbol"
          :buy-currency-symbol="buyCurrencySymbol"
          :visible-columns="catalogVisibleColumns"
          :can-delete-lines="canDeleteOrderLines"
          v-model:selected-line-ids="selectedOrderLineIds"
          @update:visible-columns="onCatalogVisibleColumnsUpdate"
          @update-item="handleUpdateCatalogOrderItem"
          @table-scroll="updateCatalogScrollbar"
          @load-more-items="loadMoreOrderItems"
          @remove-selected-lines="confirmRemoveSelectedOrderLines"
        />

        <div class="staff-order-catalog-footer shrink-0 bg-white border-top shadow-xs">
          <CatalogOrderStaffActions
            variant="footer"
            :status="currentOrder.status"
            :is-primary-loading="isCatalogPrimaryLoading"
            :primary-disabled="catalogPrimaryDisabled"
            :primary-disabled-reason="catalogPrimaryDisabledReason"
            @primary-action="handleCatalogPrimaryAction"
          >
            <div class="excel-scrollbar-wrapper row items-center no-wrap">
              <button type="button" class="excel-scroll-arrow-btn" @click="scrollCatalogTableByStep(-150)">
                <q-icon name="ph ph-caret-left" size="13px" />
              </button>
              <div
                ref="catalogScrollTrackRef"
                class="excel-scroll-track cursor-pointer"
                @click="onCatalogScrollTrackClick"
              >
                <div
                  class="excel-scroll-thumb"
                  :style="{ width: catalogScrollThumbWidth + '%', left: catalogScrollThumbLeft + '%' }"
                  @mousedown="startCatalogScrollThumbDrag"
                />
              </div>
              <button type="button" class="excel-scroll-arrow-btn" @click="scrollCatalogTableByStep(150)">
                <q-icon name="ph ph-caret-right" size="13px" />
              </button>
            </div>
          </CatalogOrderStaffActions>
        </div>

        <CatalogOrderBulkPastePanel
          ref="catalogBulkPasteRef"
          :order="currentOrder"
          :items="orderItems"
          :load-all-items-for-paste="loadAllOrderItemsForBulkPaste"
          :save-updates="saveCatalogBulkPasteUpdates"
        />
      </template>

      <!-- OTHER SHOP TYPES (Dropship/Fixed) -->
      <div v-else class="q-gutter-y-md">
        <template v-if="isResellDiscountReview">
          <DropshipResellDiscountReviewPanel
            :order="currentOrder"
            :items="orderItems"
            :currency-symbol="currencySymbol"
            @confirmed="onResellDiscountReviewComplete"
            @cancelled="onResellDiscountReviewComplete"
          />

          <div class="row q-col-gutter-lg">
            <div class="col-xs-12 col-md-6">
              <StaffOrderSummaryCard
                :order="currentOrder"
                :order-items="orderItems"
                :currency-symbol="currencySymbol"
                :is-updating-charges="false"
                read-only
              />
            </div>
            <div class="col-xs-12 col-md-6">
              <StaffOrderShippingCard :order="currentOrder" read-only />
            </div>
          </div>
        </template>

        <template v-else>
          <StaffOrderHeader
            :order="currentOrder"
            :can-fulfill="canFulfill"
            :is-processing-dropship="isProcessingDropship"
            @add-to-dropship="addToDropshipDesk"
          />

          <StaffOrderStatusWorkflow
            :order="currentOrder"
            :workflow-statuses="workflowStatuses"
            :changing-status="isUpdatingStatus"
            :target-updating-status="targetUpdatingStatus"
            @change-status="changeOrderStatus"
          />

          <div class="row justify-end">
            <q-btn
              outline
              no-caps
              color="primary"
              icon="ph ph-chat-circle-dots"
              label="Comments"
              @click="orderCommentsOpen = true"
            />
          </div>

          <div class="row q-col-gutter-lg">
            <div class="col-xs-12 col-md-8" style="min-width: 0">
              <StaffOrderItemsList
                :order="currentOrder"
                :order-items="orderItems"
                :currency-symbol="currencySymbol"
                :can-action="canAction"
                :can-fulfill="canFulfill"
                :can-delete-lines="canDeleteOrderLines"
                v-model:selected-line-ids="selectedOrderLineIds"
                :is-removing-lines="isRemovingOrderLines"
                :is-deleting-order="isDeletingOrder"
                :is-submitting-pricing="isSubmittingPricing"
                :is-confirming-order="isConfirmingOrder"
                :is-placing-procurement="isPlacingProcurement"
                @delete-order="confirmDeleteOrder"
                @submit-pricing="handleSubmitStaffPricing"
                @confirm-order="handleConfirmOrder"
                @place-procurement="handlePlaceForProcurement"
                @remove-selected-lines="confirmRemoveSelectedOrderLines"
              />
            </div>

            <div class="col-xs-12 col-md-4">
              <div class="column q-gutter-md">
                <StaffOrderSummaryCard
                  :order="currentOrder"
                  :order-items="orderItems"
                  :currency-symbol="currencySymbol"
                  :is-updating-charges="isUpdatingCharges"
                  @update-charges="handleUpdateCharges"
                />
                <StaffOrderShippingCard :order="currentOrder" />
              </div>
            </div>
          </div>
        </template>
      </div>
    </template>

    <div
      v-else
      class="column items-center justify-center q-pa-xl text-center"
    >
      <q-icon name="ph ph-package" size="48px" color="grey-5" class="q-mb-sm" />
      <div class="text-h6 text-grey-7">Order not found</div>
      <q-btn flat color="primary" label="Go Back to Orders" class="q-mt-md" @click="goBack" />
    </div>

    <!-- Catalog Customer Backlog Drawer -->
    <StaffOrderRecordCommentsDialog
      v-if="currentOrder"
      v-model="orderCommentsOpen"
      :order-id="currentOrder.id"
    />

    <CatalogBacklogDrawer
      v-if="currentOrder && currentOrder.profile_id"
      v-model="showBacklogDrawer"
      :tenant-id="currentOrder.tenant_id"
      :profile-id="currentOrder.profile_id"
    />

    <CatalogOrderSettingsDialog
      v-if="currentOrder"
      v-model="showCatalogSettingsDialog"
      :order="currentOrder"
      :items="orderItems"
      :initial-tab="catalogSettingsInitialTab"
      :saving-rates="isSavingRates"
      :item-count="catalogSummarySnapshot.itemCount"
      :buy-currency-symbol="catalogSummarySnapshot.buyCurrencySymbol"
      :sell-currency-symbol="catalogSummarySnapshot.sellCurrencySymbol"
      :conversion-rate="catalogSummarySnapshot.conversionRate"
      :cargo-rate="catalogSummarySnapshot.cargoRate"
      :totals="catalogSummarySnapshot.totals"
      :show-cancel="currentOrder.status !== 'delivered' && currentOrder.status !== 'cancelled'"
      :is-deleting="isCancellingCatalogOrder"
      :can-download-excel="canDownloadCatalogExcel"
      :bills-parent-tenant-id="billsParentTenantId"
      :hidden-from-customer-saving="isUpdatingHiddenFromCustomer"
      :creating-bill="createKernelDraftBillMutation.isPending.value"
      @download-excel="handleCatalogDownloadExcel"
      @update-hidden-from-customer="onCatalogHiddenFromCustomerChange"
      @cancel-order="onCatalogSettingsCancelOrder"
      @open-bill="onOpenBillFromDrawer"
      @create-bill="onCreateBillFromDrawer"
      @save-rates="handleSaveRates"
      @change-rates="handleChangeRates"
    />

    <CatalogOrderStatusOverrideDialog
      v-if="currentOrder"
      v-model="showStatusOverrideDialog"
      :order="currentOrder"
      :loading="isUpdatingStatus || isCancellingCatalogOrder || isCancellingDropshipOrder"
      @apply="handleStatusOverride"
    />

    <DropshipOrderCancelDialog
      v-if="currentOrder && isCatalogShop"
      v-model="showCatalogCancelDialog"
      mode="catalog"
      :order-id="currentOrder.id"
      :order-no="currentOrder.order_no"
      @cancelled="onCatalogOrderCancelled"
    />

    <DropshipOrderCancelDialog
      v-if="currentOrder && currentOrder.shop_type_snapshot === 'dropship'"
      v-model="showDropshipCancelDialog"
      mode="dropship"
      :order-id="currentOrder.id"
      :order-no="currentOrder.order_no"
      @cancelled="onDropshipOrderCancelled"
    />

    <input
      ref="wtsFileInputRef"
      type="file"
      accept=".xlsx,.csv"
      class="hidden"
      @change="handleWtsFileSelected"
    />

    <WtsOrderExcelReportDialog
      v-model="wtsReportDialogOpen"
      :report="wtsReportData"
      @download-report="downloadWtsReportExcel"
    />
  </q-page>
</template>

<script setup lang="ts">
import { ref, computed, watch, onMounted, onUnmounted, unref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useQuasar } from 'quasar';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useShopOrderDetailQuery } from '../../composables/useShopOrderDetailQuery';
import { shopOrderQueryKeys } from '../../shared/queryKeys/shopOrderQueryKeys';
import { useMutation, useQueryClient } from '@tanstack/vue-query';
import {
  useUpdateOrderStatusMutation,
  useSubmitStaffPricingMutation,
  useConfirmShopOrderMutation,
  usePlaceOrderForProcurementMutation,
  useUpdateOrderChargesMutation,
  useDeleteShopOrderMutation,
  useCancelDropshipOrderMutation,
  useCancelShopOrderMutation,
  useProcessDropshipOrderMutation,
} from '../../composables/useShopOrderMutations';
import {
  useSaveCatalogRatesMutation,
  useUpdateShopOrderHiddenFromCustomerMutation,
  useUpdateCatalogOrderItemMutation,
  useBulkUpdateCatalogOrderItemsMutation,
  useStaffPriceCatalogOrderMutation,
  useStaffFinalizeCatalogPricesMutation,
  useStaffStartCatalogProcurementMutation,
  useStaffSetCatalogDeliveredQtyMutation,
  useStaffCloseCatalogProcurementMutation,
  useStaffSetCatalogOrderedQtyMutation,
} from '../../composables/useCatalogOrderMutations';
import { useCatalogOrderExcelDownload } from '../../composables/useCatalogOrderExcelDownload';
import { useCopyCatalogOrderToPbcMutation } from '../../submodules/product_based_costing/composables/useProductBasedCostingFileMutations';
import {
  fetchWtsProductIds,
  useWtsOrderExcelFill,
} from '../../composables/useWtsOrderExcelFill';
import {
  calculateItemFirstOfferPrice,
  calculateItemFinalOfferPrice,
  getFirstOfferUnitAmount,
  getFinalOfferUnitAmount,
} from '../../utils/catalogPricingUtils';
import {
  resolveCatalogPurchaseCurrencySymbol,
  resolveCatalogSellCurrencySymbol,
} from '../../utils/resolveCatalogOrderCurrency';
import {
  isCatalogFirstOfferLocked,
  isCatalogOfferPriceLocked,
  isCatalogStaffQuantityEditable,
  getStaffCatalogPrimaryAction,
  getStaffCatalogPrimaryActionTargetStatus,
  getCatalogWorkflowStatusConfirmation,
  normalizeCatalogOrderStatus,
  type StaffCatalogPrimaryAction,
} from '../../utils/catalogOrderStatus';
import type { CatalogBulkPasteUpdate } from '../../composables/useCatalogOrderBulkPaste';
import { shopOrderRepository } from '../../repositories/shopOrderRepository';
import { useShopOrderStore } from '../../stores/shopOrderStore';

import StaffOrderHeader from '../../components/StaffOrderHeader.vue';
import StaffOrderStatusWorkflow from '../../components/StaffOrderStatusWorkflow.vue';
import StaffOrderItemsList from '../../components/StaffOrderItemsList.vue';
import StaffOrderSummaryCard from '../../components/StaffOrderSummaryCard.vue';
import StaffOrderShippingCard from '../../components/StaffOrderShippingCard.vue';
import StaffOrderDetailSkeleton from '../../components/StaffOrderDetailSkeleton.vue';
import DropshipResellDiscountReviewPanel from '../../components/DropshipResellDiscountReviewPanel.vue';

import CatalogOrderWorkflowBar from '../../components/CatalogOrderWorkflowBar.vue';
import CatalogOrderBulkPastePanel from '../../components/CatalogOrderBulkPastePanel.vue';
import CatalogOrderItemsTable from '../../components/CatalogOrderItemsTable.vue';
import CatalogOrderStaffActions from '../../components/CatalogOrderStaffActions.vue';
import CatalogOrderStatusOverrideDialog from '../../components/CatalogOrderStatusOverrideDialog.vue';
import CatalogOrderSettingsDialog, {
  type CatalogOrderSettingsTab,
} from '../../components/CatalogOrderSettingsDialog.vue';
import CatalogBacklogDrawer from '../../components/CatalogBacklogDrawer.vue';
import WtsOrderExcelReportDialog from '../../components/WtsOrderExcelReportDialog.vue';
import StaffOrderRecordCommentsDialog from 'src/modules/comments/components/StaffOrderRecordCommentsDialog.vue';
import DropshipOrderCancelDialog from '../../components/DropshipOrderCancelDialog.vue';
import type { ShopOrderBillListItem } from '../../types/shopOrderBillList';
import { useMembershipColumnPreference } from 'src/modules/tenant/submodules/membership/composables/useMembershipColumnPreference';
import {
  handleApiFailure,
  parseSupabaseError,
  showErrorNotification,
  showSuccessNotification,
} from 'src/utils/appFeedback';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const shopOrderStore = useShopOrderStore();
const { t } = useI18n();
const $q = useQuasar();
const { downloadCatalogOrderExcel } = useCatalogOrderExcelDownload();
const { mutateAsync: copyCatalogOrderToPbc, isPending: isCopyingCatalogToPbc } =
  useCopyCatalogOrderToPbcMutation();
const {
  reportDialogOpen: wtsReportDialogOpen,
  reportData: wtsReportData,
  processWtsOrderFile,
  downloadReportExcel: downloadWtsReportExcel,
} = useWtsOrderExcelFill();

const orderId = computed(() => Number(route.params.id || 0));

const skeletonVariant = computed<'catalog' | 'dropship'>(() => {
  const state = history.state as { shopTypeSnapshot?: string } | null;
  return state?.shopTypeSnapshot === 'vendor_catalog' ? 'catalog' : 'dropship';
});

const { data: orderDetailsData, isLoading, isError, error, refetch, isFetching, hasNextItemsPage, isFetchingNextItemsPage, fetchNextItemsPage } =
  useShopOrderDetailQuery(orderId);
const queryClient = useQueryClient();

const isReloadingOrder = computed(
  () => isFetching.value && !!orderDetailsData.value && !isLoading.value,
);

const currentOrder = computed(() => orderDetailsData.value?.order || null);

const isCatalogShop = computed(
  () => currentOrder.value?.shop_type_snapshot === 'vendor_catalog',
);

const isResellDiscountReview = computed(
  () =>
    currentOrder.value?.shop_type_snapshot === 'dropship' &&
    currentOrder.value?.status === 'resell_discount_requested',
);

const onResellDiscountReviewComplete = () => {
  void refetch();
};

const billsParentTenantId = computed(
  () => authStore.selectedTenant?.parent_id ?? authStore.tenantId ?? null,
);

const reloadOrderDetails = async () => {
  await refetch();
  const parentId = billsParentTenantId.value;
  if (parentId != null && orderId.value > 0) {
    await queryClient.invalidateQueries({
      queryKey: shopOrderQueryKeys.billsForShopOrder(parentId, orderId.value),
    });
    if (shopOrderStore.orderBillBundlesOrderId === orderId.value) {
      await shopOrderStore.fetchOrderBillDetailBundles(parentId, orderId.value);
    }
  }
};

const loadMoreOrderItems = async () => {
  if (!hasNextItemsPage.value || isFetchingNextItemsPage.value) return;
  await fetchNextItemsPage();
};

const onOpenBillFromDrawer = (_bill: ShopOrderBillListItem) => {
  if (!orderId.value) return;
  showCatalogSettingsDialog.value = false;
  void router.push({
    name: 'app-shop-order-create-bill-page',
    params: { id: String(orderId.value) },
    query: { bill: String(_bill.id) },
  });
};

const createKernelDraftBillMutation = useMutation({
  mutationFn: async () => {
    const order = currentOrder.value;
    const deskTenantId = authStore.tenantId;
    if (!order || deskTenantId == null) {
      throw new Error('Order or tenant context is missing');
    }
    return shopOrderRepository.createShopOrderKernelDraftBill(deskTenantId, order);
  },
  onSuccess: async (res) => {
    if (!res.success || res.bill_id == null) {
      const msg =
        res.error === 'order billing profile is required'
          ? t('shop_admin.catalog_create_bill_no_profile', 'Billing profile is required on this order.')
          : (res.error ?? 'Failed to create bill');
      showErrorNotification(msg);
      return;
    }
    showSuccessNotification(
      t('shop_admin.catalog_create_bill_success', {
        no: res.invoice_no ?? res.bill_id,
      }),
    );
    await reloadOrderDetails();
  },
  onError: (err) => {
    showErrorNotification(parseSupabaseError(err, 'Failed to create bill'));
  },
});

const onCreateBillFromDrawer = () => {
  if (!orderId.value || createKernelDraftBillMutation.isPending.value) return;
  if (!currentOrder.value?.profile_id) {
    showErrorNotification(
      t('shop_admin.catalog_create_bill_no_profile', 'Billing profile is required on this order.'),
    );
    return;
  }
  createKernelDraftBillMutation.mutate();
};

const { mutate: updateOrderStatus, isPending: isUpdatingStatus } = useUpdateOrderStatusMutation();
const { mutate: submitStaffPricing, isPending: isSubmittingPricing } = useSubmitStaffPricingMutation();
const { mutate: confirmShopOrder, isPending: isConfirmingOrder } = useConfirmShopOrderMutation();
const { mutate: placeOrderForProcurement, isPending: isPlacingProcurement } = usePlaceOrderForProcurementMutation();
const { mutate: updateOrderCharges, isPending: isUpdatingCharges } = useUpdateOrderChargesMutation();
const { mutate: deleteShopOrder, isPending: isDeletingOrder } = useDeleteShopOrderMutation();
const { mutate: cancelCatalogShopOrder, isPending: isCancellingCatalogOrder } =
  useCancelShopOrderMutation();
const { mutate: cancelDropshipShopOrder, isPending: isCancellingDropshipOrder } =
  useCancelDropshipOrderMutation();
const { mutate: processDropshipOrder, isPending: isProcessingDropship } = useProcessDropshipOrderMutation();

// Catalog Specific Mutations
const { mutate: saveCatalogRates, isPending: isSavingRates } = useSaveCatalogRatesMutation();
const { mutate: updateHiddenFromCustomer, isPending: isUpdatingHiddenFromCustomer } =
  useUpdateShopOrderHiddenFromCustomerMutation();

const onCatalogHiddenFromCustomerChange = (hidden: boolean) => {
  if (!currentOrder.value) return;
  updateHiddenFromCustomer({
    tenantId: currentOrder.value.tenant_id,
    orderId: currentOrder.value.id,
    hiddenFromCustomer: hidden,
  });
};
const { mutate: updateCatalogOrderItem } = useUpdateCatalogOrderItemMutation();
const { mutateAsync: bulkUpdateCatalogOrderItems } = useBulkUpdateCatalogOrderItemsMutation();
const { mutate: staffPriceCatalog, isPending: isStaffPricingCatalog } = useStaffPriceCatalogOrderMutation();
const { mutate: staffFinalizeCatalog, isPending: isStaffFinalizingCatalog } =
  useStaffFinalizeCatalogPricesMutation();
const { mutate: staffStartProcurement, isPending: isStaffStartingProcurement } =
  useStaffStartCatalogProcurementMutation();
const { mutate: staffSetDeliveredQty, isPending: isStaffMarkingDelivered } =
  useStaffSetCatalogDeliveredQtyMutation();
const { mutate: staffCloseCatalogProcurement, isPending: isStaffClosingCatalog } =
  useStaffCloseCatalogProcurementMutation();
const { mutate: staffMarkDispatch, isPending: isStaffMarkingDispatch } =
  useStaffSetCatalogOrderedQtyMutation();

const catalogTargetUpdatingStatus = ref<string | null>(null);

const isCatalogWorkflowUpdating = computed(
  () =>
    isUpdatingStatus.value ||
    isCatalogPrimaryLoading.value ||
    isStaffMarkingDispatch.value,
);

const handleUpdateCatalogOrderItem = ({
  itemId,
  productId,
  payload,
}: {
  itemId: number;
  productId: number | null;
  payload: any;
}) => {
  if (!orderId.value) return;

  let nextPayload = payload ?? {};
  const orderStatus = currentOrder.value?.status;
  if (isCatalogOfferPriceLocked(orderStatus)) {
    const {
      staff_offer_amount: _staff,
      final_price_amount: _final,
      is_first_offer_manual: _firstManual,
      is_final_offer_manual: _finalManual,
      ...rest
    } = nextPayload;
    nextPayload = rest;
  }
  if (isCatalogFirstOfferLocked(orderStatus)) {
    const {
      cost_price_amount: _cost,
      staff_offer_amount: _staff,
      is_first_offer_manual: _manual,
      ...rest
    } = nextPayload;
    nextPayload = rest;
  }
  if (!isCatalogStaffQuantityEditable(orderStatus)) {
    const {
      quantity: _qty,
      confirmed_quantity: _confirmedQty,
      ...rest
    } = nextPayload;
    nextPayload = rest;
  }
  if (!Object.keys(nextPayload).length) return;

  updateCatalogOrderItem({
    tenantId: authStore.tenantId,
    orderId: orderId.value,
    itemId,
    productId,
    payload: nextPayload,
  });
};

const showBacklogDrawer = ref(false);
const orderCommentsOpen = ref(false);
const showStatusOverrideDialog = ref(false);
const showCatalogCancelDialog = ref(false);
const showDropshipCancelDialog = ref(false);
const showCatalogSettingsDialog = ref(false);
const catalogSettingsInitialTab = ref<CatalogOrderSettingsTab>('summary');
const catalogBulkPasteRef = ref<InstanceType<typeof CatalogOrderBulkPastePanel> | null>(null);

function openCatalogSettings(tab: CatalogOrderSettingsTab = 'summary') {
  catalogSettingsInitialTab.value = tab;
  showCatalogSettingsDialog.value = true;
}

const openCatalogBulkPaste = () => {
  catalogBulkPasteRef.value?.openBulkPasteDialog('all');
};

const saveCatalogBulkPasteUpdates = async (updates: CatalogBulkPasteUpdate[]) => {
  const tenantId = authStore.tenantId;
  if (!tenantId || !orderId.value) {
    throw new Error('Tenant context required.');
  }
  await bulkUpdateCatalogOrderItems({
    tenantId,
    orderId: orderId.value,
    updates,
  });
};

const loadAllOrderItemsForBulkPaste = async () => {
  const tenantId = authStore.tenantId;
  if (!tenantId || !orderId.value) {
    throw new Error('Tenant context required.');
  }
  const { items } = await shopOrderRepository.getShopOrderById(tenantId, orderId.value);
  return items;
};

const targetUpdatingStatus = ref<string | null>(null);
const orderItems = ref<any[]>([]);

const canDownloadCatalogExcel = computed(() => orderItems.value.length > 0);
const hasWtsProducts = ref(false);
const wtsFileInputRef = ref<HTMLInputElement | null>(null);
const checkedWtsOrderKey = ref('');

watch(
  [isCatalogShop, () => currentOrder.value?.id ?? 0, () => orderItems.value.map((i) => i.product_id).join(',')],
  async ([catalog, oid, productIdsKey]) => {
    if (!catalog || !oid || !productIdsKey) {
      hasWtsProducts.value = false;
      checkedWtsOrderKey.value = '';
      return;
    }
    const key = `${oid}:${productIdsKey}`;
    if (key === checkedWtsOrderKey.value) return;
    checkedWtsOrderKey.value = key;
    try {
      const wtsIds = await fetchWtsProductIds(orderItems.value.map((i) => i.product_id));
      if (checkedWtsOrderKey.value === key) {
        hasWtsProducts.value = wtsIds.size > 0;
      }
    } catch {
      if (checkedWtsOrderKey.value === key) {
        hasWtsProducts.value = false;
      }
    }
  },
  { immediate: true },
);

const ensureAllCatalogItemsLoaded = async () => {
  while (hasNextItemsPage.value) {
    await fetchNextItemsPage();
  }
};

function openWtsFilePicker() {
  if (!wtsFileInputRef.value) return;
  wtsFileInputRef.value.value = '';
  wtsFileInputRef.value.click();
}

function handleWtsFileSelected(event: Event) {
  const input = event.target as HTMLInputElement | null;
  const file = input?.files?.[0];
  if (!file) return;
  void processWtsOrderFile(
    $q,
    file,
    currentOrder.value,
    () => orderItems.value,
    ensureAllCatalogItemsLoaded,
  );
}

function handleCatalogDownloadExcel(payload: { includeImages: boolean }) {
  void downloadCatalogOrderExcel($q, currentOrder.value, orderItems.value, {
    includeImages: payload.includeImages,
  });
}

function handleCopyCatalogToPbc() {
  const order = currentOrder.value;
  if (!order || !orderItems.value.length) return;

  const orderLabel = order.order_no?.trim() || order.name?.trim() || `#${order.id}`;

  $q.dialog({
    title: 'Copy to PBC',
    html: true,
    message: [
      `Create a new product-based costing file from order <b>${orderLabel}</b>.`,
      '',
      'Each copied line will use:',
      '• Quantity: 1',
      '• Product weight: from this order',
      '• Package weight: from this order',
      '• Prices: from this order',
    ].join('<br>'),
    persistent: true,
    ok: {
      label: 'Copy',
      color: 'primary',
      unelevated: true,
    },
    cancel: {
      label: t('shop_admin.cancel'),
      flat: true,
    },
  }).onOk(() => {
    void runCopyCatalogToPbc();
  });
}

async function runCopyCatalogToPbc() {
  const order = currentOrder.value;
  if (!order || !orderItems.value.length) return;

  try {
    await ensureAllCatalogItemsLoaded();
    const { copiedFileId } = await copyCatalogOrderToPbc({
      order,
      items: orderItems.value,
    });
    await router.push({
      name: 'product-based-costing-file-details-page',
      params: {
        tenantSlug: route.params.tenantSlug,
        id: copiedFileId,
      },
    });
  } catch {
    // mutation shows dialog
  }
}

const catalogAllColumnNames = [
  'sl',
  'image',
  'name',
  'brand',
  'note',
  'code_barcode_id',
  'qty_customer',
  'purchase_price_unit',
  'purchase_price_total',
  'product_weight_gm',
  'package_weight_gm',
  'total_weight_gm',
  'cargo_rate',
  'cargo_cost_unit_purchase',
  'landed_cost_unit_purchase',
  'landed_cost_row_purchase',
  'landed_cost_unit_sell',
  'landed_cost_row_sell',
  'first_offer_unit',
  'first_offer_row',
  'first_offer_margin',
  'counter_offer_unit',
  'counter_offer_row',
  'counter_offer_margin',
  'final_offer_unit',
  'final_offer_row',
  'final_offer_margin',
  'status',
];

const catalogAlwaysVisibleColumns = ['sl', 'image', 'name', 'status'];

const catalogDefaultVisibleColumns = [
  'sl',
  'image',
  'name',
  'brand',
  'qty_customer',
  'code_barcode_id',
  'purchase_price_unit',
  'purchase_price_total',
  'total_weight_gm',
  'cargo_cost_unit_purchase',
  'landed_cost_unit_purchase',
  'landed_cost_unit_sell',
  'landed_cost_row_sell',
  'first_offer_unit',
  'first_offer_row',
  'first_offer_margin',
  'counter_offer_unit',
  'counter_offer_row',
  'counter_offer_margin',
  'final_offer_unit',
  'final_offer_row',
  'final_offer_margin',
  'status',
];

const { visibleColumns: rawCatalogVisibleColumns } = useMembershipColumnPreference({
  preferenceKey: 'ui.shopOrder.staffCatalogVisibleColumns',
  allColumnNames: catalogAllColumnNames,
  alwaysVisibleColumns: catalogAlwaysVisibleColumns,
  defaultVisibleColumns: catalogDefaultVisibleColumns,
});

const catalogOrderStatus = computed(() =>
  normalizeCatalogOrderStatus(currentOrder.value?.status),
);

const catalogVisibleColumns = computed<string[]>({
  get: () => {
    if (catalogOrderStatus.value === 'priced') {
      const hiddenInPriced = [
        'counter_offer_unit',
        'counter_offer_row',
        'counter_offer_margin',
        'final_offer_unit',
        'final_offer_row',
        'final_offer_margin',
      ];
      return rawCatalogVisibleColumns.value.filter((col) => !hiddenInPriced.includes(col));
    }
    return rawCatalogVisibleColumns.value;
  },
  set: (val: string[]) => {
    rawCatalogVisibleColumns.value = val;
  },
});

const catalogRatesParams = computed(() => ({
  conversion_rate: currentOrder.value?.conversion_rate,
  cargo_rate: currentOrder.value?.cargo_rate,
  first_offer_rate: currentOrder.value?.first_offer_rate ?? currentOrder.value?.profit_rate,
  final_offer_rate: currentOrder.value?.final_offer_rate,
  profit_rate: currentOrder.value?.profit_rate,
  profit_basis: currentOrder.value?.profit_basis,
}));

const isCatalogPrimaryLoading = computed(
  () =>
    isStaffPricingCatalog.value ||
    isStaffFinalizingCatalog.value ||
    isStaffStartingProcurement.value ||
    isStaffMarkingDelivered.value ||
    isStaffClosingCatalog.value,
);

const catalogPrimaryDisabled = computed(() => {
  const action = getStaffCatalogPrimaryAction(currentOrder.value?.status);
  if (!action || !orderItems.value.length) return true;
  if (action === 'send_first_offer') {
    return !orderItems.value.every(
      (item) =>
        getFirstOfferUnitAmount(
          item,
          catalogRatesParams.value,
          currentOrder.value?.package_weight_kg,
        ) > 0,
    );
  }
  if (action === 'send_final_offer') {
    return !orderItems.value.every(
      (item) =>
        getFinalOfferUnitAmount(
          item,
          catalogRatesParams.value,
          currentOrder.value?.package_weight_kg,
        ) > 0,
    );
  }
  return false;
});

const catalogPrimaryDisabledReason = computed(() => {
  const action = getStaffCatalogPrimaryAction(currentOrder.value?.status);
  if (action === 'send_first_offer' && catalogPrimaryDisabled.value) {
    return 'Complete costing and first-offer prices for all lines';
  }
  if (action === 'send_final_offer' && catalogPrimaryDisabled.value) {
    return 'Set final offer prices for all lines';
  }
  return '';
});

const sendFirstOfferConfirmMessage = computed(() =>
  currentOrder.value?.is_negotiable_snapshot
    ? t('shop_admin.send_first_offer_confirm_negotiable')
    : t('shop_admin.send_first_offer_confirm_accept_only'),
);

function buildStaffOfferPayload() {
  return orderItems.value.map((item) => ({
    id: item.id,
    staff_offer_amount: getFirstOfferUnitAmount(
      item,
      catalogRatesParams.value,
      currentOrder.value?.package_weight_kg,
    ),
    staff_offer_currency_id:
      item.staff_offer_currency_id ||
      item.unit_sell_price_currency_id ||
      item.unit_list_price_currency_id,
    is_first_offer_manual: item.is_first_offer_manual,
    weight_kg: item.weight_kg,
    product_weight_gm: item.product_weight_gm,
    package_weight_gm: item.package_weight_gm,
  }));
}

function buildFinalOfferPayload() {
  return orderItems.value.map((item) => ({
    id: item.id,
    final_offer_amount: getFinalOfferUnitAmount(
      item,
      catalogRatesParams.value,
      currentOrder.value?.package_weight_kg,
    ),
    final_offer_currency_id:
      item.staff_offer_currency_id ||
      item.unit_sell_price_currency_id ||
      item.unit_list_price_currency_id,
  }));
}

const isCatalogOrFixedShopOrder = computed(() => {
  const st = currentOrder.value?.shop_type_snapshot;
  return st === 'vendor_catalog' || st === 'fixed_price';
});

const onCatalogOrderCancelled = () => {
  void reloadOrderDetails();
};

const onDropshipOrderCancelled = () => {
  void reloadOrderDetails();
};

const handleStatusOverride = ({
  status,
  reason,
}: {
  status: string;
  reason: string;
}) => {
  if (!orderId.value) return;
  const normalized = normalizeCatalogOrderStatus(status);
  if (normalized === 'cancelled' && isCatalogOrFixedShopOrder.value) {
    cancelCatalogShopOrder(
      { orderId: orderId.value, reason: reason.trim() || null },
      {
        onSuccess: () => {
          showStatusOverrideDialog.value = false;
        },
      },
    );
    return;
  }
  if (normalized === 'cancelled' && currentOrder.value?.shop_type_snapshot === 'dropship') {
    cancelDropshipShopOrder(
      { orderId: orderId.value, reason: reason.trim() || null },
      {
        onSuccess: () => {
          showStatusOverrideDialog.value = false;
        },
      },
    );
    return;
  }
  updateOrderStatus(
    { orderId: orderId.value, status },
    {
      onSuccess: () => {
        showStatusOverrideDialog.value = false;
        $q.notify({
          type: 'info',
          message: `Status overridden to ${status}. ${reason}`,
        });
      },
    },
  );
};

const confirmCatalogWorkflowStatusChange = (
  currentStatus: string,
  nextStatus: string,
): Promise<boolean> =>
  new Promise((resolve) => {
    const conf = getCatalogWorkflowStatusConfirmation(currentStatus, nextStatus, {
      orderNo: currentOrder.value?.order_no,
      isNegotiable: !!currentOrder.value?.is_negotiable_snapshot,
      firstOfferConfirmMessage: sendFirstOfferConfirmMessage.value,
    });
    $q.dialog({
      title: conf.title,
      message: conf.message,
      cancel: { label: 'Cancel', flat: true, color: 'grey-7' },
      ok: {
        label: conf.okLabel,
        color: conf.okColor ?? 'primary',
        unelevated: true,
      },
      persistent: true,
    })
      .onOk(() => resolve(true))
      .onCancel(() => resolve(false))
      .onDismiss(() => resolve(false));
  });

const executeCatalogWorkflowStatusChange = async (normalizedNext: string, rawNext: string) => {
  if (!orderId.value || !currentOrder.value) return;

  catalogTargetUpdatingStatus.value = normalizedNext;

  const current = normalizeCatalogOrderStatus(currentOrder.value.status);

  if (normalizedNext === 'cancelled') {
    catalogTargetUpdatingStatus.value = null;
    showCatalogCancelDialog.value = true;
    return;
  }

  if (normalizedNext === 'dispatch' && current === 'procuring') {
    staffMarkDispatch(
      { orderId: orderId.value, items: [] },
      { onSettled: () => { catalogTargetUpdatingStatus.value = null; } },
    );
    return;
  }

  const primaryAction = getStaffCatalogPrimaryAction(currentOrder.value.status);
  const primaryTarget = primaryAction
    ? normalizeCatalogOrderStatus(getStaffCatalogPrimaryActionTargetStatus(primaryAction))
    : null;

  if (primaryAction && primaryTarget === normalizedNext) {
    await runCatalogPrimaryActionMutation(primaryAction, () => {
      catalogTargetUpdatingStatus.value = null;
    });
    return;
  }

  if (normalizedNext === 'delivered') {
    staffSetDeliveredQty(
      { orderId: orderId.value },
      { onSettled: () => { catalogTargetUpdatingStatus.value = null; } },
    );
    return;
  }

  if (normalizedNext === 'closed') {
    staffCloseCatalogProcurement(orderId.value, {
      onSettled: () => { catalogTargetUpdatingStatus.value = null; },
    });
    return;
  }

  if (normalizedNext === 'procuring') {
    staffStartProcurement(orderId.value, {
      onSettled: () => { catalogTargetUpdatingStatus.value = null; },
    });
    return;
  }

  if (normalizedNext === 'priced') {
    staffPriceCatalog(
      {
        orderId: orderId.value,
        items: buildStaffOfferPayload(),
        profitBasis: currentOrder.value?.profit_basis,
      },
      { onSettled: () => { catalogTargetUpdatingStatus.value = null; } },
    );
    return;
  }

  if (normalizedNext === 'final_offered') {
    staffFinalizeCatalog(
      {
        orderId: orderId.value,
        items: buildFinalOfferPayload(),
      },
      { onSettled: () => { catalogTargetUpdatingStatus.value = null; } },
    );
    return;
  }

  updateOrderStatus(
    { orderId: orderId.value, status: rawNext },
    { onSettled: () => { catalogTargetUpdatingStatus.value = null; } },
  );
};

const runCatalogPrimaryActionMutation = (
  action: StaffCatalogPrimaryAction,
  onSettled?: () => void,
) => {
  if (!orderId.value || !currentOrder.value) return;

  const settled = { onSettled: () => onSettled?.() };

  switch (action) {
    case 'send_first_offer':
      staffPriceCatalog(
        {
          orderId: orderId.value,
          items: buildStaffOfferPayload(),
          profitBasis: currentOrder.value.profit_basis,
        },
        settled,
      );
      break;
    case 'send_final_offer':
      staffFinalizeCatalog(
        {
          orderId: orderId.value,
          items: buildFinalOfferPayload(),
        },
        settled,
      );
      break;
    case 'start_procurement':
      staffStartProcurement(orderId.value, settled);
      break;
    case 'mark_delivered':
      staffSetDeliveredQty({ orderId: orderId.value }, settled);
      break;
    case 'mark_closed':
      staffCloseCatalogProcurement(orderId.value, settled);
      break;
  }
};

const handleCatalogPrimaryAction = async (action: StaffCatalogPrimaryAction) => {
  if (!orderId.value || !currentOrder.value) return;
  const target = normalizeCatalogOrderStatus(getStaffCatalogPrimaryActionTargetStatus(action));
  const ok = await confirmCatalogWorkflowStatusChange(currentOrder.value.status, target);
  if (!ok) return;
  await executeCatalogWorkflowStatusChange(target, target);
};

const onCatalogWorkflowStatusClick = async (nextStatus: string) => {
  if (!orderId.value || !currentOrder.value) return;
  const normalized = normalizeCatalogOrderStatus(nextStatus);
  const current = normalizeCatalogOrderStatus(currentOrder.value.status);
  if (current === normalized || isCatalogWorkflowUpdating.value) return;

  if (current === 'cancelled' && normalized !== 'cancelled') {
    showStatusOverrideDialog.value = true;
    return;
  }

  const ok = await confirmCatalogWorkflowStatusChange(currentOrder.value.status, normalized);
  if (!ok) return;

  await executeCatalogWorkflowStatusChange(normalized, nextStatus);
};

const onCatalogVisibleColumnsUpdate = (columns: string[]) => {
  catalogVisibleColumns.value = columns;
};

watch(
  orderItems,
  (items) => {
    const valid = new Set(items.map((i: { id: number }) => i.id));
    const next = selectedOrderLineIds.value.filter((id) => valid.has(id));
    if (next.length !== selectedOrderLineIds.value.length) {
      selectedOrderLineIds.value = next;
    }
  },
  { deep: true },
);

watch(
  () => orderDetailsData.value,
  (newData) => {
    if (!newData) return;
    const fetchedItems = newData.items || [];
    const currentItemsMap = new Map(orderItems.value.map((i) => [i.id, i]));

    const next = fetchedItems.map((item: any) => {
      const local = currentItemsMap.get(item.id);
      const res = { ...item };
      if (local?.is_first_offer_manual) {
        res.staff_offer_amount = local.staff_offer_amount;
        res.is_first_offer_manual = true;
      }
      if (local?.is_final_offer_manual) {
        res.final_price_amount = local.final_price_amount;
        res.is_final_offer_manual = true;
      }
      return res;
    });

    const unchanged =
      next.length === orderItems.value.length &&
      next.every((item, idx) => {
        const prev = orderItems.value[idx];
        if (!prev || prev.id !== item.id) return false;
        if (prev.updated_at !== item.updated_at) return false;
        if (prev.is_first_offer_manual || prev.is_final_offer_manual) return false;
        return true;
      });
    if (!unchanged) {
      orderItems.value = next;
    }
  },
  { immediate: true },
);

const workflowStatuses = computed(() => {
  if (currentOrder.value?.shop_type_snapshot === 'dropship') {
    return [
      'submitted',
      'resell_discount_requested',
      'confirmed',
      'processing',
      'ready_for_pickup',
      'shipped',
      'delivered',
      'returned',
      'payment_received',
    ];
  }
  return [
    'draft',
    'submitted',
    'negotiating',
    'priced',
    'confirmed',
    'placed',
    'fulfilled',
  ];
});

const currencySymbol = computed(() => resolveCatalogSellCurrencySymbol(currentOrder.value));

const buyCurrencySymbol = computed(() =>
  resolveCatalogPurchaseCurrencySymbol(currentOrder.value, orderItems.value),
);

const canAction = computed(() => {
  const o = currentOrder.value;
  return !!(o && (o.status === 'submitted' || o.status === 'negotiating' || o.status === 'priced'));
});

const canFulfill = computed(() => {
  const o = currentOrder.value;
  if (!o || o.status !== 'confirmed') return false;
  return o.shop_type_snapshot === 'vendor_catalog';
});

const selectedOrderLineIds = ref<number[]>([]);
const isRemovingOrderLines = ref(false);

/** Match `delete_shop_order_items_for_staff` RPC — lines editable through procurement / pre-ship processing only */
const ORDER_STATUSES_ALLOW_DELETE_LINES: readonly string[] = [
  'draft',
  'submitted',
  'costing_pending',
  'negotiating',
  'priced',
  'countered',
  'final_offered',
  'confirmed',
  'placed',
  'procuring',
  'processing',
];

const canDeleteOrderLines = computed(() => {
  const o = currentOrder.value;
  if (!o) return false;
  if (orderItems.value.length <= 1) return false;
  return ORDER_STATUSES_ALLOW_DELETE_LINES.includes(String(o.status));
});

const confirmRemoveSelectedOrderLines = () => {
  const ids = [...selectedOrderLineIds.value];
  if (!ids.length) return;
  const total = orderItems.value.length;
  if (ids.length >= total) {
    $q.notify({ type: 'warning', message: t('shop_admin.cannot_remove_last_line') });
    return;
  }
  $q.dialog({
    title: t('shop_admin.remove_customer_order_items_title'),
    message: t('shop_admin.delete_order_lines_confirm', { count: ids.length }),
    persistent: true,
    ok: {
      label: t('shop_admin.delete'),
      color: 'negative',
      flat: true,
    },
    cancel: {
      label: t('shop_admin.cancel'),
      flat: true,
    },
  }).onOk(async () => {
    isRemovingOrderLines.value = true;
    try {
      if (!orderId.value) return;
      await shopOrderRepository.deleteShopOrderItemsForStaff(orderId.value, ids);
      showSuccessNotification(t('shop_admin.order_lines_removed'));
      selectedOrderLineIds.value = [];
      await reloadOrderDetails();
    } catch (e: unknown) {
      handleApiFailure(
        { success: false },
        e instanceof Error ? e.message : 'Failed to remove lines',
      );
    } finally {
      isRemovingOrderLines.value = false;
    }
  });
};

const changeOrderStatus = (newStatus: string) => {
  if (!orderId.value || !currentOrder.value) return;
  if (currentOrder.value.status === newStatus) return;

  if (newStatus === 'cancelled' && currentOrder.value.shop_type_snapshot === 'dropship') {
    showDropshipCancelDialog.value = true;
    return;
  }

  targetUpdatingStatus.value = newStatus;
  updateOrderStatus(
    { orderId: orderId.value, status: newStatus },
    {
      onSettled: () => {
        targetUpdatingStatus.value = null;
      },
    },
  );
};

const recalculateOffers = (rates: {
  conversion_rate: number | null;
  cargo_rate: number | null;
  profit_rate: number | null;
  first_offer_rate?: number | null;
  final_offer_rate?: number | null;
  profit_basis: 'purchase' | 'total_cost';
}) => {
  const offerPriceLocked = isCatalogOfferPriceLocked(currentOrder.value?.status);
  if (offerPriceLocked) return;
  orderItems.value.forEach((item) => {
    if (!item.is_first_offer_manual) {
      item.staff_offer_amount = calculateItemFirstOfferPrice(
        item,
        {
          conversion_rate: rates.conversion_rate ?? currentOrder.value?.conversion_rate,
          cargo_rate: rates.cargo_rate ?? currentOrder.value?.cargo_rate,
          first_offer_rate: rates.first_offer_rate ?? rates.profit_rate ?? currentOrder.value?.first_offer_rate ?? currentOrder.value?.profit_rate,
          profit_basis: rates.profit_basis ?? currentOrder.value?.profit_basis,
        },
        currentOrder.value?.package_weight_kg,
      );
    }
    if (!item.is_final_offer_manual) {
      if (rates.final_offer_rate != null && rates.final_offer_rate > 0) {
        item.final_price_amount = calculateItemFinalOfferPrice(
          item,
          {
            conversion_rate: rates.conversion_rate ?? currentOrder.value?.conversion_rate,
            cargo_rate: rates.cargo_rate ?? currentOrder.value?.cargo_rate,
            final_offer_rate: rates.final_offer_rate,
            first_offer_rate: rates.first_offer_rate ?? rates.profit_rate ?? currentOrder.value?.first_offer_rate ?? currentOrder.value?.profit_rate,
            profit_basis: rates.profit_basis ?? currentOrder.value?.profit_basis,
          },
          currentOrder.value?.package_weight_kg,
        );
      } else {
        item.final_price_amount = item.staff_offer_amount;
      }
    }
  });
};

const handleChangeRates = (payload: {
  conversion_rate: number | null;
  cargo_rate: number | null;
  profit_rate: number | null;
  first_offer_rate: number | null;
  final_offer_rate: number | null;
  profit_basis: 'purchase' | 'total_cost';
}) => {
  recalculateOffers(payload);
};

const handleSaveRates = (payload: {
  conversion_rate: number | null;
  cargo_rate: number | null;
  profit_rate: number | null;
  first_offer_rate: number | null;
  final_offer_rate: number | null;
  profit_basis: 'purchase' | 'total_cost';
}) => {
  if (!orderId.value) return;
  recalculateOffers(payload);
  saveCatalogRates({ orderId: orderId.value, payload });
};

const handlePlaceForProcurement = () => {
  if (orderId.value) {
    placeOrderForProcurement(orderId.value);
  }
};

const addToDropshipDesk = () => {
  if (orderId.value) {
    processDropshipOrder(orderId.value);
  }
};

const confirmDeleteOrder = () => {
  $q.dialog({
    title: t('shop_admin.delete_order'),
    message: t(
      'shop_admin.delete_cancelled_order_confirm',
      'This cancelled order will be permanently removed. This cannot be undone.',
    ),
    persistent: true,
    ok: {
      label: t('shop_admin.delete'),
      color: 'negative',
      flat: true,
    },
    cancel: {
      label: t('shop_admin.cancel'),
      flat: true,
    },
  }).onOk(() => {
    if (orderId.value) {
      deleteShopOrder(orderId.value, {
        onSuccess: () => {
          void router.push({
            name: 'app-shop-orders-page',
            params: { tenantSlug: route.params.tenantSlug },
          });
        },
      });
    }
  });
};

const handleSubmitStaffPricing = () => {
  if (!orderId.value || !currentOrder.value) return;
  const payload = orderItems.value.map((item) => ({
    id: item.id,
    staff_offer_amount: Number(item.staff_offer_amount || 0),
    staff_offer_currency_id:
      item.staff_offer_currency_id ||
      item.unit_sell_price_currency_id ||
      item.unit_list_price_currency_id,
  }));

  const isInitialSubmission = currentOrder.value.status === 'submitted';
  submitStaffPricing({
    orderId: orderId.value,
    items: payload,
    isInitialSubmission,
  });
};

const handleConfirmOrder = () => {
  if (orderId.value) {
    confirmShopOrder(orderId.value);
  }
};

const handleUpdateCharges = ({ payload, closeDialog }: { payload: any; closeDialog: () => void }) => {
  if (!orderId.value) return;
  updateOrderCharges(
    { orderId: orderId.value, payload },
    {
      onSuccess: () => {
        closeDialog();
      },
    },
  );
};

const goBack = () => {
  const slug = route.params.tenantSlug;
  const tenantSlug = typeof slug === 'string' && slug ? `/${slug}` : '';
  void router.push(`${tenantSlug}/app/shop/orders`);
};

const catalogItemsTableRef = ref<InstanceType<typeof CatalogOrderItemsTable> | null>(null);

const EMPTY_CATALOG_TOTALS = {
  totalQuantity: 0,
  totalWeightGm: 0,
  grandTotalPurchasePrice: 0,
  grandTotalCargoPurchase: 0,
  grandTotalLandedPurchase: 0,
  grandTotalLandedSell: 0,
  grandTotalFirstOffer: 0,
  overallFirstOfferMargin: 0,
  grandTotalCounterOffer: 0,
  overallCounterOfferMargin: 0,
  grandTotalFinalOffer: 0,
  overallFinalOfferMargin: 0,
};

const readCatalogTableField = <T,>(v: T | { value: T } | undefined, fallback: T): T => {
  if (v === undefined || v === null) return fallback;
  if (typeof v === 'object' && 'value' in (v as object)) return (v as { value: T }).value;
  return v as T;
};

const catalogSummarySnapshot = computed(() => {
  // Re-run when line items or order rates change (table expose alone does not always invalidate parent).
  void orderItems.value;
  void currentOrder.value?.conversion_rate;
  void currentOrder.value?.cargo_rate;
  void currentOrder.value?.package_weight_kg;

  const table = catalogItemsTableRef.value as {
    itemCount?: number | { value: number };
    buyCurrency?: string | { value: string };
    sellCurrency?: string | { value: string };
    FX?: number | { value: number };
    cargoRate?: number | { value: number };
    summaryTotals?: typeof EMPTY_CATALOG_TOTALS | { value: typeof EMPTY_CATALOG_TOTALS };
  } | null;

  return {
    itemCount: Number(readCatalogTableField(table?.itemCount, 0)),
    buyCurrencySymbol: buyCurrencySymbol.value,
    sellCurrencySymbol: currencySymbol.value,
    conversionRate: Number(readCatalogTableField(table?.FX, 0)),
    cargoRate: Number(readCatalogTableField(table?.cargoRate, 0)),
    totals: readCatalogTableField(table?.summaryTotals, EMPTY_CATALOG_TOTALS),
  };
});

function onCatalogSettingsCancelOrder() {
  showCatalogSettingsDialog.value = false;
  showCatalogCancelDialog.value = true;
}
const catalogScrollTrackRef = ref<HTMLElement | null>(null);
const catalogScrollThumbWidth = ref(30);
const catalogScrollThumbLeft = ref(0);

const getCatalogTableScrollEl = (): HTMLElement | null =>
  catalogItemsTableRef.value?.tableScrollContainerRef ?? null;

const updateCatalogScrollbar = () => {
  const el = getCatalogTableScrollEl();
  if (!el) return;
  const maxScrollLeft = el.scrollWidth - el.clientWidth;
  if (maxScrollLeft <= 0) {
    catalogScrollThumbWidth.value = 100;
    catalogScrollThumbLeft.value = 0;
    return;
  }
  const ratio = el.clientWidth / el.scrollWidth;
  const thumbWidthPct = Math.max(15, Math.min(80, ratio * 100));
  catalogScrollThumbWidth.value = thumbWidthPct;
  const scrollFraction = el.scrollLeft / maxScrollLeft;
  catalogScrollThumbLeft.value = scrollFraction * (100 - thumbWidthPct);
};

const scrollCatalogTableByStep = (delta: number) => {
  getCatalogTableScrollEl()?.scrollBy({ left: delta, behavior: 'smooth' });
};

const onCatalogScrollTrackClick = (e: MouseEvent) => {
  const table = getCatalogTableScrollEl();
  const track = catalogScrollTrackRef.value;
  if (!table || !track) return;
  const rect = track.getBoundingClientRect();
  const fraction = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
  const maxScrollLeft = table.scrollWidth - table.clientWidth;
  table.scrollTo({ left: fraction * maxScrollLeft, behavior: 'smooth' });
};

const startCatalogScrollThumbDrag = (e: MouseEvent) => {
  e.preventDefault();
  e.stopPropagation();
  const table = getCatalogTableScrollEl();
  const track = catalogScrollTrackRef.value;
  if (!table || !track) return;

  const startX = e.clientX;
  const startScrollLeft = table.scrollLeft;
  const trackRect = track.getBoundingClientRect();
  const availableTrackWidth = trackRect.width * (1 - catalogScrollThumbWidth.value / 100);
  const maxScrollLeft = table.scrollWidth - table.clientWidth;

  const onMouseMove = (moveEvent: MouseEvent) => {
    if (availableTrackWidth <= 0) return;
    const deltaScroll = ((moveEvent.clientX - startX) / availableTrackWidth) * maxScrollLeft;
    table.scrollLeft = Math.max(0, Math.min(maxScrollLeft, startScrollLeft + deltaScroll));
    updateCatalogScrollbar();
  };

  const onMouseUp = () => {
    window.removeEventListener('mousemove', onMouseMove);
    window.removeEventListener('mouseup', onMouseUp);
  };

  window.addEventListener('mousemove', onMouseMove);
  window.addEventListener('mouseup', onMouseUp);
};

watch(
  () => [orderItems.value.length, catalogVisibleColumns.value],
  () => {
    requestAnimationFrame(updateCatalogScrollbar);
  },
);

onMounted(() => {
  window.addEventListener('resize', updateCatalogScrollbar);
  requestAnimationFrame(updateCatalogScrollbar);
});

onUnmounted(() => {
  window.removeEventListener('resize', updateCatalogScrollbar);
});
</script>

<script lang="ts">
export default {
  name: 'StaffOrderDetailPage',
};
</script>

<style scoped>
.staff-order-detail-page {
  padding-bottom: 88px;
}

.staff-order-detail-page--catalog {
  padding-bottom: 0;
}

.border-bottom {
  border-bottom: 1px solid rgba(0, 0, 0, 0.08);
}

.border-top {
  border-top: 1px solid rgba(0, 0, 0, 0.08);
}

.excel-scrollbar-wrapper {
  width: min(420px, 100%);
  gap: 4px;
}

.excel-scroll-track {
  position: relative;
  flex: 1;
  height: 10px;
  background: #e2e8f0;
  border-radius: 999px;
  overflow: hidden;
}

.excel-scroll-thumb {
  position: absolute;
  top: 0;
  height: 100%;
  background: #64748b;
  border-radius: 999px;
  cursor: grab;
}

.excel-scroll-arrow-btn {
  border: none;
  background: transparent;
  color: #64748b;
  cursor: pointer;
  padding: 2px 4px;
  border-radius: 4px;
}

.excel-scroll-arrow-btn:hover {
  background: var(--tf-hover-bg);
  color: #334155;
}
</style>
