<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap">
    <header class="row items-center q-gutter-sm q-pb-sm flex-shrink-0">
      <span class="text-h6 col">Create AP bill</span>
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
      message="Go back and select order lines from the same store and supplier."
      icon="ph ph-receipt"
    />

    <template v-else>
      <q-card flat bordered class="q-pa-md q-mb-sm">
        <div class="row items-center q-col-gutter-md pp-create-ap-bill__meta-row">
          <q-select
            v-model="currencyCode"
            class="pp-create-ap-bill__currency col-auto"
            dense
            outlined
            options-dense
            emit-value
            map-options
            label="Bill currency"
            :options="currencyOptions"
          />
          <q-input
            v-model.number="shippingFee"
            type="number"
            class="pp-create-ap-bill__fee col-auto"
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
            class="pp-create-ap-bill__fee col-auto"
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
            class="pp-create-ap-bill__fee col-auto"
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

      <q-card flat bordered class="col min-h-0 column no-wrap">
        <q-markup-table flat dense class="col-scroll">
          <thead>
            <tr>
              <th class="text-left">Item</th>
              <th class="text-right">Qty</th>
              <th class="text-right">Customer order unit price</th>
              <th class="text-right">Line total</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="line in workingLines" :key="line.id">
              <td>
                <div class="row items-center no-wrap q-gutter-xs">
                  <q-avatar
                    v-if="line.image_url"
                    class="pp-create-ap-bill__thumb"
                    square
                  >
                    <img :src="line.image_url" alt="" />
                  </q-avatar>
                  <span>{{ line.product_name || line.description || '—' }}</span>
                </div>
              </td>
              <td class="text-right">
                <q-input
                  v-model.number="line.placed_qty"
                  type="number"
                  dense
                  outlined
                  class="pp-create-ap-bill__qty"
                  input-class="text-right font-mono"
                  :min="0"
                  step="any"
                  aria-label="Bill quantity"
                />
              </td>
              <td class="text-right font-mono">{{ line.unit_price }}</td>
              <td class="text-right font-mono text-weight-medium">{{ lineTotal(line) }}</td>
            </tr>
          </tbody>
          <tfoot>
            <tr>
              <td colspan="3" class="text-right text-weight-medium">Total</td>
              <td class="text-right font-mono text-weight-bold">{{ formatTotal }}</td>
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
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import { gatePpApBillSelection } from '../utils/ppApBillSelection';
import { ppApBillableQty, ppApLineTotal } from '../utils/ppApBillMath';
import {
  buildPpApBillQuantities,
  normalizePpApBillWorkingLine,
  ppBillQuantitiesAllPositive,
} from '../utils/ppBillQuantities';
import { ppOrderLineHostLabel } from '../utils/ppOrderLineUrl';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();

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
    ppPurchaseQueryKeys.createApBillLines(tenantId.value, lineIds.value.join(',')),
  ),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null || lineIds.value.length === 0) return [] as PpOrderLine[];
    return ppBillsRepository.getOrderLinesByIds(id, lineIds.value);
  },
  enabled: computed(() => tenantId.value != null && lineIds.value.length > 0),
});

const workingLines = ref<PpOrderLine[]>([]);

watch(
  () => linesQuery.data.value,
  (rows) => {
    workingLines.value = (rows ?? []).map((l) => normalizePpApBillWorkingLine(l));
    if (note.value.trim()) return;
    const host = rows?.[0] ? ppOrderLineHostLabel(rows[0].url) : '';
    if (host) note.value = host;
  },
  { immediate: true },
);

const lineTotal = (line: PpOrderLine) => ppApLineTotal(line);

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

const selectionGate = computed(() => gatePpApBillSelection(workingLines.value));

const quantitiesOk = computed(() =>
  ppBillQuantitiesAllPositive(workingLines.value, ppApBillableQty),
);

const canSubmit = computed(
  () =>
    selectionGate.value.ok &&
    quantitiesOk.value &&
    Number(shippingFee.value ?? 0) >= 0 &&
    Number(taxFee.value ?? 0) >= 0 &&
    Number(otherFee.value ?? 0) >= 0 &&
    tenantId.value != null &&
    workingLines.value.length > 0,
);

const createMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    if (id == null) throw new Error('No tenant');
    if (!selectionGate.value.ok) throw new Error(selectionGate.value.reason);
    return ppBillsRepository.createApBillFromLines(
      id,
      workingLines.value.map((l) => l.id),
      currencyCode.value,
      note.value,
      buildPpApBillQuantities(workingLines.value),
      null,
      normalizeFee(shippingFee.value),
      normalizeFee(taxFee.value),
      normalizeFee(otherFee.value),
    );
  },
  onSuccess: (result) => {
    showSuccessNotification(`Draft bill ${result.invoice_no ?? result.bill_id} created.`);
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
.pp-create-ap-bill__thumb {
  width: 1in;
  height: 1in;
  flex-shrink: 0;
}

.pp-create-ap-bill__thumb :deep(img) {
  object-fit: contain;
}

.pp-create-ap-bill__qty {
  width: 5.5rem;
  margin-left: auto;
}

.pp-create-ap-bill__currency {
  width: 7.5rem;
  min-width: 7.5rem;
}

.pp-create-ap-bill__fee {
  width: 7.5rem;
  min-width: 7.5rem;
}

.pp-create-ap-bill__meta-row {
  flex-wrap: wrap;
}
</style>