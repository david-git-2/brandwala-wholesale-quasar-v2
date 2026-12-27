<template>
  <q-card flat bordered class="q-mb-md overflow-hidden">
    <div class="row items-center justify-between wrap q-gutter-sm q-px-md q-py-sm tf-bundle-packing__header">
      <div>
        <div class="text-subtitle2 text-weight-medium row items-center q-gutter-xs">
          <q-icon name="ph ph-package" size="18px" />
          <span>Boxes</span>
          <q-badge
            v-if="snapshot && snapshot.boxes.length > 0"
            color="primary"
            text-color="white"
            class="font-mono"
            :label="`Total: ${totalBoxWeightKg.toFixed(2)} kg`"
          />
        </div>
        <div class="text-caption tf-bundle-packing__muted">
          Record box weights for cargo billing. Assigning items to boxes is optional.
        </div>
      </div>
      <TfBtn
        v-if="isOpen"
        variant="secondary"
        size="sm"
        icon="ph ph-plus"
        label="Add box"
        :loading="addBoxMutation.isPending.value"
        @click="addBoxMutation.mutate()"
      />
    </div>
    <q-separator />

    <div class="q-pa-md">
      <TfSkeletonRows v-if="boxesQuery.isPending.value" :rows="3" :cols="1" />

    <template v-else-if="snapshot">
      <q-banner
        v-if="overBilledItems.length"
        dense
        rounded
        class="bg-warning text-dark q-mb-sm"
      >
        <template #avatar>
          <q-icon name="ph ph-warning" />
        </template>
        Boxed qty exceeds billed qty for
        {{ overBilledItems.length }} item{{ overBilledItems.length === 1 ? '' : 's' }}.
      </q-banner>

      <div v-if="!snapshot.boxes.length" class="text-caption tf-bundle-packing__muted q-py-xs">
        No boxes yet. Add a store AR bill to this bundle, or click Add box.
      </div>

      <template v-else>
        <div class="q-pb-sm">
          <TfDrawerSectionTabs
            v-if="selectedBoxId != null"
            v-model="selectedBoxId"
            :tabs="boxTabs"
            aria-label="Bundle boxes"
          />
        </div>

        <div v-if="selectedBox" class="tf-bundle-packing__box-panel q-pa-sm">
          <div class="row items-center wrap q-gutter-xs">
          <q-input
            v-model.number="weightDraft"
            dense
            outlined
            hide-bottom-space
            type="number"
            min="0"
            step="0.01"
            label="Box weight (kg)"
            input-class="font-mono text-right"
            style="width: 145px"
            :disable="!isOpen || setWeightMutation.isPending.value"
          />
          <TfBtn
            v-if="isOpen"
            variant="primary"
            size="sm"
            label="Save kg"
            :disable="weightDraft == null || weightDraft < 0"
            :loading="setWeightMutation.isPending.value"
            @click="onSaveWeight"
          />
          <TfBtn
            v-if="isOpen && !showItemAssignment && displayRows.length === 0 && (snapshot?.billed_items.length ?? 0) > 0"
            variant="tertiary"
            size="sm"
            icon="ph ph-plus"
            :label="`Assign items to Box ${selectedBox.box_no} (optional)`"
            @click="showItemAssignment = true"
          />
        </div>

        <template v-if="selectedBox && (showItemAssignment || displayRows.length > 0)">
          <q-separator class="q-my-xs" />
          <div class="row items-center justify-between wrap q-gutter-xs q-py-xs">
            <span class="text-caption tf-bundle-packing__muted">
              Items in Box {{ selectedBox.box_no }} (optional)
            </span>
            <div v-if="isOpen" class="row items-center q-gutter-xs">
              <TfBtn
                v-if="displayRows.length === 0"
                variant="tertiary"
                size="sm"
                label="Hide"
                @click="showItemAssignment = false"
              />
              <TfBtn
                variant="primary"
                size="sm"
                label="Save qty"
                :disable="!hasQtyChanges"
                :loading="saveMutation.isPending.value"
                @click="onSaveQty"
              />
            </div>
          </div>

          <div v-if="isOpen" class="row q-pb-sm">
            <q-select
              v-model="addItemOrderLineId"
              dense
              outlined
              clearable
              emit-value
              map-options
              options-dense
              label="Add billed item to this box"
              :options="addItemOptions"
              class="col-12 col-md-8"
              style="min-width: 220px"
            />
            <TfBtn
              variant="secondary"
              size="sm"
              label="Add"
              class="q-ml-sm self-end"
              :disable="addItemOrderLineId == null"
              @click="onAddItem"
            />
          </div>

          <div class="tf-bundle-packing__table-scroll">
          <q-markup-table flat bordered dense>
            <thead>
              <tr>
                <th class="text-left" style="width: 56px" />
                <th class="text-left">Item</th>
                <th class="text-right">Billed</th>
                <th class="text-right">Remaining</th>
                <th class="text-right">Qty in box</th>
                <th v-if="isOpen" class="text-right" />
              </tr>
            </thead>
            <tbody>
              <tr v-for="row in displayRows" :key="row.order_line_id">
                <td>
                  <q-img
                    v-if="row.image_url"
                    :src="row.image_url"
                    ratio="1"
                    style="width: 44px; height: 44px; border-radius: 4px"
                    spinner-color="primary"
                  />
                  <div
                    v-else
                    class="flex flex-center bg-grey-3 text-grey-7"
                    style="width: 44px; height: 44px; border-radius: 4px"
                  >
                    <q-icon name="ph ph-image" size="20px" />
                  </div>
                </td>
                <td>
                  <div class="text-weight-medium">
                    {{ row.product_name || ppOrderLineHostLabel(row.url) || `Line #${row.order_line_id}` }}
                  </div>
                  <div class="text-caption tf-bundle-packing__muted">
                    {{ ppOrderLineHostLabel(row.url) || '—' }}
                  </div>
                </td>
                <td class="text-right font-mono">{{ row.billed_qty }}</td>
                <td class="text-right font-mono">{{ row.remaining_qty }}</td>
                <td class="text-right">
                  <q-input
                    :model-value="qtyDraft(row.order_line_id)"
                    type="number"
                    :min="0"
                    step="1"
                    dense
                    outlined
                    hide-bottom-space
                    input-class="font-mono text-right"
                    style="width: 84px; display: inline-block"
                    :disable="!isOpen || saveMutation.isPending.value"
                    @update:model-value="(v) => setQtyDraft(row.order_line_id, v)"
                  />
                </td>
                <td v-if="isOpen" class="text-right">
                  <TfBtn
                    variant="tertiary"
                    size="sm"
                    icon="ph ph-trash"
                    label="Remove"
                    @click="setQtyDraft(row.order_line_id, 0)"
                  />
                </td>
              </tr>
              <tr v-if="!displayRows.length">
                <td :colspan="isOpen ? 6 : 5" class="text-caption tf-bundle-packing__muted text-center q-py-md">
                  No items in this box. Add a billed item above.
                </td>
              </tr>
            </tbody>
          </q-markup-table>
          </div>
        </template>
        </div>
      </template>
    </template>
    </div>
  </q-card>
</template>

<script setup lang="ts">
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { computed, reactive, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs, { type TfDrawerSectionTab } from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import {
  ppBillsRepository,
  type PpBundleBilledItem,
  type PpBundleBox,
} from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import { sumBundleBoxWeightKg } from '../utils/bundleWeight';
import { ppOrderLineHostLabel } from '../utils/ppOrderLineUrl';

const props = defineProps<{
  tenantId: number;
  bundleId: number;
  bundleStatus: string;
}>();

const emit = defineEmits<{
  (e: 'changed'): void;
}>();

const queryClient = useQueryClient();
const isOpen = computed(() => props.bundleStatus === 'open');

const boxesQuery = useQuery({
  queryKey: computed(() => [
    'pp-bundle-boxes',
    props.tenantId,
    props.bundleId,
    props.bundleStatus,
  ]),
  queryFn: () =>
    ppBillsRepository.loadBundleBoxesForUi(
      props.tenantId,
      props.bundleId,
      props.bundleStatus,
    ),
});

const snapshot = computed(() => boxesQuery.data.value ?? null);

const selectedBoxId = ref<number | null>(null);
const weightDraft = ref<number | null>(null);
const qtyDrafts = reactive<Record<number, number>>({});
const addItemOrderLineId = ref<number | null>(null);
const showItemAssignment = ref(false);

const totalBoxWeightKg = computed(() => sumBundleBoxWeightKg(snapshot.value?.boxes ?? []));

watch(
  () => snapshot.value?.boxes,
  (boxes) => {
    if (!boxes?.length) {
      selectedBoxId.value = null;
      return;
    }
    if (selectedBoxId.value == null || !boxes.some((b) => b.id === selectedBoxId.value)) {
      selectedBoxId.value = boxes[0]?.id ?? null;
    }
  },
  { immediate: true },
);

const selectedBox = computed((): PpBundleBox | null => {
  const id = selectedBoxId.value;
  if (id == null || !snapshot.value) return null;
  return snapshot.value.boxes.find((b) => b.id === id) ?? null;
});

watch(
  () => [selectedBox.value?.id, selectedBox.value?.weight_kg] as const,
  ([, w]) => {
    weightDraft.value = w ?? null;
    showItemAssignment.value = false;
    for (const k of Object.keys(qtyDrafts)) delete qtyDrafts[Number(k)];
  },
  { immediate: true },
);

const boxTabs = computed<TfDrawerSectionTab[]>(() =>
  (snapshot.value?.boxes ?? []).map((b) => ({
    name: b.id,
    icon: 'ph ph-cube',
    label:
      b.weight_kg != null && b.weight_kg > 0
        ? `Box ${b.box_no} (${b.weight_kg} kg)`
        : `Box ${b.box_no}`,
    activeColor: 'primary',
  })),
);

const billedByOrderLineId = computed(() => {
  const map = new Map<number, PpBundleBilledItem>();
  for (const item of snapshot.value?.billed_items ?? []) {
    map.set(item.order_line_id, item);
  }
  return map;
});

type DisplayRow = {
  order_line_id: number;
  product_name: string | null;
  image_url: string | null;
  url: string;
  billed_qty: number;
  remaining_qty: number;
  delivered_qty: number;
};

const displayRows = computed((): DisplayRow[] => {
  const box = selectedBox.value;
  const snap = snapshot.value;
  if (!box || !snap) return [];

  const lineIds = new Set(box.lines.map((l) => l.order_line_id));
  const rows: DisplayRow[] = [];

  for (const line of box.lines) {
    const billed = billedByOrderLineId.value.get(line.order_line_id);
    const totalBoxed = totalBoxedDraftForOrderLine(line.order_line_id);
    const billedQty = billed?.billed_qty ?? 0;
    rows.push({
      order_line_id: line.order_line_id,
      product_name: line.product_name ?? billed?.product_name ?? null,
      image_url: line.image_url ?? billed?.image_url ?? null,
      url: line.url || billed?.url || '',
      billed_qty: billedQty,
      remaining_qty: Math.max(0, billedQty - totalBoxed),
      delivered_qty: line.delivered_qty,
    });
  }

  for (const id of Object.keys(qtyDrafts).map(Number)) {
    if (lineIds.has(id)) continue;
    const billed = billedByOrderLineId.value.get(id);
    if (!billed) continue;
    const draft = qtyDraft(id);
    if (draft <= 0) continue;
    const totalBoxed = totalBoxedDraftForOrderLine(id);
    rows.push({
      order_line_id: id,
      product_name: billed.product_name,
      image_url: billed.image_url,
      url: billed.url,
      billed_qty: billed.billed_qty,
      remaining_qty: Math.max(0, billed.billed_qty - totalBoxed),
      delivered_qty: 0,
    });
  }

  return rows.sort((a, b) => a.order_line_id - b.order_line_id);
});

function totalBoxedDraftForOrderLine(orderLineId: number): number {
  const snap = snapshot.value;
  if (!snap) return 0;
  let sum = 0;
  for (const box of snap.boxes) {
    const saved = box.lines.find((l) => l.order_line_id === orderLineId)?.packed_qty ?? 0;
    if (box.id === selectedBoxId.value && orderLineId in qtyDrafts) {
      sum += qtyDraft(orderLineId);
    } else {
      sum += saved;
    }
  }
  return sum;
}

const overBilledItems = computed(() => {
  const snap = snapshot.value;
  if (!snap) return [];
  return snap.billed_items.filter((item) => totalBoxedDraftForOrderLine(item.order_line_id) > item.billed_qty);
});

const addItemOptions = computed(() => {
  const box = selectedBox.value;
  if (!box || !snapshot.value) return [];
  const inBox = new Set(box.lines.map((l) => l.order_line_id));
  return snapshot.value.billed_items
    .filter((item) => {
      if (inBox.has(item.order_line_id)) return false;
      return item.billed_qty - totalBoxedDraftForOrderLine(item.order_line_id) > 0;
    })
    .map((item) => ({
      label:
        item.product_name ||
        ppOrderLineHostLabel(item.url) ||
        `Line #${item.order_line_id}`,
      value: item.order_line_id,
    }));
});

const qtyDraft = (orderLineId: number): number => {
  if (orderLineId in qtyDrafts) return qtyDrafts[orderLineId] ?? 0;
  const line = selectedBox.value?.lines.find((l) => l.order_line_id === orderLineId);
  return line?.packed_qty ?? 0;
};

const setQtyDraft = (orderLineId: number, val: string | number | null) => {
  const num = Number(val);
  qtyDrafts[orderLineId] = Number.isFinite(num) && num >= 0 ? Math.trunc(num) : 0;
};

const hasQtyChanges = computed(() => {
  const box = selectedBox.value;
  if (!box) return false;
  const savedIds = new Set(box.lines.map((l) => l.order_line_id));
  for (const line of box.lines) {
    if (qtyDraft(line.order_line_id) !== line.packed_qty) return true;
  }
  for (const id of Object.keys(qtyDrafts).map(Number)) {
    if (!savedIds.has(id) && qtyDraft(id) > 0) return true;
    if (savedIds.has(id) && qtyDraft(id) !== (box.lines.find((l) => l.order_line_id === id)?.packed_qty ?? 0)) {
      return true;
    }
  }
  return false;
});

const invalidateAll = async () => {
  await queryClient.invalidateQueries({ queryKey: ['pp-bundle-boxes'] });
  await queryClient.invalidateQueries({
    queryKey: ppPurchaseQueryKeys.billBundleDetail(props.tenantId, props.bundleId),
  });
  emit('changed');
};

const addBoxMutation = useMutation({
  mutationFn: async () => {
    const created = await ppBillsRepository.createBundleBox(props.tenantId, props.bundleId);
    return created;
  },
  onSuccess: async (created) => {
    showSuccessNotification(`Box ${created.box_no} created.`);
    await invalidateAll();
    selectedBoxId.value = created.id;
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not create box.');
  },
});

const saveMutation = useMutation({
  mutationFn: async () => {
    const box = selectedBox.value;
    if (!box) throw new Error('No box selected');
    const seen = new Set<number>();
    const lines: Array<{ order_line_id: number; packed_qty: number }> = [];
    for (const line of box.lines) {
      seen.add(line.order_line_id);
      lines.push({
        order_line_id: line.order_line_id,
        packed_qty: qtyDraft(line.order_line_id),
      });
    }
    for (const id of Object.keys(qtyDrafts).map(Number)) {
      if (seen.has(id)) continue;
      lines.push({ order_line_id: id, packed_qty: qtyDraft(id) });
    }
    return ppBillsRepository.saveBundleBoxLines(props.tenantId, box.id, lines);
  },
  onSuccess: async () => {
    for (const k of Object.keys(qtyDrafts)) delete qtyDrafts[Number(k)];
    showSuccessNotification('Box quantities saved.');
    await invalidateAll();
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to save box quantities.');
  },
});

const setWeightMutation = useMutation({
  mutationFn: async (kg: number) => {
    const box = selectedBox.value;
    if (!box) throw new Error('No box selected');
    return ppBillsRepository.setBundleBoxWeight(props.tenantId, box.id, kg);
  },
  onSuccess: async () => {
    showSuccessNotification('Box weight saved.');
    await invalidateAll();
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to save box weight.');
  },
});

const onSaveQty = () => saveMutation.mutate();
const onSaveWeight = () => {
  if (weightDraft.value == null || weightDraft.value < 0) return;
  setWeightMutation.mutate(weightDraft.value);
};

const onAddItem = () => {
  const id = addItemOrderLineId.value;
  if (id == null) return;
  const billed = billedByOrderLineId.value.get(id);
  const remaining = billed
    ? Math.max(0, billed.billed_qty - totalBoxedDraftForOrderLine(id))
  : 1;
  qtyDrafts[id] = remaining > 0 ? remaining : 1;
  addItemOrderLineId.value = null;
};
</script>

<style scoped>
.tf-bundle-packing__header {
  background: var(--tf-surface-subtle, rgba(128, 128, 128, 0.06));
}

.tf-bundle-packing__box-panel {
  border: 1px solid var(--tf-border-subtle, rgba(128, 128, 128, 0.2));
  border-radius: var(--tf-radius-sm, 6px);
  background: var(--tf-surface-subtle, rgba(128, 128, 128, 0.03));
}

.tf-bundle-packing__table-scroll {
  overflow-x: auto;
  max-width: 100%;
}

.tf-bundle-packing__table-scroll :deep(.q-markup-table) {
  overflow-x: auto;
  overflow-y: auto;
  max-height: 420px;
}

.tf-bundle-packing__muted {
  color: var(--tf-text-muted);
}
</style>