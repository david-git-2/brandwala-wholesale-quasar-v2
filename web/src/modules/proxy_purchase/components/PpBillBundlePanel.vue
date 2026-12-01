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
              :label="bundleDetail.bundle.status"
            />
          </div>
          <div class="row items-center q-gutter-xs">
            <q-input
              v-model.number="bundleWeightKg"
              dense
              outlined
              type="number"
              min="0"
              step="0.01"
              label="Weight (kg)"
              style="width: 115px"
            />
            <TfBtn
              variant="secondary"
              size="sm"
              label="Save kg"
              :loading="setWeightMutation.isPending.value"
              :disable="bundleWeightKg == null || bundleWeightKg < 0"
              @click="onSaveWeight"
            />
            <TfBtn
              variant="secondary"
              size="sm"
              icon="ph ph-package"
              label="Handover"
              :loading="handoverMutation.isPending.value"
              @click="onHandoverBundle"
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
} from 'src/modules/finance/submodules/bills_pays/repositories/billBundleRepository';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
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
const bundleWeightKg = ref<number | null>(null);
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
    label: `${b.bundle_no ?? `#${b.id}`}${b.title && b.title !== b.bundle_no ? ` — ${b.title}` : ''} (${b.bill_count} bills · BDT ${b.total_amount.toFixed(2)})`,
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

const isBillInSelectedBundle = computed(() => {
  if (props.billId == null || !bundleDetail.value) return false;
  return bundleDetail.value.bills.some((b) => b.bill_id === props.billId);
});

const invalidateBundleQueries = async () => {
  await Promise.all([
    queryClient.invalidateQueries({
      queryKey: ['pp-purchase-bill-bundles', props.tenantId],
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-purchase-bill-bundle-detail', props.tenantId],
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-purchase-ar-bills-list', props.tenantId],
    }),
  ]);
  emit('changed');
};

const createBundleMutation = useMutation({
  mutationFn: async () => {
    return billBundleRepository.createBundle({
      tenantId: props.tenantId,
      bundleKind: props.bundleKind,
      title: newTitle.value,
      counterpartyProfileId: props.counterpartyProfileId,
      currencyCode: 'BDT',
      billIds: props.billId != null ? [props.billId] : undefined,
      note: newNote.value,
    });
  },
  onSuccess: async (res) => {
    selectedBundleId.value = res.bundle.id;
    showCreateDialog.value = false;
    newTitle.value = '';
    newNote.value = '';
    showSuccessNotification(`Created bundle ${res.bundle.bundle_no ?? `#${res.bundle.id}`}.`);
    await invalidateBundleQueries();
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
    return billBundleRepository.addBillsToBundle(
      props.tenantId,
      selectedBundleId.value,
      [props.billId],
    );
  },
  onSuccess: async () => {
    showSuccessNotification('Bill stapled to bundle.');
    await invalidateBundleQueries();
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to staple bill.');
  },
});

const removeBillMutation = useMutation({
  mutationFn: async (targetBillId: number) => {
    if (selectedBundleId.value == null) throw new Error('No bundle selected');
    return billBundleRepository.removeBillFromBundle(
      props.tenantId,
      selectedBundleId.value,
      targetBillId,
    );
  },
  onSuccess: async () => {
    showSuccessNotification('Bill removed from bundle.');
    await invalidateBundleQueries();
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to unstaple bill.');
  },
});

const updateBundleStatusMutation = useMutation({
  mutationFn: async (status: BillBundleStatus) => {
    if (selectedBundleId.value == null) throw new Error('No bundle selected');
    return billBundleRepository.updateBundle({
      tenantId: props.tenantId,
      bundleId: selectedBundleId.value,
      status,
    });
  },
  onSuccess: async () => {
    showSuccessNotification('Bundle status updated.');
    await invalidateBundleQueries();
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
  void createBundleMutation.mutateAsync();
};

const onStapleCurrentBill = () => {
  void addBillMutation.mutateAsync();
};

const onRemoveBill = (targetBillId: number) => {
  void removeBillMutation.mutateAsync(targetBillId);
};

const setWeightMutation = useMutation({
  mutationFn: async (weightKg: number) => {
    if (selectedBundleId.value == null) throw new Error('Select a bundle first.');
    return ppBillsRepository.setBundleWeight(props.tenantId, selectedBundleId.value, weightKg);
  },
  onSuccess: () => {
    $q.notify({ type: 'positive', message: 'Bundle weight saved.' });
    void bundleDetailQuery.refetch();
  },
  onError: (err) => {
    $q.notify({ type: 'negative', message: err instanceof Error ? err.message : 'Failed to save weight.' });
  },
});

const handoverMutation = useMutation({
  mutationFn: async () => {
    if (selectedBundleId.value == null) throw new Error('Select a bundle first.');
    return ppBillsRepository.handoverBundle(props.tenantId, selectedBundleId.value, null);
  },
  onSuccess: () => {
    $q.notify({ type: 'positive', message: 'Bundle handed over.' });
    void bundleDetailQuery.refetch();
  },
  onError: (err) => {
    $q.notify({ type: 'negative', message: err instanceof Error ? err.message : 'Failed to handover bundle.' });
  },
});

const onSaveWeight = () => {
  if (bundleWeightKg.value == null || bundleWeightKg.value < 0) return;
  setWeightMutation.mutate(bundleWeightKg.value);
};

const onHandoverBundle = () => {
  handoverMutation.mutate();
};

const onToggleBundleStatus = (status: BillBundleStatus) => {
  void updateBundleStatusMutation.mutateAsync(status);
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
</script>

<style scoped>
.tf-bill-bundle__muted {
  color: var(--tf-text-muted);
}

.tf-bill-bundle__dialog {
  min-width: min(440px, 92vw);
}
</style>
