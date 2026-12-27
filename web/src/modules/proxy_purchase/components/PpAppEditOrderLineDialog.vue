<template>
  <FilterSidebar
    :model-value="modelValue"
    :title="isAddMode ? 'Add item' : 'Edit order line'"
    width="min(480px, 92vw)"
    :resizable="false"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <q-card flat bordered class="row no-wrap items-center q-pa-sm q-mb-sm pp-add-item-preview">
      <q-img
        v-if="imageUrl.trim()"
        :src="imageUrl.trim()"
        class="pp-add-item-preview__thumb"
        fit="cover"
      />
      <div v-else class="pp-add-item-preview__thumb flex flex-center">
        <q-icon name="ph ph-image" size="20px" color="grey-6" />
      </div>
      <div class="col min-width-0 q-pl-sm">
        <div class="text-weight-medium ellipsis">
          {{ productName.trim() || 'Product name' }}
        </div>
        <div class="text-caption text-grey-8">
          {{ unitPrice == null ? 'Price' : unitPrice }}
        </div>
      </div>
    </q-card>
    <div class="text-caption text-grey-7 q-mb-sm">Customer link &amp; ops fields</div>
    <div class="q-gutter-y-sm">
      <q-input
        v-model="url"
        :class="{ 'pp-app-edit-line__url': !isAddMode }"
        outlined
        dense
        hide-bottom-space
        :readonly="!isAddMode"
        label="Product URL"
        type="url"
        :autofocus="isAddMode"
        @click="!isAddMode ? openUrl() : undefined"
      >
        <template v-if="!isAddMode" #append>
          <q-icon
            name="ph ph-arrow-square-out"
            class="cursor-pointer"
            @click.stop="openUrl"
          />
        </template>
      </q-input>
      <q-input
        :model-value="storeLabel"
        outlined
        dense
        hide-bottom-space
        readonly
        label="Store"
      />
      <q-input
        v-model.number="neededQty"
        outlined
        dense
        hide-bottom-space
        :readonly="!isAddMode"
        type="number"
        label="Quantity needed"
        min="1"
        step="1"
      />
      <q-input
        v-model="description"
        outlined
        dense
        hide-bottom-space
        :readonly="!isAddMode"
        type="textarea"
        label="Customer description"
        :rows="3"
      />
      <q-input v-model="productName" outlined dense hide-bottom-space label="Product name" />
      <q-input v-model="imageUrl" outlined dense hide-bottom-space label="Image URL" type="url" />
      <q-input
        v-model.number="unitPrice"
        outlined
        dense
        hide-bottom-space
        type="number"
        min="0"
        step="0.01"
        label="Customer order unit price"
      />
      <q-select
        v-model="supplierGroupId"
        outlined
        dense
        emit-value
        map-options
        clearable
        label="Supplier group"
        :options="supplierOptions"
        :loading="supplierGroupsQuery.isPending.value"
      />
      <q-input
        v-model.number="cartQty"
        outlined
        dense
        hide-bottom-space
        type="number"
        min="0"
        step="1"
        clearable
        label="Cart quantity"
      />
    </div>

    <div v-if="!isAddMode && editLine" class="q-mt-md column q-gutter-y-sm">
      <div
        v-if="unplacedOpenQty > 0 || (editLine.cancelled_qty ?? 0) > 0"
        class="q-pa-sm rounded-borders"
        style="border: 1px solid var(--tf-border)"
      >
        <div class="row items-center justify-between q-gutter-xs q-mb-xs">
          <span class="text-caption text-weight-medium">Unplaced cancellation</span>
          <span class="text-caption text-grey-7">
            Unplaced: {{ unplacedOpenQty }}
            <span v-if="(editLine.cancelled_qty ?? 0) > 0">
              · Cancelled: {{ editLine.cancelled_qty }}
            </span>
          </span>
        </div>
        <div v-if="unplacedOpenQty > 0" class="row items-center q-gutter-xs no-wrap">
          <q-input
            v-model.number="cancelUnplacedDraft"
            type="number"
            min="1"
            :max="unplacedOpenQty"
            step="1"
            dense
            outlined
            hide-bottom-space
            label="Cancel qty"
            style="width: 110px"
            :disable="cancelUnplacedMutation.isPending.value"
          />
          <TfBtn
            variant="secondary"
            size="sm"
            color="negative"
            label="Cancel unplaced"
            :loading="cancelUnplacedMutation.isPending.value"
            :disable="!cancelUnplacedDraft || cancelUnplacedDraft <= 0 || cancelUnplacedDraft > unplacedOpenQty"
            @click="onCancelUnplaced"
          />
        </div>
      </div>

      <div>
        <div class="row items-center justify-between q-mb-xs">
          <span class="text-caption text-grey-7 text-weight-medium">Orders &amp; Packages</span>
          <TfBtn
            v-if="canAddMoreBatches"
            variant="tertiary"
            size="sm"
            icon="ph ph-plus"
            :label="batches.length === 0 ? 'Add order' : 'Add split order'"
            :disable="supplierGroupId == null || batchSaving"
            @click="openCreateOrderDialog"
          />
        </div>
        <div v-if="supplierGroupId == null" class="text-caption text-grey-6 q-mb-xs">
          Assign a supplier group to add order batches and packages.
        </div>
        <div v-if="!batches.length" class="text-caption text-grey-6">
          No orders recorded yet.
        </div>
        <q-list v-else dense bordered separator class="rounded-borders">
          <q-item v-for="b in batches" :key="b.id" class="column items-stretch q-py-sm">
            <div class="row items-center justify-between no-wrap q-gutter-xs">
              <q-item-section>
                <q-item-label class="row items-center no-wrap q-gutter-x-xs text-weight-medium">
                  <q-icon
                    v-if="b.has_issued_ap_bill"
                    name="ph ph-lock"
                    size="13px"
                    color="warning"
                  />
                  <span class="font-mono">#{{ b.origin_order_number || '—' }}</span>
                  <TfBtn
                    v-if="b.order_url"
                    variant="icon"
                    size="sm"
                    icon="ph ph-arrow-square-out"
                    aria-label="Open supplier order page"
                    @click.stop="openPpOrderLineUrl(b.order_url)"
                  />
                </q-item-label>
                <q-item-label caption>
                  Placed: {{ b.placed_qty }} · UK Good: {{ b.uk_good_received }}
                  <span v-if="b.web_purchase_price != null">
                    · {{ b.currency_code || '' }} {{ b.web_purchase_price }}
                  </span>
                </q-item-label>
              </q-item-section>
              <div class="row items-center no-wrap q-gutter-xs shrink-0">
                <TfBtn
                  variant="tertiary"
                  size="sm"
                  icon="ph ph-pencil-simple"
                  label="Order"
                  :disable="batchSaving"
                  @click="openEditOrderDialog(b)"
                />
                <TfBtn
                  variant="tertiary"
                  size="sm"
                  icon="ph ph-package"
                  :label="`Packages (${(b.parcels ?? []).length})`"
                  :disable="batchSaving"
                  @click="openParcelsDialog(b)"
                />
                <TfBtn
                  v-if="b.origin_order_number?.trim()"
                  variant="tertiary"
                  size="sm"
                  label="AP bill"
                  @click="openApBill(b)"
                />
                <TfBtn
                  v-if="b.placed_qty - b.uk_good_received > 0"
                  variant="tertiary"
                  size="sm"
                  color="negative"
                  label="Store cancel"
                  @click="toggleStoreCancelBatch(b.id, b.placed_qty - b.uk_good_received)"
                />
              </div>
            </div>

            <div
              v-if="b.parcels && b.parcels.length > 0"
              class="column q-gutter-y-xs q-mt-xs q-pl-sm"
            >
              <div
                v-for="parcel in b.parcels"
                :key="parcel.id"
                class="row items-center no-wrap q-gutter-x-xs text-caption cursor-pointer"
                @click="openParcelsDialog(b)"
              >
                <q-icon
                  :name="parcel.status === 'received' ? 'ph ph-check-circle' : 'ph ph-package'"
                  :color="parcel.status === 'received' ? 'positive' : 'amber-8'"
                  size="13px"
                  class="shrink-0"
                />
                <span class="font-mono text-weight-medium">{{ parcel.tracking_number }}</span>
                <q-badge
                  dense
                  :color="parcel.status === 'received' ? 'positive' : 'amber-8'"
                  :label="parcel.status === 'received' ? `Arrived (${parcel.received_qty})` : 'Pending'"
                />
              </div>
            </div>
            <div v-else class="text-caption text-grey-6 q-mt-xs q-pl-sm">
              No packages
            </div>

            <div
              v-if="storeCancelBatchId === b.id"
              class="row items-center wrap q-gutter-xs q-pt-xs"
            >
              <q-input
                v-model.number="storeCancelQty"
                type="number"
                min="1"
                :max="b.placed_qty - b.uk_good_received"
                step="1"
                dense
                outlined
                hide-bottom-space
                label="Qty"
                style="width: 80px"
                :disable="storeCancelMutation.isPending.value"
              />
              <q-input
                v-model="storeCancelComment"
                dense
                outlined
                hide-bottom-space
                placeholder="Reason (optional)"
                class="col"
                :disable="storeCancelMutation.isPending.value"
              />
              <TfBtn
                variant="primary"
                size="sm"
                color="negative"
                label="Confirm"
                :loading="storeCancelMutation.isPending.value"
                :disable="!storeCancelQty || storeCancelQty <= 0"
                @click="onConfirmStoreCancel(b.id)"
              />
            </div>
          </q-item>
        </q-list>
      </div>
    </div>

    <PpOrderBatchDialog
      v-model="orderBatchDialogOpen"
      :batch="activeOrderBatch"
      :needed-qty="Number(neededQty ?? editLine?.needed_qty ?? 0)"
      :total-placed-other="totalPlacedOther"
      :supplier-group-id="supplierGroupId"
      :store-host="storeLabel"
      :existing-order-numbers="batches.map((b) => b.origin_order_number)"
      :default-web-price="editLine?.unit_price ?? null"
      can-receive
      :saving="batchSaving"
      @save-batch="onSaveBatch"
      @delete-batch="onDeleteBatch"
    />

    <PpBatchParcelsDialog
      v-model="parcelsDialogOpen"
      :batch="activeParcelsBatch"
      can-receive
      :saving="batchSaving"
      @save-parcel="onSaveParcel"
      @delete-parcel="onDeleteParcel"
      @receive-parcel="onReceiveParcel"
      @receive-parcels="onReceiveParcels"
      @unreceive-parcel="onUnreceiveParcel"
      @mark-parcel-lost="onMarkParcelLost"
    />

    <template #footer>
      <div class="row items-center justify-between q-gutter-sm">
        <TfBtn
          v-if="!isAddMode && editLine"
          variant="tertiary"
          size="md"
          color="negative"
          icon="ph ph-trash"
          label="Delete"
          :loading="deleting"
          :disable="loading"
          @click="$emit('delete', editLine.id)"
        />
        <span v-else />
        <div class="row justify-end q-gutter-sm">
          <TfBtn variant="tertiary" size="md" label="Cancel" @click="$emit('update:modelValue', false)" />
          <TfBtn
            variant="primary"
            size="md"
            :label="isAddMode ? 'Add' : 'Save'"
            :loading="loading"
            :disable="!canSubmit || deleting"
            @click="submit"
          />
        </div>
      </div>
    </template>
  </FilterSidebar>
</template>

<script setup lang="ts">
import { useMutation, useQueryClient } from '@tanstack/vue-query';
import { computed, ref, watch } from 'vue';
import { useRouter } from 'vue-router';
import FilterSidebar from 'src/components/FilterSidebar.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { usePpPeopleGroupsQuery } from '../composables/usePpPeopleGroupsQuery';
import { usePpStaffOrderLineMutations } from '../composables/usePpStaffOrderLineMutations';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import type {
  PpOrderLine,
  PpPurchaseBatch,
  PpStaffOrderLineUpdatePayload,
  PpStaffOrderLineWritePayload,
} from '../types/ppPurchaseRequest';
import {
  buildPpStaffOrderLineUpdate,
  buildPpStaffOrderLineWrite,
} from '../utils/ppStaffOrderLineUpdate';
import {
  openPpOrderLineUrl,
  ppOrderLineHostLabel,
} from '../utils/ppOrderLineUrl';
import PpBatchParcelsDialog from './order-lines/PpBatchParcelsDialog.vue';
import PpOrderBatchDialog from './order-lines/PpOrderBatchDialog.vue';

const props = defineProps<{
  modelValue: boolean;
  loading?: boolean;
  deleting?: boolean;
  editLine?: PpOrderLine | null;
  addMode?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  submit: [payload: PpStaffOrderLineUpdatePayload];
  create: [payload: PpStaffOrderLineWritePayload];
  delete: [lineId: number];
}>();

const isAddMode = computed(() => props.addMode === true);
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const unplacedOpenQty = computed(() => {
  const l = props.editLine;
  if (!l) return 0;
  if (l.unplaced_open_qty != null) return Math.max(0, Number(l.unplaced_open_qty));
  return Math.max(0, Number(l.needed_qty ?? 0) - Number(l.placed_qty ?? 0) - Number(l.cancelled_qty ?? 0));
});

const cancelUnplacedDraft = ref<number>(1);
const storeCancelBatchId = ref<number | null>(null);
const storeCancelQty = ref<number>(1);
const storeCancelComment = ref('');

watch(
  () => [props.modelValue, props.editLine?.id] as const,
  () => {
    cancelUnplacedDraft.value = unplacedOpenQty.value > 0 ? unplacedOpenQty.value : 1;
    storeCancelBatchId.value = null;
    storeCancelQty.value = 1;
    storeCancelComment.value = '';
  },
);

const invalidateAfterCancel = async () => {
  await Promise.all([
    queryClient.invalidateQueries({ queryKey: ['pp-purchase-staff-order-lines'] }),
    queryClient.invalidateQueries({ queryKey: ['pp-line-batches'] }),
    queryClient.invalidateQueries({ queryKey: ['pp-uk-complaints'] }),
  ]);
};

const cancelUnplacedMutation = useMutation({
  mutationFn: async () => {
    const tid = authStore.tenantId;
    const lid = props.editLine?.id;
    if (tid == null || lid == null) throw new Error('Order line not ready.');
    return ppPurchaseRequestRepository.cancelOrderLineUnplacedQty(
      tid,
      lid,
      cancelUnplacedDraft.value,
    );
  },
  onSuccess: async () => {
    showSuccessNotification('Unplaced quantity cancelled.');
    await invalidateAfterCancel();
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to cancel unplaced qty.');
  },
});

const storeCancelMutation = useMutation({
  mutationFn: async (batchId: number) => {
    const tid = authStore.tenantId;
    if (tid == null) throw new Error('Tenant not ready.');
    return ppPurchaseRequestRepository.flagUkComplaint(
      tid,
      batchId,
      'store_cancelled_post_checkout',
      storeCancelQty.value,
      null,
      storeCancelComment.value.trim() || null,
    );
  },
  onSuccess: async () => {
    showSuccessNotification('Post-checkout store cancellation recorded.');
    storeCancelBatchId.value = null;
    storeCancelComment.value = '';
    await invalidateAfterCancel();
  },
  onError: (err: unknown) => {
    showErrorNotification(
      err instanceof Error ? err.message : 'Failed to record store cancellation.',
    );
  },
});

const onCancelUnplaced = () => {
  cancelUnplacedMutation.mutate();
};

const toggleStoreCancelBatch = (batchId: number, maxQty: number) => {
  if (storeCancelBatchId.value === batchId) {
    storeCancelBatchId.value = null;
    return;
  }
  storeCancelBatchId.value = batchId;
  storeCancelQty.value = Math.max(1, maxQty);
  storeCancelComment.value = '';
};

const onConfirmStoreCancel = (batchId: number) => {
  storeCancelMutation.mutate(batchId);
};

const localBatches = ref<PpPurchaseBatch[]>([]);
const batches = computed(() => localBatches.value);

watch(
  () => [props.modelValue, props.editLine] as const,
  ([open, line]) => {
    if (!open || !line) {
      localBatches.value = [];
      return;
    }
    localBatches.value = line.purchase_batches ?? [];
  },
  { immediate: true },
);

const {
  upsertBatch,
  deleteBatch,
  upsertParcel,
  deleteParcel,
  receiveParcel,
  receiveParcels,
  unreceiveParcel,
  markParcelLost,
} = usePpStaffOrderLineMutations();

const batchSaving = computed(
  () =>
    upsertBatch.isPending.value ||
    deleteBatch.isPending.value ||
    upsertParcel.isPending.value ||
    deleteParcel.isPending.value ||
    receiveParcel.isPending.value ||
    receiveParcels.isPending.value ||
    unreceiveParcel.isPending.value ||
    markParcelLost.isPending.value,
);

const totalPlaced = computed(() =>
  batches.value.reduce((sum, b) => sum + Number(b.placed_qty || 0), 0),
);
const canAddMoreBatches = computed(
  () => totalPlaced.value < Number(neededQty.value ?? props.editLine?.needed_qty ?? 0),
);

const orderBatchDialogOpen = ref(false);
const activeOrderBatch = ref<PpPurchaseBatch | null>(null);
const parcelsDialogOpen = ref(false);
const activeParcelsBatchId = ref<number | null>(null);

const activeParcelsBatch = computed(
  () => batches.value.find((b) => b.id === activeParcelsBatchId.value) ?? null,
);

const totalPlacedOther = computed(() => {
  const activeId = activeOrderBatch.value?.id;
  return batches.value.reduce(
    (sum, b) => (b.id === activeId ? sum : sum + Number(b.placed_qty || 0)),
    0,
  );
});

const openCreateOrderDialog = () => {
  activeOrderBatch.value = null;
  orderBatchDialogOpen.value = true;
};

const openEditOrderDialog = (batch: PpPurchaseBatch) => {
  activeOrderBatch.value = batch;
  orderBatchDialogOpen.value = true;
};

const openParcelsDialog = (batch: PpPurchaseBatch) => {
  activeParcelsBatchId.value = batch.id;
  parcelsDialogOpen.value = true;
};

const openApBill = (batch: PpPurchaseBatch) => {
  const order = batch.origin_order_number?.trim();
  if (!order) return;
  const store = storeLabel.value.trim().toLowerCase();
  void router.push({
    name: 'proxy-purchase-store-ap-bill-page',
    query: {
      ...(store ? { store } : {}),
      order,
    },
  });
};

const onSaveBatch = async (payload: {
  batchId?: number | null;
  originOrderNumber: string;
  placedQty: number;
  webPurchasePrice?: number | null;
  orderUrl?: string | null;
}) => {
  const lid = props.editLine?.id;
  if (lid == null) return;
  localBatches.value = await upsertBatch.mutateAsync({ orderLineId: lid, ...payload });
  orderBatchDialogOpen.value = false;
};

const onDeleteBatch = async (batchId: number) => {
  localBatches.value = await deleteBatch.mutateAsync(batchId);
  orderBatchDialogOpen.value = false;
};

const onSaveParcel = async (payload: {
  batchId: number;
  parcelId?: number | null;
  trackingNumber: string;
  trackingUrl?: string | null;
  dispatchedAt?: string | null;
  estimatedArrivalAt?: string | null;
  allocatedQty?: number | null;
}) => {
  localBatches.value = await upsertParcel.mutateAsync(payload);
};

const onMarkParcelLost = async (parcelId: number) => {
  await markParcelLost.mutateAsync(parcelId);
};

const onUnreceiveParcel = async (payload: { parcelId: number; batchId: number }) => {
  await unreceiveParcel.mutateAsync(payload);
  localBatches.value = localBatches.value.map((b) => {
    if (b.id !== payload.batchId) return b;
    const parcel = (b.parcels ?? []).find((p) => p.id === payload.parcelId);
    if (!parcel) return b;
    const nextGood = Math.max(0, b.uk_good_received - (parcel.received_qty ?? 0));
    return {
      ...b,
      uk_good_received: nextGood,
      parcels: (b.parcels ?? []).map((p) =>
        p.id === payload.parcelId
          ? { ...p, status: 'pending' as const, received_qty: 0, received_at: null }
          : p,
      ),
    };
  });
};

const onDeleteParcel = async (parcelId: number) => {
  localBatches.value = await deleteParcel.mutateAsync(parcelId);
};

const onReceiveParcel = async (payload: {
  parcelId: number;
  batchId: number;
  receivedQty: number;
  itemCondition: 'good' | 'damaged' | 'wrong_item';
  comment?: string;
}) => {
  await receiveParcel.mutateAsync(payload);
  localBatches.value = localBatches.value.map((b) => {
    if (b.id !== payload.batchId) return b;
    const nextGood =
      payload.itemCondition === 'good'
        ? b.uk_good_received + payload.receivedQty
        : b.uk_good_received;
    return {
      ...b,
      uk_good_received: nextGood,
      parcels: (b.parcels ?? []).map((p) =>
        p.id === payload.parcelId
          ? { ...p, status: 'received' as const, received_qty: payload.receivedQty }
          : p,
      ),
    };
  });
};

const onReceiveParcels = async (
  payloads: Array<{
    parcelId: number;
    batchId: number;
    receivedQty: number;
    itemCondition: 'good' | 'damaged' | 'wrong_item';
  }>,
) => {
  await receiveParcels.mutateAsync(payloads);
  const byId = new Map(payloads.map((p) => [p.parcelId, p]));
  localBatches.value = localBatches.value.map((b) => {
    const hits = payloads.filter((p) => p.batchId === b.id);
    if (!hits.length) return b;
    const extraGood = hits
      .filter((p) => p.itemCondition === 'good')
      .reduce((s, p) => s + p.receivedQty, 0);
    return {
      ...b,
      uk_good_received: b.uk_good_received + extraGood,
      parcels: (b.parcels ?? []).map((p) => {
        const hit = byId.get(p.id);
        return hit
          ? { ...p, status: 'received' as const, received_qty: hit.receivedQty }
          : p;
      }),
    };
  });
};

const supplierType = ref<'supplier'>('supplier');
const supplierGroupsQuery = usePpPeopleGroupsQuery(supplierType);
const url = ref('');
const neededQty = ref<number | null>(null);
const description = ref('');
const productName = ref('');
const imageUrl = ref('');
const unitPrice = ref<number | null>(null);
const supplierGroupId = ref<number | null>(null);
const cartQty = ref<number | null>(null);

const supplierOptions = computed(() =>
  (supplierGroupsQuery.data.value ?? []).map((g) => ({
    label: g.name,
    value: g.id,
  })),
);

const storeLabel = computed(() => ppOrderLineHostLabel(url.value));

const resetForm = () => {
  url.value = '';
  neededQty.value = null;
  description.value = '';
  productName.value = '';
  imageUrl.value = '';
  unitPrice.value = null;
  supplierGroupId.value = null;
  cartQty.value = null;
};

const populateFromEdit = () => {
  const line = props.editLine;
  if (!line) return;
  url.value = line.url;
  neededQty.value = Number(line.needed_qty);
  description.value = line.description?.trim() ?? '';
  productName.value = line.product_name?.trim() ?? '';
  imageUrl.value = line.image_url?.trim() ?? '';
  unitPrice.value = line.unit_price == null ? null : Number(line.unit_price);
  supplierGroupId.value = line.pp_supplier_group_id;
  cartQty.value = line.cart_qty == null ? null : Number(line.cart_qty);
};

watch(
  () => [props.modelValue, props.editLine, props.addMode] as const,
  ([open]) => {
    if (!open) return;
    if (isAddMode.value) {
      resetForm();
      return;
    }
    populateFromEdit();
  },
);

const canSubmit = computed(() => {
  const qty = neededQty.value;
  return url.value.trim().length > 0 && qty != null && Number.isFinite(qty) && qty > 0;
});

const openUrl = () => {
  openPpOrderLineUrl(url.value);
};

const submit = () => {
  if (!canSubmit.value || neededQty.value == null) return;
  if (isAddMode.value) {
    emit(
      'create',
      buildPpStaffOrderLineWrite({
        url: url.value.trim(),
        needed_qty: neededQty.value,
        description: description.value.trim() || null,
        product_name: productName.value.trim() || null,
        image_url: imageUrl.value.trim() || null,
        unit_price: unitPrice.value,
        pp_supplier_group_id: supplierGroupId.value,
        placement_status: 'requested',
        cart_qty: cartQty.value ?? 0,
      }),
    );
    return;
  }
  const line = props.editLine;
  if (!line) return;
  emit(
    'submit',
    buildPpStaffOrderLineUpdate(line, {
      url: url.value.trim(),
      needed_qty: neededQty.value,
      description: description.value.trim() || null,
      product_name: productName.value.trim() || null,
      image_url: imageUrl.value.trim() || null,
      unit_price: unitPrice.value,
      pp_supplier_group_id: supplierGroupId.value,
      cart_qty: cartQty.value ?? 0,
    }),
  );
};
</script>

<style scoped>
.pp-shipment-opt__name {
  font-size: 13px;
  font-weight: 600;
  line-height: 1.35;
}

.pp-shipment-opt__id {
  font-size: 11px;
  font-weight: 600;
  font-variant-numeric: tabular-nums;
  font-family: var(--tf-font-mono);
  color: var(--tf-neutral-muted);
}

.pp-add-item-preview__thumb {
  width: 56px;
  height: 56px;
  border-radius: 6px;
  background: var(--tf-disabled-bg);
  flex-shrink: 0;
}

.pp-app-edit-line__url :deep(.q-field__control) {
  cursor: pointer;
}

.pp-app-edit-line__url :deep(input) {
  cursor: pointer;
  color: var(--q-primary);
  text-decoration: underline;
  text-underline-offset: 2px;
}
</style>