<script setup lang="ts">
import { computed, nextTick, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import DropshipOrderConfirmedInvoicePaper from '../../components/DropshipOrderConfirmedInvoicePaper.vue';
import DropshipOrderItemStockPickDialog from '../../components/DropshipOrderItemStockPickDialog.vue';
import DropshipAddGiftItemDialog from '../../components/DropshipAddGiftItemDialog.vue';
import DropshipOrderCancelDialog from '../../components/DropshipOrderCancelDialog.vue';
import { useDropshipOrderDetailV2Query } from '../../composables/useDropshipOrderDetailV2Query';
import { useDropshipCourierOptions } from '../../composables/useDropshipCourierOptions';
import { useDropshipOrderProcessingDesk } from '../../composables/useDropshipOrderProcessingDesk';
import { useDropshipOrderStatusRedirect } from '../../composables/useDropshipOrderStatusRedirect';
import { shopOrderRepository } from '../../repositories/shopOrderRepository';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useDropshipProcessingFulfillmentDraft } from '../../composables/useDropshipProcessingFulfillmentDraft';
import { applyDropshipOrderDetailV2ToCache } from '../../utils/dropshipOrderDetailV2CacheUtils';
import { isDropshipLineResolved } from '../../utils/dropshipInvoiceFulfillment';
import {
  createEmptyDropshipInvoiceSummary,
  type DropshipInvoiceSummaryState,
} from '../../utils/dropshipInvoiceSummary';
import type {
  DropshipInvoiceCourierState,
  DropshipInvoicePickupState,
} from '../../utils/dropshipInvoiceFulfillment';
import type { ShopOrderItem } from '../../types';
import {
  requestConfirmation,
  showErrorNotification,
  showSuccessNotification,
  parseSupabaseError,
} from 'src/utils/appFeedback';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const tenantSlug = computed(() =>
  typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : null,
);
const orderId = computed(() => Number(route.params.id || 0));

const orderDetailQuery = useDropshipOrderDetailV2Query({ tenantSlug, orderId });

const order = computed(() => orderDetailQuery.data.value?.order ?? null);
const serverOrderItems = computed(() => orderDetailQuery.data.value?.items ?? []);

const fulfillmentDraft = useDropshipProcessingFulfillmentDraft(serverOrderItems);
const {
  displayOrderItems,
  hasFulfillmentDraftChanges,
  draftPicksForItem,
  addDraftPick,
  removeDraftPick,
  markDraftUnavailable,
  clearDraftUnavailable,
  discardFulfillmentDraft,
  getFulfillmentCommitPayload,
  markFulfillmentCommitted,
  resetFromServerItems,
} = fulfillmentDraft;

const orderItems = displayOrderItems;

const totalDeliveredQtyLocal = computed(() =>
  orderItems.value.reduce((sum, item) => sum + Number(item.confirmed_quantity ?? 0), 0),
);

const allLinesResolvedLocalFromDraft = computed(() => {
  const lines = orderItems.value.filter((item) => item.quantity > 0);
  return lines.length > 0 && lines.every((item) => isDropshipLineResolved(item));
});

const summaryForm = ref<DropshipInvoiceSummaryState>(createEmptyDropshipInvoiceSummary());

const { couriers, courierOptions } = useDropshipCourierOptions({
  tenantSlug,
  orderTenantId: computed(() => order.value?.tenant_id),
});

const pickupForm = reactive<DropshipInvoicePickupState>({
  pickup_location_id: null,
  sender_name: '',
  pickup_phone: '',
  pickup_address: '',
});

const courierForm = reactive<DropshipInvoiceCourierState>({
  courier_service_id: null,
  courier_awb_number: '',
  tracking_url: '',
  allow_open_box: false,
  cod_charge: 0,
});

const formReady = ref(false);
const pickDialogOpen = ref(false);
const giftDialogOpen = ref(false);
const cancelDialogOpen = ref(false);
const pickTargetItem = ref<ShopOrderItem | null>(null);
const actionLoading = ref(false);

const canMarkReadyForPickup = computed(
  () => orderDetailQuery.data.value?.permissions.can_mark_ready_for_pickup ?? false,
);
const canCancelOrder = computed(
  () => orderDetailQuery.data.value?.permissions.can_cancel_order ?? false,
);
const allLinesResolved = allLinesResolvedLocalFromDraft;
const totalDeliveredQty = totalDeliveredQtyLocal;

const isLoading = computed(() => orderDetailQuery.isLoading.value);
const loadError = computed(() => orderDetailQuery.error.value);

const processingDesk = useDropshipOrderProcessingDesk({
  tenantSlug,
  orderId,
  order,
  orderItems,
  summaryForm,
  pickupForm,
  courierForm,
  couriers,
  canMarkReadyForPickup,
  allLinesResolved,
  totalDeliveredQty,
  formReady,
  refetchOrderDetail: () => orderDetailQuery.refetch(),
  hasFulfillmentDraftChanges,
  getFulfillmentCommitPayload,
  markFulfillmentCommitted,
  discardFulfillmentDraft,
  onReadyForPickupCommitted: (raw) => {
    const tenantId = authStore.tenantId ?? 0;
    if (tenantId <= 0) return;
    const detail = applyDropshipOrderDetailV2ToCache(tenantId, orderId.value, raw);
    resetFromServerItems(detail.items);
  },
});

const {
  saving,
  advancingStatus,
  hasUnsavedDeskChanges,
  pickupLocationOptions,
  pendingLineNames,
  hasCourier,
  hasPickupLocation,
  allLinesResolvedLocal,
  canAdvanceToReadyForPickup,
  readyForPickupBlockReason,
  showNothingToShipBanner,
  advanceToReadyForPickup,
  onPickupLocationSelect,
  invalidateDetail,
  confirmDiscardUnsavedChanges,
  syncPersistedSnapshot,
} = processingDesk;

watch(
  () => orderDetailQuery.data.value,
  async (detail, previous) => {
    if (!detail) {
      formReady.value = false;
      return;
    }

    const sameOrder = previous?.order.id === detail.order.id;
    if (
      sameOrder &&
      formReady.value &&
      (hasUnsavedDeskChanges.value || hasFulfillmentDraftChanges.value)
    ) {
      return;
    }

    formReady.value = false;
    resetFromServerItems(detail.items);
    summaryForm.value = { ...detail.summary };
    Object.assign(pickupForm, detail.fulfillment.pickup);
    Object.assign(courierForm, detail.fulfillment.courier);
    await nextTick();
    formReady.value = true;
    syncPersistedSnapshot();
  },
  { immediate: true },
);

useDropshipOrderStatusRedirect({
  expectedView: 'processing',
  status: computed(() => order.value?.status ?? null),
  orderId,
  tenantSlug,
  enabled: computed(() => !isLoading.value && !!order.value),
});

const selectedCourier = computed(() =>
  couriers.value.find((courier) => courier.id === courierForm.courier_service_id),
);

const deliveryZoneLabel = computed(
  () =>
    orderDetailQuery.data.value?.computed.delivery_zone_label ??
    (order.value?.shipping_district?.trim().toLowerCase() === 'dhaka' ? 'Inside Dhaka' : 'Outside Dhaka'),
);

const onCourierChange = () => {
  const courier = selectedCourier.value;
  if (!courier) return;

  courierForm.allow_open_box = courier.open_box_default_allowed;

  if (courier.tracking_url_template && courierForm.courier_awb_number.trim()) {
    courierForm.tracking_url = courier.tracking_url_template.replace(
      '{awb}',
      courierForm.courier_awb_number.trim(),
    );
  }
};

const openPickDialog = (itemId: number) => {
  pickTargetItem.value = orderItems.value.find((item) => item.id === itemId) ?? null;
  pickDialogOpen.value = true;
};

const onMarkUnavailableFromPickDialog = async () => {
  const itemId = pickTargetItem.value?.id;
  if (itemId == null) return;
  const confirmed = await requestConfirmation(
    'Mark this line unavailable? Delivered qty will be 0. Saved when you mark ready for pickup.',
    'Mark unavailable',
    'Mark unavailable',
  );
  if (!confirmed) return;
  markDraftUnavailable(itemId);
  pickDialogOpen.value = false;
};

const repickLine = (itemId: number) => {
  clearDraftUnavailable(itemId);
  openPickDialog(itemId);
};

const onDraftAdd = (payload: { row: import('../../repositories/shopOrderRepository').OrderItemPickStockRow; quantity: number }) => {
  const itemId = pickTargetItem.value?.id;
  if (itemId == null) return;
  addDraftPick(itemId, payload.row, payload.quantity);
};

const onDraftRemove = (pickId: number) => {
  const itemId = pickTargetItem.value?.id;
  if (itemId == null) return;
  removeDraftPick(itemId, pickId);
};

const removePick = (pickId: number, itemId: number) => {
  removeDraftPick(itemId, pickId);
};

const onOrderCancelled = async () => {
  const ok = await confirmDiscardUnsavedChanges();
  if (!ok) return;
  void router.push({ name: 'app-shop-dropship-orders-page' });
};

const autoGiftsSkipped = computed(() => {
  const skipped = order.value?.auto_gifts_apply_result?.skipped;
  return Array.isArray(skipped) ? skipped : [];
});

const removeGift = async (itemId: number) => {
  actionLoading.value = true;
  try {
    const res = await shopOrderRepository.removeDropshipOrderGiftItem(itemId);
    if (!res.success) throw new Error(res.error || 'Failed to remove gift');
    showSuccessNotification('Gift removed.');
    await invalidateDetail();
  } catch (err) {
    showErrorNotification(parseSupabaseError(err, 'Failed to remove gift'));
  } finally {
    actionLoading.value = false;
  }
};

const onUpdateGiftCost = async (payload: {
  itemId: number;
  amount: number;
  chargedTo: 'reseller' | 'tenant';
}) => {
  try {
    const res = await shopOrderRepository.updateDropshipOrderGiftItemCost(
      payload.itemId,
      payload.amount,
      payload.amount > 0 ? payload.chargedTo : null,
    );
    if (!res.success) throw new Error(res.error || 'Failed to update gift cost');
    await invalidateDetail();
  } catch (err) {
    showErrorNotification(parseSupabaseError(err, 'Failed to update gift cost'));
  }
};
</script>

<template>
  <q-page class="tf-page dropship-order-detail-v2">
    <div class="tf-page__stack">
      <q-banner
        v-if="autoGiftsSkipped.length"
        dense
        rounded
        class="bg-orange-1 text-orange-10"
      >
        Some auto gifts were skipped (not enough customer stock).
        <span v-for="(row, idx) in autoGiftsSkipped" :key="idx" class="q-ml-xs">
          Product #{{ row.product_id }}: {{ row.error }}
        </span>
      </q-banner>

      <q-banner
        v-if="showNothingToShipBanner"
        dense
        rounded
        class="bg-red-1 text-red-10"
        role="alert"
      >
        Nothing to ship on this order. Cancel the order or go back and pick stock on at least one line.
        <template #action>
          <q-btn
            v-if="canCancelOrder"
            flat
            no-caps
            color="negative"
            label="Cancel order"
            @click="cancelDialogOpen = true"
          />
        </template>
      </q-banner>

      <section v-if="isLoading" class="dropship-order-detail-v2__loading">
        <q-skeleton type="rect" height="520px" class="dropship-order-detail-v2__paper-skeleton" />
      </section>

      <section v-else-if="loadError" class="text-caption text-negative">
        {{ loadError instanceof Error ? loadError.message : 'Failed to load order.' }}
      </section>

      <template v-else-if="order">
        <div class="dropship-order-detail-v2__status-actions row items-center justify-between">
          <div class="row items-center q-gutter-x-sm">
            <q-chip
              dense
              :color="allLinesResolvedLocal ? 'positive' : 'orange-9'"
              text-color="white"
              icon="ph ph-package"
              class="text-weight-bold"
            >
              {{ allLinesResolvedLocal ? 'All lines picked or cancelled' : `${pendingLineNames.length} line(s) pending` }}
            </q-chip>
            <q-chip
              dense
              :color="hasPickupLocation ? 'positive' : 'grey-6'"
              text-color="white"
              icon="ph ph-map-pin"
              class="text-weight-bold"
            >
              {{ hasPickupLocation ? 'Pickup location set' : 'Pickup location needed' }}
            </q-chip>
            <q-chip
              dense
              :color="hasCourier ? 'positive' : 'grey-6'"
              text-color="white"
              icon="ph ph-truck"
              class="text-weight-bold"
            >
              {{ hasCourier ? (courierForm.courier_awb_number ? `AWB: ${courierForm.courier_awb_number}` : 'Courier selected') : 'Courier needed' }}
            </q-chip>
            <span
              v-if="hasUnsavedDeskChanges"
              class="text-caption text-weight-medium text-orange-9 q-ml-xs"
            >
              Unsaved changes — saved when you mark ready for pickup
            </span>
          </div>

          <div class="row items-center q-gutter-x-sm">
            <q-btn
              v-if="canCancelOrder"
              outline
              color="negative"
              no-caps
              icon="ph ph-x-circle"
              label="Cancel order"
              @click="cancelDialogOpen = true"
            />
          </div>
        </div>

        <DropshipOrderConfirmedInvoicePaper
          :order="order"
          :order-items="orderItems"
          editable-summary
          show-delivered-quantities
          show-stock-pick-actions
          show-fulfillment-blocks
          v-model:summary="summaryForm"
          v-model:pickup="pickupForm"
          v-model:courier="courierForm"
          :pickup-location-options="pickupLocationOptions"
          :courier-options="courierOptions"
          :delivery-zone-label="deliveryZoneLabel"
          @pickup-select="onPickupLocationSelect"
          @courier-change="onCourierChange"
          @pick-stock="openPickDialog"
          @repick-line="repickLine"
          @remove-pick="(p) => removePick(p.pickId, p.itemId)"
          @add-gift="giftDialogOpen = true"
          @remove-gift="removeGift"
          @update-gift-cost="onUpdateGiftCost"
        />

        <div
          v-if="canMarkReadyForPickup"
          class="dropship-order-detail-v2__primary-cta"
        >
          <q-btn
            color="primary"
            unelevated
            no-caps
            icon="ph ph-check-circle"
            label="Ready for pickup"
            class="text-weight-bold"
            style="border-radius: 8px; min-width: 200px"
            :loading="advancingStatus || saving"
            :disable="!canAdvanceToReadyForPickup || advancingStatus || saving"
            @click="advanceToReadyForPickup()"
          >
            <q-tooltip v-if="readyForPickupBlockReason">
              {{ readyForPickupBlockReason }}
            </q-tooltip>
          </q-btn>
        </div>
      </template>
    </div>

    <DropshipAddGiftItemDialog
      v-if="order"
      v-model="giftDialogOpen"
      :order-id="order.id"
      :shop-id="order.shop_id"
      :customer-group-id="order.customer_group_id"
      @added="invalidateDetail"
    />

    <DropshipOrderItemStockPickDialog
      v-model="pickDialogOpen"
      :order-item="pickTargetItem"
      :draft-picks="pickTargetItem ? draftPicksForItem(pickTargetItem.id) : []"
      @draft-add="onDraftAdd"
      @draft-remove="onDraftRemove"
      @mark-unavailable="onMarkUnavailableFromPickDialog"
    />

    <DropshipOrderCancelDialog
      v-if="order"
      v-model="cancelDialogOpen"
      :order-id="order.id"
      :order-no="order.order_no"
      :has-invoice="!!order.global_invoice_id"
      @cancelled="onOrderCancelled"
    />
  </q-page>
</template>

<style scoped>
.dropship-order-detail-v2 {
  min-height: 100%;
}

.dropship-order-detail-v2__info-banner {
  border: 1px solid rgba(249, 115, 22, 0.25);
  max-width: 1100px;
  margin: 0 auto;
  width: 100%;
}

.dropship-order-detail-v2__paper-skeleton {
  max-width: 1100px;
  margin: 0 auto;
  border-radius: 12px;
}

.dropship-order-detail-v2__status-actions {
  max-width: 1100px;
  margin: 0 auto;
  width: 100%;
  display: flex;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 0.5rem;
}

.dropship-order-detail-v2__primary-cta {
  max-width: 1100px;
  margin: 1.25rem auto 0;
  width: 100%;
  display: flex;
  justify-content: center;
  position: sticky;
  bottom: 12px;
  z-index: 2;
}
</style>
