<template>
  <div class="column no-wrap col min-h-0 q-gutter-y-sm">
    <div class="row items-center justify-between wrap q-gutter-sm shrink-0">
      <div class="row items-center wrap q-gutter-sm">
        <q-btn-toggle
          v-model="panelView"
          dense
          unelevated
          no-caps
          toggle-color="primary"
          :options="[
            { label: 'Parcels', value: 'parcels' },
            { label: 'Complaints & Returns', value: 'complaints' },
          ]"
        />
        <q-select
          v-if="!supplierScoped"
          v-model="selectedSupplierGroupId"
          dense
          outlined
          options-dense
          clearable
          emit-value
          map-options
          label="Supplier"
          :options="supplierOptions"
          :loading="supplierGroupsQuery.isPending.value"
          style="min-width: 200px"
        />
        <q-btn-toggle
          v-if="panelView === 'parcels'"
          v-model="statusFilter"
          dense
          unelevated
          no-caps
          toggle-color="primary"
          :options="[
            { label: 'Pending', value: 'pending' },
            { label: 'Received', value: 'received' },
            { label: 'All', value: 'all' },
          ]"
        />
        <q-input
          v-if="panelView === 'parcels'"
          v-model="searchText"
          dense
          outlined
          clearable
          debounce="150"
          placeholder="Search tracking # or product..."
          style="min-width: 210px"
        >
          <template #prepend>
            <q-icon name="ph ph-magnifying-glass" size="16px" />
          </template>
        </q-input>
      </div>
      <TfBtn
        variant="secondary"
        size="sm"
        icon="ph ph-arrows-clockwise"
        label="Refresh"
        :loading="panelView === 'parcels' ? parcelsQuery.isFetching.value : complaintsQuery.isFetching.value"
        @click="panelView === 'parcels' ? parcelsQuery.refetch() : complaintsQuery.refetch()"
      />
    </div>

    <div v-if="panelView === 'parcels'" class="col min-h-0 overflow-auto">
      <TfSkeletonRows v-if="parcelsQuery.isPending.value" :rows="6" :cols="1" />
      <TfEmptyState
        v-else-if="!filteredParcels.length"
        title="No UK parcels"
        :message="
          statusFilter === 'pending'
            ? 'All synced tracking parcels have been received, or no tracking IDs have been added yet.'
            : 'Parcels synced from order tracking IDs will appear here for UK receiving.'
        "
        icon="ph ph-package"
      />
      <TfEntityListShell v-else>
        <TfEntityListRow
          v-for="parcel in filteredParcels"
          :key="parcel.id"
        >
          <template #title>
            <div class="row items-center wrap q-gutter-xs">
              <span class="font-mono text-weight-medium">{{ parcel.tracking_number }}</span>
              <span v-if="parcel.product_name" class="text-caption text-grey-7">
                · {{ parcel.product_name }}
              </span>
              <span
                v-if="!supplierScoped && supplierName(parcel.pp_supplier_group_id)"
                class="text-caption text-grey-7"
              >
                · {{ supplierName(parcel.pp_supplier_group_id) }}
              </span>
              <q-badge
                v-if="parcelHasOpenComplaint(parcel.id)"
                color="negative"
                outline
                label="Blocked for cargo"
              />
            </div>
          </template>
          <template #meta>
            <div v-if="parcel.batches.length" class="column q-gutter-y-xs q-mt-xs">
              <div
                v-for="batch in parcel.batches"
                :key="batch.purchase_batch_id"
                class="column q-gutter-y-xs"
              >
                <div class="row items-center wrap q-gutter-sm">
                  <span class="font-mono text-caption">
                    Order #{{ batch.origin_order_number || '—' }}
                  </span>
                  <span class="text-caption text-grey-7">
                    Placed {{ batch.placed_qty }} · UK Good {{ batch.uk_good_received }} · Warehouse {{ batch.uk_ready_qty }}
                  </span>
                  <q-badge
                    v-if="batchHasOpenComplaint(batch.purchase_batch_id)"
                    color="negative"
                    label="Open complaint · Cargo excluded"
                  />
                  <q-select
                    :model-value="conditionDraft(parcel.id, batch.purchase_batch_id)"
                    :options="conditionOptions"
                    dense
                    outlined
                    options-dense
                    emit-value
                    map-options
                    label="Condition"
                    style="min-width: 125px"
                    :disable="isParcelMutating(parcel.id)"
                    @update:model-value="(val) => setConditionDraft(parcel.id, batch.purchase_batch_id, val)"
                  />
                  <q-input
                    :model-value="qtyDraft(parcel, batch)"
                    type="number"
                    min="0"
                    :max="maxReceivableQty(batch)"
                    step="1"
                    dense
                    outlined
                    hide-bottom-space
                    label="Qty"
                    input-class="font-mono text-right"
                    style="width: 90px"
                    :disable="isParcelMutating(parcel.id)"
                    @update:model-value="(val) => setQtyDraft(parcel.id, batch.purchase_batch_id, val)"
                  />
                  <TfBtn
                    v-if="batch.placed_qty - batch.uk_good_received > 0"
                    variant="tertiary"
                    size="sm"
                    color="warning"
                    label="Flag missing"
                    @click="toggleMissingForm(parcel.id, batch)"
                  />
                </div>

                <div
                  v-if="conditionDraft(parcel.id, batch.purchase_batch_id) !== 'good'"
                  class="row items-center q-gutter-xs"
                >
                  <q-input
                    :model-value="conditionCommentDraft(parcel.id, batch.purchase_batch_id)"
                    dense
                    outlined
                    hide-bottom-space
                    class="col"
                    placeholder="Describe damaged / wrong item (auto-opens UK complaint)"
                    :disable="isParcelMutating(parcel.id)"
                    @update:model-value="(val) => setConditionCommentDraft(parcel.id, batch.purchase_batch_id, val)"
                  />
                </div>

                <div
                  v-if="missingFormKey === draftKey(parcel.id, batch.purchase_batch_id)"
                  class="row items-center wrap q-gutter-xs q-pa-xs rounded-borders"
                  style="border: 1px solid var(--tf-border)"
                >
                  <q-input
                    v-model.number="missingQty"
                    type="number"
                    min="1"
                    :max="Math.max(1, batch.placed_qty - batch.uk_good_received)"
                    step="1"
                    dense
                    outlined
                    hide-bottom-space
                    label="Missing qty"
                    style="width: 100px"
                  />
                  <q-input
                    v-model="missingComment"
                    dense
                    outlined
                    hide-bottom-space
                    class="col"
                    placeholder="Required comment for missing item..."
                  />
                  <TfBtn
                    variant="primary"
                    size="sm"
                    color="warning"
                    label="Submit missing"
                    :loading="flagMutation.isPending.value"
                    :disable="!missingQty || missingQty <= 0 || !missingComment.trim()"
                    @click="onSubmitMissing(parcel.id, batch.purchase_batch_id)"
                  />
                </div>
              </div>
            </div>
            <span v-else class="text-caption text-grey-7">
              No purchase batches linked to this order line yet.
            </span>

            <div
              v-if="lostParcelId === parcel.id"
              class="row items-center wrap q-gutter-xs q-mt-xs q-pa-xs rounded-borders"
              style="border: 1px solid var(--tf-border)"
            >
              <q-input
                v-model="lostComment"
                dense
                outlined
                hide-bottom-space
                class="col"
                placeholder="Required comment for lost UK parcel..."
              />
              <TfBtn
                variant="primary"
                size="sm"
                color="negative"
                label="Confirm parcel lost"
                :loading="flagMutation.isPending.value"
                :disable="!lostComment.trim()"
                @click="onConfirmParcelLost(parcel)"
              />
            </div>
          </template>
          <template #aside>
            <div class="row items-center no-wrap q-gutter-xs">
              <TfStatusBadge :status="parcel.status" :label="parcel.status" />
              <TfBtn
                v-if="parcel.status === 'pending' && parcel.batches.length > 0"
                variant="tertiary"
                size="sm"
                color="negative"
                label="Mark lost"
                @click="toggleLostForm(parcel.id)"
              />
              <TfBtn
                v-if="parcel.status === 'received'"
                variant="primary"
                size="sm"
                color="amber-9"
                label="Undo arrival"
                :loading="isParcelUnreceiving(parcel.id)"
                :disable="isParcelMutating(parcel.id)"
                @click="onUnreceiveParcel(parcel.id)"
              />
              <TfBtn
                v-if="parcel.batches.length > 0"
                :variant="parcel.status === 'pending' ? 'primary' : 'secondary'"
                size="sm"
                :label="parcel.status === 'pending' ? 'Receive' : 'Update'"
                :loading="isParcelReceiving(parcel.id)"
                :disable="isParcelMutating(parcel.id)"
                @click="onReceiveParcel(parcel)"
              />
            </div>
          </template>
        </TfEntityListRow>
      </TfEntityListShell>
    </div>

    <div v-else class="col min-h-0 overflow-auto">
      <TfSkeletonRows v-if="complaintsQuery.isPending.value" :rows="5" :cols="1" />
      <TfEmptyState
        v-else-if="!complaints.length"
        title="No UK complaints or returns"
        message="Damaged, wrong, missing, or lost UK parcel reports will appear here."
        icon="ph ph-warning-circle"
      />
      <TfEntityListShell v-else>
        <TfEntityListRow
          v-for="c in complaints"
          :key="Number(c.id)"
        >
          <template #title>
            <div class="row items-center wrap q-gutter-xs">
              <q-badge
                :color="String(c.status) === 'open' ? 'negative' : 'positive'"
                :label="String(c.issue_type).replace(/_/g, ' ')"
              />
              <span class="font-mono text-weight-medium">
                Order #{{ String(c.origin_order_number || '—') }} · Qty {{ Number(c.qty ?? 0) }}
              </span>
              <span v-if="c.product_name" class="text-caption text-grey-7">
                · {{ String(c.product_name) }}
              </span>
            </div>
          </template>
          <template #meta>
            <div class="column q-gutter-y-xs q-mt-xs">
              <div v-if="c.comment" class="text-caption text-grey-7">
                Note: {{ String(c.comment) }}
              </div>
              <div class="row items-center wrap q-gutter-xs">
                <q-input
                  :model-value="returnTrackingDraft(c)"
                  dense
                  outlined
                  hide-bottom-space
                  label="Return tracking #"
                  style="min-width: 170px"
                  @update:model-value="(v) => setReturnTrackingDraft(Number(c.id), v)"
                />
                <q-select
                  :model-value="returnStatusDraft(c)"
                  :options="returnStatusOptions"
                  dense
                  outlined
                  options-dense
                  emit-value
                  map-options
                  clearable
                  label="Return status"
                  style="min-width: 140px"
                  @update:model-value="(v) => setReturnStatusDraft(Number(c.id), v)"
                />
                <q-input
                  :model-value="returnCommentDraft(c)"
                  dense
                  outlined
                  hide-bottom-space
                  class="col"
                  placeholder="Return / supplier comment..."
                  @update:model-value="(v) => setReturnCommentDraft(Number(c.id), v)"
                />
              </div>
            </div>
          </template>
          <template #aside>
            <div class="row items-center no-wrap q-gutter-xs">
              <TfStatusBadge :status="String(c.status)" :label="String(c.status)" />
              <TfBtn
                variant="secondary"
                size="sm"
                label="Save return"
                :loading="returnMutation.isPending.value && savingReturnId === Number(c.id)"
                @click="onSaveReturn(c)"
              />
            </div>
          </template>
        </TfEntityListRow>
      </TfEntityListShell>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { computed, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfEntityListRow from 'src/components/ui/TfEntityListRow.vue';
import TfEntityListShell from 'src/components/ui/TfEntityListShell.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { usePpPeopleGroupsQuery } from '../composables/usePpPeopleGroupsQuery';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';

type OriginParcel = Awaited<ReturnType<typeof ppPurchaseRequestRepository.listOriginParcels>>[number];
type OriginParcelBatch = OriginParcel['batches'][number];
type ItemCondition = 'good' | 'damaged' | 'wrong_item';

const props = withDefaults(
  defineProps<{
    supplierScoped?: boolean;
    enabled?: boolean;
    persistQuery?: boolean;
  }>(),
  {
    supplierScoped: false,
    enabled: true,
    persistQuery: false,
  },
);

const PARCEL_QUERY_KEYS = ['pview', 'psupplier', 'pstatus', 'pq'] as const;
const route = useRoute();
const router = useRouter();

const parseParcelQuery = () => {
  const q = route.query;
  const viewRaw = typeof q.pview === 'string' ? q.pview : '';
  const statusRaw = typeof q.pstatus === 'string' ? q.pstatus : '';
  const supplierRaw = typeof q.psupplier === 'string' ? q.psupplier : '';
  const searchRaw = typeof q.pq === 'string' ? q.pq : '';
  const supplierId = Number(supplierRaw);
  return {
    panelView: viewRaw === 'complaints' ? ('complaints' as const) : ('parcels' as const),
    statusFilter:
      statusRaw === 'received' || statusRaw === 'all'
        ? statusRaw
        : ('pending' as const),
    selectedSupplierGroupId:
      Number.isInteger(supplierId) && supplierId > 0 ? supplierId : null,
    searchText: searchRaw,
  };
};

const initialParcelQuery = props.persistQuery ? parseParcelQuery() : null;

const authStore = useAuthStore();
const queryClient = useQueryClient();

const panelView = ref<'parcels' | 'complaints'>(initialParcelQuery?.panelView ?? 'parcels');
const selectedSupplierGroupId = ref<number | null>(
  initialParcelQuery?.selectedSupplierGroupId ?? null,
);
const statusFilter = ref<'pending' | 'received' | 'all'>(
  (initialParcelQuery?.statusFilter ?? 'pending') as 'pending' | 'received' | 'all',
);
const searchText = ref(initialParcelQuery?.searchText ?? '');

if (props.persistQuery) {
  watch(
    [panelView, selectedSupplierGroupId, statusFilter, searchText],
    () => {
      const nextQuery: Record<string, any> = { ...route.query };
      for (const key of PARCEL_QUERY_KEYS) {
        delete nextQuery[key];
      }
      if (panelView.value === 'complaints') nextQuery.pview = 'complaints';
      if (selectedSupplierGroupId.value != null) {
        nextQuery.psupplier = String(selectedSupplierGroupId.value);
      }
      if (statusFilter.value !== 'pending') nextQuery.pstatus = statusFilter.value;
      const q = searchText.value.trim();
      if (q) nextQuery.pq = q;

      const same = PARCEL_QUERY_KEYS.every((key) => {
        const a = route.query[key];
        const b = nextQuery[key];
        const av = Array.isArray(a) ? a[0] : a;
        const bv = Array.isArray(b) ? b[0] : b;
        return (av ?? undefined) === (bv ?? undefined);
      });
      if (!same) {
        void router.replace({ query: nextQuery });
      }
    },
  );

  watch(
    () => route.query,
    () => {
      const parsed = parseParcelQuery();
      if (panelView.value !== parsed.panelView) panelView.value = parsed.panelView;
      if (statusFilter.value !== parsed.statusFilter) {
        statusFilter.value = parsed.statusFilter as 'pending' | 'received' | 'all';
      }
      if (selectedSupplierGroupId.value !== parsed.selectedSupplierGroupId) {
        selectedSupplierGroupId.value = parsed.selectedSupplierGroupId;
      }
      if (searchText.value !== parsed.searchText) searchText.value = parsed.searchText;
    },
  );
}
const receivingParcelId = ref<number | null>(null);
const unreceivingParcelId = ref<number | null>(null);
const savingReturnId = ref<number | null>(null);

const conditionOptions: Array<{ label: string; value: ItemCondition }> = [
  { label: 'Good', value: 'good' },
  { label: 'Damaged', value: 'damaged' },
  { label: 'Wrong Item', value: 'wrong_item' },
];

const returnStatusOptions = [
  { label: 'Pending', value: 'pending' },
  { label: 'Shipped', value: 'shipped' },
  { label: 'Delivered', value: 'delivered' },
];

const supplierType = computed(() => 'supplier' as const);
const supplierGroupsQuery = usePpPeopleGroupsQuery(supplierType);

const supplierOptions = computed(() =>
  (supplierGroupsQuery.data.value ?? []).map((g) => ({
    label: g.name,
    value: g.id,
  })),
);

const supplierNameById = computed(() => {
  const map = new Map<number, string>();
  for (const g of supplierGroupsQuery.data.value ?? []) {
    map.set(g.id, g.name);
  }
  return map;
});

const supplierName = (id: number | null): string => {
  if (id == null) return '';
  return supplierNameById.value.get(id) ?? `Supplier #${id}`;
};

const parcelsQuery = useQuery({
  queryKey: computed(() => [
    'pp-origin-parcels',
    authStore.tenantId,
    props.supplierScoped ? 'scoped' : selectedSupplierGroupId.value ?? 'all',
  ]),
  queryFn: async () => {
    const tid = authStore.tenantId;
    if (tid == null) return [];
    return ppPurchaseRequestRepository.listOriginParcels(
      tid,
      props.supplierScoped ? null : selectedSupplierGroupId.value,
    );
  },
  enabled: computed(() => props.enabled && authStore.tenantId != null),
});

const complaintsQuery = useQuery({
  queryKey: computed(() => [
    'pp-uk-complaints',
    authStore.tenantId,
    props.supplierScoped ? 'scoped' : selectedSupplierGroupId.value ?? 'all',
  ]),
  queryFn: async () => {
    const tid = authStore.tenantId;
    if (tid == null) return [];
    return ppPurchaseRequestRepository.listUkComplaints(tid, {
      supplierGroupId: props.supplierScoped ? null : selectedSupplierGroupId.value,
    });
  },
  enabled: computed(() => props.enabled && authStore.tenantId != null),
});

const complaints = computed(() => complaintsQuery.data.value ?? []);

const openComplaintParcelIds = computed(() => {
  const set = new Set<number>();
  for (const c of complaints.value) {
    if (String(c.status) === 'open' && c.parcel_id != null) {
      set.add(Number(c.parcel_id));
    }
  }
  return set;
});

const openComplaintBatchIds = computed(() => {
  const set = new Set<number>();
  for (const c of complaints.value) {
    if (String(c.status) === 'open' && c.purchase_batch_id != null) {
      set.add(Number(c.purchase_batch_id));
    }
  }
  return set;
});

const parcelHasOpenComplaint = (parcelId: number) => openComplaintParcelIds.value.has(parcelId);
const batchHasOpenComplaint = (batchId: number) => openComplaintBatchIds.value.has(batchId);

const filteredParcels = computed(() => {
  const list = parcelsQuery.data.value ?? [];
  const q = searchText.value.trim().toLowerCase();
  return list.filter((p) => {
    if (statusFilter.value !== 'all' && p.status !== statusFilter.value) {
      return false;
    }
    if (!q) return true;
    const matchesTracking = p.tracking_number.toLowerCase().includes(q);
    const matchesProduct = (p.product_name ?? '').toLowerCase().includes(q);
    const matchesOrder = p.batches.some((b) =>
      (b.origin_order_number ?? '').toLowerCase().includes(q),
    );
    return matchesTracking || matchesProduct || matchesOrder;
  });
});

const qtyDrafts = reactive<Record<string, number>>({});
const conditionDrafts = reactive<Record<string, ItemCondition>>({});
const conditionComments = reactive<Record<string, string>>({});

const draftKey = (parcelId: number, batchId: number) => `${parcelId}:${batchId}`;

const defaultQtyForBatch = (parcel: OriginParcel, batch: OriginParcelBatch): number => {
  if (parcel.status === 'received' || batch.received_in_parcel_qty > 0) {
    return batch.received_in_parcel_qty;
  }
  return Math.max(0, batch.placed_qty - batch.uk_good_received);
};

const maxReceivableQty = (batch: OriginParcelBatch): number =>
  Math.max(0, batch.placed_qty - Math.max(0, batch.uk_good_received - batch.received_in_parcel_qty));

const qtyDraft = (parcel: OriginParcel, batch: OriginParcelBatch): number => {
  const key = draftKey(parcel.id, batch.purchase_batch_id);
  return key in qtyDrafts ? (qtyDrafts[key] ?? 0) : defaultQtyForBatch(parcel, batch);
};

const setQtyDraft = (parcelId: number, batchId: number, val: string | number | null) => {
  const parsed = Number(val);
  qtyDrafts[draftKey(parcelId, batchId)] = Number.isFinite(parsed) && parsed >= 0 ? Math.trunc(parsed) : 0;
};

const conditionDraft = (parcelId: number, batchId: number): ItemCondition =>
  conditionDrafts[draftKey(parcelId, batchId)] ?? 'good';

const setConditionDraft = (parcelId: number, batchId: number, val: ItemCondition) => {
  conditionDrafts[draftKey(parcelId, batchId)] = val;
};

const conditionCommentDraft = (parcelId: number, batchId: number): string =>
  conditionComments[draftKey(parcelId, batchId)] ?? '';

const setConditionCommentDraft = (parcelId: number, batchId: number, val: string | number | null) => {
  conditionComments[draftKey(parcelId, batchId)] = val == null ? '' : String(val);
};

const invalidateAll = async () => {
  await Promise.all([
    queryClient.invalidateQueries({ queryKey: ['pp-origin-parcels'] }),
    queryClient.invalidateQueries({ queryKey: ['pp-uk-complaints'] }),
    queryClient.invalidateQueries({ queryKey: ['pp-purchase-staff-order-lines'] }),
    queryClient.invalidateQueries({ queryKey: ['pp-purchase-supplier-order-lines'] }),
    queryClient.invalidateQueries({ queryKey: ['pp-line-batches'] }),
  ]);
};

const receiveMutation = useMutation({
  mutationFn: async (parcel: OriginParcel) => {
    const tid = authStore.tenantId;
    if (tid == null) throw new Error('Tenant not ready.');
    receivingParcelId.value = parcel.id;
    const items = parcel.batches.map((b) => {
      const cond = conditionDraft(parcel.id, b.purchase_batch_id);
      const comment = conditionCommentDraft(parcel.id, b.purchase_batch_id).trim();
      if (cond !== 'good' && qtyDraft(parcel, b) > 0 && !comment) {
        throw new Error('Please enter a comment when marking an item Damaged or Wrong Item.');
      }
      return {
        purchase_batch_id: b.purchase_batch_id,
        received_qty: qtyDraft(parcel, b),
        item_condition: cond,
        ...(comment ? { comment } : {}),
      };
    });
    return ppPurchaseRequestRepository.receiveOriginParcel(tid, parcel.id, items);
  },
  onSuccess: async () => {
    showSuccessNotification('UK parcel received in warehouse.');
    await invalidateAll();
  },
  onError: (err) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to receive parcel.');
  },
  onSettled: () => {
    receivingParcelId.value = null;
  },
});

const unreceiveMutation = useMutation({
  mutationFn: async (parcelId: number) => {
    const tid = authStore.tenantId;
    if (tid == null) throw new Error('Tenant not ready.');
    unreceivingParcelId.value = parcelId;
    return ppPurchaseRequestRepository.unreceiveOriginParcel(tid, parcelId);
  },
  onSuccess: async () => {
    showSuccessNotification('Arrival undone.');
    await invalidateAll();
  },
  onError: (err) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not undo arrival.');
  },
  onSettled: () => {
    unreceivingParcelId.value = null;
  },
});

const isParcelReceiving = (parcelId: number) =>
  receiveMutation.isPending.value && receivingParcelId.value === parcelId;

const isParcelUnreceiving = (parcelId: number) =>
  unreceiveMutation.isPending.value && unreceivingParcelId.value === parcelId;

const isParcelMutating = (parcelId: number) =>
  isParcelReceiving(parcelId) || isParcelUnreceiving(parcelId);

const onReceiveParcel = (parcel: OriginParcel) => {
  receiveMutation.mutate(parcel);
};

const onUnreceiveParcel = (parcelId: number) => {
  unreceiveMutation.mutate(parcelId);
};

const missingFormKey = ref<string | null>(null);
const missingQty = ref<number>(1);
const missingComment = ref('');

const toggleMissingForm = (parcelId: number, batch: OriginParcelBatch) => {
  const key = draftKey(parcelId, batch.purchase_batch_id);
  if (missingFormKey.value === key) {
    missingFormKey.value = null;
    return;
  }
  missingFormKey.value = key;
  missingQty.value = Math.max(1, batch.placed_qty - batch.uk_good_received);
  missingComment.value = '';
};

const lostParcelId = ref<number | null>(null);
const lostComment = ref('');

const toggleLostForm = (parcelId: number) => {
  if (lostParcelId.value === parcelId) {
    lostParcelId.value = null;
    return;
  }
  lostParcelId.value = parcelId;
  lostComment.value = '';
};

const flagMutation = useMutation({
  mutationFn: async (payload: {
    batchId: number;
    issueType: 'missing' | 'parcel_lost';
    qty: number;
    parcelId: number;
    comment: string;
  }) => {
    const tid = authStore.tenantId;
    if (tid == null) throw new Error('Tenant not ready.');
    return ppPurchaseRequestRepository.flagUkComplaint(
      tid,
      payload.batchId,
      payload.issueType,
      payload.qty,
      payload.parcelId,
      payload.comment,
    );
  },
  onSuccess: async () => {
    showSuccessNotification('UK complaint flagged.');
    missingFormKey.value = null;
    missingComment.value = '';
    lostParcelId.value = null;
    lostComment.value = '';
    await invalidateAll();
  },
  onError: (err) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to flag complaint.');
  },
});

const onSubmitMissing = (parcelId: number, batchId: number) => {
  flagMutation.mutate({
    batchId,
    issueType: 'missing',
    qty: missingQty.value,
    parcelId,
    comment: missingComment.value.trim(),
  });
};

const onConfirmParcelLost = async (parcel: OriginParcel) => {
  const comment = lostComment.value.trim();
  if (!comment) return;
  const targets = parcel.batches.filter((b) => b.placed_qty - b.uk_good_received > 0);
  const firstBatch = targets[0] ?? parcel.batches[0];
  if (!firstBatch) return;
  await flagMutation.mutateAsync({
    batchId: firstBatch.purchase_batch_id,
    issueType: 'parcel_lost',
    qty: Math.max(1, firstBatch.placed_qty - firstBatch.uk_good_received),
    parcelId: parcel.id,
    comment,
  });
};

const returnTrackingDrafts = reactive<Record<number, string>>({});
const returnStatusDrafts = reactive<Record<number, string | null>>({});
const returnCommentDrafts = reactive<Record<number, string>>({});

const returnTrackingDraft = (c: Record<string, unknown>): string => {
  const id = Number(c.id);
  return id in returnTrackingDrafts
    ? (returnTrackingDrafts[id] ?? '')
    : typeof c.return_tracking_number === 'string'
      ? c.return_tracking_number
      : '';
};
const setReturnTrackingDraft = (id: number, val: string | number | null) => {
  returnTrackingDrafts[id] = val == null ? '' : String(val);
};

const returnStatusDraft = (c: Record<string, unknown>): string | null => {
  const id = Number(c.id);
  return id in returnStatusDrafts
    ? (returnStatusDrafts[id] ?? null)
    : typeof c.return_status === 'string'
      ? c.return_status
      : null;
};
const setReturnStatusDraft = (id: number, val: string | null) => {
  returnStatusDrafts[id] = val;
};

const returnCommentDraft = (c: Record<string, unknown>): string => {
  const id = Number(c.id);
  return id in returnCommentDrafts
    ? (returnCommentDrafts[id] ?? '')
    : typeof c.comment === 'string'
      ? c.comment
      : '';
};
const setReturnCommentDraft = (id: number, val: string | number | null) => {
  returnCommentDrafts[id] = val == null ? '' : String(val);
};

const returnMutation = useMutation({
  mutationFn: async (c: Record<string, unknown>) => {
    const tid = authStore.tenantId;
    if (tid == null) throw new Error('Tenant not ready.');
    const id = Number(c.id);
    savingReturnId.value = id;
    return ppPurchaseRequestRepository.updateUkComplaintReturn(
      tid,
      id,
      returnTrackingDraft(c).trim() || null,
      returnStatusDraft(c),
      returnCommentDraft(c).trim() || null,
    );
  },
  onSuccess: async () => {
    showSuccessNotification('Return tracking & comment saved.');
    await invalidateAll();
  },
  onError: (err) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to save return details.');
  },
  onSettled: () => {
    savingReturnId.value = null;
  },
});

const onSaveReturn = (c: Record<string, unknown>) => {
  returnMutation.mutate(c);
};
</script>
