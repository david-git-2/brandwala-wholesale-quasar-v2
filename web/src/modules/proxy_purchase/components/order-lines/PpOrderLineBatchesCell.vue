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
        <div class="pp-order-line-batches-cell__order-col row items-center no-wrap q-gutter-x-xs">
          <q-icon
            v-if="batch.has_issued_ap_bill"
            name="ph ph-lock"
            size="12px"
            color="warning"
            class="shrink-0"
          >
            <q-tooltip>Locked by issued Store AP Bill {{ batch.ap_bill_invoice_no || '' }}</q-tooltip>
          </q-icon>
          <span class="font-mono text-weight-medium ellipsis">
            #{{ batch.origin_order_number }}
          </span>
          <q-badge color="grey-7" outline :label="`${batch.placed_qty}`" class="font-mono shrink-0" />
          <TfBtn
            variant="icon"
            size="sm"
            icon="ph ph-pencil-simple"
            class="shrink-0"
            :disable="disabled || saving"
            aria-label="Edit order"
            @click="openEditOrderDialog(batch)"
          >
            <q-tooltip>Edit Order ID &amp; Qty</q-tooltip>
          </TfBtn>
          <TfBtn
            variant="icon"
            size="sm"
            icon="ph ph-package"
            class="shrink-0"
            :disable="disabled || saving"
            aria-label="Manage parcels"
            @click="openParcelsDialog(batch)"
          >
            <q-tooltip>Manage parcels &amp; tracking</q-tooltip>
          </TfBtn>
        </div>

        <div
          v-if="showTrackers"
          class="pp-order-line-batches-cell__trackers-col column q-gutter-y-xs cursor-pointer"
          @click="openParcelsDialog(batch)"
        >
          <div
            v-for="parcel in batch.parcels ?? []"
            :key="parcel.id"
            class="row items-center no-wrap q-gutter-x-xs"
          >
            <q-icon
              :name="parcel.status === 'received' ? 'ph ph-check-circle' : 'ph ph-package'"
              :color="parcel.status === 'received' ? 'positive' : 'amber-8'"
              size="13px"
              class="shrink-0"
            />
            <span class="font-mono text-caption ellipsis">{{ parcel.tracking_number }}</span>
            <span v-if="parcel.estimated_arrival_at" class="text-caption text-grey-6 shrink-0">
              · ETA {{ formatShortDate(parcel.estimated_arrival_at) }}
            </span>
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
        v-if="canAddMore"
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
      v-model="orderDialogOpen"
      :batch="activeOrderBatch"
      :needed-qty="neededQty"
      :total-placed-other="totalPlacedOther"
      :default-web-price="defaultWebPrice"
      :saving="saving"
      @save-batch="onDialogSaveBatch"
      @delete-batch="onDialogDeleteBatch"
    />

    <PpBatchParcelsDialog
      v-model="parcelsDialogOpen"
      :batch="activeParcelsBatch"
      :can-receive="canReceive"
      :saving="saving"
      @save-parcel="(p) => emit('save-parcel', p)"
      @delete-parcel="(id) => emit('delete-parcel', id)"
      @receive-parcel="(p) => emit('receive-parcel', p)"
    />
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import type { PpPurchaseBatch } from '../../types/ppPurchaseRequest';
import PpBatchParcelsDialog from './PpBatchParcelsDialog.vue';
import PpOrderBatchDialog from './PpOrderBatchDialog.vue';

const props = withDefaults(
  defineProps<{
    batches: PpPurchaseBatch[];
    neededQty: number;
    hasSupplier: boolean;
    defaultWebPrice?: number | null;
    disabled?: boolean;
    saving?: boolean;
    showTrackers?: boolean;
    canReceive?: boolean;
  }>(),
  {
    defaultWebPrice: null,
    disabled: false,
    saving: false,
    showTrackers: false,
    canReceive: false,
  },
);

const emit = defineEmits<{
  'save-batch': [
    payload: {
      batchId?: number | null;
      originOrderNumber: string;
      placedQty: number;
      paymentRef?: string | null;
      webPurchasePrice?: number | null;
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
    },
  ];
  'delete-parcel': [parcelId: number];
  'receive-parcel': [
    payload: {
      parcelId: number;
      batchId: number;
      receivedQty: number;
      itemCondition: 'good' | 'damaged' | 'wrong_item';
      comment?: string;
    },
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

const formatShortDate = (iso: string): string => {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return d.toLocaleDateString(undefined, { month: 'short', day: 'numeric' });
};
</script>

<style scoped>
.pp-order-line-batches-cell__branch {
  display: grid;
  grid-template-columns: minmax(9.5rem, 1fr) minmax(10rem, 1.2fr);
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
</style>
