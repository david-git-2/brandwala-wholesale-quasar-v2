<template>
  <div class="pp-order-line-batches-cell column q-gutter-y-xs full-width" @click.stop>
    <div v-if="!hasSupplier" class="text-caption text-grey-6 text-center">
      Assign supplier first
    </div>

    <template v-else>
      <div
        v-for="batch in batches"
        :key="batch.id"
        class="pp-order-line-batches-cell__branch"
      >
        <div
          class="pp-order-line-batches-cell__order-col row items-center no-wrap q-gutter-x-xs"
          :class="{ 'cursor-pointer': !readonly || Boolean(batchOrderUrl(batch)) }"
          @click="readonly ? onReadonlyOrderColClick(batch) : undefined"
        >
          <q-icon
            v-if="batch.has_issued_ap_bill"
            name="ph ph-lock"
            size="12px"
            color="warning"
            class="shrink-0"
          >
            <q-tooltip>Locked by issued Store AP Bill {{ batch.ap_bill_invoice_no || '' }}</q-tooltip>
          </q-icon>
          <span class="font-mono text-weight-medium ellipsis pp-order-line-batches-cell__order-trigger">
            #{{ batch.origin_order_number }}
          </span>
          <TfBtn
            v-if="batch.order_url && !hideOrderLink"
            variant="icon"
            size="sm"
            icon="ph ph-arrow-square-out"
            class="shrink-0"
            aria-label="Open supplier order page"
            @click.stop="openPpOrderLineUrl(batch.order_url)"
          />
          <q-badge color="grey-7" outline :label="`${batch.placed_qty}`" class="font-mono shrink-0" />

          <q-menu v-if="!readonly" auto-close>
            <q-list dense style="min-width: 185px">
              <q-item clickable @click="openOrderDetailsPage(batch)">
                <q-item-section avatar style="min-width: 28px">
                  <q-icon name="ph ph-eye" size="16px" />
                </q-item-section>
                <q-item-section>View order details</q-item-section>
              </q-item>
              <q-item clickable @click="openEditOrderDialog(batch)">
                <q-item-section avatar style="min-width: 28px">
                  <q-icon name="ph ph-pencil-simple" size="16px" />
                </q-item-section>
                <q-item-section>Edit line order ID</q-item-section>
              </q-item>
              <q-item clickable @click="openOrderOverviewDialog(batch)">
                <q-item-section avatar style="min-width: 28px">
                  <q-icon name="ph ph-receipt" size="16px" />
                </q-item-section>
                <q-item-section>Edit order ID</q-item-section>
              </q-item>
              <q-item clickable @click="openParcelsDialog(batch)">
                <q-item-section avatar style="min-width: 28px">
                  <q-icon name="ph ph-package" size="16px" />
                </q-item-section>
                <q-item-section>Edit parcel</q-item-section>
              </q-item>
            </q-list>
          </q-menu>
        </div>

        <div
          v-if="showTrackers"
          class="pp-order-line-batches-cell__trackers-col column q-gutter-y-xs"
          :class="{ 'cursor-pointer': !readonly }"
          @click="readonly ? undefined : openParcelsDialog(batch)"
        >
          <div
            v-for="parcel in batch.parcels ?? []"
            :key="parcel.id"
            class="row items-center justify-between no-wrap q-gutter-x-xs"
          >
            <div class="row items-center no-wrap q-gutter-x-xs min-width-0">
              <q-icon
                :name="parcel.status === 'received' ? 'ph ph-check-circle' : 'ph ph-package'"
                :color="parcel.status === 'received' ? 'positive' : 'amber-8'"
                size="13px"
                class="shrink-0"
              />
              <TfBtn
                v-if="parcel.tracking_url?.trim() && !hideTrackingLink"
                variant="link"
                size="sm"
                class="font-mono text-caption ellipsis pp-order-line-batches-cell__tracking-link"
                :label="parcel.tracking_number"
                @click.stop="openPpOrderLineUrl(parcel.tracking_url!)"
              />
              <span v-else class="font-mono text-caption ellipsis">{{ parcel.tracking_number }}</span>
              <span v-if="parcel.estimated_arrival_at" class="text-caption text-grey-6 shrink-0">
                · ETA {{ formatShortDate(parcel.estimated_arrival_at) }}
              </span>
            </div>
            <div
              v-if="canReceive && !readonly && (parcel.status === 'pending' || parcel.status === 'received')"
              class="row items-center no-wrap shrink-0"
              @click.stop
            >
              <TfBtn
                v-if="parcel.status === 'pending'"
                variant="success"
                size="sm"
                label="Mark arrived"
                class="pp-order-line-batches-cell__parcel-action"
                :disable="disabled || saving"
                @click="markParcelArrived(batch, parcel)"
              />
              <TfBtn
                v-else
                variant="primary"
                size="sm"
                color="amber-9"
                label="Undo arrival"
                class="pp-order-line-batches-cell__parcel-action"
                :disable="disabled || saving"
                @click="emit('unreceive-parcel', { parcelId: parcel.id, batchId: batch.id })"
              />
            </div>
          </div>
          <span
            v-if="!(batch.parcels && batch.parcels.length)"
            class="text-caption text-grey-6"
          >
            No parcels
          </span>
        </div>
      </div>

      <TfBtn
        v-if="canAddMore && !readonly"
        variant="tertiary"
        size="sm"
        icon="ph ph-plus"
        :label="batches.length === 0 ? 'Add order' : 'Add split order'"
        class="self-start pp-order-line-batches-cell__add-btn"
        :disable="disabled || saving"
        @click="openCreateOrderDialog"
      />
    </template>

    <PpOrderBatchDialog
      v-if="!readonly"
      v-model="orderDialogOpen"
      :batch="activeOrderBatch"
      :needed-qty="neededQty"
      :total-placed-other="totalPlacedOther"
      :supplier-group-id="supplierGroupId"
      :store-host="storeHost"
      :existing-order-numbers="batches.map((b) => b.origin_order_number)"
      :default-web-price="defaultWebPrice"
      :can-receive="canReceive"
      :saving="saving"
      @save-batch="onDialogSaveBatch"
      @delete-batch="onDialogDeleteBatch"
    />

    <PpOrderOverviewDialog
      v-if="!readonly"
      v-model="overviewDialogOpen"
      :origin-order-number="overviewOrderNumber"
      :primary-batch-id="overviewBatchId"
      :can-receive="canReceive"
    />

    <PpBatchParcelsDialog
      v-if="!readonly"
      v-model="parcelsDialogOpen"
      :batch="activeParcelsBatch"
      :can-receive="canReceive"
      :saving="saving"
      @save-parcel="(p) => emit('save-parcel', p)"
      @delete-parcel="(id) => emit('delete-parcel', id)"
      @receive-parcel="(p) => emit('receive-parcel', p)"
      @receive-parcels="(p) => emit('receive-parcels', p)"
      @unreceive-parcel="(payload) => emit('unreceive-parcel', payload)"
      @mark-parcel-lost="(id) => emit('mark-parcel-lost', id)"
    />
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import type { PpBatchParcel, PpPurchaseBatch } from '../../types/ppPurchaseRequest';
import { openPpOrderLineUrl } from '../../utils/ppOrderLineUrl';
import PpBatchParcelsDialog from './PpBatchParcelsDialog.vue';
import PpOrderBatchDialog from './PpOrderBatchDialog.vue';
import PpOrderOverviewDialog from './PpOrderOverviewDialog.vue';

const props = withDefaults(
  defineProps<{
    batches: PpPurchaseBatch[];
    neededQty: number;
    hasSupplier: boolean;
    supplierGroupId?: number | null;
    storeHost?: string;
    defaultWebPrice?: number | null;
    disabled?: boolean;
    saving?: boolean;
    showTrackers?: boolean;
    canReceive?: boolean;
    readonly?: boolean;
    hideOrderLink?: boolean;
    hideTrackingLink?: boolean;
  }>(),
  {
    supplierGroupId: null,
    storeHost: '',
    defaultWebPrice: null,
    disabled: false,
    saving: false,
    showTrackers: false,
    canReceive: false,
    readonly: false,
    hideOrderLink: false,
    hideTrackingLink: false,
  },
);

const router = useRouter();

const batchOrderUrl = (batch: PpPurchaseBatch) => batch.order_url?.trim() ?? '';

const onReadonlyOrderColClick = (batch: PpPurchaseBatch) => {
  const url = batchOrderUrl(batch);
  if (!url) return;
  openPpOrderLineUrl(url);
};

const openOrderDetailsPage = (batch: PpPurchaseBatch) => {
  const orderNumber = batch.origin_order_number?.trim();
  if (!orderNumber) return;
  void router.push({
    name: 'proxy-purchase-order-details-page',
    params: { orderNumber },
  });
};

const emit = defineEmits<{
  'save-batch': [
    payload: {
      batchId?: number | null;
      originOrderNumber: string;
      placedQty: number;
      paymentRef?: string | null;
      webPurchasePrice?: number | null;
      orderUrl?: string | null;
    },
  ];
  'delete-batch': [batchId: number];
  'save-parcel': [
    payload: {
      batchId: number;
      parcelId?: number | null;
      trackingNumber: string;
      trackingUrl?: string | null;
      dispatchedAt?: string | null;
      estimatedArrivalAt?: string | null;
      allocatedQty?: number | null;
    },
  ];
  'delete-parcel': [parcelId: number];
  'mark-parcel-lost': [parcelId: number];
  'unreceive-parcel': [payload: { parcelId: number; batchId: number }];
  'receive-parcel': [
    payload: {
      parcelId: number;
      batchId: number;
      receivedQty: number;
      itemCondition: 'good' | 'damaged' | 'wrong_item';
      comment?: string;
    },
  ];
  'receive-parcels': [
    payloads: Array<{
      parcelId: number;
      batchId: number;
      receivedQty: number;
      itemCondition: 'good' | 'damaged' | 'wrong_item';
    }>,
  ];
}>();

const totalPlaced = computed(() =>
  props.batches.reduce((sum, b) => sum + (Number.isFinite(b.placed_qty) ? b.placed_qty : 0), 0),
);
const canAddMore = computed(() => Math.max(0, props.neededQty - totalPlaced.value) > 0);

const orderDialogOpen = ref(false);
const editingOrderBatchId = ref<number | null>(null);

const activeOrderBatch = computed(() =>
  editingOrderBatchId.value == null
    ? null
    : props.batches.find((b) => b.id === editingOrderBatchId.value) ?? null,
);

const totalPlacedOther = computed(() =>
  props.batches
    .filter((b) => b.id !== editingOrderBatchId.value)
    .reduce((sum, b) => sum + (Number.isFinite(b.placed_qty) ? b.placed_qty : 0), 0),
);

const overviewDialogOpen = ref(false);
const overviewOrderNumber = ref('');
const overviewBatchId = ref<number | null>(null);

const parcelsDialogOpen = ref(false);
const parcelsBatchId = ref<number | null>(null);

const activeParcelsBatch = computed(() =>
  parcelsBatchId.value == null
    ? null
    : props.batches.find((b) => b.id === parcelsBatchId.value) ?? null,
);

const openCreateOrderDialog = () => {
  editingOrderBatchId.value = null;
  orderDialogOpen.value = true;
};

const openEditOrderDialog = (batch: PpPurchaseBatch) => {
  editingOrderBatchId.value = batch.id;
  orderDialogOpen.value = true;
};

const openOrderOverviewDialog = (batch: PpPurchaseBatch) => {
  overviewOrderNumber.value = batch.origin_order_number;
  overviewBatchId.value = batch.id;
  overviewDialogOpen.value = true;
};

const openParcelsDialog = (batch: PpPurchaseBatch) => {
  parcelsBatchId.value = batch.id;
  parcelsDialogOpen.value = true;
};

const onDialogSaveBatch = (payload: {
  batchId?: number | null;
  originOrderNumber: string;
  placedQty: number;
  paymentRef?: string | null;
  webPurchasePrice?: number | null;
}) => {
  emit('save-batch', payload);
  orderDialogOpen.value = false;
};

const onDialogDeleteBatch = (batchId: number) => {
  emit('delete-batch', batchId);
  orderDialogOpen.value = false;
};

const markParcelArrived = (batch: PpPurchaseBatch, parcel: PpBatchParcel) => {
  emit('receive-parcel', {
    parcelId: parcel.id,
    batchId: batch.id,
    receivedQty: Math.max(1, parcel.allocated_qty || batch.placed_qty || 1),
    itemCondition: 'good',
  });
};

const formatShortDate = (iso: string): string => {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return d.toLocaleDateString(undefined, { month: 'short', day: 'numeric' });
};
</script>

<style scoped>
.pp-order-line-batches-cell__branch {
  display: grid;
  grid-template-columns: minmax(8.5rem, 0.9fr) minmax(10.5rem, 1.2fr);
  gap: 0.4rem;
  align-items: start;
  padding: 0.25rem 0.35rem;
  border-radius: 4px;
  border-bottom: 1px dashed var(--tf-neutral-border);
}

.pp-order-line-batches-cell__branch:last-of-type {
  border-bottom: none;
}

.pp-order-line-batches-cell__order-col {
  min-width: 0;
  padding: 2px 4px;
  border-radius: 4px;
}

.pp-order-line-batches-cell__order-col:hover {
  background: var(--tf-disabled-bg);
}

.pp-order-line-batches-cell__order-trigger {
  text-decoration: underline;
  text-decoration-style: dotted;
  text-underline-offset: 2px;
}

.pp-order-line-batches-cell__trackers-col {
  min-width: 0;
  padding-left: 0.5rem;
  border-left: 2px solid var(--tf-neutral-border);
}

.pp-order-line-batches-cell__trackers-col:hover {
  opacity: 0.85;
}

.pp-order-line-batches-cell__add-btn {
  padding-left: 4px;
  padding-right: 6px;
  min-height: 22px;
  font-size: 11px;
}

.pp-order-line-batches-cell__parcel-action {
  padding-left: 6px;
  padding-right: 6px;
  min-height: 20px;
  font-size: 11px;
}
</style>
