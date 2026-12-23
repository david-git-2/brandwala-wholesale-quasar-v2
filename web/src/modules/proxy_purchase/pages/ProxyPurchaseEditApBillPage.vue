<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap">
    <header class="row items-center q-gutter-sm q-pb-sm flex-shrink-0">
      <span class="text-h6 col min-width-0 ellipsis">
        Edit draft bill
        <span v-if="billHeader?.invoice_no" class="text-weight-regular text-grey-8">
          · {{ billHeader.invoice_no }}
        </span>
      </span>
      <TfBtn
        v-if="workingLines.length && !bundleQuery.isPending.value"
        variant="primary"
        size="md"
        icon="ph ph-floppy-disk"
        label="Save draft"
        :loading="saveMutation.isPending.value"
        :disable="!canSubmit"
        @click="onSubmit"
      />
    </header>

    <div v-if="bundleQuery.isPending.value" class="col flex flex-center">
      <q-spinner color="primary" size="32px" />
    </div>

    <TfEmptyState
      v-else-if="bundleQuery.isError.value"
      class="col"
      title="Could not load bill"
      :message="bundleQuery.error.value?.message ?? 'Try again later.'"
      icon="ph ph-warning-circle"
    />

    <template v-else-if="billHeader">
      <q-banner
        v-if="linkedCargoClaims.length > 0"
        dense
        rounded
        class="bg-amber-1 text-amber-10 q-mb-sm"
      >
        <template #avatar>
          <q-icon name="ph ph-warning-circle" color="amber-9" />
        </template>
        <div class="text-body2">
          <strong>{{ linkedCargoClaims.length }} Linked Cargo Claim(s)</strong> · Applied Deduction:
          <span class="font-mono">{{ linkedClaimsAppliedTotal.toFixed(2) }}</span> · Excess Open
          Debit:
          <span class="font-mono">{{ linkedClaimsExcessTotal.toFixed(2) }}</span>
        </div>
      </q-banner>
      <q-card flat bordered class="q-pa-md q-mb-sm">
        <div class="row items-center q-col-gutter-md pp-edit-ap-bill__meta-row">
          <q-select
            v-model="currencyCode"
            class="pp-edit-ap-bill__currency col-auto"
            dense
            outlined
            options-dense
            emit-value
            map-options
            label="Bill currency"
            :options="currencyOptions"
          />
          <q-input
            v-model="invoiceDate"
            class="col-auto"
            dense
            outlined
            type="date"
            label="Invoice date"
          />
          <q-input
            v-model.number="shippingFee"
            type="number"
            class="pp-edit-ap-bill__fee col-auto"
            dense
            outlined
            :min="0"
            step="any"
            input-class="text-right font-mono"
            label="Shipping fee"
          />
          <q-input
            v-model.number="taxFee"
            type="number"
            class="pp-edit-ap-bill__fee col-auto"
            dense
            outlined
            :min="0"
            step="any"
            input-class="text-right font-mono"
            label="Tax / VAT"
          />
          <q-input
            v-model.number="otherFee"
            type="number"
            class="pp-edit-ap-bill__fee col-auto"
            dense
            outlined
            :min="0"
            step="any"
            input-class="text-right font-mono"
            label="Other fee"
          />
          <q-input
            v-model="note"
            class="col min-width-0"
            dense
            outlined
            label="Note (shop URL / store)"
          />
        </div>
      </q-card>

      <ul class="row items-center q-gutter-sm q-ma-none q-pb-sm q-pl-none list-none">
        <li>
          <TfBtn
            variant="secondary"
            size="sm"
            icon="ph ph-plus"
            label="Add lines"
            :disable="availableCandidates.length === 0"
            @click="showAddDialog = true"
          />
        </li>
      </ul>

      <q-card flat bordered class="col min-h-0 column no-wrap">
        <q-markup-table v-if="workingLines.length" flat dense class="col-scroll">
          <thead>
            <tr>
              <th class="text-left">Item</th>
              <th class="text-right">Qty</th>
              <th class="text-right">Unit price</th>
              <th class="text-right">Line total</th>
              <th class="text-center pp-edit-ap-bill__actions-col" />
            </tr>
          </thead>
          <tbody>
            <tr v-for="line in workingLines" :key="line.id">
              <td>
                <div class="row items-center no-wrap q-gutter-xs">
                  <q-avatar v-if="line.image_url" class="pp-edit-ap-bill__thumb" square>
                    <img :src="line.image_url" alt="" />
                  </q-avatar>
                  <span>{{ line.product_name || line.description || '—' }}</span>
                </div>
              </td>
              <td class="text-right">
                <q-input
                  v-model.number="line.ap_bill_qty"
                  type="number"
                  dense
                  outlined
                  class="pp-edit-ap-bill__qty"
                  input-class="text-right font-mono"
                  :min="0"
                  step="any"
                  aria-label="Bill quantity"
                />
              </td>
              <td class="text-right font-mono">{{ line.unit_price }}</td>
              <td class="text-right font-mono text-weight-medium">{{ lineTotal(line) }}</td>
              <td class="text-center">
                <TfBtn
                  variant="icon"
                  size="sm"
                  icon="ph ph-x"
                  :aria-label="`Remove line ${line.id}`"
                  :disable="workingLines.length <= 1"
                  @click="removeLine(line.id)"
                />
              </td>
            </tr>
          </tbody>
          <tfoot>
            <tr>
              <td colspan="3" class="text-right text-weight-medium">Total</td>
              <td class="text-right font-mono text-weight-bold">{{ formatTotal }}</td>
              <td />
            </tr>
          </tfoot>
        </q-markup-table>
        <TfEmptyState
          v-else
          title="No lines on bill"
          message="Add order lines from the same store and supplier."
          icon="ph ph-receipt"
        />
      </q-card>
    </template>

    <q-dialog v-model="showAddDialog">
      <q-card class="pp-edit-ap-bill__dialog">
        <q-card-section class="row items-center justify-between">
          <span class="text-h6">Add order lines</span>
          <q-btn v-close-popup flat round dense icon="ph ph-x" aria-label="Close" />
        </q-card-section>
        <q-card-section class="q-pt-none">
          <TfEmptyState
            v-if="!availableCandidates.length"
            title="No more lines"
            message="All matching unbilled lines are already on this bill."
            icon="ph ph-receipt"
          />
          <q-list v-else bordered separator class="rounded-borders">
            <q-item
              v-for="line in availableCandidates"
              :key="line.id"
              tag="label"
              clickable
              v-ripple
            >
              <q-item-section side>
                <q-checkbox v-model="addPickIds" :val="line.id" dense />
              </q-item-section>
              <q-item-section>
                <q-item-label>{{ line.product_name || line.description || `Line #${line.id}` }}</q-item-label>
                <q-item-label caption>Qty {{ billQty(line) }} · {{ line.unit_price }}</q-item-label>
              </q-item-section>
            </q-item>
          </q-list>
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="secondary" label="Cancel" v-close-popup />
          <TfBtn
            variant="primary"
            label="Add selected"
            :disable="addPickIds.length === 0"
            @click="confirmAddLines"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppBillsRepository, type PpApBillBundle } from '../repositories/ppBillsRepository';
import { ppShipmentRepository } from '../repositories/ppShipmentRepository';
import { gatePpApBillSelection } from '../utils/ppApBillSelection';
import { ppApBillableQty } from '../utils/ppApBillMath';
import { ppOrderLineCheckoutWebPrice } from '../utils/ppOrderLineWebPrice';
import {
  normalizePpApBillWorkingLine,
  ppBillQuantitiesAllPositive,
} from '../utils/ppBillQuantities';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const currencyOptions = [
  { label: 'BDT', value: 'BDT' },
  { label: 'GBP', value: 'GBP' },
  { label: 'USD', value: 'USD' },
] as const;

const currencyCode = ref<string>('BDT');
const shippingFee = ref<number>(0);
const taxFee = ref<number>(0);
const otherFee = ref<number>(0);
const note = ref('');
const invoiceDate = ref('');
type PpApBillWorkingLine = PpOrderLine & { ap_bill_qty: number };

const toApWorkingLine = (line: PpOrderLine): PpApBillWorkingLine => ({
  ...normalizePpApBillWorkingLine(line),
  ap_bill_qty: ppApBillableQty(line),
});

const workingLines = ref<PpApBillWorkingLine[]>([]);
const candidatePool = ref<PpOrderLine[]>([]);
const showAddDialog = ref(false);
const addPickIds = ref<number[]>([]);
const bundleHydrated = ref(false);

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const billId = computed(() => {
  const raw = route.params.billId;
  const id = typeof raw === 'string' ? Number(raw) : Number(raw?.[0]);
  return Number.isFinite(id) && id > 0 ? id : null;
});

const bundleQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.editApBill(tenantId.value, billId.value)),
  queryFn: async () => {
    const tId = tenantId.value;
    const bId = billId.value;
    if (tId == null || bId == null) throw new Error('Missing bill');
    return ppBillsRepository.getApBill(tId, bId);
  },
  enabled: computed(() => tenantId.value != null && billId.value != null),
});

const billHeader = computed(() => bundleQuery.data.value?.bill ?? null);

const linkedCargoClaimsQuery = useQuery({
  queryKey: computed(() => ['pp-cargo-claims-for-bill', tenantId.value, billId.value]),
  enabled: computed(() => tenantId.value != null && billId.value != null),
  queryFn: () => ppShipmentRepository.listCargoClaimsForBill(tenantId.value!, billId.value!),
});

const linkedCargoClaims = computed(() => linkedCargoClaimsQuery.data.value ?? []);
const linkedClaimsAppliedTotal = computed(() =>
  linkedCargoClaims.value.reduce((sum, c) => sum + Number(c.applied_amount ?? 0), 0),
);
const linkedClaimsExcessTotal = computed(() =>
  linkedCargoClaims.value.reduce((sum, c) => sum + Number(c.excess_debit_amount ?? 0), 0),
);

watch(billId, () => {
  bundleHydrated.value = false;
});

watch(
  () => bundleQuery.data.value,
  (bundle) => {
    if (!bundle || bundleHydrated.value) return;
    if (bundle.bill.status !== 'draft') {
      const slug =
        typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
      void router.replace(billDetailRoute(bundle.bill.bill_id, slug));
      return;
    }
    currencyCode.value = bundle.bill.currency_code || 'BDT';
    shippingFee.value = Number(bundle.bill.shipping_fee ?? 0);
    taxFee.value = Number(bundle.bill.tax_fee ?? 0);
    otherFee.value = Number(bundle.bill.other_fee ?? 0);
    note.value = bundle.bill.note ?? '';
    invoiceDate.value = bundle.bill.invoice_date?.slice(0, 10) ?? '';
    workingLines.value = bundle.lines.map((l) =>
      toApWorkingLine({ ...l, bill_id: bundle.bill.bill_id }),
    );
    candidatePool.value = bundle.candidates;
    bundleHydrated.value = true;
  },
  { immediate: true },
);

const workingIdSet = computed(() => new Set(workingLines.value.map((l) => l.id)));

const availableCandidates = computed(() =>
  candidatePool.value.filter((l) => !workingIdSet.value.has(l.id)),
);

const billQty = (line: PpOrderLine) => ppApBillableQty(line);

const lineTotal = (line: PpApBillWorkingLine) => {
  const qty = Number(line.ap_bill_qty ?? 0);
  const unitPrice = ppOrderLineCheckoutWebPrice(line) ?? 0;
  return Math.round(Math.max(0, qty) * Number(unitPrice) * 100) / 100;
};

const normalizeFee = (raw: number | null | undefined) => {
  const val = Number(raw ?? 0);
  return Number.isFinite(val) && val > 0 ? val : 0;
};

const formatTotal = computed(() => {
  const items = workingLines.value.reduce((s, l) => s + lineTotal(l), 0);
  return (
    items +
    normalizeFee(shippingFee.value) +
    normalizeFee(taxFee.value) +
    normalizeFee(otherFee.value)
  ).toFixed(2);
});

const selectionGate = computed(() =>
  gatePpApBillSelection(workingLines.value, { allowBillId: billId.value }),
);

const quantitiesOk = computed(() =>
  ppBillQuantitiesAllPositive(workingLines.value, (l) => (l as PpApBillWorkingLine).ap_bill_qty),
);

const canSubmit = computed(
  () =>
    selectionGate.value.ok &&
    quantitiesOk.value &&
    Number(shippingFee.value ?? 0) >= 0 &&
    Number(taxFee.value ?? 0) >= 0 &&
    Number(otherFee.value ?? 0) >= 0 &&
    tenantId.value != null &&
    billId.value != null,
);

const removeLine = (lineId: number) => {
  if (workingLines.value.length <= 1) return;
  workingLines.value = workingLines.value.filter((l) => l.id !== lineId);
};

const confirmAddLines = () => {
  const pick = new Set(addPickIds.value);
  const toAdd = candidatePool.value.filter((l) => pick.has(l.id));
  workingLines.value = [
    ...workingLines.value,
    ...toAdd.map((l) => toApWorkingLine({ ...l, bill_id: billId.value })),
  ];
  addPickIds.value = [];
  showAddDialog.value = false;
};

watch(showAddDialog, (open) => {
  if (!open) addPickIds.value = [];
});

let latestSaveSeq = 0;

const saveMutation = useMutation({
  mutationFn: async () => {
    const tId = tenantId.value;
    const bId = billId.value;
    if (tId == null || bId == null) throw new Error('No tenant or bill');
    if (!selectionGate.value.ok) throw new Error(selectionGate.value.reason);
    const seq = ++latestSaveSeq;
    const submittedLines = workingLines.value.map((l) => ({ ...l }));
    const currency = currencyCode.value;
    const noteText = note.value;
    const invoiceDateStr = invoiceDate.value || null;
    const shipping = normalizeFee(shippingFee.value);
    const tax = normalizeFee(taxFee.value);
    const other = normalizeFee(otherFee.value);
    const result = await ppBillsRepository.updateApBillDraft(
      tId,
      bId,
      submittedLines.map((l) => l.id),
      currency,
      noteText,
      invoiceDateStr,
      Object.fromEntries(submittedLines.map((l) => [String(l.id), l.ap_bill_qty])),
      null,
      shipping,
      tax,
      other,
    );
    return {
      result,
      tId,
      bId,
      seq,
      currency,
      noteText,
      invoiceDateStr,
      shipping,
      tax,
      other,
      submittedLines,
    };
  },
  onSuccess: async ({
    result,
    tId,
    bId,
    seq,
    currency,
    noteText,
    invoiceDateStr,
    shipping,
    tax,
    other,
    submittedLines,
  }) => {
    if (seq !== latestSaveSeq) return;
    if (!result || typeof result !== 'object' || result.bill_id == null) {
      // bandwidth-ok: fallback refetch when save returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.editApBill(tId, bId),
      });
      return;
    }
    showSuccessNotification(`Draft bill ${result.invoice_no ?? result.bill_id} saved.`);
    queryClient.setQueryData<PpApBillBundle | undefined>(
      ppPurchaseQueryKeys.editApBill(tId, bId),
      (prev) => ({
        bill: {
          bill_id: result.bill_id,
          invoice_no: result.invoice_no ?? prev?.bill.invoice_no ?? null,
          status: result.status ?? prev?.bill.status ?? 'draft',
          currency_code: currency,
          note: noteText.trim() || null,
          invoice_date: invoiceDateStr,
          due_date: prev?.bill.due_date ?? null,
          total_amount: result.total_amount ?? prev?.bill.total_amount ?? 0,
          due_amount: result.due_amount ?? prev?.bill.due_amount ?? 0,
          store_host: result.store_host ?? prev?.bill.store_host ?? null,
          pp_supplier_group_id:
            result.pp_supplier_group_id ?? prev?.bill.pp_supplier_group_id ?? null,
          shipping_fee: result.shipping_fee ?? shipping,
          tax_fee: result.tax_fee ?? tax,
          other_fee: result.other_fee ?? other,
        },
        lines: submittedLines.map((l) => ({ ...l, bill_id: result.bill_id })),
        candidates: prev?.candidates ?? candidatePool.value,
      }),
    );
    await Promise.all([
      queryClient.invalidateQueries({
        queryKey: ['pp-purchase-config-ap-bills'],
        refetchType: 'none',
      }),
      queryClient.invalidateQueries({
        queryKey: ['pp-purchase-staff-order-lines'],
        refetchType: 'none',
      }),
    ]);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not save bill.');
  },
});

const onSubmit = () => {
  if (saveMutation.isPending.value) return;
  if (!canSubmit.value) {
    if (!selectionGate.value.ok) showErrorNotification(selectionGate.value.reason);
    return;
  }
  saveMutation.mutate();
};
</script>

<style scoped>
.pp-edit-ap-bill__thumb {
  width: 1in;
  height: 1in;
  flex-shrink: 0;
}

.pp-edit-ap-bill__thumb :deep(img) {
  object-fit: contain;
}

.pp-edit-ap-bill__qty {
  width: 5.5rem;
  margin-left: auto;
}

.pp-edit-ap-bill__currency {
  width: 7.5rem;
  min-width: 7.5rem;
}

.pp-edit-ap-bill__fee {
  width: 7.5rem;
  min-width: 7.5rem;
}

.pp-edit-ap-bill__meta-row {
  flex-wrap: wrap;
}

.pp-edit-ap-bill__actions-col {
  width: 3rem;
}

.pp-edit-ap-bill__dialog {
  min-width: min(420px, 92vw);
  max-width: 520px;
}

.list-none {
  list-style: none;
}
</style>