<template>
  <FilterSidebar
    :model-value="modelValue"
    :title="isAddMode ? 'Add item' : 'Edit order line'"
    width="min(480px, 92vw)"
    :resizable="false"
    @update:model-value="$emit('update:modelValue', $event)"
  >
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
      <q-input
        v-model="originOrderNumber"
        outlined
        dense
        hide-bottom-space
        clearable
        label="Order number"
      />
      <div class="column q-gutter-xs">
        <div class="row items-center justify-between">
          <span class="text-caption text-weight-medium">Tracking</span>
          <TfBtn
            variant="tertiary"
            size="sm"
            icon="ph ph-plus"
            label="Add tracker"
            @click="addTracker"
          />
        </div>
        <div
          v-for="idx in trackerIndices"
          :key="`dlg-track-${idx}`"
          class="row items-center q-gutter-xs no-wrap"
        >
          <q-input
            :model-value="trackingUrls[idx] ?? ''"
            outlined
            dense
            hide-bottom-space
            clearable
            class="col"
            :label="`Tracking URL ${trackerIndices.length > 1 ? idx + 1 : ''}`.trim()"
            type="url"
            @update:model-value="(v) => updateTrackingUrl(idx, v)"
          >
            <template #append>
              <q-icon
                v-if="(trackingUrls[idx] ?? '').trim()"
                name="ph ph-arrow-square-out"
                class="cursor-pointer"
                @click.stop="openPpOrderLineUrl(trackingUrls[idx] ?? '')"
              />
            </template>
          </q-input>
          <q-input
            :model-value="trackingIds[idx] ?? ''"
            outlined
            dense
            hide-bottom-space
            clearable
            class="col-5"
            :label="`Tracking ID ${trackerIndices.length > 1 ? idx + 1 : ''}`.trim()"
            @update:model-value="(v) => updateTrackingId(idx, v)"
          />
          <TfBtn
            v-if="trackerIndices.length > 1 || (trackingUrls[idx] ?? '').trim().length > 0 || (trackingIds[idx] ?? '').trim().length > 0"
            variant="icon"
            size="sm"
            icon="ph ph-x"
            :aria-label="`Remove tracker ${idx + 1}`"
            @click="removeTracker(idx)"
          />
        </div>
      </div>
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
      <q-select
        v-model="placementStatus"
        outlined
        dense
        emit-value
        map-options
        label="Fulfillment"
        :options="placementOptions"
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
      <q-input
        v-model.number="placedQty"
        outlined
        dense
        hide-bottom-space
        type="number"
        min="0"
        step="1"
        clearable
        label="Ordered quantity"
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
        <div class="text-caption text-grey-7 q-mb-xs">
          Split placements (batches)
        </div>
        <div v-if="batchesQuery.isPending.value" class="text-caption text-grey-6">
          Loading batches…
        </div>
        <div v-else-if="!batches.length" class="text-caption text-grey-6">
          No split batches recorded yet.
        </div>
        <q-list v-else dense bordered separator class="rounded-borders">
          <q-item v-for="b in batches" :key="b.id" class="column items-stretch">
            <div class="row items-center justify-between no-wrap q-gutter-xs">
              <q-item-section>
                <q-item-label class="text-weight-medium">
                  Order #{{ b.origin_order_number || '—' }}
                </q-item-label>
                <q-item-label caption>
                  Placed: {{ b.placed_qty }} · UK Good: {{ b.uk_good_received }}
                  <span v-if="b.web_purchase_price != null">
                    · {{ b.currency_code || '' }} {{ b.web_purchase_price }}
                  </span>
                </q-item-label>
              </q-item-section>
              <TfBtn
                v-if="b.placed_qty - b.uk_good_received > 0"
                variant="tertiary"
                size="sm"
                color="negative"
                label="Store cancel"
                @click="toggleStoreCancelBatch(b.id, b.placed_qty - b.uk_good_received)"
              />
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
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { computed, ref, watch } from 'vue';
import FilterSidebar from 'src/components/FilterSidebar.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { usePpPeopleGroupsQuery } from '../composables/usePpPeopleGroupsQuery';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import type {
  PpOrderLine,
  PpOrderLinePlacementStatus,
  PpStaffOrderLineUpdatePayload,
  PpStaffOrderLineWritePayload,
} from '../types/ppPurchaseRequest';
import { PP_ORDER_LINE_STAFF_PLACEMENT_OPTIONS } from '../utils/ppOrderLinePlacement';
import {
  buildPpStaffOrderLineUpdate,
  buildPpStaffOrderLineWrite,
} from '../utils/ppStaffOrderLineUpdate';
import {
  normalizePpTrackingUrls,
  openPpOrderLineUrl,
  ppOrderLineHostLabel,
} from '../utils/ppOrderLineUrl';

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

const batchesQuery = useQuery({
  queryKey: computed(() => ['pp-line-batches', authStore.tenantId, props.editLine?.id]),
  queryFn: async () => {
    const tid = authStore.tenantId;
    const lid = props.editLine?.id;
    if (tid == null || lid == null) return [];
    return ppPurchaseRequestRepository.listPurchaseBatchesForLine(tid, lid);
  },
  enabled: computed(
    () => props.modelValue && !isAddMode.value && props.editLine?.id != null && authStore.tenantId != null,
  ),
});
const batches = computed(() => batchesQuery.data.value ?? []);

const supplierType = ref<'supplier'>('supplier');
const supplierGroupsQuery = usePpPeopleGroupsQuery(supplierType);
const url = ref('');
const originOrderNumber = ref('');
const trackingUrls = ref<string[]>(['']);
const trackingIds = ref<string[]>(['']);
const neededQty = ref<number | null>(null);
const description = ref('');
const productName = ref('');
const imageUrl = ref('');
const unitPrice = ref<number | null>(null);
const supplierGroupId = ref<number | null>(null);
const placementStatus = ref<PpOrderLinePlacementStatus>('requested');
const cartQty = ref<number | null>(null);
const placedQty = ref<number | null>(null);

const placementOptions = PP_ORDER_LINE_STAFF_PLACEMENT_OPTIONS;

const supplierOptions = computed(() =>
  (supplierGroupsQuery.data.value ?? []).map((g) => ({
    label: g.name,
    value: g.id,
  })),
);

const storeLabel = computed(() => ppOrderLineHostLabel(url.value));

const resetForm = () => {
  url.value = '';
  originOrderNumber.value = '';
  trackingUrls.value = [''];
  trackingIds.value = [''];
  neededQty.value = null;
  description.value = '';
  productName.value = '';
  imageUrl.value = '';
  unitPrice.value = null;
  supplierGroupId.value = null;
  placementStatus.value = 'requested';
  cartQty.value = null;
  placedQty.value = null;
};

const populateFromEdit = () => {
  const line = props.editLine;
  if (!line) return;
  url.value = line.url;
  originOrderNumber.value = line.origin_order_number?.trim() ?? '';
  const existingTrackers = normalizePpTrackingUrls(line.tracking_urls, line.tracking_url);
  const existingIds = normalizePpTrackingUrls(line.tracking_ids, line.tracking_id);
  const rowCount = Math.max(existingTrackers.length, existingIds.length, 1);
  trackingUrls.value = Array.from({ length: rowCount }, (_, i) => existingTrackers[i] ?? '');
  trackingIds.value = Array.from({ length: rowCount }, (_, i) => existingIds[i] ?? '');
  neededQty.value = Number(line.needed_qty);
  description.value = line.description?.trim() ?? '';
  productName.value = line.product_name?.trim() ?? '';
  imageUrl.value = line.image_url?.trim() ?? '';
  unitPrice.value = line.unit_price == null ? null : Number(line.unit_price);
  supplierGroupId.value = line.pp_supplier_group_id;
  placementStatus.value = line.placement_status === 'none' ? 'requested' : line.placement_status;
  cartQty.value = line.cart_qty == null ? null : Number(line.cart_qty);
  placedQty.value = line.placed_qty == null ? null : Number(line.placed_qty);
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

const trackerIndices = computed(() => {
  const count = Math.max(trackingUrls.value.length, trackingIds.value.length, 1);
  return Array.from({ length: count }, (_, i) => i);
});

const addTracker = () => {
  trackingUrls.value = [...trackingUrls.value, ''];
  trackingIds.value = [...trackingIds.value, ''];
};

const updateTrackingUrl = (idx: number, val: string | number | null) => {
  const next = [...trackingUrls.value];
  next[idx] = val == null ? '' : String(val);
  trackingUrls.value = next;
};

const updateTrackingId = (idx: number, val: string | number | null) => {
  const next = [...trackingIds.value];
  next[idx] = val == null ? '' : String(val);
  trackingIds.value = next;
};

const removeTracker = (idx: number) => {
  if (trackerIndices.value.length <= 1) {
    trackingUrls.value = [''];
    trackingIds.value = [''];
    return;
  }
  trackingUrls.value = trackingUrls.value.filter((_, i) => i !== idx);
  trackingIds.value = trackingIds.value.filter((_, i) => i !== idx);
};

const formInput = () => {
  const normalizedTrackers = normalizePpTrackingUrls(trackingUrls.value);
  const normalizedTrackingIds = normalizePpTrackingUrls(trackingIds.value);
  return {
    url: url.value.trim(),
    origin_order_number: originOrderNumber.value.trim() || null,
    tracking_url: normalizedTrackers[0] ?? null,
    tracking_urls: normalizedTrackers,
    tracking_id: normalizedTrackingIds[0] ?? null,
    tracking_ids: normalizedTrackingIds,
    needed_qty: neededQty.value as number,
    description: description.value.trim() || null,
    product_name: productName.value.trim() || null,
    image_url: imageUrl.value.trim() || null,
    unit_price: unitPrice.value,
    pp_supplier_group_id: supplierGroupId.value,
    placement_status: placementStatus.value,
    cart_qty: cartQty.value ?? 0,
    placed_qty: placedQty.value,
  };
};

const submit = () => {
  if (!canSubmit.value || neededQty.value == null) return;
  if (isAddMode.value) {
    emit('create', buildPpStaffOrderLineWrite(formInput()));
    return;
  }
  const line = props.editLine;
  if (!line) return;
  emit('submit', buildPpStaffOrderLineUpdate(line, formInput()));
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