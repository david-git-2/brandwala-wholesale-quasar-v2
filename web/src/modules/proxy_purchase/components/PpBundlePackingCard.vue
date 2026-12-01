<template>
  <q-card flat bordered class="q-pa-sm q-mb-md">
    <div class="row items-center justify-between wrap q-gutter-sm q-pb-sm">
      <div>
        <div class="text-subtitle2 text-weight-medium row items-center q-gutter-xs">
          <q-icon name="ph ph-package" size="18px" />
          <span>BD Packing, Weight &amp; Handover</span>
        </div>
        <div class="text-caption tf-bundle-packing__muted">
          Pack arrived BD warehouse items into this bundle, weigh it, and record customer handover.
        </div>
      </div>
      <div class="row items-center wrap q-gutter-xs">
        <q-input
          v-model.number="weightDraft"
          dense
          outlined
          hide-bottom-space
          type="number"
          min="0"
          step="0.01"
          label="Bundle weight (kg)"
          input-class="font-mono text-right"
          style="width: 145px"
          :disable="!isOpen || setWeightMutation.isPending.value"
        />
        <TfBtn
          v-if="isOpen"
          variant="secondary"
          size="sm"
          label="Save kg"
          :disable="weightDraft == null || weightDraft < 0"
          :loading="setWeightMutation.isPending.value"
          @click="onSaveWeight"
        />
        <TfBtn
          v-if="isOpen"
          variant="primary"
          size="sm"
          icon="ph ph-package"
          label="Save packed"
          :disable="!hasPackChanges || hasUnpackViolation"
          :loading="packMutation.isPending.value"
          @click="onSavePacked"
        />
        <TfBtn
          v-if="isOpen && hasPackedLines"
          variant="secondary"
          size="sm"
          icon="ph ph-handshake"
          label="Handover"
          :loading="handoverMutation.isPending.value"
          @click="onHandover"
        />
      </div>
    </div>

    <TfSkeletonRows v-if="linesQuery.isPending.value" :rows="3" :cols="1" />
    <div v-else-if="!packableLines.length" class="text-caption tf-bundle-packing__muted q-py-xs">
      No arrived BD warehouse items (`local_received_qty &gt; 0`) available for this customer yet.
    </div>
    <template v-else>
      <q-banner
        v-if="hasUnpackViolation"
        dense
        rounded
        class="bg-warning text-dark q-mb-sm"
      >
        <template #avatar>
          <q-icon name="ph ph-warning" />
        </template>
        Cannot unpack items below their AR-billed quantity. Void unpaid AR bills or issue an AR Credit Note first.
      </q-banner>

      <q-markup-table flat bordered dense>
      <thead>
        <tr>
          <th class="text-left">Item</th>
          <th class="text-left">Flight</th>
          <th class="text-left">Order #</th>
          <th class="text-right">BD Arrived</th>
          <th class="text-right">BD Lost</th>
          <th class="text-right">Avail</th>
          <th class="text-right">Packed</th>
          <th class="text-right">BD Whse Left</th>
          <th class="text-right">Item kg</th>
          <th class="text-right">Delivered</th>
          <th v-if="isOpen" class="text-right">Actions</th>
        </tr>
      </thead>
      <tbody>
        <tr v-for="row in packableLines" :key="row.shipment_line_id">
          <td>
            <div class="text-weight-medium">
              {{ row.product_name || ppOrderLineHostLabel(row.url) || `Line #${row.order_line_id}` }}
            </div>
            <div class="text-caption tf-bundle-packing__muted">
              {{ ppOrderLineHostLabel(row.url) || '—' }}
              <span v-if="row.ar_billed_qty > 0" class="q-ml-xs font-mono">
                · AR Billed: {{ row.ar_billed_qty }}
              </span>
            </div>
          </td>
          <td class="font-mono text-caption">{{ row.shipment_code }}</td>
          <td class="font-mono text-caption">
            {{ row.origin_order_number ? `#${row.origin_order_number}` : '—' }}
          </td>
          <td class="text-right font-mono">{{ row.local_received_qty }}</td>
          <td class="text-right font-mono">{{ row.local_lost_qty }}</td>
          <td class="text-right font-mono">{{ row.available_to_pack }}</td>
          <td class="text-right">
            <q-input
              :model-value="packedDraft(row)"
              type="number"
              :min="row.min_packed_in_bundle"
              :max="row.available_to_pack"
              step="1"
              dense
              outlined
              hide-bottom-space
              :error="Boolean(unpackGuardMessage(row))"
              input-class="font-mono text-right"
              style="width: 84px; display: inline-block"
              :disable="!isOpen || packMutation.isPending.value"
              @update:model-value="(v) => setPackedDraft(row.shipment_line_id, v)"
            />
            <div v-if="unpackGuardMessage(row)" class="text-caption text-negative q-mt-xs">
              {{ unpackGuardMessage(row) }}
            </div>
          </td>
          <td class="text-right font-mono">
            {{ liveRemainingBdWarehouse(row) }}
          </td>
          <td class="text-right">
            <q-input
              :model-value="itemWeightDraft(row)"
              type="number"
              min="0"
              step="0.01"
              dense
              outlined
              hide-bottom-space
              placeholder="—"
              input-class="font-mono text-right"
              style="width: 84px; display: inline-block"
              :disable="!isOpen || packMutation.isPending.value"
              @update:model-value="(v) => setItemWeightDraft(row.shipment_line_id, v)"
            />
          </td>
          <td class="text-right font-mono">{{ row.delivered_in_bundle_qty }}</td>
          <td v-if="isOpen" class="text-right">
            <TfBtn
              variant="danger-trigger"
              size="sm"
              icon="ph ph-warning"
              label="BD Lost"
              :disable="row.unpacked_qty <= 0 || bdLossMutation.isPending.value"
              @click="openBdLossDialog(row)"
            >
              <q-tooltip v-if="row.unpacked_qty <= 0">
                Cannot mark BD warehouse loss: all arrived units are already packed or AR-billed.
              </q-tooltip>
            </TfBtn>
          </td>
        </tr>
      </tbody>
      </q-markup-table>
    </template>

    <q-dialog v-model="bdLossDialogOpen">
      <q-card style="min-width: 340px; max-width: 92vw">
        <q-card-section>
          <div class="text-subtitle1 text-weight-medium">Mark BD Warehouse Lost</div>
          <div class="text-caption tf-bundle-packing__muted">
            {{ bdLossTarget?.product_name || `Line #${bdLossTarget?.order_line_id ?? ''}` }} · Unpacked
            stock: {{ bdLossTarget?.unpacked_qty ?? 0 }}
          </div>
        </q-card-section>
        <q-card-section class="q-pt-none">
          <q-input
            v-model.number="bdLossDeltaQty"
            type="number"
            dense
            outlined
            label="Lost quantity"
            :min="1"
            :max="bdLossTarget?.unpacked_qty ?? 1"
            step="1"
            input-class="font-mono text-right"
          />
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="secondary" label="Cancel" @click="bdLossDialogOpen = false" />
          <TfBtn
            variant="danger-trigger"
            label="Confirm BD Loss"
            :disable="!canSubmitBdLoss"
            :loading="bdLossMutation.isPending.value"
            @click="onConfirmBdLoss"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>
  </q-card>
</template>

<script setup lang="ts">
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { computed, reactive, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import {
  ppBillsRepository,
  type PpBundlePackableShipmentLine,
} from '../repositories/ppBillsRepository';
import { ppShipmentRepository } from '../repositories/ppShipmentRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import { ppOrderLineHostLabel } from '../utils/ppOrderLineUrl';

const props = defineProps<{
  tenantId: number;
  customerGroupId: number;
  bundleId: number;
  bundleStatus: string;
  initialWeightKg?: number | null;
}>();

const emit = defineEmits<{
  (e: 'changed'): void;
}>();

const queryClient = useQueryClient();
const isOpen = computed(() => props.bundleStatus === 'open');

const weightDraft = ref<number | null>(props.initialWeightKg ?? null);
watch(
  () => [props.bundleId, props.initialWeightKg] as const,
  ([, w]) => {
    weightDraft.value = w ?? null;
  },
  { immediate: true },
);

const linesQuery = useQuery({
  queryKey: computed(() => [
    'pp-bundle-packable-lines',
    props.tenantId,
    props.customerGroupId,
    props.bundleId,
  ]),
  queryFn: () =>
    ppBillsRepository.listCustomerBundleShipmentLines(
      props.tenantId,
      props.customerGroupId,
      props.bundleId,
    ),
});

const packableLines = computed(() => linesQuery.data.value ?? []);
const hasPackedLines = computed(() => packableLines.value.some((r) => r.packed_in_bundle_qty > 0));

const packedDrafts = reactive<Record<number, number>>({});
const itemWeightDrafts = reactive<Record<number, number | null>>({});

watch(
  () => props.bundleId,
  () => {
    for (const k of Object.keys(packedDrafts)) delete packedDrafts[Number(k)];
    for (const k of Object.keys(itemWeightDrafts)) delete itemWeightDrafts[Number(k)];
  },
);

const packedDraft = (row: PpBundlePackableShipmentLine): number =>
  row.shipment_line_id in packedDrafts
    ? (packedDrafts[row.shipment_line_id] ?? 0)
    : row.packed_in_bundle_qty;

const setPackedDraft = (shipmentLineId: number, val: string | number | null) => {
  const num = Number(val);
  packedDrafts[shipmentLineId] = Number.isFinite(num) && num >= 0 ? Math.trunc(num) : 0;
};

const itemWeightDraft = (row: PpBundlePackableShipmentLine): number | null =>
  row.shipment_line_id in itemWeightDrafts
    ? (itemWeightDrafts[row.shipment_line_id] ?? null)
    : row.item_weight_kg;

const setItemWeightDraft = (shipmentLineId: number, val: string | number | null) => {
  if (val === '' || val == null) {
    itemWeightDrafts[shipmentLineId] = null;
    return;
  }
  const num = Number(val);
  itemWeightDrafts[shipmentLineId] = Number.isFinite(num) && num >= 0 ? num : null;
};

const liveRemainingBdWarehouse = (row: PpBundlePackableShipmentLine): number =>
  Math.max(0, row.available_to_pack - packedDraft(row));

const unpackGuardMessage = (row: PpBundlePackableShipmentLine): string | null => {
  const draft = packedDraft(row);
  if (draft >= row.min_packed_in_bundle) return null;
  return `Min ${row.min_packed_in_bundle} (${row.ar_billed_qty} AR-billed); void or credit AR bill first.`;
};

const hasUnpackViolation = computed(() =>
  packableLines.value.some((row) => unpackGuardMessage(row) !== null),
);

const hasPackChanges = computed(() =>
  packableLines.value.some(
    (row) =>
      packedDraft(row) !== row.packed_in_bundle_qty ||
      itemWeightDraft(row) !== row.item_weight_kg,
  ),
);

const invalidateAll = async () => {
  await Promise.all([
    queryClient.invalidateQueries({ queryKey: ['pp-bundle-packable-lines'] }),
    queryClient.invalidateQueries({
      queryKey: ppPurchaseQueryKeys.billBundleDetail(props.tenantId, props.bundleId),
    }),
    queryClient.invalidateQueries({
      queryKey: ppPurchaseQueryKeys.arBillableLines(props.tenantId, props.customerGroupId),
    }),
    queryClient.invalidateQueries({ queryKey: ['pp-purchase-staff-order-lines'] }),
  ]);
  emit('changed');
};

const packMutation = useMutation({
  mutationFn: async () => {
    const items = packableLines.value
      .filter(
        (row) =>
          packedDraft(row) !== row.packed_in_bundle_qty ||
          itemWeightDraft(row) !== row.item_weight_kg ||
          packedDraft(row) > 0,
      )
      .map((row) => ({
        shipment_line_id: row.shipment_line_id,
        packed_qty: packedDraft(row),
        item_weight_kg: itemWeightDraft(row),
      }))
      .filter((item) => item.packed_qty >= 0);
    if (!items.length) throw new Error('No packing changes to save.');
    return ppBillsRepository.packBundleLines(props.tenantId, props.bundleId, items);
  },
  onSuccess: async () => {
    for (const k of Object.keys(packedDrafts)) delete packedDrafts[Number(k)];
    for (const k of Object.keys(itemWeightDrafts)) delete itemWeightDrafts[Number(k)];
    showSuccessNotification('Bundle items packed.');
    await invalidateAll();
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to pack bundle items.');
  },
});

const setWeightMutation = useMutation({
  mutationFn: async (kg: number) =>
    ppBillsRepository.setBundleWeight(props.tenantId, props.bundleId, kg),
  onSuccess: async () => {
    showSuccessNotification('Bundle weight saved.');
    await invalidateAll();
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to save bundle weight.');
  },
});

const handoverMutation = useMutation({
  mutationFn: async () => ppBillsRepository.handoverBundle(props.tenantId, props.bundleId, null),
  onSuccess: async () => {
    showSuccessNotification('Bundle handed over to customer.');
    await invalidateAll();
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to handover bundle.');
  },
});

const onSavePacked = () => {
  packMutation.mutate();
};

const onSaveWeight = () => {
  if (weightDraft.value == null || weightDraft.value < 0) return;
  setWeightMutation.mutate(weightDraft.value);
};

const onHandover = () => {
  handoverMutation.mutate();
};

const bdLossDialogOpen = ref(false);
const bdLossTarget = ref<PpBundlePackableShipmentLine | null>(null);
const bdLossDeltaQty = ref<number>(1);

const openBdLossDialog = (row: PpBundlePackableShipmentLine) => {
  bdLossTarget.value = row;
  bdLossDeltaQty.value = Math.min(1, row.unpacked_qty);
  bdLossDialogOpen.value = true;
};

const canSubmitBdLoss = computed(() => {
  const target = bdLossTarget.value;
  if (!target) return false;
  return (
    Number.isFinite(bdLossDeltaQty.value) &&
    bdLossDeltaQty.value > 0 &&
    bdLossDeltaQty.value <= target.unpacked_qty
  );
});

const bdLossMutation = useMutation({
  mutationFn: async () => {
    const target = bdLossTarget.value;
    if (!target) throw new Error('No item selected');
    await ppShipmentRepository.recordBdWarehouseLoss(
      props.tenantId,
      target.shipment_line_id,
      bdLossDeltaQty.value,
    );
  },
  onSuccess: async () => {
    bdLossDialogOpen.value = false;
    showSuccessNotification('BD warehouse loss recorded.');
    await invalidateAll();
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to record BD warehouse loss.');
  },
});

const onConfirmBdLoss = () => {
  if (!canSubmitBdLoss.value) return;
  bdLossMutation.mutate();
};
</script>

<style scoped>
.tf-bundle-packing__muted {
  color: var(--tf-text-muted);
}
</style>
