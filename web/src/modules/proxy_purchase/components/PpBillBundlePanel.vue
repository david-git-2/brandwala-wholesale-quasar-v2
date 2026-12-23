<template>
  <q-card flat bordered class="q-pa-md">
    <div class="row items-center justify-between q-gutter-sm q-pb-sm">
      <div>
        <div class="text-subtitle2 text-weight-medium row items-center q-gutter-xs">
          <q-icon name="ph ph-paperclip" size="18px" />
          <span>Bill Bundle (Staple)</span>
        </div>
        <div class="text-caption tf-bill-bundle__muted">
          Group multiple AR product bills and cargo bills for
          {{ customerName || 'this customer' }} into one file.
        </div>
      </div>
      <div v-if="counterpartyProfileId != null" class="row items-center q-gutter-xs">
        <TfBtn
          variant="secondary"
          size="sm"
          icon="ph ph-plus"
          label="New bundle"
          :loading="createBundleMutation.isPending.value"
          @click="openCreateDialog"
        />
      </div>
    </div>

    <div v-if="counterpartyProfileId == null" class="text-caption tf-bill-bundle__muted">
      Select or save a customer bill with a linked profile to staple bills into a bundle.
    </div>

    <template v-else>
      <div class="row items-end q-col-gutter-sm q-pb-sm">
        <div class="col-12 col-sm-7">
          <q-select
            v-model="selectedBundleId"
            dense
            outlined
            options-dense
            clearable
            emit-value
            map-options
            label="Select customer bundle"
            :options="bundleOptions"
            :loading="bundlesQuery.isPending.value"
          />
        </div>
        <div v-if="billId != null && selectedBundle && selectedBundle.status === 'open'" class="col-auto">
          <TfBtn
            v-if="!isBillInSelectedBundle"
            variant="primary"
            size="sm"
            icon="ph ph-paperclip"
            label="Staple this bill"
            :loading="addBillMutation.isPending.value"
            @click="onStapleCurrentBill"
          />
          <TfStatusBadge v-else status="completed" label="Stapled" />
        </div>
      </div>

      <TfSkeletonRows v-if="selectedBundleId != null && bundleDetailQuery.isPending.value" :rows="3" :cols="1" />

      <div v-else-if="bundleDetail" class="q-pt-xs">
        <div class="row items-center justify-between q-gutter-sm q-pb-xs">
          <div class="row items-center q-gutter-xs">
            <span class="font-mono text-weight-medium">
              {{ bundleDetail.bundle.bundle_no }}
            </span>
            <span v-if="bundleDetail.bundle.title" class="text-body2">
              — {{ bundleDetail.bundle.title }}
            </span>
            <TfStatusBadge
              :status="bundleDetail.bundle.status"
              :label="bundleDetail.bundle.status === 'rolled_over' ? 'Rolled Over' : bundleDetail.bundle.status"
            />
          </div>
          <div v-if="bundleDetail.bundle.status !== 'rolled_over' && bundleDetail.bundle.status !== 'voided'" class="row items-center q-gutter-xs">
            <TfBtn
              v-if="canRolloverBundle"
              variant="secondary"
              size="sm"
              icon="ph ph-arrow-u-up-right"
              label="Roll Over Unpaid Bills"
              :loading="rolloverMutation.isPending.value"
              @click="openRolloverDialog"
            />
            <TfBtn
              v-if="bundleDetail.bundle.status === 'open'"
              variant="tertiary"
              size="sm"
              icon="ph ph-lock-simple"
              label="Close bundle"
              :loading="updateBundleStatusMutation.isPending.value"
              @click="onToggleBundleStatus('closed')"
            />
            <TfBtn
              v-else-if="bundleDetail.bundle.status === 'closed'"
              variant="tertiary"
              size="sm"
              icon="ph ph-lock-simple-open"
              label="Reopen"
              :loading="updateBundleStatusMutation.isPending.value"
              @click="onToggleBundleStatus('open')"
            />
          </div>
          <div v-else-if="bundleDetail.bundle.status === 'rolled_over'" class="text-caption tf-bill-bundle__muted">
            Locked (rolled over)
          </div>
        </div>

        <div class="row q-gutter-md text-body2 q-pb-sm">
          <span>
            Bills:
            <strong class="font-mono">{{ bundleDetail.summary.bill_count }}</strong>
          </span>
          <span>
            Total:
            <strong class="font-mono">
              {{ bundleDetail.bundle.currency_code }} {{ bundleDetail.summary.total_amount.toFixed(2) }}
            </strong>
          </span>
          <span>
            Paid:
            <strong class="font-mono">
              {{ bundleDetail.bundle.currency_code }} {{ bundleDetail.summary.paid_amount.toFixed(2) }}
            </strong>
          </span>
          <span>
            Due:
            <strong class="font-mono">
              {{ bundleDetail.bundle.currency_code }} {{ bundleDetail.summary.due_amount.toFixed(2) }}
            </strong>
          </span>
        </div>

        <q-markup-table v-if="bundleDetail.bills.length > 0" flat bordered dense>
          <thead>
            <tr>
              <th class="text-left">Invoice #</th>
              <th class="text-left">Type</th>
              <th class="text-left">Status</th>
              <th class="text-right">Total</th>
              <th class="text-right">Paid</th>
              <th class="text-right">Due</th>
              <th class="text-right" />
            </tr>
          </thead>
          <tbody>
            <tr v-for="item in bundleDetail.bills" :key="item.bill_id">
              <td class="font-mono">
                <a
                  href="javascript:void(0)"
                  class="text-primary text-weight-medium"
                  @click="openBillDetail(item.bill_id)"
                >
                  {{ item.invoice_no || `#${item.bill_id}` }}
                </a>
                <div v-if="(bundleCreditNotesByBillId.get(item.bill_id) ?? []).length > 0" class="q-pt-xs row items-center q-gutter-xs">
                  <q-badge
                    v-for="cn in bundleCreditNotesByBillId.get(item.bill_id)"
                    :key="cn.bill_id"
                    outline
                    color="deep-orange"
                    class="cursor-pointer font-mono"
                    :label="`CN ${cn.invoice_no || `#${cn.bill_id}`} (-${cn.total_amount.toFixed(0)})`"
                    @click="openBillDetail(cn.bill_id)"
                  />
                </div>
              </td>
              <td>
                <span>{{ kindLabel(item.kind) }}</span>
                <q-badge
                  v-if="item.kind === 'proxy_purchase_ar' && item.meta?.pp_store_host"
                  outline
                  color="primary"
                  class="q-ml-xs font-mono"
                  :label="`${String(item.meta.pp_store_host)} · ${
                    item.meta.pp_origin_order_number === 'NO_ORDER'
                      ? 'No Order #'
                      : `#${String(item.meta.pp_origin_order_number ?? '')}`
                  }`"
                />
              </td>
              <td>
                <TfStatusBadge :status="item.status" :label="item.status" />
              </td>
              <td class="text-right font-mono">
                {{ item.currency_code }} {{ item.total_amount.toFixed(2) }}
              </td>
              <td class="text-right font-mono">
                {{ item.currency_code }} {{ item.paid_amount.toFixed(2) }}
              </td>
              <td class="text-right font-mono">
                {{ item.currency_code }} {{ item.due_amount.toFixed(2) }}
              </td>
              <td class="text-right">
                <TfBtn
                  v-if="bundleDetail.bundle.status === 'open'"
                  variant="tertiary"
                  size="sm"
                  icon="ph ph-link-break"
                  label="Unstaple"
                  :loading="removeBillMutation.isPending.value"
                  @click="onRemoveBill(item.bill_id)"
                />
              </td>
            </tr>
          </tbody>
        </q-markup-table>
        <div v-else class="text-caption tf-bill-bundle__muted">
          No bills stapled to this bundle yet.
        </div>
      </div>
    </template>

    <q-dialog v-model="showCreateDialog">
      <q-card class="tf-bill-bundle__dialog">
        <q-card-section>
          <div class="text-h6">Create Bill Bundle</div>
          <div class="text-caption tf-bill-bundle__muted">
            Create a new staple file for {{ customerName || 'this customer' }}.
          </div>
        </q-card-section>
        <q-card-section class="q-gutter-sm">
          <q-input
            v-model="newTitle"
            dense
            outlined
            label="Bundle title (optional)"
            placeholder="e.g. Nov Shipment #12"
          />
          <q-input
            v-model="newNote"
            dense
            outlined
            type="textarea"
            rows="2"
            label="Note (optional)"
          />
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="tertiary" label="Cancel" @click="showCreateDialog = false" />
          <TfBtn
            variant="primary"
            :label="billId != null ? 'Create & staple bill' : 'Create bundle'"
            :loading="createBundleMutation.isPending.value"
            @click="onCreateBundle"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <q-dialog v-model="showRolloverDialog">
      <q-card class="tf-bill-bundle__dialog">
        <q-card-section>
          <div class="text-h6">Roll Over Unpaid Bills</div>
          <div class="text-caption tf-bill-bundle__muted">
            Marks {{ bundleDetail?.bundle.bundle_no || 'this bundle' }} as
            <strong>rolled_over</strong>. Fully paid bills stay locked here; unpaid or partially paid
            bills carry only their remaining <strong>Due</strong> balance forward without double-counting prior payments.
          </div>
        </q-card-section>
        <q-card-section class="q-pt-none q-gutter-sm">
          <div>
            <div class="text-caption text-weight-medium q-mb-xs">
              Staying locked in rolled_over bundle ({{ rolloverLockedBills.length }})
            </div>
            <div v-if="!rolloverLockedBills.length" class="text-caption tf-bill-bundle__muted">
              None — all active bills have an unpaid balance.
            </div>
            <q-list v-else dense bordered separator class="rounded-borders">
              <q-item v-for="b in rolloverLockedBills" :key="b.bill_id">
                <q-item-section>
                  <q-item-label class="font-mono text-caption">
                    {{ b.invoice_no || `#${b.bill_id}` }}
                  </q-item-label>
                </q-item-section>
                <q-item-section side class="font-mono text-caption">
                  Paid {{ b.currency_code }} {{ b.paid_amount.toFixed(2) }} · Due 0.00
                </q-item-section>
              </q-item>
            </q-list>
          </div>

          <div>
            <div class="text-caption text-weight-medium q-mb-xs">
              Moving to next open bundle ({{ rolloverMovingBills.length }})
            </div>
            <q-list dense bordered separator class="rounded-borders">
              <q-item v-for="b in rolloverMovingBills" :key="b.bill_id">
                <q-item-section>
                  <q-item-label class="font-mono text-caption">
                    {{ b.invoice_no || `#${b.bill_id}` }}
                  </q-item-label>
                  <q-item-label caption class="font-mono">
                    Total {{ b.total_amount.toFixed(2) }} · Paid {{ b.paid_amount.toFixed(2) }}
                  </q-item-label>
                </q-item-section>
                <q-item-section side class="font-mono text-caption text-weight-medium">
                  Due {{ b.currency_code }} {{ b.due_amount.toFixed(2) }}
                </q-item-section>
              </q-item>
            </q-list>
          </div>

          <q-select
            v-model="rolloverTargetBundleId"
            dense
            outlined
            options-dense
            clearable
            emit-value
            map-options
            label="Target open bundle (leave empty to create new)"
            :options="rolloverTargetOptions"
          />
          <q-input
            v-if="rolloverTargetBundleId == null"
            v-model="rolloverNewTitle"
            dense
            outlined
            label="New open bundle title (optional)"
            placeholder="e.g. Carryover Balance"
          />
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="tertiary" label="Cancel" @click="showRolloverDialog = false" />
          <TfBtn
            variant="primary"
            icon="ph ph-arrow-u-up-right"
            label="Confirm rollover"
            :disable="!rolloverMovingBills.length"
            :loading="rolloverMutation.isPending.value"
            @click="onConfirmRollover"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>
  </q-card>
</template>

<script setup lang="ts">
import { useQuasar } from 'quasar';
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import {
  billBundleRepository,
  type BillBundleStatus,
  type KernelBillBundleDetail,
  type KernelBillBundleListItem,
} from 'src/modules/finance/submodules/bills_pays/repositories/billBundleRepository';
import { ppBillsRepository, type PpArCreditNoteSummary } from '../repositories/ppBillsRepository';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const props = withDefaults(
  defineProps<{
    tenantId: number;
    billId: number | null;
    counterpartyProfileId: number | null;
    customerName?: string | null;
    bundleKind?: string;
    initialBundleId?: number | null;
  }>(),
  {
    customerName: null,
    bundleKind: 'proxy_purchase_ar',
    initialBundleId: null,
  },
);

const emit = defineEmits<{
  (e: 'changed'): void;
}>();

const route = useRoute();
const router = useRouter();
const queryClient = useQueryClient();

const $q = useQuasar();
const selectedBundleId = ref<number | null>(props.initialBundleId ?? null);
const showCreateDialog = ref(false);
const newTitle = ref('');
const newNote = ref('');

watch(
  () => props.initialBundleId,
  (val) => {
    if (val != null) selectedBundleId.value = val;
  },
);

const bundlesQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.billBundles(props.tenantId, props.counterpartyProfileId),
  ),
  queryFn: async () => {
    if (props.counterpartyProfileId == null) return [];
    return billBundleRepository.listBundles({
      tenantId: props.tenantId,
      bundleKind: props.bundleKind,
      counterpartyProfileId: props.counterpartyProfileId,
    });
  },
  enabled: computed(() => props.counterpartyProfileId != null),
});

watch(
  () => [bundlesQuery.data.value, props.billId] as const,
  ([list]) => {
    if (!list?.length) return;
    if (selectedBundleId.value != null && list.some((b) => b.id === selectedBundleId.value)) {
      return;
    }
    const firstOpen = list.find((b) => b.status === 'open') ?? list[0];
    selectedBundleId.value = firstOpen?.id ?? null;
  },
  { immediate: true },
);

const bundleOptions = computed(() =>
  (bundlesQuery.data.value ?? []).map((b) => ({
    label: `${b.bundle_no ?? `#${b.id}`}${b.title && b.title !== b.bundle_no ? ` — ${b.title}` : ''}${b.status === 'rolled_over' ? ' [Rolled Over]' : ''} (${b.bill_count} bills · BDT ${b.due_amount.toFixed(2)} due)`,
    value: b.id,
  })),
);

const selectedBundle = computed(
  () => (bundlesQuery.data.value ?? []).find((b) => b.id === selectedBundleId.value) ?? null,
);

const bundleDetailQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.billBundleDetail(props.tenantId, selectedBundleId.value),
  ),
  queryFn: async () => {
    if (selectedBundleId.value == null) return null;
    return billBundleRepository.getBundle(props.tenantId, selectedBundleId.value);
  },
  enabled: computed(() => selectedBundleId.value != null),
});

const bundleDetail = computed(() => bundleDetailQuery.data.value ?? null);

const bundleBillIds = computed(() =>
  (bundleDetail.value?.bills ?? []).map((b) => b.bill_id),
);

const bundleCreditNotesQuery = useQuery({
  queryKey: computed(() => [
    'pp-bundle-credit-notes',
    props.tenantId,
    selectedBundleId.value,
    bundleBillIds.value.join(','),
  ]),
  queryFn: async () => {
    if (!bundleBillIds.value.length) return [] as PpArCreditNoteSummary[];
    return ppBillsRepository.listArCreditNotes(props.tenantId, bundleBillIds.value);
  },
  enabled: computed(() => bundleBillIds.value.length > 0),
});

const bundleCreditNotesByBillId = computed(() => {
  const map = new Map<number, PpArCreditNoteSummary[]>();
  for (const cn of bundleCreditNotesQuery.data.value ?? []) {
    if (cn.parent_bill_id == null) continue;
    const list = map.get(cn.parent_bill_id) ?? [];
    list.push(cn);
    map.set(cn.parent_bill_id, list);
  }
  return map;
});

const isBillInSelectedBundle = computed(() => {
  if (props.billId == null || !bundleDetail.value) return false;
  return bundleDetail.value.bills.some((b) => b.bill_id === props.billId);
});

const toBundleListItem = (detail: KernelBillBundleDetail): KernelBillBundleListItem => ({
  ...detail.bundle,
  bill_count: detail.bills.length,
  total_amount: detail.summary.total_amount,
  paid_amount: detail.summary.paid_amount,
  due_amount: detail.summary.due_amount,
  written_off_amount: detail.summary.written_off_amount,
});

const patchBundleCaches = (tId: number, detail: KernelBillBundleDetail) => {
  queryClient.setQueryData(
    ppPurchaseQueryKeys.billBundleDetail(tId, detail.bundle.id),
    detail,
  );
  const item = toBundleListItem(detail);
  queryClient.setQueryData<KernelBillBundleListItem[] | undefined>(
    ppPurchaseQueryKeys.billBundles(tId, props.counterpartyProfileId),
    (prev) => {
      if (!prev) return [item];
      const idx = prev.findIndex((b) => b.id === item.id);
      if (idx === -1) return [item, ...prev];
      const next = [...prev];
      next[idx] = item;
      return next;
    },
  );
};

const markOffscreenBundleListsStale = async (tId: number) => {
  await queryClient.invalidateQueries({
    queryKey: ['pp-purchase-ar-bills-list', tId],
    refetchType: 'none',
  });
  emit('changed');
};

let latestBundleSeq = 0;

const createBundleMutation = useMutation({
  mutationFn: async () => {
    const tId = props.tenantId;
    const seq = ++latestBundleSeq;
    const res = await billBundleRepository.createBundle({
      tenantId: tId,
      bundleKind: props.bundleKind,
      title: newTitle.value,
      counterpartyProfileId: props.counterpartyProfileId,
      currencyCode: 'BDT',
      billIds: props.billId != null ? [props.billId] : undefined,
      note: newNote.value,
    });
    return { res, tId, seq };
  },
  onSuccess: async ({ res, tId, seq }) => {
    if (seq !== latestBundleSeq) return;
    if (!res?.bundle?.id) {
      // bandwidth-ok: fallback refetch when save returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.billBundles(tId, props.counterpartyProfileId),
      });
      return;
    }
    selectedBundleId.value = res.bundle.id;
    showCreateDialog.value = false;
    newTitle.value = '';
    newNote.value = '';
    showSuccessNotification(`Created bundle ${res.bundle.bundle_no ?? `#${res.bundle.id}`}.`);
    patchBundleCaches(tId, res);
    await markOffscreenBundleListsStale(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to create bundle.');
  },
});

const addBillMutation = useMutation({
  mutationFn: async () => {
    if (selectedBundleId.value == null || props.billId == null) {
      throw new Error('Select a bundle and bill');
    }
    const tId = props.tenantId;
    const bndId = selectedBundleId.value;
    const seq = ++latestBundleSeq;
    const res = await billBundleRepository.addBillsToBundle(tId, bndId, [props.billId]);
    return { res, tId, bndId, seq };
  },
  onSuccess: async ({ res, tId, bndId, seq }) => {
    if (seq !== latestBundleSeq) return;
    if (!res?.bundle?.id) {
      // bandwidth-ok: fallback refetch when save returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.billBundleDetail(tId, bndId),
      });
      return;
    }
    showSuccessNotification('Bill stapled to bundle.');
    patchBundleCaches(tId, res);
    await markOffscreenBundleListsStale(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to staple bill.');
  },
});

const removeBillMutation = useMutation({
  mutationFn: async (targetBillId: number) => {
    if (selectedBundleId.value == null) throw new Error('No bundle selected');
    const tId = props.tenantId;
    const bndId = selectedBundleId.value;
    const seq = ++latestBundleSeq;
    const res = await billBundleRepository.removeBillFromBundle(tId, bndId, targetBillId);
    return { res, tId, bndId, seq };
  },
  onSuccess: async ({ res, tId, bndId, seq }) => {
    if (seq !== latestBundleSeq) return;
    if (!res?.bundle?.id) {
      // bandwidth-ok: fallback refetch when save returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.billBundleDetail(tId, bndId),
      });
      return;
    }
    showSuccessNotification('Bill removed from bundle.');
    patchBundleCaches(tId, res);
    await markOffscreenBundleListsStale(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to unstaple bill.');
  },
});

const updateBundleStatusMutation = useMutation({
  mutationFn: async (status: BillBundleStatus) => {
    if (selectedBundleId.value == null) throw new Error('No bundle selected');
    const tId = props.tenantId;
    const bndId = selectedBundleId.value;
    const seq = ++latestBundleSeq;
    const res = await billBundleRepository.updateBundle({
      tenantId: tId,
      bundleId: bndId,
      status,
    });
    return { res, tId, bndId, seq };
  },
  onSuccess: async ({ res, tId, bndId, seq }) => {
    if (seq !== latestBundleSeq) return;
    if (!res?.bundle?.id) {
      // bandwidth-ok: fallback refetch when save returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.billBundleDetail(tId, bndId),
      });
      return;
    }
    showSuccessNotification('Bundle status updated.');
    patchBundleCaches(tId, res);
    await markOffscreenBundleListsStale(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to update bundle.');
  },
});

const openCreateDialog = () => {
  newTitle.value = props.customerName ? `${props.customerName} AR Bundle` : '';
  newNote.value = '';
  showCreateDialog.value = true;
};

const onCreateBundle = () => {
  if (createBundleMutation.isPending.value) return;
  createBundleMutation.mutate();
};

const onStapleCurrentBill = () => {
  if (addBillMutation.isPending.value) return;
  addBillMutation.mutate();
};

const onRemoveBill = (targetBillId: number) => {
  if (removeBillMutation.isPending.value) return;
  removeBillMutation.mutate(targetBillId);
};

const onToggleBundleStatus = (status: BillBundleStatus) => {
  if (updateBundleStatusMutation.isPending.value) return;
  updateBundleStatusMutation.mutate(status);
};

const openBillDetail = (targetBillId: number) => {
  const slug =
    typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  void router.push(billDetailRoute(targetBillId, slug));
};

const kindLabel = (kind: string) => {
  if (kind === 'proxy_purchase_ar') return 'AR Product';
  if (kind === 'proxy_purchase_ar_cargo') return 'AR Cargo';
  return kind;
};

const showRolloverDialog = ref(false);
const rolloverTargetBundleId = ref<number | null>(null);
const rolloverNewTitle = ref('');

const canRolloverBundle = computed(() => {
  const detail = bundleDetail.value;
  if (!detail) return false;
  return (
    (detail.bundle.status === 'open' || detail.bundle.status === 'closed') &&
    detail.summary.due_amount > 0
  );
});

const rolloverLockedBills = computed(() =>
  (bundleDetail.value?.bills ?? []).filter(
    (b) => b.status !== 'voided' && b.due_amount <= 0,
  ),
);

const rolloverMovingBills = computed(() =>
  (bundleDetail.value?.bills ?? []).filter(
    (b) => b.status !== 'voided' && b.due_amount > 0,
  ),
);

const rolloverTargetOptions = computed(() =>
  (bundlesQuery.data.value ?? [])
    .filter((b) => b.status === 'open' && b.id !== selectedBundleId.value)
    .map((b) => ({
      label: `${b.bundle_no ?? `#${b.id}`}${b.title && b.title !== b.bundle_no ? ` — ${b.title}` : ''}`,
      value: b.id,
    })),
);

const openRolloverDialog = () => {
  rolloverTargetBundleId.value = null;
  rolloverNewTitle.value = props.customerName ? `${props.customerName} Carryover` : '';
  showRolloverDialog.value = true;
};

const rolloverMutation = useMutation({
  mutationFn: async () => {
    if (selectedBundleId.value == null) throw new Error('Select a bundle first.');
    const tId = props.tenantId;
    const bndId = selectedBundleId.value;
    const seq = ++latestBundleSeq;
    const res = await billBundleRepository.rolloverBundle({
      tenantId: tId,
      bundleId: bndId,
      targetBundleId: rolloverTargetBundleId.value,
      title: rolloverTargetBundleId.value == null ? rolloverNewTitle.value : undefined,
    });
    return { res, tId, bndId, seq };
  },
  onSuccess: async ({ res, tId, bndId, seq }) => {
    if (seq !== latestBundleSeq) return;
    if (!res?.target_bundle?.bundle?.id) {
      // bandwidth-ok: fallback refetch when save returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.billBundleDetail(tId, bndId),
      });
      return;
    }
    showRolloverDialog.value = false;
    showSuccessNotification(
      `Rolled over ${res.rolled_over_bill_ids.length} unpaid bill(s) to ${res.target_bundle.bundle.bundle_no ?? `#${res.target_bundle.bundle.id}`}.`,
    );
    const rolledSet = new Set(res.rolled_over_bill_ids);
    queryClient.setQueryData<KernelBillBundleDetail | undefined>(
      ppPurchaseQueryKeys.billBundleDetail(tId, res.source_bundle_id ?? bndId),
      (prev) =>
        prev
          ? {
              ...prev,
              bundle: { ...prev.bundle, status: res.source_status },
              bills: prev.bills.filter((b) => !rolledSet.has(b.bill_id)),
            }
          : prev,
    );
    patchBundleCaches(tId, res.target_bundle);
    await Promise.all([
      queryClient.invalidateQueries({
        queryKey: ['pp-customer-bundles', tId],
        refetchType: 'none',
      }),
      queryClient.invalidateQueries({
        queryKey: ['pp-bundle-detail', tId],
        refetchType: 'none',
      }),
    ]);
    selectedBundleId.value = res.target_bundle.bundle.id;
    emit('changed');
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to roll over bundle.');
  },
});

const onConfirmRollover = () => {
  if (rolloverMutation.isPending.value) return;
  rolloverMutation.mutate();
};
</script>

<style scoped>
.tf-bill-bundle__muted {
  color: var(--tf-text-muted);
}

.tf-bill-bundle__dialog {
  min-width: min(440px, 92vw);
}
</style>
