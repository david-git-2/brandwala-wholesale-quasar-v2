<template>
  <div class="q-mt-sm column q-gutter-sm">
    <q-banner
      v-if="hasAnyApExtras"
      dense
      rounded
      class="pp-ar-extras__banner"
    >
      <template #avatar>
        <q-icon name="ph ph-info" color="warning" size="20px" />
      </template>
      <div class="column q-gutter-xs">
        <div class="row items-center justify-between wrap q-gutter-sm">
          <span class="text-weight-medium text-body2">
            Linked AP store charges (per customer)
          </span>
          <div v-if="!readonly" class="row items-center q-gutter-xs">
            <TfBtn
              v-if="hasRemainingExtras"
              variant="secondary"
              size="sm"
              icon="ph ph-check-circle"
              label="Apply remaining"
              @click="applyRemaining"
            />
            <TfBtn
              variant="tertiary"
              size="sm"
              icon="ph ph-copy"
              label="Apply full"
              @click="applyFull"
            />
          </div>
        </div>
        <div
          v-for="ap in visibleSummaries"
          :key="ap.ap_bill_id"
          class="text-caption row items-center wrap q-gutter-x-md q-gutter-y-xs"
        >
          <span class="font-mono text-weight-medium">
            {{ ap.invoice_no || `AP #${ap.ap_bill_id}` }}
            <span v-if="ap.store_host">({{ ap.store_host }})</span>
          </span>
          <span v-if="ap.shipping_fee > 0">
            Shipping: <strong>{{ ap.currency_code }} {{ ap.shipping_fee.toFixed(2) }}</strong>
            · Billed: {{ ap.billed_shipping_fee.toFixed(2) }}
            · <strong :class="ap.remaining_shipping_fee > 0 ? 'text-warning' : 'text-positive'">
              Rem: {{ ap.remaining_shipping_fee.toFixed(2) }}
            </strong>
          </span>
          <span v-if="ap.tax_fee > 0">
            Tax: <strong>{{ ap.currency_code }} {{ ap.tax_fee.toFixed(2) }}</strong>
            · Billed: {{ ap.billed_tax_fee.toFixed(2) }}
            · <strong :class="ap.remaining_tax_fee > 0 ? 'text-warning' : 'text-positive'">
              Rem: {{ ap.remaining_tax_fee.toFixed(2) }}
            </strong>
          </span>
          <span v-if="ap.other_fee > 0">
            Other: <strong>{{ ap.currency_code }} {{ ap.other_fee.toFixed(2) }}</strong>
            · Billed: {{ ap.billed_other_fee.toFixed(2) }}
            · <strong :class="ap.remaining_other_fee > 0 ? 'text-warning' : 'text-positive'">
              Rem: {{ ap.remaining_other_fee.toFixed(2) }}
            </strong>
          </span>
        </div>
      </div>
    </q-banner>

    <div class="row items-center q-gutter-sm wrap">
      <q-input
        :model-value="shippingFee"
        type="number"
        class="pp-ar-extras__field"
        dense
        outlined
        hide-bottom-space
        :min="0"
        step="any"
        :readonly="readonly"
        input-class="text-right font-mono"
        :label="`Shipping (${sourceCurrency})`"
        @update:model-value="onUpdateFee('shipping', $event)"
      >
        <template v-if="feeBdt(shippingFee) > 0" #append>
          <span class="pp-ar-extras__bdt font-mono">{{ feeBdt(shippingFee).toFixed(0) }} BDT</span>
        </template>
      </q-input>
      <q-input
        :model-value="taxFee"
        type="number"
        class="pp-ar-extras__field"
        dense
        outlined
        hide-bottom-space
        :min="0"
        step="any"
        :readonly="readonly"
        input-class="text-right font-mono"
        :label="`Tax / VAT (${sourceCurrency})`"
        @update:model-value="onUpdateFee('tax', $event)"
      >
        <template v-if="feeBdt(taxFee) > 0" #append>
          <span class="pp-ar-extras__bdt font-mono">{{ feeBdt(taxFee).toFixed(0) }} BDT</span>
        </template>
      </q-input>
      <q-input
        :model-value="otherFee"
        type="number"
        class="pp-ar-extras__field"
        dense
        outlined
        hide-bottom-space
        :min="0"
        step="any"
        :readonly="readonly"
        input-class="text-right font-mono"
        :label="`Other fee (${sourceCurrency})`"
        @update:model-value="onUpdateFee('other', $event)"
      >
        <template v-if="feeBdt(otherFee) > 0" #append>
          <span class="pp-ar-extras__bdt font-mono">{{ feeBdt(otherFee).toFixed(0) }} BDT</span>
        </template>
      </q-input>
      <q-checkbox
        :model-value="applyProfitOnFees"
        dense
        class="pp-ar-extras__check"
        :disable="readonly"
        label="Apply profit % to store fees"
        @update:model-value="$emit('update:applyProfitOnFees', Boolean($event))"
      />
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import type {
  PpApExtrasSummaryRow,
  PpArApFeeAllocation,
} from '../repositories/ppBillsRepository';
import { ppArFeeTotalBdt } from '../utils/ppArBillMath';

const props = withDefaults(
  defineProps<{
    summaries: PpApExtrasSummaryRow[];
    sourceCurrency: string;
    profitPct: number;
    booksExchangeRate: number;
    shippingFee: number;
    taxFee: number;
    otherFee: number;
    applyProfitOnFees: boolean;
    readonly?: boolean;
  }>(),
  {
    readonly: false,
  },
);

const emit = defineEmits<{
  'update:shippingFee': [value: number];
  'update:taxFee': [value: number];
  'update:otherFee': [value: number];
  'update:applyProfitOnFees': [value: boolean];
  'update:allocations': [value: PpArApFeeAllocation[]];
}>();

const visibleSummaries = computed(() =>
  props.summaries.filter(
    (s) => s.shipping_fee > 0 || s.tax_fee > 0 || s.other_fee > 0,
  ),
);

const hasAnyApExtras = computed(() => visibleSummaries.value.length > 0);

const hasRemainingExtras = computed(() =>
  visibleSummaries.value.some(
    (s) =>
      s.remaining_shipping_fee > 0 ||
      s.remaining_tax_fee > 0 ||
      s.remaining_other_fee > 0,
  ),
);

function feeBdt(src: number): number {
  return ppArFeeTotalBdt(
    src,
    props.profitPct,
    props.applyProfitOnFees,
    props.booksExchangeRate,
  );
}

function buildAllocations(
  shipping: number,
  tax: number,
  other: number,
  mode: 'remaining' | 'full' | 'proportional',
): PpArApFeeAllocation[] {
  const list = visibleSummaries.value;
  if (list.length === 0) return [];
  if (mode === 'remaining') {
    return list.map((s) => ({
      ap_bill_id: s.ap_bill_id,
      shipping_fee: s.remaining_shipping_fee,
      tax_fee: s.remaining_tax_fee,
      other_fee: s.remaining_other_fee,
    }));
  }
  if (mode === 'full') {
    return list.map((s) => ({
      ap_bill_id: s.ap_bill_id,
      shipping_fee: s.shipping_fee,
      tax_fee: s.tax_fee,
      other_fee: s.other_fee,
    }));
  }
  const first = list[0];
  if (!first) return [];
  return [
    {
      ap_bill_id: first.ap_bill_id,
      shipping_fee: Math.max(0, shipping),
      tax_fee: Math.max(0, tax),
      other_fee: Math.max(0, other),
    },
  ];
}

function applyRemaining() {
  const shipping = visibleSummaries.value.reduce((s, r) => s + r.remaining_shipping_fee, 0);
  const tax = visibleSummaries.value.reduce((s, r) => s + r.remaining_tax_fee, 0);
  const other = visibleSummaries.value.reduce((s, r) => s + r.remaining_other_fee, 0);
  emit('update:shippingFee', Math.round(shipping * 100) / 100);
  emit('update:taxFee', Math.round(tax * 100) / 100);
  emit('update:otherFee', Math.round(other * 100) / 100);
  emit('update:allocations', buildAllocations(shipping, tax, other, 'remaining'));
}

function applyFull() {
  const shipping = visibleSummaries.value.reduce((s, r) => s + r.shipping_fee, 0);
  const tax = visibleSummaries.value.reduce((s, r) => s + r.tax_fee, 0);
  const other = visibleSummaries.value.reduce((s, r) => s + r.other_fee, 0);
  emit('update:shippingFee', Math.round(shipping * 100) / 100);
  emit('update:taxFee', Math.round(tax * 100) / 100);
  emit('update:otherFee', Math.round(other * 100) / 100);
  emit('update:allocations', buildAllocations(shipping, tax, other, 'full'));
}

function onUpdateFee(kind: 'shipping' | 'tax' | 'other', raw: string | number | null) {
  const val = Math.max(0, Number(raw ?? 0) || 0);
  const nextShipping = kind === 'shipping' ? val : props.shippingFee;
  const nextTax = kind === 'tax' ? val : props.taxFee;
  const nextOther = kind === 'other' ? val : props.otherFee;
  if (kind === 'shipping') emit('update:shippingFee', val);
  if (kind === 'tax') emit('update:taxFee', val);
  if (kind === 'other') emit('update:otherFee', val);
  emit('update:allocations', buildAllocations(nextShipping, nextTax, nextOther, 'proportional'));
}
</script>

<style scoped>
.pp-ar-extras__banner {
  background: color-mix(in srgb, var(--q-warning) 10%, transparent);
  border: 1px solid color-mix(in srgb, var(--q-warning) 30%, transparent);
}

.pp-ar-extras__field {
  width: 12.5rem;
}

.pp-ar-extras__bdt {
  margin-left: 6px;
  padding-left: 8px;
  border-left: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.12));
  font-size: 11px;
  line-height: 1.2;
  color: var(--tf-neutral-muted, rgba(0, 0, 0, 0.55));
  white-space: nowrap;
}

.pp-ar-extras__check {
  min-height: 40px;
}
</style>
