<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap">
    <header class="row items-center q-gutter-sm q-pb-sm flex-shrink-0">
      <span class="text-h6 col min-width-0 ellipsis row items-center q-gutter-xs">
        <span>
          Edit AR bill
          <span v-if="billHeader?.invoice_no" class="text-weight-regular text-grey-8">
            · {{ billHeader.invoice_no }}
          </span>
        </span>
        <TfStatusBadge
          v-if="billHeader"
          :status="billHeader.status"
          :label="billHeader.status"
        />
      </span>
      <TfBtn
        v-if="billHeader && !bundleQuery.isPending.value && billHeader.status !== 'voided'"
        variant="danger-trigger"
        size="md"
        icon="ph ph-prohibit"
        label="Void AR Bill"
        :disable="paidAmount > 0 || voidMutation.isPending.value"
        :loading="voidMutation.isPending.value"
        @click="openVoidDialog"
      >
        <q-tooltip v-if="paidAmount > 0">
          Cannot void a paid or partially paid AR bill. Issue an AR Credit Note instead.
        </q-tooltip>
      </TfBtn>
      <TfBtn
        v-if="billHeader && !bundleQuery.isPending.value && canIssueCreditNote"
        variant="secondary"
        size="md"
        icon="ph ph-receipt"
        label="Issue AR Credit Note"
        @click="showCreditNoteDialog = true"
      />
      <TfBtn
        v-if="billHeader && !bundleQuery.isPending.value"
        variant="secondary"
        size="md"
        icon="ph ph-printer"
        label="Print"
        :to="{ name: 'proxy-purchase-ar-bill-print-page', params: { billId: String(billHeader.bill_id) } }"
      />
      <TfBtn
        v-if="workingLines.length && !bundleQuery.isPending.value && billHeader?.status === 'draft'"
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
      <q-card flat bordered class="q-pa-md q-mb-sm">
        <div class="row items-end q-col-gutter-md wrap pp-edit-ar-bill__meta-row">
          <q-input
            v-model.number="profitPct"
            class="col-auto pp-edit-ar-bill__field"
            type="number"
            dense
            outlined
            label="Profit %"
            suffix="%"
          />
          <q-input
            v-model.number="booksExchangeRate"
            class="col-auto pp-edit-ar-bill__field"
            type="number"
            dense
            outlined
            :label="`BDT per 1 ${sourceCurrency}`"
            :hint="rateHint"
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
            v-model="note"
            class="col min-width-0"
            dense
            outlined
            label="Note"
          />
        </div>
        <div class="row q-gutter-md q-mt-sm text-body2">
          <span>
            Source subtotal:
            <strong class="font-mono">{{ sourceSubtotal.toFixed(2) }} {{ sourceCurrency }}</strong>
          </span>
          <span v-if="profitPct > 0">
            After {{ profitPct }}%:
            <strong class="font-mono">{{ afterProfitSubtotal.toFixed(2) }} {{ sourceCurrency }}</strong>
          </span>
          <span class="text-weight-medium">
            Bill total:
            <strong class="font-mono">{{ bdtGrandTotal.toFixed(2) }} BDT</strong>
          </span>
          <span>
            Paid:
            <strong class="font-mono">{{ paidAmount.toFixed(2) }} BDT</strong>
          </span>
          <span>
            Due:
            <strong class="font-mono">{{ dueAmount.toFixed(2) }} BDT</strong>
          </span>
        </div>
        <PpArStoreExtrasCard
          :summaries="apExtrasSummary"
          :source-currency="sourceCurrency"
          :profit-pct="Number(profitPct || 0)"
          :books-exchange-rate="effectiveRate"
          v-model:shipping-fee="shippingFee"
          v-model:tax-fee="taxFee"
          v-model:other-fee="otherFee"
          v-model:apply-profit-on-fees="applyProfitOnFees"
          @update:allocations="apFeeAllocations = $event"
        />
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
              <th class="text-right">Source price</th>
              <th class="text-right">After profit</th>
              <th class="text-right">Line (BDT)</th>
              <th class="text-center pp-edit-ar-bill__actions-col" />
            </tr>
          </thead>
          <tbody>
            <tr v-for="line in workingLines" :key="line.id">
              <td>
                <div class="row items-center no-wrap q-gutter-xs">
                  <q-avatar v-if="line.image_url" class="pp-edit-ar-bill__thumb" square>
                    <img :src="line.image_url" alt="" />
                  </q-avatar>
                  <span>{{ line.product_name || line.description || '—' }}</span>
                </div>
              </td>
              <td class="text-right">
                <q-input
                  v-model.number="line.ar_bill_qty"
                  type="number"
                  dense
                  outlined
                  class="pp-edit-ar-bill__qty"
                  input-class="text-right font-mono"
                  :min="0"
                  step="any"
                  aria-label="Bill quantity"
                />
              </td>
              <td class="text-right font-mono">{{ formatSourcePrice(line) }}</td>
              <td class="text-right font-mono">{{ formatAfterProfit(line) }}</td>
              <td class="text-right font-mono text-weight-medium">
                {{ lineTotalBdt(line).toFixed(2) }}
              </td>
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
              <td colspan="4" class="text-right text-weight-medium">Total (BDT)</td>
              <td class="text-right font-mono text-weight-bold">{{ bdtGrandTotal.toFixed(2) }}</td>
              <td />
            </tr>
          </tfoot>
        </q-markup-table>
        <TfEmptyState
          v-else
          title="No lines on bill"
          message="Add local-warehouse order lines for the same customer and currency."
          icon="ph ph-receipt"
        />
      </q-card>

      <q-card v-if="creditNotes.length > 0" flat bordered class="q-pa-sm q-mt-sm flex-shrink-0">
        <div class="text-subtitle2 q-pb-xs">Linked AR Credit Notes</div>
        <q-markup-table flat dense>
          <thead>
            <tr>
              <th class="text-left">Credit Note #</th>
              <th class="text-left">Status</th>
              <th class="text-right">Amount</th>
              <th class="text-right">Unapplied Due</th>
              <th class="text-left">Note</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="cn in creditNotes" :key="cn.bill_id">
              <td class="font-mono">
                <a
                  href="javascript:void(0)"
                  class="text-primary text-weight-medium"
                  @click="openCreditNoteDetail(cn.bill_id)"
                >
                  {{ cn.invoice_no || `#${cn.bill_id}` }}
                </a>
              </td>
              <td>
                <TfStatusBadge :status="cn.status" :label="cn.status" />
              </td>
              <td class="text-right font-mono">{{ cn.currency_code }} {{ cn.total_amount.toFixed(2) }}</td>
              <td class="text-right font-mono">{{ cn.currency_code }} {{ cn.due_amount.toFixed(2) }}</td>
              <td class="text-caption">{{ cn.note || '—' }}</td>
            </tr>
          </tbody>
        </q-markup-table>
      </q-card>
    </template>

    <q-dialog v-model="showVoidDialog">
      <q-card style="min-width: min(400px, 92vw)">
        <q-card-section>
          <div class="text-h6">Void Store AR Bill</div>
          <div class="text-caption text-grey-7">
            Voiding {{ billHeader?.invoice_no || `#${billHeader?.bill_id ?? ''}` }} will unlink it
            from any open bundle, restore available qty, and restore 1st-bill store extras if it was
            the only active bill in the group.
          </div>
        </q-card-section>
        <q-card-section class="q-pt-none">
          <q-input
            v-model="voidReason"
            dense
            outlined
            label="Reason (optional)"
            placeholder="e.g. Incorrect quantities or wrong customer"
          />
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="tertiary" label="Cancel" @click="showVoidDialog = false" />
          <TfBtn
            variant="danger-trigger"
            icon="ph ph-prohibit"
            label="Confirm Void"
            :loading="voidMutation.isPending.value"
            @click="onConfirmVoid"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <PpArCreditNoteDialog
      v-if="tenantId != null && billHeader != null"
      v-model="showCreditNoteDialog"
      :tenant-id="tenantId"
      :bill-id="billHeader.bill_id"
      :bill-invoice-no="billHeader.invoice_no"
      :currency-code="billHeader.currency_code"
      :total-amount="billHeader.total_amount"
      :due-amount="dueAmount"
      :bill-lines="billCreditLines"
      :already-credited-amount="alreadyCreditedAmount"
      @created="onCreditNoteCreated"
    />

    <q-dialog v-model="showAddDialog">
      <q-card class="pp-edit-ar-bill__dialog">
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
                <q-item-label caption>Qty {{ billQty(line) }} · {{ line.unit_price }} {{ line.currency_code }}</q-item-label>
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
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import PpArCreditNoteDialog from '../components/PpArCreditNoteDialog.vue';
import PpArStoreExtrasCard from '../components/PpArStoreExtrasCard.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import {
  ppBillsRepository,
  type PpArApFeeAllocation,
  type PpArBillBundle,
} from '../repositories/ppBillsRepository';
import { gatePpArBillSelection } from '../utils/ppArBillSelection';
import {
  ppArBdtGrandTotal,
  ppArBilledUnitSource,
  ppArExtrasBdtTotal,
  ppArLineTotalBdt,
  ppArSourceSubtotal,
} from '../utils/ppArBillMath';
import {
  buildPpArBillQuantities,
  normalizePpArBillWorkingLine,
  ppArBillWorkingQty,
  ppBillQuantitiesAllPositive,
  type PpArBillWorkingLine,
} from '../utils/ppBillQuantities';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const profitPct = ref<number>(0);
const booksExchangeRate = ref<number>(1);
const note = ref('');
const invoiceDate = ref('');
const shippingFee = ref<number>(0);
const taxFee = ref<number>(0);
const otherFee = ref<number>(0);
const applyProfitOnFees = ref<boolean>(false);
const apFeeAllocations = ref<PpArApFeeAllocation[]>([]);
const workingLines = ref<PpArBillWorkingLine[]>([]);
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
  queryKey: computed(() => ppPurchaseQueryKeys.editArBill(tenantId.value, billId.value)),
  queryFn: async () => {
    const tId = tenantId.value;
    const bId = billId.value;
    if (tId == null || bId == null) throw new Error('Missing bill');
    return ppBillsRepository.getArBill(tId, bId);
  },
  enabled: computed(() => tenantId.value != null && billId.value != null),
});

const billHeader = computed(() => bundleQuery.data.value?.bill ?? null);
const paidAmount = computed(() => Number(billHeader.value?.paid_amount ?? 0));
const dueAmount = computed(() => Number(billHeader.value?.due_amount ?? 0));
const billCreditLines = computed(() => bundleQuery.data.value?.bill_lines ?? []);
const creditNotes = computed(() => bundleQuery.data.value?.credit_notes ?? []);
const alreadyCreditedAmount = computed(() =>
  creditNotes.value.reduce((sum, cn) => sum + cn.total_amount, 0),
);
const canIssueCreditNote = computed(() => {
  const st = billHeader.value?.status;
  return (
    st != null &&
    ['issued', 'partial', 'paid', 'written_off'].includes(st) &&
    (billHeader.value?.total_amount ?? 0) - alreadyCreditedAmount.value > 0
  );
});

const showVoidDialog = ref(false);
const voidReason = ref('');
const showCreditNoteDialog = ref(false);

const openVoidDialog = () => {
  if (paidAmount.value > 0) return;
  voidReason.value = '';
  showVoidDialog.value = true;
};

const invalidateOffscreenArLists = async (tId: number | null) => {
  await Promise.all([
    queryClient.invalidateQueries({
      queryKey: ['pp-purchase-ar-bills-list', tId],
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-purchase-ar-billable-lines', tId],
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-customer-bundles', tId],
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-bundle-detail', tId],
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-purchase-staff-order-lines'],
      refetchType: 'none',
    }),
  ]);
};

let latestArSeq = 0;

const voidMutation = useMutation({
  mutationFn: async () => {
    const tId = tenantId.value;
    const bId = billId.value;
    if (tId == null || bId == null) throw new Error('No tenant or bill');
    const seq = ++latestArSeq;
    const res = await ppBillsRepository.voidArBill(tId, bId, voidReason.value);
    return { res, tId, bId, seq };
  },
  onSuccess: async ({ res, tId, bId, seq }) => {
    if (seq !== latestArSeq) return;
    if (res == null) {
      // bandwidth-ok: fallback refetch when void returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.editArBill(tId, bId),
      });
      return;
    }
    showVoidDialog.value = false;
    showSuccessNotification('Store AR Bill voided.');
    queryClient.setQueryData<PpArBillBundle | undefined>(
      ppPurchaseQueryKeys.editArBill(tId, bId),
      (prev) =>
        prev
          ? {
              ...prev,
              bill: {
                ...prev.bill,
                status: 'voided',
                due_amount: 0,
              },
            }
          : prev,
    );
    await invalidateOffscreenArLists(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to void AR bill.');
  },
});

const onConfirmVoid = () => {
  if (voidMutation.isPending.value) return;
  voidMutation.mutate();
};

const onCreditNoteCreated = async () => {
  await Promise.all([
    invalidateOffscreenArLists(tenantId.value),
    // bandwidth-ok: credit note dialog emits no payload and updates bill credit_notes and totals
    queryClient.invalidateQueries({
      queryKey: ppPurchaseQueryKeys.editArBill(tenantId.value, billId.value),
    }),
  ]);
};

const openCreditNoteDetail = (cnBillId: number) => {
  const slug =
    typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  void router.push(billDetailRoute(cnBillId, slug));
};

watch(billId, () => {
  bundleHydrated.value = false;
});

watch(
  () => bundleQuery.data.value,
  (bundle) => {
    if (!bundle || bundleHydrated.value) return;
    profitPct.value = bundle.bill.profit_pct ?? 0;
    booksExchangeRate.value = bundle.bill.books_exchange_rate ?? 1;
    note.value = bundle.bill.note ?? '';
    invoiceDate.value = bundle.bill.invoice_date?.slice(0, 10) ?? '';
    shippingFee.value = Number(bundle.bill.shipping_fee ?? 0);
    taxFee.value = Number(bundle.bill.tax_fee ?? 0);
    otherFee.value = Number(bundle.bill.other_fee ?? 0);
    applyProfitOnFees.value = Boolean(bundle.bill.apply_profit_on_fees ?? false);
    apFeeAllocations.value = [];
    workingLines.value = bundle.lines.map((l) =>
      normalizePpArBillWorkingLine({ ...l, ar_bill_id: bundle.bill.bill_id }),
    );
    candidatePool.value = bundle.candidates;
    bundleHydrated.value = true;
  },
  { immediate: true },
);

const sourceCurrency = computed(() => {
  const fromBill = billHeader.value?.txn_currency_code?.trim().toUpperCase();
  if (fromBill) return fromBill;
  return workingLines.value[0]?.currency_code?.trim().toUpperCase() || 'BDT';
});

const rateHint = computed(() =>
  sourceCurrency.value === 'BDT'
    ? 'Source is BDT — rate stays 1.'
    : 'Multiply source (after profit) to get BDT.',
);

const effectiveRate = computed(() =>
  sourceCurrency.value === 'BDT' ? 1 : Math.max(0, Number(booksExchangeRate.value) || 0),
);

const workingIdSet = computed(() => new Set(workingLines.value.map((l) => l.id)));

const availableCandidates = computed(() =>
  candidatePool.value.filter((l) => !workingIdSet.value.has(l.id)),
);

const billQty = (line: PpOrderLine) => ppArBillWorkingQty(line as PpArBillWorkingLine);

const formatSourcePrice = (line: PpOrderLine) => {
  const qty = billQty(line);
  const unit = Number(line.unit_price ?? 0);
  return `${unit} × ${qty}`;
};

const formatAfterProfit = (line: PpOrderLine) => {
  const unit = Number(line.unit_price ?? 0);
  return ppArBilledUnitSource(unit, profitPct.value).toFixed(4);
};

const lineTotalBdt = (line: PpArBillWorkingLine) =>
  ppArLineTotalBdt(line, profitPct.value, effectiveRate.value, billQty(line));

const sourceSubtotal = computed(() => ppArSourceSubtotal(workingLines.value, billQty));

const afterProfitSubtotal = computed(() =>
  workingLines.value.reduce((sum, l) => {
    const qty = billQty(l);
    const unit = Number(l.unit_price ?? 0);
    return sum + ppArBilledUnitSource(unit, profitPct.value) * qty;
  }, 0),
);

const apExtrasSummary = computed(() => bundleQuery.data.value?.ap_extras_summary ?? []);

const bdtGrandTotal = computed(
  () =>
    ppArBdtGrandTotal(workingLines.value, profitPct.value, effectiveRate.value, billQty) +
    ppArExtrasBdtTotal(
      shippingFee.value,
      taxFee.value,
      otherFee.value,
      profitPct.value,
      applyProfitOnFees.value,
      effectiveRate.value,
    ),
);

const selectionGate = computed(() =>
  gatePpArBillSelection(workingLines.value, { allowArBillId: billId.value }),
);

const quantitiesOk = computed(() =>
  ppBillQuantitiesAllPositive(workingLines.value, billQty),
);

const canSubmit = computed(
  () =>
    selectionGate.value.ok &&
    quantitiesOk.value &&
    tenantId.value != null &&
    billId.value != null &&
    workingLines.value.length > 0 &&
    effectiveRate.value > 0,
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
    ...toAdd.map((l) => normalizePpArBillWorkingLine({ ...l, ar_bill_id: billId.value })),
  ];
  addPickIds.value = [];
  showAddDialog.value = false;
};

watch(showAddDialog, (open) => {
  if (!open) addPickIds.value = [];
});

const saveMutation = useMutation({
  mutationFn: async () => {
    const tId = tenantId.value;
    const bId = billId.value;
    if (tId == null || bId == null) throw new Error('No tenant or bill');
    if (!selectionGate.value.ok) throw new Error(selectionGate.value.reason);
    if (effectiveRate.value <= 0) throw new Error('Conversion rate must be positive.');
    const seq = ++latestArSeq;
    const submittedLines = workingLines.value.map((l) => ({ ...l }));
    const pct = profitPct.value;
    const rate = effectiveRate.value;
    const noteText = note.value;
    const invoiceDateStr = invoiceDate.value || null;
    const shipping = shippingFee.value;
    const tax = taxFee.value;
    const other = otherFee.value;
    const applyOnFees = applyProfitOnFees.value;
    const result = await ppBillsRepository.updateArBillDraft(
      tId,
      bId,
      submittedLines.map((l) => l.id),
      pct,
      rate,
      noteText,
      invoiceDateStr,
      buildPpArBillQuantities(submittedLines),
      {
        shippingFee: shipping,
        taxFee: tax,
        otherFee: other,
        applyProfitOnFees: applyOnFees,
        apFeeAllocations: apFeeAllocations.value,
      },
    );
    return {
      result,
      tId,
      bId,
      seq,
      pct,
      rate,
      noteText,
      invoiceDateStr,
      shipping,
      tax,
      other,
      applyOnFees,
      submittedLines,
    };
  },
  onSuccess: async ({
    result,
    tId,
    bId,
    seq,
    pct,
    rate,
    noteText,
    invoiceDateStr,
    shipping,
    tax,
    other,
    applyOnFees,
    submittedLines,
  }) => {
    if (seq !== latestArSeq) return;
    if (!result || typeof result !== 'object' || result.bill_id == null) {
      // bandwidth-ok: fallback refetch when save returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.editArBill(tId, bId),
      });
      return;
    }
    showSuccessNotification(`Draft AR bill ${result.invoice_no ?? result.bill_id} saved.`);
    queryClient.setQueryData<PpArBillBundle | undefined>(
      ppPurchaseQueryKeys.editArBill(tId, bId),
      (prev) =>
        prev
          ? {
              ...prev,
              bill: {
                ...prev.bill,
                bill_id: result.bill_id,
                invoice_no: result.invoice_no ?? prev.bill.invoice_no,
                status: result.status ?? prev.bill.status,
                profit_pct: pct,
                books_exchange_rate: rate,
                note: noteText.trim() || null,
                invoice_date: invoiceDateStr,
                total_amount: result.total_amount ?? prev.bill.total_amount,
                due_amount: result.due_amount ?? prev.bill.due_amount,
                shipping_fee: result.shipping_fee ?? shipping,
                tax_fee: result.tax_fee ?? tax,
                other_fee: result.other_fee ?? other,
                apply_profit_on_fees: applyOnFees,
              },
              lines: submittedLines,
            }
          : prev,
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
.pp-edit-ar-bill__thumb {
  width: 1in;
  height: 1in;
  flex-shrink: 0;
}

.pp-edit-ar-bill__thumb :deep(img) {
  object-fit: contain;
}

.pp-edit-ar-bill__qty {
  width: 5.5rem;
  margin-left: auto;
}

.pp-edit-ar-bill__field {
  min-width: 7.5rem;
  max-width: 10rem;
}

.pp-edit-ar-bill__meta-row {
  flex-wrap: wrap;
}

.pp-edit-ar-bill__actions-col {
  width: 3rem;
}

.pp-edit-ar-bill__dialog {
  min-width: min(420px, 92vw);
  max-width: 520px;
}

.list-none {
  list-style: none;
}
</style>