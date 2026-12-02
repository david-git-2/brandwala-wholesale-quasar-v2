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
            Ordered {{ batch?.placed_qty ?? 0 }} · UK Good {{ batch?.uk_good_received ?? 0 }}
          </div>
        </div>
        <q-space />
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" />
      </q-card-section>

      <q-separator />

      <q-card-section class="q-gutter-y-sm scroll" style="max-height: 75vh">
        <div class="row items-center justify-between">
          <div class="text-caption text-weight-medium text-grey-7">
            Parcels ({{ parcels.length }})
          </div>
          <TfBtn
            variant="secondary"
            size="sm"
            icon="ph ph-plus"
            label="Add parcel"
            :loading="saving"
            :disable="saving"
            @click="addQuickParcel"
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
                :model-value="true"
                :disable="parcel.status === 'received' || saving"
                dense
                label="In this parcel"
                @update:model-value="(val) => { if (!val) emit('delete-parcel', parcel.id); }"
              />
              <span class="font-mono text-weight-medium">{{ parcel.tracking_number }}</span>
              <q-badge
                :color="parcel.status === 'received' ? 'positive' : 'amber-8'"
                :label="parcel.status === 'received' ? `Arrived (${parcel.received_qty})` : 'Pending'"
              />
            </div>
            <div class="row items-center q-gutter-xs">
              <TfBtn
                v-if="parcel.tracking_url"
                variant="icon"
                size="sm"
                icon="ph ph-arrow-square-out"
                aria-label="Open tracking URL"
                @click="openPpOrderLineUrl(parcel.tracking_url)"
              />
              <TfBtn
                v-if="parcel.status !== 'received'"
                variant="icon"
                size="sm"
                color="negative"
                icon="ph ph-trash"
                aria-label="Delete parcel"
                :disable="saving"
                @click="emit('delete-parcel', parcel.id)"
              />
            </div>
          </div>

          <div class="row q-col-gutter-xs">
            <div class="col-12 col-sm-6">
              <q-input
                :model-value="parcelDrafts[parcel.id]?.trackingNumber ?? ''"
                outlined
                dense
                hide-bottom-space
                label="Parcel Name / Tracking ID *"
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
                label="Tracking URL"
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
                label="Dispatch Time"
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
                label="Estimated Arrival (ETA)"
                :disable="saving"
                @update:model-value="(v) => setParcelField(parcel.id, 'estimatedArrivalAt', String(v ?? ''))"
              />
            </div>
          </div>

          <div class="row items-center justify-between wrap q-gutter-xs">
            <q-checkbox
              v-if="canReceive"
              :model-value="parcel.status === 'received' || arrivedExpanded[parcel.id] === true"
              :disable="parcel.status === 'received' || saving"
              dense
              label="Arrived"
              @update:model-value="(val) => onToggleArrived(parcel, Boolean(val))"
            />
            <span v-else />
            <TfBtn
              variant="secondary"
              size="sm"
              label="Save parcel"
              :loading="saving"
              :disable="!(parcelDrafts[parcel.id]?.trackingNumber ?? '').trim()"
              @click="saveParcel(parcel.id)"
            />
          </div>

          <div
            v-if="canReceive && parcel.status !== 'received' && arrivedExpanded[parcel.id]"
            class="q-pa-sm rounded-borders pp-batch-parcels-dialog__receive-box q-gutter-y-xs"
          >
            <div class="text-caption text-grey-8">
              Confirm UK warehouse receipt for this parcel. Good pieces become available for cargo shipment.
            </div>
            <div class="row q-col-gutter-xs items-center">
              <div class="col-4 col-sm-3">
                <q-input
                  v-model.number="receiveDrafts[parcel.id]!.qty"
                  type="number"
                  min="1"
                  :max="remainingToReceive > 0 ? remainingToReceive : undefined"
                  step="1"
                  outlined
                  dense
                  hide-bottom-space
                  label="Qty *"
                  :disable="saving"
                />
              </div>
              <div class="col-8 col-sm-4">
                <q-select
                  v-model="receiveDrafts[parcel.id]!.condition"
                  :options="conditionOptions"
                  outlined
                  dense
                  hide-bottom-space
                  options-dense
                  emit-value
                  map-options
                  label="Condition"
                  :disable="saving"
                />
              </div>
              <div class="col-12 col-sm-5">
                <q-input
                  v-model="receiveDrafts[parcel.id]!.comment"
                  outlined
                  dense
                  hide-bottom-space
                  label="Comment / notes"
                  :disable="saving"
                />
              </div>
            </div>
            <div class="row justify-end q-gutter-xs">
              <TfBtn
                variant="tertiary"
                size="sm"
                label="Cancel"
                :disable="saving"
                @click="arrivedExpanded[parcel.id] = false"
              />
              <TfBtn
                variant="primary"
                size="sm"
                color="positive"
                label="Confirm arrival"
                :loading="saving"
                :disable="!receiveDrafts[parcel.id] || receiveDrafts[parcel.id]!.qty <= 0"
                @click="submitReceiveParcel(parcel.id)"
              />
            </div>
          </div>
        </q-card>

        <q-card
          v-for="op in orderParcels"
          :key="`sibling-${op.tracking_number}`"
          flat
          bordered
          class="q-pa-sm"
        >
          <div class="row items-center justify-between wrap q-gutter-xs">
            <div class="row items-center q-gutter-xs">
              <q-checkbox
                :model-value="false"
                :disable="saving"
                dense
                label="In this parcel"
                @update:model-value="(val) => { if (val) linkExistingParcel(op); }"
              />
              <span class="font-mono text-weight-medium">{{ op.tracking_number }}</span>
              <q-badge
                :color="op.status === 'received' ? 'positive' : 'grey-6'"
                outline
                :label="op.status === 'received' ? 'Arrived' : 'Other item in order'"
              />
            </div>
            <TfBtn
              v-if="op.tracking_url"
              variant="icon"
              size="sm"
              icon="ph ph-arrow-square-out"
              aria-label="Open tracking URL"
              @click="openPpOrderLineUrl(op.tracking_url)"
            />
          </div>
        </q-card>
      </q-card-section>

      <q-separator />
      <q-card-actions align="right">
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
}>();

const parcels = computed(() => props.batch?.parcels ?? []);
const remainingToReceive = computed(() => {
  if (!props.batch) return 0;
  return Math.max(0, props.batch.placed_qty - props.batch.uk_good_received);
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
};

const parcelDrafts = reactive<Record<number, ParcelDraft>>({});
const arrivedExpanded = reactive<Record<number, boolean>>({});
const receiveDrafts = reactive<
  Record<number, { qty: number; condition: 'good' | 'damaged' | 'wrong_item'; comment: string }>
>({});

const conditionOptions = [
  { label: 'Good', value: 'good' },
  { label: 'Damaged', value: 'damaged' },
  { label: 'Wrong item', value: 'wrong_item' },
];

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
      return;
    }
    for (const p of b.parcels ?? []) {
      parcelDrafts[p.id] = {
        trackingNumber: p.tracking_number,
        trackingUrl: p.tracking_url ?? '',
        dispatchedAt: toLocalInput(p.dispatched_at),
        estimatedArrivalAt: toLocalInput(p.estimated_arrival_at),
      };
      arrivedExpanded[p.id] = false;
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
    };
  }
  parcelDrafts[parcelId][field] = value;
};

const addQuickParcel = () => {
  if (!props.batch) return;
  const existingNames = new Set([
    ...parcels.value.map((p) => p.tracking_number.trim().toLowerCase()),
    ...orderParcels.value.map((p) => p.tracking_number.trim().toLowerCase()),
  ]);
  let idx = 1;
  while (existingNames.has(`parcel ${idx}`)) {
    idx += 1;
  }
  emit('save-parcel', {
    batchId: props.batch.id,
    parcelId: null,
    trackingNumber: `Parcel ${idx}`,
    trackingUrl: null,
    dispatchedAt: null,
    estimatedArrivalAt: null,
  });
};

const saveParcel = (parcelId: number) => {
  if (!props.batch) return;
  const draft = parcelDrafts[parcelId];
  if (!draft || !draft.trackingNumber.trim()) return;
  emit('save-parcel', {
    batchId: props.batch.id,
    parcelId,
    trackingNumber: draft.trackingNumber.trim(),
    trackingUrl: draft.trackingUrl.trim() || null,
    dispatchedAt: toIsoOrNull(draft.dispatchedAt),
    estimatedArrivalAt: toIsoOrNull(draft.estimatedArrivalAt),
  });
};

const onToggleArrived = (parcel: PpBatchParcel, checked: boolean) => {
  arrivedExpanded[parcel.id] = checked;
  if (checked && !receiveDrafts[parcel.id]) {
    receiveDrafts[parcel.id] = {
      qty: remainingToReceive.value > 0 ? remainingToReceive.value : 1,
      condition: 'good',
      comment: '',
    };
  }
};

const submitReceiveParcel = (parcelId: number) => {
  if (!props.batch) return;
  const draft = receiveDrafts[parcelId];
  if (!draft || draft.qty <= 0) return;
  emit('receive-parcel', {
    parcelId,
    batchId: props.batch.id,
    receivedQty: draft.qty,
    itemCondition: draft.condition,
    ...(draft.comment.trim() ? { comment: draft.comment.trim() } : {}),
  });
  arrivedExpanded[parcelId] = false;
};
</script>

<style scoped>
.pp-batch-parcels-dialog__receive-box {
  background: var(--tf-disabled-bg);
  border: 1px solid var(--tf-neutral-border);
}
</style>
