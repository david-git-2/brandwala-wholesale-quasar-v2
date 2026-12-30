<template>
  <q-dialog
    :model-value="modelValue"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <q-card style="width: 720px; max-width: 96vw">
      <q-card-section class="row items-center q-pb-xs">
        <div>
          <div class="row items-center q-gutter-x-xs">
            <span class="text-subtitle1 text-weight-bold">
              Order #{{ originOrderNumber }}
            </span>
            <TfBtn
              v-if="overview?.order_url"
              variant="icon"
              size="sm"
              icon="ph ph-arrow-square-out"
              aria-label="Open supplier order page"
              @click="openPpOrderLineUrl(overview.order_url)"
            />
          </div>
          <div class="text-caption text-grey-7">
            All items &amp; parcels under this store order
          </div>
        </div>
        <q-space />
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" aria-label="Close" />
      </q-card-section>

      <q-separator />

      <q-card-section v-if="loading" class="text-center q-pa-lg">
        <q-spinner size="md" color="primary" />
      </q-card-section>

      <q-card-section v-else class="q-gutter-y-md scroll" style="max-height: 75vh">
        <q-banner
          v-if="overview?.has_issued_ap_bill"
          dense
          rounded
          class="bg-amber-1 text-amber-10"
        >
          <template #avatar>
            <q-icon name="ph ph-lock" color="warning" />
          </template>
          Store AP Bill {{ overview.ap_bill_invoice_no || '' }} is issued — item quantities are locked.
        </q-banner>

        <div class="column q-gutter-y-sm">
          <div class="row items-center justify-between">
            <div class="text-caption text-weight-medium text-grey-7">
              All Parcels ({{ parcels.length }})
            </div>
            <TfBtn
              v-if="items.length > 0"
              variant="secondary"
              size="sm"
              icon="ph ph-plus"
              label="Add parcel"
              :disable="busy"
              @click="addQuickParcel"
            />
          </div>

          <div v-if="!parcels.length" class="text-caption text-grey-6">
            No parcels recorded for this order yet.
          </div>

          <q-card
            v-for="parcel in parcels"
            :key="parcel.id"
            flat
            bordered
            class="q-pa-sm q-gutter-y-sm"
          >
            <div class="row items-center justify-between wrap q-gutter-xs">
              <div class="row items-center q-gutter-xs">
                <span class="font-mono text-weight-medium">{{ parcel.tracking_number }}</span>
                <span class="text-caption text-grey-7">· {{ parcel.product_name }}</span>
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
                  :disable="busy"
                  @click="removeParcel(parcel.id)"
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
                  :disable="busy"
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
                  :disable="busy"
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
                  :disable="busy"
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
                  :disable="busy"
                  @update:model-value="(v) => setParcelField(parcel.id, 'estimatedArrivalAt', String(v ?? ''))"
                />
              </div>
            </div>

            <div class="row justify-end">
              <TfBtn
                variant="secondary"
                size="sm"
                label="Save parcel"
                :disable="busy || !(parcelDrafts[parcel.id]?.trackingNumber ?? '').trim()"
                @click="saveParcel(parcel)"
              />
            </div>
          </q-card>
        </div>

        <q-separator />

        <div class="column q-gutter-y-xs">
          <div class="text-caption text-weight-medium text-grey-7">
            Items in Order ({{ items.length }})
          </div>
          <q-card v-for="item in items" :key="item.batch_id" flat bordered class="q-pa-sm">
            <div class="row items-center q-col-gutter-xs">
              <div class="col-12 col-sm-5">
                <div class="text-weight-medium ellipsis">{{ item.product_name }}</div>
                <div class="text-caption text-grey-7">
                  Needed {{ item.needed_qty }} · UK Good {{ item.uk_good_received }}
                </div>
              </div>
              <div class="col-5 col-sm-3">
                <q-input
                  :model-value="itemDrafts[item.batch_id]?.placedQty ?? item.placed_qty"
                  type="number"
                  min="1"
                  :max="item.needed_qty"
                  step="1"
                  outlined
                  dense
                  hide-bottom-space
                  label="Ordered Qty"
                  :readonly="item.has_issued_ap_bill"
                  :disable="busy"
                  @update:model-value="(v) => setItemField(item.batch_id, 'placedQty', Number(v))"
                />
              </div>
              <div class="col-5 col-sm-3">
                <q-input
                  :model-value="itemDrafts[item.batch_id]?.webPrice ?? item.web_purchase_price"
                  type="number"
                  min="0"
                  step="0.01"
                  outlined
                  dense
                  hide-bottom-space
                  label="Web Price"
                  :disable="busy"
                  @update:model-value="(v) => setItemField(item.batch_id, 'webPrice', v === '' ? null : Number(v))"
                />
              </div>
              <div class="col-2 col-sm-1 row justify-end">
                <TfBtn
                  variant="icon"
                  size="sm"
                  icon="ph ph-check"
                  color="positive"
                  :disable="busy"
                  aria-label="Save item"
                  @click="saveItem(item)"
                />
              </div>
            </div>
          </q-card>
        </div>
      </q-card-section>

      <q-separator />
      <q-card-actions align="right">
        <TfBtn v-close-popup variant="tertiary" size="sm" label="Close" />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { useQueryClient } from '@tanstack/vue-query';
import { computed, reactive, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppPurchaseRequestRepository } from '../../repositories/ppPurchaseRequestRepository';
import { openPpOrderLineUrl } from '../../utils/ppOrderLineUrl';

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    originOrderNumber: string;
    primaryBatchId?: number | null;
    canReceive?: boolean;
  }>(),
  {
    primaryBatchId: null,
    canReceive: false,
  },
);

defineEmits<{
  'update:modelValue': [value: boolean];
}>();

const authStore = useAuthStore();
const queryClient = useQueryClient();

type OrderOverview = Awaited<ReturnType<typeof ppPurchaseRequestRepository.getOrderOverview>>;
type OverviewItem = OrderOverview['items'][number];
type OverviewParcel = OrderOverview['parcels'][number];

const loading = ref(false);
const saving = ref(false);
const busy = computed(() => loading.value || saving.value);
const overview = ref<OrderOverview | null>(null);
const items = computed(() => overview.value?.items ?? []);
const parcels = computed(() => overview.value?.parcels ?? []);

const itemDrafts = reactive<
  Record<number, { placedQty: number; webPrice: number | null }>
>({});
const parcelDrafts = reactive<
  Record<
    number,
    { trackingNumber: string; trackingUrl: string; dispatchedAt: string; estimatedArrivalAt: string }
  >
>({});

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

const invalidateOrderLines = () => {
  void queryClient.invalidateQueries({ queryKey: ['pp-purchase-staff-order-lines', authStore.tenantId] });
  void queryClient.invalidateQueries({ queryKey: ['pp-purchase-supplier-order-lines', authStore.tenantId] });
};

const loadOverview = async () => {
  const tid = authStore.tenantId;
  if (!tid || !props.originOrderNumber.trim()) return;
  loading.value = true;
  try {
    const data = await ppPurchaseRequestRepository.getOrderOverview(
      tid,
      props.originOrderNumber,
      props.canReceive ? null : authStore.customerGroupMemberId,
    );
    overview.value = data;
    for (const it of data.items) {
      itemDrafts[it.batch_id] = {
        placedQty: it.placed_qty,
        webPrice: it.web_purchase_price,
      };
    }
    for (const p of data.parcels) {
      parcelDrafts[p.id] = {
        trackingNumber: p.tracking_number,
        trackingUrl: p.tracking_url ?? '',
        dispatchedAt: toLocalInput(p.dispatched_at),
        estimatedArrivalAt: toLocalInput(p.estimated_arrival_at),
      };
    }
  } catch (err) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not load order overview.');
  } finally {
    loading.value = false;
  }
};

watch(
  () => [props.modelValue, props.originOrderNumber] as const,
  ([open]) => {
    if (open) void loadOverview();
  },
  { immediate: true },
);

const setItemField = (
  batchId: number,
  field: 'placedQty' | 'webPrice',
  val: number | null,
) => {
  if (!itemDrafts[batchId]) {
    itemDrafts[batchId] = { placedQty: 1, webPrice: null };
  }
  if (field === 'placedQty') {
    itemDrafts[batchId].placedQty = val ?? 1;
  } else {
    itemDrafts[batchId].webPrice = val;
  }
};

const setParcelField = (
  parcelId: number,
  field: 'trackingNumber' | 'trackingUrl' | 'dispatchedAt' | 'estimatedArrivalAt',
  val: string,
) => {
  if (!parcelDrafts[parcelId]) {
    parcelDrafts[parcelId] = {
      trackingNumber: '',
      trackingUrl: '',
      dispatchedAt: '',
      estimatedArrivalAt: '',
    };
  }
  parcelDrafts[parcelId][field] = val;
};

const saveItem = async (item: OverviewItem) => {
  const tid = authStore.tenantId;
  const draft = itemDrafts[item.batch_id];
  if (!tid || !draft) return;
  saving.value = true;
  try {
    await ppPurchaseRequestRepository.upsertOrderLinePurchaseBatch(tid, {
      orderLineId: item.order_line_id,
      batchId: item.batch_id,
      originOrderNumber: props.originOrderNumber,
      placedQty: draft.placedQty,
      webPurchasePrice: draft.webPrice,
      peopleGroupMemberId: props.canReceive ? null : authStore.customerGroupMemberId,
    });
    showSuccessNotification('Order item updated.');
    invalidateOrderLines();
    await loadOverview();
  } catch (err) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not update item.');
  } finally {
    saving.value = false;
  }
};

const addQuickParcel = async () => {
  const tid = authStore.tenantId;
  const targetBatchId = props.primaryBatchId ?? items.value[0]?.batch_id;
  if (!tid || !targetBatchId) return;
  const existingNames = new Set(
    parcels.value.map((p) => p.tracking_number.trim().toLowerCase()),
  );
  let idx = 1;
  while (existingNames.has(`parcel ${idx}`)) idx += 1;
  saving.value = true;
  try {
    await ppPurchaseRequestRepository.upsertBatchParcel(tid, {
      batchId: targetBatchId,
      trackingNumber: `Parcel ${idx}`,
      peopleGroupMemberId: props.canReceive ? null : authStore.customerGroupMemberId,
    });
    showSuccessNotification(`Parcel ${idx} added.`);
    invalidateOrderLines();
    await loadOverview();
  } catch (err) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not add parcel.');
  } finally {
    saving.value = false;
  }
};

const saveParcel = async (parcel: OverviewParcel) => {
  const tid = authStore.tenantId;
  const draft = parcelDrafts[parcel.id];
  const targetBatchId = parcel.purchase_batch_id ?? props.primaryBatchId ?? items.value[0]?.batch_id;
  if (!tid || !draft || !targetBatchId) return;
  saving.value = true;
  try {
    await ppPurchaseRequestRepository.upsertBatchParcel(tid, {
      batchId: targetBatchId,
      parcelId: parcel.id,
      trackingNumber: draft.trackingNumber.trim(),
      trackingUrl: draft.trackingUrl.trim() || null,
      dispatchedAt: toIsoOrNull(draft.dispatchedAt),
      estimatedArrivalAt: toIsoOrNull(draft.estimatedArrivalAt),
      peopleGroupMemberId: props.canReceive ? null : authStore.customerGroupMemberId,
    });
    showSuccessNotification('Parcel updated.');
    invalidateOrderLines();
    await loadOverview();
  } catch (err) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not update parcel.');
  } finally {
    saving.value = false;
  }
};

const removeParcel = async (parcelId: number) => {
  const tid = authStore.tenantId;
  if (!tid) return;
  saving.value = true;
  try {
    await ppPurchaseRequestRepository.deleteBatchParcel(
      tid,
      parcelId,
      props.canReceive ? null : authStore.customerGroupMemberId,
    );
    showSuccessNotification('Parcel removed.');
    invalidateOrderLines();
    await loadOverview();
  } catch (err) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not remove parcel.');
  } finally {
    saving.value = false;
  }
};
</script>
