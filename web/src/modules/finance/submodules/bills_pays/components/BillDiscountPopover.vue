<template>
  <q-menu
    v-model="open"
    anchor="bottom right"
    self="top right"
    :offset="[0, 6]"
    class="bill-discount-popover-menu"
    @before-show="syncFromProps"
  >
    <div class="bill-discount-popover q-pa-sm" @click.stop>
      <div class="row items-center justify-between q-mb-xs">
        <span class="text-caption text-weight-bold text-uppercase bill-discount-popover__title">
          {{ title }}
        </span>
        <span class="text-caption font-mono bill-discount-popover__base">
          {{ perUnit ? `${formatMoney(safeBase)} × ${formattedQty}` : formatMoney(safeBase) }}
        </span>
      </div>

      <div class="column q-gutter-xs">
        <q-input
          v-model.number="discountInput"
          type="number"
          outlined
          dense
          hide-bottom-space
          min="0"
          :max="safeBase"
          step="any"
          autofocus
          :label="perUnit ? 'Discount per item' : 'Discount'"
          input-class="text-right font-mono"
          @update:model-value="onDiscountChange"
          @keyup.enter="onApply"
          @keyup.esc="open = false"
        />

        <q-input
          v-model.number="finalInput"
          type="number"
          outlined
          dense
          hide-bottom-space
          min="0"
          :max="safeBase"
          step="any"
          :label="perUnit ? 'Final price per item' : 'Final price'"
          input-class="text-right font-mono"
          @update:model-value="onFinalChange"
          @keyup.enter="onApply"
          @keyup.esc="open = false"
        />
      </div>

      <div
        v-if="perUnit"
        class="bill-discount-popover__preview bill-discount-popover__preview--stacked font-mono text-caption q-mt-xs"
      >
        <div class="bill-discount-popover__preview-row">
          <span>({{ formatMoney(safeBase) }}</span>
          <span class="bill-discount-popover__minus">− {{ formatMoney(clampedUnitDiscount) }}</span>
          <span>) × {{ formattedQty }}</span>
        </div>
        <div class="bill-discount-popover__preview-row">
          <span class="bill-discount-popover__minus">−{{ formatMoney(totalDiscount) }}</span>
          <span>= {{ formatMoney(totalFinal) }}</span>
        </div>
      </div>
      <div v-else class="bill-discount-popover__preview font-mono text-caption q-mt-xs">
        <span>{{ formatMoney(safeBase) }}</span>
        <span class="bill-discount-popover__minus">− {{ formatMoney(clampedUnitDiscount) }}</span>
        <span>= {{ formatMoney(totalFinal) }}</span>
      </div>

      <div class="row items-center justify-between q-mt-sm q-gutter-xs">
        <TfBtn
          v-if="discountAmount > 0"
          variant="tertiary"
          size="sm"
          color="negative"
          icon="ph ph-trash"
          label="Remove"
          :disable="loading"
          @click="onRemove"
        />
        <span v-else />
        <div class="row items-center q-gutter-xs">
          <TfBtn
            variant="tertiary"
            size="sm"
            label="Cancel"
            :disable="loading"
            @click="open = false"
          />
          <TfBtn
            variant="primary"
            size="sm"
            label="Apply"
            :loading="loading"
            @click="onApply"
          />
        </div>
      </div>
    </div>
  </q-menu>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { formatSettlementCurrencyAmount } from 'src/utils/currency';

const props = withDefaults(
  defineProps<{
    baseAmount: number;
    discountAmount: number;
    quantity?: number;
    perUnit?: boolean;
    currencyCode?: string;
    title?: string;
    loading?: boolean;
  }>(),
  {
    quantity: 1,
    perUnit: false,
    currencyCode: 'BDT',
    title: 'Discount',
    loading: false,
  },
);

const emit = defineEmits<{
  save: [discountAmount: number];
}>();

const open = ref(false);
const discountInput = ref<number>(0);
const finalInput = ref<number>(0);

const round2 = (n: number): number => Math.round(n * 100) / 100;
const round4 = (n: number): number => Math.round(n * 10000) / 10000;

const safeBase = computed(() => Math.max(0, round2(Number(props.baseAmount) || 0)));
const safeQty = computed(() => {
  if (!props.perUnit) return 1;
  const q = Number(props.quantity);
  return Number.isFinite(q) && q > 0 ? q : 1;
});
const formattedQty = computed(() =>
  Number.isInteger(safeQty.value) ? String(safeQty.value) : String(round2(safeQty.value)),
);
const totalGross = computed(() => round2(safeBase.value * safeQty.value));

const clampedUnitDiscount = computed(() => {
  const raw = Number(discountInput.value);
  if (!Number.isFinite(raw)) return 0;
  return round4(Math.min(Math.max(raw, 0), safeBase.value));
});

const totalDiscount = computed(() => {
  if (!props.perUnit) return round2(clampedUnitDiscount.value);
  return round2(Math.min(clampedUnitDiscount.value * safeQty.value, totalGross.value));
});

const totalFinal = computed(() =>
  round2(Math.max(0, totalGross.value - totalDiscount.value)),
);

const formatMoney = (val: number): string =>
  formatSettlementCurrencyAmount(val, props.currencyCode);

const syncFromProps = () => {
  const base = safeBase.value;
  const qty = safeQty.value;
  const totalDisc = Math.min(Math.max(Number(props.discountAmount) || 0, 0), totalGross.value);
  const unitDisc = props.perUnit
    ? round4(Math.min(totalDisc / qty, base))
    : round2(Math.min(totalDisc, base));
  discountInput.value = unitDisc;
  finalInput.value = round2(Math.max(0, base - unitDisc));
};

const onDiscountChange = (val: string | number | null) => {
  const raw = Number(val);
  const disc = Number.isFinite(raw) ? round4(Math.min(Math.max(raw, 0), safeBase.value)) : 0;
  finalInput.value = round2(Math.max(0, safeBase.value - disc));
};

const onFinalChange = (val: string | number | null) => {
  const raw = Number(val);
  const fin = Number.isFinite(raw) ? round2(Math.min(Math.max(raw, 0), safeBase.value)) : 0;
  discountInput.value = round4(Math.max(0, safeBase.value - fin));
};

const onApply = () => {
  emit('save', totalDiscount.value);
  open.value = false;
};

const onRemove = () => {
  emit('save', 0);
  open.value = false;
};
</script>

<style scoped lang="scss">
.bill-discount-popover {
  min-width: 288px;
  max-width: 340px;
  background: var(--tf-neutral-canvas);
  color: var(--tf-neutral-ink);
  border: 1px solid var(--tf-neutral-border-strong);
  border-radius: var(--tf-radius-sm, 8px);
}

.bill-discount-popover :deep(.q-field__control) {
  background: var(--tf-neutral-surface);
}

.bill-discount-popover__title {
  color: var(--tf-neutral-muted);
  letter-spacing: 0.04em;
}

.bill-discount-popover__base {
  color: var(--tf-neutral-ink);
  font-variant-numeric: tabular-nums;
}

.bill-discount-popover__preview {
  display: flex;
  flex-wrap: nowrap;
  align-items: center;
  justify-content: flex-end;
  gap: 6px;
  white-space: nowrap;
  padding: 6px 8px;
  background: var(--tf-neutral-surface);
  border: 1px solid var(--tf-neutral-border);
  border-radius: var(--tf-radius-sm, 8px);
  color: var(--tf-neutral-muted);
  font-variant-numeric: tabular-nums;
}

.bill-discount-popover__preview--stacked {
  flex-direction: column;
  align-items: flex-end;
  gap: 2px;
}

.bill-discount-popover__preview-row {
  display: flex;
  align-items: center;
  justify-content: flex-end;
  gap: 6px;
}

.bill-discount-popover__minus {
  color: var(--tf-error);
  font-weight: 600;
}
</style>
