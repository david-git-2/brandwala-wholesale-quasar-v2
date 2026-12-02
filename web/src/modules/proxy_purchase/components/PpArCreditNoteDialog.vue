<template>
  <q-dialog :model-value="modelValue" @update:model-value="emit('update:modelValue', $event)">
    <q-card style="min-width: min(520px, 94vw); max-width: 96vw">
      <q-card-section>
        <div class="text-h6">Issue AR Credit Note</div>
        <div class="text-caption text-grey-7">
          Parent bill: <span class="font-mono">{{ billInvoiceNo || `#${billId}` }}</span>
          · Total {{ currencyCode }} {{ totalAmount.toFixed(2) }}
          · Due {{ currencyCode }} {{ dueAmount.toFixed(2) }}
        </div>
      </q-card-section>

      <q-card-section class="q-pt-none q-gutter-sm">
        <div v-if="creditableLines.length > 0" class="row items-center q-gutter-sm">
          <q-btn-toggle
            v-model="mode"
            dense
            no-caps
            unelevated
            toggle-color="primary"
            :options="[
              { label: 'By line quantity', value: 'lines' },
              { label: 'By amount', value: 'amount' },
            ]"
          />
        </div>

        <template v-if="mode === 'lines' && creditableLines.length > 0">
          <q-markup-table flat bordered dense>
            <thead>
              <tr>
                <th class="text-left">Line</th>
                <th class="text-right">Avail qty</th>
                <th class="text-right">Unit price</th>
                <th class="text-right">Credit qty</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="bl in creditableLines" :key="bl.bill_line_id">
                <td class="text-caption">{{ bl.description || `Line #${bl.bill_line_id}` }}</td>
                <td class="text-right font-mono">{{ bl.remaining_qty }}</td>
                <td class="text-right font-mono">{{ bl.unit_price.toFixed(2) }}</td>
                <td class="text-right">
                  <q-input
                    :model-value="lineQtyDrafts[bl.bill_line_id] ?? 0"
                    type="number"
                    min="0"
                    :max="bl.remaining_qty"
                    step="1"
                    dense
                    outlined
                    hide-bottom-space
                    input-class="font-mono text-right"
                    style="width: 84px; display: inline-block"
                    @update:model-value="(v) => setLineQty(bl.bill_line_id, v, bl.remaining_qty)"
                  />
                </td>
              </tr>
            </tbody>
          </q-markup-table>
        </template>

        <q-input
          v-else
          v-model.number="amountDraft"
          type="number"
          min="0.01"
          :max="remainingCreditableAmount"
          step="1"
          dense
          outlined
          :label="`Credit amount (${currencyCode})`"
          :hint="`Max creditable: ${currencyCode} ${remainingCreditableAmount.toFixed(2)}`"
          input-class="font-mono text-right"
        />

        <q-input
          v-model="noteDraft"
          dense
          outlined
          label="Reason / note"
          placeholder="e.g. Damaged in BD warehouse or returned items"
        />

        <q-checkbox
          v-if="dueAmount > 0"
          v-model="applyToParent"
          dense
          label="Apply credit note immediately to reduce parent bill due balance"
        />
      </q-card-section>

      <q-card-actions align="right">
        <TfBtn variant="tertiary" label="Cancel" @click="emit('update:modelValue', false)" />
        <TfBtn
          variant="primary"
          icon="ph ph-receipt"
          label="Issue Credit Note"
          :disable="!canSubmit"
          :loading="mutation.isPending.value"
          @click="onSubmit"
        />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { useMutation } from '@tanstack/vue-query';
import { computed, reactive, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import {
  ppBillsRepository,
  type PpArBillLineCreditInfo,
} from '../repositories/ppBillsRepository';

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    tenantId: number;
    billId: number;
    billInvoiceNo?: string | null;
    currencyCode?: string;
    totalAmount: number;
    dueAmount: number;
    billLines?: PpArBillLineCreditInfo[];
    alreadyCreditedAmount?: number;
  }>(),
  {
    billInvoiceNo: null,
    currencyCode: 'BDT',
    billLines: () => [],
    alreadyCreditedAmount: 0,
  },
);

const emit = defineEmits<{
  (e: 'update:modelValue', v: boolean): void;
  (e: 'created'): void;
}>();

const creditableLines = computed(() =>
  (props.billLines ?? []).filter((bl) => bl.remaining_qty > 0),
);
const remainingCreditableAmount = computed(() =>
  Math.max(0, props.totalAmount - (props.alreadyCreditedAmount ?? 0)),
);

const mode = ref<'lines' | 'amount'>('lines');
const amountDraft = ref<number>(0);
const noteDraft = ref('');
const applyToParent = ref(true);
const lineQtyDrafts = reactive<Record<number, number>>({});

watch(
  () => props.modelValue,
  (open) => {
    if (!open) return;
    mode.value = creditableLines.value.length > 0 ? 'lines' : 'amount';
    amountDraft.value = remainingCreditableAmount.value;
    noteDraft.value = '';
    applyToParent.value = props.dueAmount > 0;
    for (const k of Object.keys(lineQtyDrafts)) delete lineQtyDrafts[Number(k)];
    for (const bl of creditableLines.value) {
      lineQtyDrafts[bl.bill_line_id] = bl.remaining_qty;
    }
  },
);

const setLineQty = (billLineId: number, raw: string | number | null, max: number) => {
  const n = Number(raw);
  if (!Number.isFinite(n) || n <= 0) {
    lineQtyDrafts[billLineId] = 0;
    return;
  }
  lineQtyDrafts[billLineId] = Math.min(max, Math.trunc(n));
};

const selectedLineQuantities = computed(() => {
  const out: Record<string, number> = {};
  for (const bl of creditableLines.value) {
    const qty = lineQtyDrafts[bl.bill_line_id] ?? 0;
    if (qty > 0) out[String(bl.bill_line_id)] = qty;
  }
  return out;
});

const canSubmit = computed(() => {
  if (mode.value === 'lines' && creditableLines.value.length > 0) {
    return Object.keys(selectedLineQuantities.value).length > 0;
  }
  return (
    Number.isFinite(amountDraft.value) &&
    amountDraft.value > 0 &&
    amountDraft.value <= remainingCreditableAmount.value
  );
});

const mutation = useMutation({
  mutationFn: async () =>
    ppBillsRepository.createArCreditNote({
      tenantId: props.tenantId,
      parentBillId: props.billId,
      amount: mode.value === 'amount' || creditableLines.value.length === 0 ? amountDraft.value : null,
      lineQuantities:
        mode.value === 'lines' && creditableLines.value.length > 0
          ? selectedLineQuantities.value
          : null,
      note: noteDraft.value,
      applyToParent: applyToParent.value,
    }),
  onSuccess: (res) => {
    showSuccessNotification(`Issued AR Credit Note ${res.invoice_no ?? `#${res.bill_id}`}.`);
    emit('update:modelValue', false);
    emit('created');
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to issue AR Credit Note.');
  },
});

const onSubmit = () => {
  if (!canSubmit.value) return;
  mutation.mutate();
};
</script>
