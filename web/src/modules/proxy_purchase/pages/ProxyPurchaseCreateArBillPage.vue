<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap">
    <header class="row items-center q-gutter-sm q-pb-sm flex-shrink-0">
      <span class="text-h6 col">Create AR bill</span>
      <TfBtn
        v-if="workingLines.length && !linesQuery.isPending.value"
        variant="primary"
        size="md"
        icon="ph ph-receipt"
        label="Create draft bill"
        :loading="createMutation.isPending.value"
        :disable="!canSubmit"
        @click="onSubmit"
      />
    </header>

    <div v-if="linesQuery.isPending.value" class="col flex flex-center">
      <q-spinner color="primary" size="32px" />
    </div>

    <TfEmptyState
      v-else-if="!workingLines.length"
      class="col"
      title="No lines selected"
      message="Go back and select local-warehouse lines for one customer group."
      icon="ph ph-receipt"
    />

    <template v-else>
      <q-card flat bordered class="q-pa-md q-mb-sm">
        <div class="row items-end q-col-gutter-md wrap">
          <q-input
            v-model.number="profitPct"
            class="col-auto pp-create-ar-bill__field"
            type="number"
            dense
            outlined
            label="Profit %"
            suffix="%"
            :rules="[(v) => v >= 0 || 'Required']"
          />
          <q-input
            v-model.number="booksExchangeRate"
            class="col-auto pp-create-ar-bill__field"
            type="number"
            dense
            outlined
            :label="`BDT per 1 ${sourceCurrency}`"
            :hint="rateHint"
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

      <q-card flat bordered class="col min-h-0 column no-wrap">
        <q-markup-table flat dense class="col-scroll">
          <thead>
            <tr>
              <th class="text-left">Item</th>
              <th class="text-right">Qty</th>
              <th class="text-right">Source price</th>
              <th class="text-right">After profit</th>
              <th class="text-right">Line (BDT)</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="line in workingLines" :key="line.id">
              <td>
                <div class="row items-center no-wrap q-gutter-xs">
                  <q-avatar v-if="line.image_url" class="pp-create-ar-bill__thumb" square>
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
                  class="pp-create-ar-bill__qty"
                  input-class="text-right font-mono"
                  :min="0"
                  step="any"
                  aria-label="Bill quantity"
                />
              </td>
              <td class="text-right font-mono">
                {{ formatSourcePrice(line) }}
              </td>
              <td class="text-right font-mono">
                {{ formatAfterProfit(line) }}
              </td>
              <td class="text-right font-mono text-weight-medium">
                {{ lineTotalBdt(line).toFixed(2) }}
              </td>
            </tr>
          </tbody>
          <tfoot>
            <tr>
              <td colspan="4" class="text-right text-weight-medium">Total (BDT)</td>
              <td class="text-right font-mono text-weight-bold">{{ bdtGrandTotal.toFixed(2) }}</td>
            </tr>
          </tfoot>
        </q-markup-table>
      </q-card>
    </template>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useMutation, useQuery } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import PpArStoreExtrasCard from '../components/PpArStoreExtrasCard.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import {
  ppBillsRepository,
  type PpApExtrasSummaryRow,
  type PpArApFeeAllocation,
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
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();

const profitPct = ref<number>(0);
const booksExchangeRate = ref<number>(1);
const note = ref('');
const shippingFee = ref<number>(0);
const taxFee = ref<number>(0);
const otherFee = ref<number>(0);
const applyProfitOnFees = ref<boolean>(false);
const apFeeAllocations = ref<PpArApFeeAllocation[]>([]);

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const lineIds = computed(() => {
  const raw = route.query.ids;
  const part = typeof raw === 'string' ? raw : '';
  return part
    .split(',')
    .map((s) => Number(s.trim()))
    .filter((id) => Number.isFinite(id) && id > 0);
});

const linesQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.createArBillLines(tenantId.value, lineIds.value.join(',')),
  ),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null || lineIds.value.length === 0) return [] as PpOrderLine[];
    return ppBillsRepository.getOrderLinesByIds(id, lineIds.value);
  },
  enabled: computed(() => tenantId.value != null && lineIds.value.length > 0),
});

const workingLines = ref<PpArBillWorkingLine[]>([]);

watch(
  () => linesQuery.data.value,
  (rows) => {
    workingLines.value = (rows ?? []).map((l) => normalizePpArBillWorkingLine(l));
  },
  { immediate: true },
);

const sourceCurrency = computed(
  () => workingLines.value[0]?.currency_code?.trim().toUpperCase() || 'BDT',
);

const rateHint = computed(() =>
  sourceCurrency.value === 'BDT'
    ? 'Source is BDT — rate stays 1.'
    : 'Multiply source (after profit) to get BDT.',
);

const billQty = (line: PpArBillWorkingLine) => ppArBillWorkingQty(line);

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

const effectiveRate = computed(() =>
  sourceCurrency.value === 'BDT' ? 1 : Math.max(0, Number(booksExchangeRate.value) || 0),
);

const sourceSubtotal = computed(() => ppArSourceSubtotal(workingLines.value, billQty));

const afterProfitSubtotal = computed(() =>
  workingLines.value.reduce((sum, l) => {
    const qty = billQty(l);
    const unit = Number(l.unit_price ?? 0);
    return sum + ppArBilledUnitSource(unit, profitPct.value) * qty;
  }, 0),
);

const apExtrasSummaryQuery = useQuery({
  queryKey: computed(() => [
    'pp-ar-ap-extras-summary-create',
    tenantId.value,
    workingLines.value[0]?.pp_customer_group_id ?? null,
    lineIds.value.join(','),
  ]),
  queryFn: async () => {
    const id = tenantId.value;
    const custId = workingLines.value[0]?.pp_customer_group_id ?? null;
    if (id == null || lineIds.value.length === 0) return [] as PpApExtrasSummaryRow[];
    return ppBillsRepository.getArApExtrasSummary(id, custId, lineIds.value);
  },
  enabled: computed(() => tenantId.value != null && workingLines.value.length > 0),
});

const apExtrasSummary = computed(() => apExtrasSummaryQuery.data.value ?? []);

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

const selectionGate = computed(() => gatePpArBillSelection(workingLines.value));

const quantitiesOk = computed(() =>
  ppBillQuantitiesAllPositive(workingLines.value, billQty),
);

const canSubmit = computed(
  () =>
    selectionGate.value.ok &&
    quantitiesOk.value &&
    tenantId.value != null &&
    workingLines.value.length > 0 &&
    effectiveRate.value > 0,
);

const createMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    if (id == null) throw new Error('No tenant');
    if (!selectionGate.value.ok) throw new Error(selectionGate.value.reason);
    if (effectiveRate.value <= 0) throw new Error('Conversion rate must be positive.');
    return ppBillsRepository.createArBillFromLines(
      id,
      workingLines.value.map((l) => l.id),
      profitPct.value,
      effectiveRate.value,
      note.value,
      buildPpArBillQuantities(workingLines.value),
      {
        shippingFee: shippingFee.value,
        taxFee: taxFee.value,
        otherFee: otherFee.value,
        applyProfitOnFees: applyProfitOnFees.value,
        apFeeAllocations: apFeeAllocations.value,
      },
    );
  },
  onSuccess: (result) => {
    showSuccessNotification(`Draft AR bill ${result.invoice_no ?? result.bill_id} created.`);
    const slug =
      typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
    void router.push(billDetailRoute(result.bill_id, slug));
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not create bill.');
  },
});

const onSubmit = () => {
  if (!canSubmit.value) {
    if (!selectionGate.value.ok) showErrorNotification(selectionGate.value.reason);
    return;
  }
  void createMutation.mutateAsync();
};
</script>

<style scoped>
.pp-create-ar-bill__thumb {
  width: 1in;
  height: 1in;
  flex-shrink: 0;
}

.pp-create-ar-bill__thumb :deep(img) {
  object-fit: contain;
}

.pp-create-ar-bill__qty {
  width: 5.5rem;
  margin-left: auto;
}

.pp-create-ar-bill__field {
  min-width: 7.5rem;
  max-width: 10rem;
}
</style>