<template>
  <AppResizableOverlayPanel
    :model-value="modelValue"
    side="right"
    :default-width="640"
    :min-width="420"
    :max-width="960"
    :z-index="6500"
    storage-key="tf_product_shipment_weight_history_drawer_w"
    aria-label="Last 8 Shipment Line Items"
    @update:model-value="(val) => emit('update:modelValue', val)"
  >
    <div class="column full-height no-wrap">
      <div class="row items-center justify-between bg-primary text-white q-px-md q-py-sm shrink-0">
        <div class="row items-center q-gutter-x-sm min-width-0">
          <q-icon name="ph ph-clock-counter-clockwise" size="20px" />
          <div class="text-subtitle1 text-weight-bold ellipsis">
            Last 8 Shipment Line Items
          </div>
        </div>
        <q-btn
          icon="ph ph-x"
          flat
          round
          dense
          color="white"
          @click="emit('update:modelValue', false)"
          aria-label="Close"
        />
      </div>

      <div v-if="productName" class="q-py-xs q-px-md bg-grey-1 border-bottom shrink-0">
        <div class="text-caption text-weight-medium text-grey-9 ellipsis">
          {{ productName }}
        </div>
      </div>

      <div class="col scroll q-pa-md min-height-0">
        <div v-if="isLoading" class="row justify-center q-py-lg">
          <q-spinner color="primary" size="28px" />
        </div>

        <q-banner v-else-if="errorMessage" dense class="bg-red-1 text-negative rounded-borders" role="alert">
          {{ errorMessage }}
        </q-banner>

        <div
          v-else-if="rows.length === 0"
          class="text-center text-caption text-grey-7 q-py-lg"
        >
          No recent non-zero shipment lines found for this product.
        </div>

        <q-markup-table v-else flat bordered dense separator="cell" class="font-mono text-caption">
          <thead>
            <tr class="bg-grey-2">
              <th class="text-left">Shipment</th>
              <th class="text-left">Date</th>
              <th class="text-center">Status</th>
              <th class="text-right">Qty</th>
              <th class="text-right">Prod (g)</th>
              <th class="text-right pkg-col-header">Pkg (g)</th>
              <th class="text-right">Total (g)</th>
              <th v-if="!readonly" class="text-center">Action</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in rows" :key="row.shipment_item_id">
              <td class="text-left font-sans text-weight-medium">
                {{ row.shipment_name }}
              </td>
              <td class="text-left">
                {{ formatRowDate(row.received_date ?? row.created_at) }}
              </td>
              <td class="text-center">
                <q-badge outline color="blue-grey-7" class="text-capitalize">
                  {{ row.shipment_status }}
                </q-badge>
              </td>
              <td class="text-right">{{ row.ordered_quantity }}</td>
              <td class="text-right">{{ Math.round(Number(row.product_weight ?? 0)) }}</td>
              <td class="text-right text-weight-bold text-primary pkg-col-cell">
                {{ Math.round(Number(row.package_weight ?? 0)) }}
              </td>
              <td class="text-right">{{ Math.round(Number(row.total_weight ?? 0)) }}</td>
              <td v-if="!readonly" class="text-center">
                <q-btn
                  flat
                  dense
                  no-caps
                  size="sm"
                  color="primary"
                  label="Apply"
                  @click="applyWeight(Math.round(Number(row.package_weight ?? 0)))"
                />
              </td>
            </tr>
          </tbody>
        </q-markup-table>
      </div>

      <q-separator />

      <div class="q-pa-md bg-grey-1 shrink-0">
        <div class="row items-center justify-between q-col-gutter-sm">
          <div class="col-12 col-sm-auto row items-center q-gutter-x-md text-caption">
            <div>
              <span class="text-grey-7">Avg Pkg:</span>
              <span class="font-mono text-weight-bold q-ml-xs">
                {{ rawAverage != null ? `${rawAverage}g` : '-' }}
              </span>
            </div>
            <div>
              <span class="text-grey-7">Avg + 10% Buffer:</span>
              <span class="font-mono text-weight-bold text-primary q-ml-xs">
                {{ bufferedAverage != null ? `${bufferedAverage}g` : '-' }}
              </span>
            </div>
            <q-btn
              v-if="!readonly && bufferedAverage != null"
              outline
              dense
              no-caps
              size="sm"
              color="primary"
              :label="`Apply Avg + 10% (${bufferedAverage}g)`"
              @click="applyWeight(bufferedAverage)"
            />
          </div>

          <div v-if="!readonly" class="col-12 col-sm-auto row items-center q-gutter-x-sm">
            <q-input
              v-model.number="draftPackageWeight"
              type="number"
              dense
              outlined
              min="0"
              step="1"
              label="Package Weight (g)"
              style="width: 145px"
              input-class="text-right font-mono"
              @keyup.enter="applyCustomWeight"
            />
            <q-btn
              unelevated
              no-caps
              color="primary"
              label="Save"
              @click="applyCustomWeight"
            />
          </div>
        </div>
      </div>
    </div>
  </AppResizableOverlayPanel>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useQuery } from '@tanstack/vue-query';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import {
  listProductRecentShipmentWeights,
  type ProductShipmentWeightHistoryRow,
} from '../repositories/shipmentWeightHistoryRepository';

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    tenantId: number | null | undefined;
    productId: number | null | undefined;
    productName?: string | null;
    currentPackageWeight?: number | null;
    readonly?: boolean;
  }>(),
  {
    productName: null,
    currentPackageWeight: null,
    readonly: false,
  },
);

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  apply: [packageWeight: number];
}>();

const draftPackageWeight = ref<number>(0);

const queryEnabled = computed(
  () => Boolean(props.modelValue && props.tenantId != null && props.productId != null),
);

const { data, isLoading, error } = useQuery<ProductShipmentWeightHistoryRow[]>({
  queryKey: computed(() => [
    'product-shipment-weight-history',
    props.tenantId ?? null,
    props.productId ?? null,
  ]),
  queryFn: () =>
    listProductRecentShipmentWeights(Number(props.tenantId), Number(props.productId), 8),
  enabled: queryEnabled,
  staleTime: 60_000,
});

const rows = computed(() => data.value ?? []);

const errorMessage = computed(() => {
  if (!error.value) return null;
  return error.value instanceof Error ? error.value.message : 'Failed to load shipment weights.';
});

const rawAverage = computed<number | null>(() => {
  const valid = rows.value
    .map((r) => Number(r.package_weight ?? 0))
    .filter((w) => Number.isFinite(w) && w > 0);
  if (valid.length === 0) return null;
  const sum = valid.reduce((acc, w) => acc + w, 0);
  return Math.round(sum / valid.length);
});

const bufferedAverage = computed<number | null>(() => {
  const valid = rows.value
    .map((r) => Number(r.package_weight ?? 0))
    .filter((w) => Number.isFinite(w) && w > 0);
  if (valid.length === 0) return null;
  const avg = valid.reduce((acc, w) => acc + w, 0) / valid.length;
  return Math.round(avg * 1.1);
});

watch(
  () => [props.modelValue, props.currentPackageWeight, bufferedAverage.value] as const,
  ([open, current, buffered]) => {
    if (!open) return;
    if (current != null && Number.isFinite(Number(current))) {
      draftPackageWeight.value = Math.round(Number(current));
    } else if (buffered != null) {
      draftPackageWeight.value = buffered;
    } else {
      draftPackageWeight.value = 0;
    }
  },
  { immediate: true },
);

function formatRowDate(raw: string | null): string {
  if (!raw) return '-';
  const d = new Date(raw);
  if (Number.isNaN(d.getTime())) return raw.slice(0, 10);
  return d.toISOString().slice(0, 10);
}

function applyWeight(weight: number) {
  const clean = Math.max(0, Math.round(Number(weight) || 0));
  draftPackageWeight.value = clean;
  emit('apply', clean);
  emit('update:modelValue', false);
}

function applyCustomWeight() {
  applyWeight(draftPackageWeight.value);
}
</script>

<style scoped>
.pkg-col-header {
  background-color: rgba(25, 118, 210, 0.12);
  color: #1565c0;
}

.pkg-col-cell {
  background-color: rgba(25, 118, 210, 0.06);
}

:global(body.body--dark) .pkg-col-header {
  background-color: rgba(66, 165, 245, 0.18);
  color: #90caf9;
}

:global(body.body--dark) .pkg-col-cell {
  background-color: rgba(66, 165, 245, 0.10);
}
</style>
