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
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" />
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

        <div class="row q-col-gutter-sm">
          <div class="col-12 col-sm-7">
            <q-input
              v-if="isLockedByIssuedBill"
              :model-value="originOrderNumber"
              outlined
              dense
              hide-bottom-space
              readonly
              label="Order ID *"
            />
            <q-select
              v-else
              v-model="originOrderNumber"
              :options="filteredOrderOptions"
              outlined
              dense
              hide-bottom-space
              use-input
              fill-input
              hide-selected
              emit-value
              map-options
              options-dense
              input-debounce="0"
              new-value-mode="add-unique"
              autofocus
              label="Order ID *"
              :loading="loadingSuggestions"
              :disable="saving"
              @filter="onFilterOptions"
              @input-value="onOrderIdInput"
            >
              <template #no-option>
                <q-item dense>
                  <q-item-section class="text-caption text-grey-6">
                    Type a new Order ID
                  </q-item-section>
                </q-item>
              </template>
            </q-select>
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

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    batch: PpPurchaseBatch | null;
    neededQty: number;
    totalPlacedOther: number;
    supplierGroupId?: number | null;
    storeHost?: string;
    defaultWebPrice?: number | null;
    canReceive?: boolean;
    saving?: boolean;
  }>(),
  {
    supplierGroupId: null,
    storeHost: '',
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
    },
  ];
  'delete-batch': [batchId: number];
}>();

const authStore = useAuthStore();

const isCreateMode = computed(() => props.batch == null);
const isLockedByIssuedBill = computed(() => Boolean(props.batch?.has_issued_ap_bill));
const maxAllowedQty = computed(() => Math.max(0, props.neededQty - props.totalPlacedOther));

const originOrderNumber = ref('');
const placedQty = ref<number | null>(null);
const webPurchasePrice = ref<number | null>(null);

type OrderOption = { label: string; value: string };
const allOrderOptions = ref<OrderOption[]>([]);
const filteredOrderOptions = ref<OrderOption[]>([]);
const loadingSuggestions = ref(false);

const loadSuggestions = async () => {
  const tid = authStore.tenantId;
  const sgId = props.supplierGroupId;
  const host = (props.storeHost ?? '').trim();
  if (!tid || !sgId || !host) {
    allOrderOptions.value = [];
    filteredOrderOptions.value = [];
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
    const mapped = rows.map((r) => ({
      value: r.origin_order_number,
      label: `#${r.origin_order_number} (${r.line_count} item${r.line_count === 1 ? '' : 's'} · ${r.total_qty} pcs)`,
    }));
    allOrderOptions.value = mapped;
    filteredOrderOptions.value = mapped;
  } catch {
    allOrderOptions.value = [];
    filteredOrderOptions.value = [];
  } finally {
    loadingSuggestions.value = false;
  }
};

const onFilterOptions = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    const needle = val.trim().toLowerCase();
    if (!needle) {
      filteredOrderOptions.value = allOrderOptions.value;
    } else {
      filteredOrderOptions.value = allOrderOptions.value.filter(
        (opt) =>
          opt.value.toLowerCase().includes(needle) ||
          opt.label.toLowerCase().includes(needle),
      );
    }
  });
};

const onOrderIdInput = (val: string) => {
  originOrderNumber.value = val;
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
      placedQty.value = b.placed_qty;
      webPurchasePrice.value = b.web_purchase_price ?? props.defaultWebPrice ?? null;
    } else {
      originOrderNumber.value = '';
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
  });
};
</script>
