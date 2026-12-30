<template>
  <q-dialog
    :model-value="modelValue"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <q-card style="width: 460px; max-width: 95vw">
      <q-card-section class="row items-center q-pb-xs">
        <div class="text-subtitle1 text-weight-bold">
          {{ isCreateMode ? 'Add Order' : `Edit Order #${batch?.origin_order_number}` }}
        </div>
        <q-space />
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" aria-label="Close" />
      </q-card-section>

      <q-separator />

      <q-card-section class="q-gutter-y-sm">
        <q-banner
          v-if="isLockedByIssuedBill"
          dense
          rounded
          class="bg-amber-1 text-amber-10"
        >
          <template #avatar>
            <q-icon name="ph ph-lock" color="warning" />
          </template>
          Store AP Bill {{ batch?.ap_bill_invoice_no || '' }} is issued — Order # and Ordered Qty are locked. Void or revert to draft to edit.
        </q-banner>

        <div
          v-if="!isLockedByIssuedBill && (loadingSuggestions || availableOrderOptions.length > 0)"
          class="column q-gutter-y-xs"
        >
          <div class="row items-center q-gutter-x-xs text-caption text-grey-7">
            <span>Open orders{{ storeHost ? ` for ${storeHost}` : '' }}</span>
            <q-spinner v-if="loadingSuggestions" size="12px" color="primary" />
          </div>
          <div v-if="availableOrderOptions.length > 0" class="row wrap q-gutter-xs">
            <q-chip
              v-for="opt in availableOrderOptions"
              :key="opt.value"
              clickable
              dense
              size="sm"
              :outline="originOrderNumber.trim() !== opt.value"
              :color="originOrderNumber.trim() === opt.value ? 'primary' : 'grey-8'"
              :text-color="originOrderNumber.trim() === opt.value ? 'white' : undefined"
              @click="selectOrderSuggestion(opt)"
            >
              <span class="font-mono text-weight-medium">#{{ opt.value }}</span>
              <span class="q-ml-xs text-caption">
                ({{ opt.lineCount }} {{ opt.lineCount === 1 ? 'item' : 'items' }} · {{ opt.totalQty }} pcs)
              </span>
            </q-chip>
          </div>
        </div>

        <div class="row q-col-gutter-sm">
          <div class="col-12 col-sm-7">
            <q-input
              v-model="originOrderNumber"
              outlined
              dense
              hide-bottom-space
              :readonly="isLockedByIssuedBill"
              :autofocus="!isLockedByIssuedBill"
              label="Order ID *"
              :disable="saving"
              @keyup.enter="submitOrder"
            />
          </div>
          <div class="col-12 col-sm-5">
            <q-input
              v-model.number="placedQty"
              type="number"
              min="1"
              :max="maxAllowedQty > 0 ? maxAllowedQty : undefined"
              step="1"
              outlined
              dense
              hide-bottom-space
              :label="`Quantity * (max ${maxAllowedQty})`"
              :readonly="isLockedByIssuedBill"
              :disable="saving"
              @keyup.enter="submitOrder"
            />
          </div>
          <div class="col-12">
            <q-input
              v-model="orderUrl"
              outlined
              dense
              clearable
              hide-bottom-space
              type="url"
              label="Supplier Order URL (optional)"
              :disable="saving"
            >
              <template v-if="orderUrl.trim()" #append>
                <q-icon
                  name="ph ph-arrow-square-out"
                  class="cursor-pointer"
                  @click.stop="openPpOrderLineUrl(orderUrl)"
                />
              </template>
            </q-input>
          </div>
          <div class="col-12">
            <q-input
              v-model.number="webPurchasePrice"
              type="number"
              min="0"
              step="0.01"
              outlined
              dense
              hide-bottom-space
              label="Web Purchase Price"
              :disable="saving"
            />
          </div>
        </div>
      </q-card-section>

      <q-separator />
      <q-card-actions class="justify-between">
        <TfBtn
          v-if="!isCreateMode && canDeleteBatch"
          variant="tertiary"
          size="sm"
          color="negative"
          icon="ph ph-trash"
          label="Delete"
          :disable="saving"
          @click="emit('delete-batch', batch!.id)"
        />
        <span v-else />
        <div class="row q-gutter-xs">
          <TfBtn v-close-popup variant="tertiary" size="sm" label="Cancel" :disable="saving" />
          <TfBtn
            variant="primary"
            size="sm"
            :label="isCreateMode ? 'Add order' : 'Save'"
            :loading="saving"
            :disable="!canSaveOrder"
            @click="submitOrder"
          />
        </div>
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppPurchaseRequestRepository } from '../../repositories/ppPurchaseRequestRepository';
import type { PpPurchaseBatch } from '../../types/ppPurchaseRequest';
import { openPpOrderLineUrl } from '../../utils/ppOrderLineUrl';

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    batch: PpPurchaseBatch | null;
    neededQty: number;
    totalPlacedOther: number;
    supplierGroupId?: number | null;
    storeHost?: string;
    existingOrderNumbers?: string[];
    defaultWebPrice?: number | null;
    canReceive?: boolean;
    saving?: boolean;
  }>(),
  {
    supplierGroupId: null,
    storeHost: '',
    existingOrderNumbers: () => [],
    defaultWebPrice: null,
    canReceive: false,
    saving: false,
  },
);

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  'save-batch': [
    payload: {
      batchId?: number | null;
      originOrderNumber: string;
      placedQty: number;
      webPurchasePrice?: number | null;
      orderUrl?: string | null;
    },
  ];
  'delete-batch': [batchId: number];
}>();

const authStore = useAuthStore();

const isCreateMode = computed(() => props.batch == null);
const isLockedByIssuedBill = computed(() => Boolean(props.batch?.has_issued_ap_bill));
const maxAllowedQty = computed(() => Math.max(0, props.neededQty - props.totalPlacedOther));

const originOrderNumber = ref('');
const orderUrl = ref('');
const placedQty = ref<number | null>(null);
const webPurchasePrice = ref<number | null>(null);

type OrderOption = { value: string; orderUrl: string | null; lineCount: number; totalQty: number };
const allOrderOptions = ref<OrderOption[]>([]);
const loadingSuggestions = ref(false);

const availableOrderOptions = computed(() => {
  const currentOrder = props.batch?.origin_order_number?.trim() ?? '';
  const usedOnLine = new Set(
    (props.existingOrderNumbers ?? [])
      .map((s) => s.trim())
      .filter((s) => s.length > 0 && s !== currentOrder),
  );
  return allOrderOptions.value.filter((opt) => !usedOnLine.has(opt.value));
});

const loadSuggestions = async () => {
  const tid = authStore.tenantId;
  const sgId = props.supplierGroupId;
  const host = (props.storeHost ?? '').trim();
  if (!tid || !sgId || !host) {
    allOrderOptions.value = [];
    return;
  }
  loadingSuggestions.value = true;
  try {
    const rows = await ppPurchaseRequestRepository.listOrderNumbersForStoreSupplier(
      tid,
      sgId,
      host,
      props.canReceive ? null : authStore.customerGroupMemberId,
    );
    allOrderOptions.value = rows.map((r) => ({
      value: r.origin_order_number,
      orderUrl: r.order_url,
      lineCount: r.line_count,
      totalQty: r.total_qty,
    }));
  } catch {
    allOrderOptions.value = [];
  } finally {
    loadingSuggestions.value = false;
  }
};

const selectOrderSuggestion = (opt: OrderOption) => {
  originOrderNumber.value = opt.value;
  if (opt.orderUrl && !orderUrl.value.trim()) {
    orderUrl.value = opt.orderUrl;
  }
};

const canDeleteBatch = computed(
  () =>
    props.batch != null &&
    !props.batch.has_issued_ap_bill &&
    props.batch.uk_good_received <= 0 &&
    (props.batch.parcels ?? []).every((p) => p.status !== 'received'),
);

const canSaveOrder = computed(
  () =>
    originOrderNumber.value.trim().length > 0 &&
    placedQty.value != null &&
    Number.isFinite(placedQty.value) &&
    placedQty.value > 0 &&
    placedQty.value <= maxAllowedQty.value,
);

watch(
  () => [props.modelValue, props.batch] as const,
  ([open, b]) => {
    if (!open) return;
    if (b) {
      originOrderNumber.value = b.origin_order_number;
      orderUrl.value = b.order_url ?? '';
      placedQty.value = b.placed_qty;
      webPurchasePrice.value = b.web_purchase_price ?? props.defaultWebPrice ?? null;
    } else {
      originOrderNumber.value = '';
      orderUrl.value = '';
      placedQty.value = maxAllowedQty.value > 0 ? maxAllowedQty.value : 1;
      webPurchasePrice.value = props.defaultWebPrice ?? null;
    }
    if (!isLockedByIssuedBill.value) {
      void loadSuggestions();
    }
  },
  { immediate: true },
);

const submitOrder = () => {
  if (!canSaveOrder.value || placedQty.value == null) return;
  emit('save-batch', {
    batchId: props.batch?.id ?? null,
    originOrderNumber: originOrderNumber.value.trim(),
    placedQty: placedQty.value,
    webPurchasePrice: webPurchasePrice.value,
    orderUrl: orderUrl.value.trim() || null,
  });
};
</script>
