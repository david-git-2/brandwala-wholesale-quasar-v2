<template>
  <q-dialog
    :model-value="modelValue"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <q-card style="width: 480px; max-width: 95vw">
      <q-card-section class="row items-center q-pb-xs">
        <div>
          <div class="text-subtitle1 text-weight-bold">Bulk Add Order &amp; Package</div>
          <div class="text-caption text-grey-7">
            Apply the same Order ID and/or Package ID to {{ lines.length }} selected
            {{ lines.length === 1 ? 'item' : 'items' }}.
          </div>
        </div>
        <q-space />
        <q-btn v-close-popup flat round dense icon="ph ph-x" :ripple="false" aria-label="Close" />
      </q-card-section>

      <q-separator />

      <q-card-section class="q-gutter-y-sm">
        <q-banner
          v-if="noSupplierCount > 0"
          dense
          rounded
          class="bg-amber-1 text-amber-10"
        >
          <template #avatar>
            <q-icon name="ph ph-warning" color="warning" />
          </template>
          {{ noSupplierCount }} selected {{ noSupplierCount === 1 ? 'item has' : 'items have' }} no
          supplier assigned and will be skipped.
        </q-banner>

        <q-banner
          v-if="!originOrderNumber.trim() && trackingNumber.trim() && noOrderCount > 0"
          dense
          rounded
          class="bg-blue-1 text-blue-10"
        >
          <template #avatar>
            <q-icon name="ph ph-info" color="info" />
          </template>
          {{ noOrderCount }} selected {{ noOrderCount === 1 ? 'item has' : 'items have' }} no Order
          ID yet. Enter an Order ID below or {{ noOrderCount === 1 ? 'it' : 'they' }} will be
          skipped.
        </q-banner>

        <div
          v-if="selectedOrderOptions.length > 0"
          class="column q-gutter-y-xs"
        >
          <div class="text-caption text-grey-7">
            Orders on selected items
          </div>
          <div class="row wrap q-gutter-xs">
            <q-chip
              v-for="opt in selectedOrderOptions"
              :key="opt.value"
              clickable
              dense
              size="sm"
              :outline="originOrderNumber.trim() !== opt.value"
              :color="originOrderNumber.trim() === opt.value ? 'primary' : 'grey-8'"
              :text-color="originOrderNumber.trim() === opt.value ? 'white' : undefined"
              @click="originOrderNumber = opt.value"
            >
              <span class="font-mono text-weight-medium">#{{ opt.value }}</span>
              <span class="q-ml-xs text-caption">
                ({{ opt.lineCount }} {{ opt.lineCount === 1 ? 'item' : 'items' }} · {{ opt.totalQty }} pcs)
              </span>
            </q-chip>
          </div>
        </div>

        <q-input
          :model-value="originOrderNumber"
          outlined
          dense
          clearable
          hide-bottom-space
          autofocus
          label="Order ID"
          hint="Leave blank to only add a package to existing orders"
          :disable="saving"
          @update:model-value="onOrderInputChange(String($event ?? ''))"
        />

        <q-input
          :model-value="orderUrl"
          outlined
          dense
          clearable
          hide-bottom-space
          type="url"
          label="Supplier Order URL (optional)"
          :disable="saving || !originOrderNumber.trim()"
          @update:model-value="orderUrl = String($event ?? '')"
        />

        <q-input
          v-model="trackingNumber"
          outlined
          dense
          hide-bottom-space
          label="Package / Tracking ID"
          hint="Leave blank to only add the Order ID"
          :disable="saving"
        />

        <q-input
          v-model="trackingUrl"
          outlined
          dense
          hide-bottom-space
          label="Tracking URL (optional)"
          :disable="saving || !trackingNumber.trim()"
        />

        <div class="row q-col-gutter-sm">
          <div class="col-12 col-sm-6">
            <q-input
              v-model="dispatchedAt"
              type="datetime-local"
              outlined
              dense
              hide-bottom-space
              stack-label
              label="Dispatch Time (optional)"
              :disable="saving || !trackingNumber.trim()"
            />
          </div>
          <div class="col-12 col-sm-6">
            <q-input
              v-model="estimatedArrivalAt"
              type="datetime-local"
              outlined
              dense
              hide-bottom-space
              stack-label
              label="Estimated Arrival (ETA)"
              :disable="saving || !trackingNumber.trim()"
            />
          </div>
        </div>
      </q-card-section>

      <q-separator />

      <q-card-actions align="right" class="q-gutter-xs">
        <TfBtn v-close-popup variant="tertiary" size="sm" label="Cancel" :disable="saving" />
        <TfBtn
          variant="primary"
          size="sm"
          label="Apply"
          :loading="saving"
          :disable="!canSubmit"
          @click="submit"
        />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import type { PpOrderLine } from '../../types/ppPurchaseRequest';

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    lines: PpOrderLine[];
    saving?: boolean;
  }>(),
  { saving: false },
);

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  submit: [
    payload: {
      originOrderNumber: string | null;
      orderUrl: string | null;
      trackingNumber: string | null;
      trackingUrl: string | null;
      dispatchedAt: string | null;
      estimatedArrivalAt: string | null;
    },
  ];
}>();

const originOrderNumber = ref('');
const orderUrl = ref('');
const trackingNumber = ref('');
const trackingUrl = ref('');
const dispatchedAt = ref('');
const estimatedArrivalAt = ref('');

watch(
  () => props.modelValue,
  (open) => {
    if (!open) return;
    originOrderNumber.value = '';
    orderUrl.value = '';
    trackingNumber.value = '';
    trackingUrl.value = '';
    dispatchedAt.value = '';
    estimatedArrivalAt.value = '';
  },
);

const selectedOrderOptions = computed(() => {
  const map = new Map<
    string,
    { value: string; orderUrl: string | null; lineIds: Set<number>; totalQty: number }
  >();
  for (const line of props.lines) {
    for (const batch of line.purchase_batches ?? []) {
      const orderNum = batch.origin_order_number?.trim();
      if (!orderNum) continue;
      const key = orderNum.toLowerCase();
      const entry = map.get(key) ?? {
        value: orderNum,
        orderUrl: batch.order_url ?? null,
        lineIds: new Set<number>(),
        totalQty: 0,
      };
      if (!entry.orderUrl && batch.order_url) {
        entry.orderUrl = batch.order_url;
      }
      entry.lineIds.add(line.id);
      entry.totalQty += Number(batch.placed_qty || 0);
      map.set(key, entry);
    }
  }
  return [...map.values()]
    .map((e) => ({
      value: e.value,
      orderUrl: e.orderUrl,
      lineCount: e.lineIds.size,
      totalQty: e.totalQty,
    }))
    .sort((a, b) => b.lineCount - a.lineCount || a.value.localeCompare(b.value));
});

const onOrderInputChange = (val: string) => {
  originOrderNumber.value = val;
  const trimmed = val.trim().toLowerCase();
  if (!trimmed) {
    orderUrl.value = '';
    return;
  }
  const matched = selectedOrderOptions.value.find((o) => o.value.toLowerCase() === trimmed);
  if (matched?.orderUrl && !orderUrl.value.trim()) {
    orderUrl.value = matched.orderUrl;
  }
};

const noSupplierCount = computed(
  () => props.lines.filter((l) => l.pp_supplier_group_id == null).length,
);

const noOrderCount = computed(
  () =>
    props.lines.filter(
      (l) => l.pp_supplier_group_id != null && !(l.purchase_batches?.length),
    ).length,
);

const canSubmit = computed(() => {
  if (props.saving || props.lines.length === 0) return false;
  return Boolean(originOrderNumber.value.trim() || trackingNumber.value.trim());
});

const toIsoOrNull = (val: string): string | null => {
  const trimmed = val.trim();
  if (!trimmed) return null;
  const d = new Date(trimmed);
  return Number.isNaN(d.getTime()) ? null : d.toISOString();
};

const submit = () => {
  if (!canSubmit.value) return;
  const order = originOrderNumber.value.trim() || null;
  const tracking = trackingNumber.value.trim() || null;
  emit('submit', {
    originOrderNumber: order,
    orderUrl: order ? orderUrl.value.trim() || null : null,
    trackingNumber: tracking,
    trackingUrl: tracking ? trackingUrl.value.trim() || null : null,
    dispatchedAt: tracking ? toIsoOrNull(dispatchedAt.value) : null,
    estimatedArrivalAt: tracking ? toIsoOrNull(estimatedArrivalAt.value) : null,
  });
};
</script>
