<template>
  <q-dialog
    :model-value="modelValue"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <q-card style="width: 620px; max-width: 95vw">
      <q-card-section class="row items-center q-pb-xs">
        <div>
          <div class="text-subtitle1 text-weight-bold">
            Parcels — Order #{{ batch?.origin_order_number || '—' }}
          </div>
          <div class="text-caption text-grey-7">
            Ordered {{ batch?.placed_qty ?? 0 }} · Allocated {{ totalAllocated }} · UK Good
            {{ batch?.uk_good_received ?? 0 }}
            <span v-if="unallocatedQty > 0"> · Unallocated {{ unallocatedQty }}</span>
          </div>
        </div>
        <q-space />
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" aria-label="Close" />
      </q-card-section>

      <q-separator />

      <q-card-section class="q-gutter-y-sm scroll" style="max-height: 75vh">
        <div class="row items-center justify-between wrap q-gutter-xs">
          <div class="row items-center q-gutter-xs">
            <div class="text-caption text-weight-medium text-grey-7">
              Parcels ({{ parcels.length }})
            </div>
            <q-checkbox
              v-if="canReceive && pendingParcels.length > 1"
              dense
              :model-value="allPendingSelected"
              :indeterminate="somePendingSelected && !allPendingSelected"
              label="Select pending"
              :disable="saving"
              @update:model-value="toggleSelectAllPending"
            />
          </div>
          <TfBtn
            v-if="unallocatedQty > 0"
            variant="tertiary"
            size="sm"
            label="Split remaining"
            :loading="saving"
            :disable="saving"
            @click="splitRemainingParcel"
          />
          <TfBtn
            v-if="!parcels.length || unallocatedQty > 0"
            variant="secondary"
            size="sm"
            icon="ph ph-plus"
            label="Add parcel"
            :loading="saving"
            :disable="saving"
            @click="() => addQuickParcel()"
          />
        </div>

        <div v-if="!parcels.length && !orderParcels.length" class="text-caption text-grey-6">
          No parcels recorded yet. Click "Add parcel" to create Parcel 1.
        </div>

        <q-card
          v-for="parcel in parcels"
          :key="`linked-${parcel.id}`"
          flat
          bordered
          class="q-pa-sm q-gutter-y-sm"
        >
          <div class="row items-center justify-between wrap q-gutter-xs">
            <div class="row items-center q-gutter-xs">
              <q-checkbox
                v-if="canReceive && parcel.status === 'pending'"
                dense
                :model-value="selectedIds.has(parcel.id)"
                :disable="saving"
                @update:model-value="(val) => toggleSelected(parcel.id, Boolean(val))"
              />
              <span class="font-mono text-weight-medium">{{ parcel.tracking_number }}</span>
              <q-badge
                :color="
                  parcel.status === 'received'
                    ? 'positive'
                    : parcel.status === 'lost'
                      ? 'negative'
                      : 'amber-8'
                "
                :label="parcelStatusLabel(parcel)"
              />
            </div>
            <div class="row items-center q-gutter-xs">
              <q-input
                v-if="parcel.status === 'pending'"
                :model-value="parcelDrafts[parcel.id]?.allocatedQty ?? 0"
                type="number"
                min="0"
                :max="batch?.placed_qty ?? undefined"
                step="1"
                outlined
                dense
                hide-bottom-space
                style="width: 6.5rem"
                label="Qty"
                :disable="saving"
                @update:model-value="(v) => setParcelAllocated(parcel.id, Number(v))"
              />
              <TfBtn
                v-if="canReceive && parcel.status === 'pending'"
                variant="primary"
                size="sm"
                color="positive"
                label="Mark arrived"
                :loading="saving"
                :disable="saving"
                @click="markArrived(parcel)"
              />
              <TfBtn
                v-if="canReceive && parcel.status === 'received'"
                variant="tertiary"
                size="sm"
                label="Undo arrival"
                :disable="saving"
                @click="batch && emit('unreceive-parcel', { parcelId: parcel.id, batchId: batch.id })"
              />
              <TfBtn
                v-if="parcel.status === 'pending'"
                variant="tertiary"
                size="sm"
                label="Lost"
                color="negative"
                :disable="saving"
                @click="markParcelLost(parcel.id)"
              />
              <TfBtn
                v-if="parcel.status === 'pending'"
                variant="icon"
                size="sm"
                color="negative"
                icon="ph ph-trash"
                aria-label="Remove parcel"
                @click="emit('delete-parcel', parcel.id)"
              />
            </div>
          </div>

          <q-expansion-item
            dense
            switch-toggle-side
            expand-separator
            label="Tracking & dates"
            header-class="text-caption text-grey-7"
          >
            <div class="q-pt-sm q-gutter-y-xs">
              <div class="row q-col-gutter-xs">
                <div class="col-12 col-sm-6">
                  <q-input
                    :model-value="parcelDrafts[parcel.id]?.trackingNumber ?? ''"
                    outlined
                    dense
                    hide-bottom-space
                    label="Parcel name / tracking ID"
                    :disable="saving"
                    @update:model-value="(v) => setParcelField(parcel.id, 'trackingNumber', String(v ?? ''))"
                  />
                </div>
                <div class="col-12 col-sm-6">
                  <q-input
                    :model-value="parcelDrafts[parcel.id]?.trackingUrl ?? ''"
                    outlined
                    dense
                    hide-bottom-space
                    label="Tracking URL (optional)"
                    :disable="saving"
                    @update:model-value="(v) => setParcelField(parcel.id, 'trackingUrl', String(v ?? ''))"
                  />
                </div>
                <div class="col-12 col-sm-6">
                  <q-input
                    :model-value="parcelDrafts[parcel.id]?.dispatchedAt ?? ''"
                    type="datetime-local"
                    outlined
                    dense
                    hide-bottom-space
                    stack-label
                    label="Dispatch (optional)"
                    :disable="saving"
                    @update:model-value="(v) => setParcelField(parcel.id, 'dispatchedAt', String(v ?? ''))"
                  />
                </div>
                <div class="col-12 col-sm-6">
                  <q-input
                    :model-value="parcelDrafts[parcel.id]?.estimatedArrivalAt ?? ''"
                    type="datetime-local"
                    outlined
                    dense
                    hide-bottom-space
                    stack-label
                    label="ETA (optional)"
                    :disable="saving"
                    @update:model-value="(v) => setParcelField(parcel.id, 'estimatedArrivalAt', String(v ?? ''))"
                  />
                </div>
              </div>
              <div class="row justify-end">
                <TfBtn
                  variant="secondary"
                  size="sm"
                  label="Save details"
                  :loading="saving"
                  :disable="!(parcelDrafts[parcel.id]?.trackingNumber ?? '').trim()"
                  @click="saveParcel(parcel.id)"
                />
              </div>
            </div>
          </q-expansion-item>
        </q-card>

        <div v-if="orderParcels.length" class="q-mt-sm">
          <div class="text-caption text-weight-medium text-grey-7">
            Same store order — other items
          </div>
          <div class="text-caption text-grey-6">
            Another item on this order already has a parcel. Put this item in that box if they shipped together.
          </div>
        </div>
        <q-card
          v-for="op in orderParcels"
          :key="`sibling-${op.tracking_number}`"
          flat
          bordered
          class="q-pa-sm"
        >
          <div class="row items-center justify-between wrap q-gutter-xs">
            <div class="column">
              <span class="font-mono text-weight-medium">{{ op.tracking_number }}</span>
              <span class="text-caption text-grey-6">Used by another item</span>
            </div>
            <div class="row items-center q-gutter-xs">
              <TfBtn
                v-if="op.tracking_url"
                variant="icon"
                size="sm"
                icon="ph ph-arrow-square-out"
                aria-label="Open tracking URL"
                @click="openPpOrderLineUrl(op.tracking_url)"
              />
              <TfBtn
                variant="secondary"
                size="sm"
                :label="`Put this item in ${op.tracking_number}`"
                :disable="saving"
                @click="linkExistingParcel(op)"
              />
            </div>
          </div>
        </q-card>
      </q-card-section>

      <q-separator />
      <q-card-actions class="row items-center justify-between wrap q-gutter-xs">
        <div class="row items-center q-gutter-xs">
          <TfBtn
            v-if="canReceive && pendingParcels.length > 0"
            variant="primary"
            size="sm"
            color="positive"
            :label="
              selectedPending.length > 0
                ? `Mark arrived (${selectedPending.length})`
                : `Arrive all pending (${pendingParcels.length})`
            "
            :loading="saving"
            :disable="saving"
            @click="markSelectedOrAllArrived"
          />
        </div>
        <TfBtn v-close-popup variant="tertiary" size="sm" label="Close" />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppPurchaseRequestRepository } from '../../repositories/ppPurchaseRequestRepository';
import type { PpBatchParcel, PpPurchaseBatch } from '../../types/ppPurchaseRequest';
import { openPpOrderLineUrl } from '../../utils/ppOrderLineUrl';

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    batch: PpPurchaseBatch | null;
    canReceive?: boolean;
    saving?: boolean;
  }>(),
  {
    canReceive: false,
    saving: false,
  },
);

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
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
  'receive-parcels': [
    payloads: Array<{
      parcelId: number;
      batchId: number;
      receivedQty: number;
      itemCondition: 'good' | 'damaged' | 'wrong_item';
    }>,
  ];
  'mark-parcel-lost': [parcelId: number];
  'unreceive-parcel': [payload: { parcelId: number; batchId: number }];
}>();

const parcels = computed(() => props.batch?.parcels ?? []);
const pendingParcels = computed(() => parcels.value.filter((p) => p.status === 'pending'));
const selectedIds = ref<Set<number>>(new Set());
const selectedPending = computed(() =>
  pendingParcels.value.filter((p) => selectedIds.value.has(p.id)),
);
const allPendingSelected = computed(
  () => pendingParcels.value.length > 0 && selectedPending.value.length === pendingParcels.value.length,
);
const somePendingSelected = computed(() => selectedPending.value.length > 0);

const toggleSelected = (parcelId: number, on: boolean) => {
  const next = new Set(selectedIds.value);
  if (on) next.add(parcelId);
  else next.delete(parcelId);
  selectedIds.value = next;
};

const toggleSelectAllPending = (on: boolean) => {
  selectedIds.value = on ? new Set(pendingParcels.value.map((p) => p.id)) : new Set();
};

const receivePayloadFor = (parcel: PpBatchParcel) => {
  const qty = Math.max(1, parcelDrafts[parcel.id]?.allocatedQty ?? parcel.allocated_qty ?? 1);
  return {
    parcelId: parcel.id,
    batchId: props.batch!.id,
    receivedQty: qty,
    itemCondition: 'good' as const,
  };
};

const markSelectedOrAllArrived = () => {
  const targets = selectedPending.value.length > 0 ? selectedPending.value : pendingParcels.value;
  if (!props.batch || targets.length === 0) return;
  emit('receive-parcels', targets.map(receivePayloadFor));
  selectedIds.value = new Set();
};
const totalAllocated = computed(() =>
  parcels.value
    .filter((p) => p.status !== 'lost')
    .reduce((sum, p) => sum + (p.allocated_qty ?? 0), 0),
);
const unallocatedQty = computed(() => {
  if (!props.batch) return 0;
  return Math.max(0, props.batch.placed_qty - totalAllocated.value);
});
const toLocalInput = (iso: string | null | undefined): string => {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
};

const toIsoOrNull = (val: string): string | null => {
  const trimmed = val.trim();
  if (!trimmed) return null;
  const d = new Date(trimmed);
  return Number.isNaN(d.getTime()) ? null : d.toISOString();
};

type ParcelDraft = {
  trackingNumber: string;
  trackingUrl: string;
  dispatchedAt: string;
  estimatedArrivalAt: string;
  allocatedQty: number;
};

const parcelDrafts = reactive<Record<number, ParcelDraft>>({});

const authStore = useAuthStore();

type SiblingOrderParcel = {
  tracking_number: string;
  tracking_url: string | null;
  dispatched_at: string | null;
  estimated_arrival_at: string | null;
  status: 'pending' | 'received';
};

const orderParcels = ref<SiblingOrderParcel[]>([]);

const loadSiblingOrderParcels = async (b: PpPurchaseBatch | null) => {
  const tid = authStore.tenantId;
  if (!b || !tid || !b.origin_order_number.trim()) {
    orderParcels.value = [];
    return;
  }
  try {
    orderParcels.value = await ppPurchaseRequestRepository.listParcelsForOrderNumber(
      tid,
      b.origin_order_number,
      b.id,
      props.canReceive ? null : authStore.customerGroupMemberId,
    );
  } catch {
    orderParcels.value = [];
  }
};

const linkExistingParcel = (op: SiblingOrderParcel) => {
  if (!props.batch) return;
  emit('save-parcel', {
    batchId: props.batch.id,
    parcelId: null,
    trackingNumber: op.tracking_number,
    trackingUrl: op.tracking_url,
    dispatchedAt: op.dispatched_at,
    estimatedArrivalAt: op.estimated_arrival_at,
  });
};

watch(
  () => [props.modelValue, props.batch] as const,
  ([open, b]) => {
    if (!open || !b) {
      orderParcels.value = [];
      selectedIds.value = new Set();
      return;
    }
    for (const p of b.parcels ?? []) {
      parcelDrafts[p.id] = {
        trackingNumber: p.tracking_number,
        trackingUrl: p.tracking_url ?? '',
        dispatchedAt: toLocalInput(p.dispatched_at),
        estimatedArrivalAt: toLocalInput(p.estimated_arrival_at),
        allocatedQty: p.allocated_qty ?? 0,
      };
    }
    void loadSiblingOrderParcels(b);
  },
  { immediate: true, deep: true },
);

const setParcelField = (parcelId: number, field: keyof ParcelDraft, value: string) => {
  if (!parcelDrafts[parcelId]) {
    parcelDrafts[parcelId] = {
      trackingNumber: '',
      trackingUrl: '',
      dispatchedAt: '',
      estimatedArrivalAt: '',
      allocatedQty: 0,
    };
  }
  (parcelDrafts[parcelId] as Record<string, unknown>)[field] = value;
};

const parcelStatusLabel = (parcel: PpBatchParcel): string => {
  if (parcel.status === 'received') return `Arrived (${parcel.received_qty})`;
  if (parcel.status === 'lost') return `Lost (${parcel.allocated_qty})`;
  return `Pending (${parcel.allocated_qty})`;
};

const setParcelAllocated = (parcelId: number, value: number) => {
  if (!parcelDrafts[parcelId]) return;
  parcelDrafts[parcelId].allocatedQty = Number.isFinite(value) && value >= 0 ? value : 0;
};

const splitRemainingParcel = () => {
  if (!props.batch || unallocatedQty.value <= 0) return;
  addQuickParcel(unallocatedQty.value);
};

const addQuickParcel = (allocatedQty?: number) => {
  if (!props.batch) return;
  const existingNames = new Set([
    ...parcels.value.map((p) => p.tracking_number.trim().toLowerCase()),
    ...orderParcels.value.map((p) => p.tracking_number.trim().toLowerCase()),
  ]);
  let idx = 1;
  while (existingNames.has(`parcel ${idx}`)) {
    idx += 1;
  }
  (emit as any)('save-parcel', {
    batchId: props.batch.id,
    parcelId: null,
    trackingNumber: `Parcel ${idx}`,
    trackingUrl: null,
    dispatchedAt: null,
    estimatedArrivalAt: null,
    allocatedQty: allocatedQty ?? (unallocatedQty.value > 0 ? unallocatedQty.value : undefined),
  });
};

const markParcelLost = (parcelId: number) => {
  emit('mark-parcel-lost', parcelId);
};

const saveParcel = (parcelId: number) => {
  if (!props.batch) return;
  const draft = parcelDrafts[parcelId];
  if (!draft || !draft.trackingNumber.trim()) return;
  (emit as any)('save-parcel', {
    batchId: props.batch.id,
    parcelId,
    trackingNumber: draft.trackingNumber.trim(),
    trackingUrl: draft.trackingUrl.trim() || null,
    dispatchedAt: toIsoOrNull(draft.dispatchedAt),
    estimatedArrivalAt: toIsoOrNull(draft.estimatedArrivalAt),
    allocatedQty: draft.allocatedQty,
  });
};

const markArrived = (parcel: PpBatchParcel) => {
  if (!props.batch) return;
  const qty = Math.max(
    1,
    parcelDrafts[parcel.id]?.allocatedQty ?? parcel.allocated_qty ?? 1,
  );
  emit('receive-parcel', {
    parcelId: parcel.id,
    batchId: props.batch.id,
    receivedQty: qty,
    itemCondition: 'good',
  });
};
</script>
