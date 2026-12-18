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
          {{ formatMoney(safeBase) }}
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
          label="Discount"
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
          label="Final price"
          input-class="text-right font-mono"
          @update:model-value="onFinalChange"
          @keyup.enter="onApply"
          @keyup.esc="open = false"
        />
      </div>

      <div class="bill-discount-popover__preview font-mono text-caption q-mt-xs">
        <span>{{ formatMoney(safeBase) }}</span>
        <span class="bill-discount-popover__minus">− {{ formatMoney(clampedDiscount) }}</span>
        <span>= {{ formatMoney(clampedFinal) }}</span>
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
    currencyCode?: string;
    title?: string;
    loading?: boolean;
  }>(),
  {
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

const safeBase = computed(() => Math.max(0, round2(Number(props.baseAmount) || 0)));

const clampedDiscount = computed(() => {
  const raw = Number(discountInput.value);
  if (!Number.isFinite(raw)) return 0;
  return round2(Math.min(Math.max(raw, 0), safeBase.value));
});

const clampedFinal = computed(() =>
  round2(Math.max(0, safeBase.value - clampedDiscount.value)),
);

const formatMoney = (val: number): string =>
  formatSettlementCurrencyAmount(val, props.currencyCode);

const syncFromProps = () => {
  const base = safeBase.value;
  const disc = round2(Math.min(Math.max(Number(props.discountAmount) || 0, 0), base));
  discountInput.value = disc;
  finalInput.value = round2(Math.max(0, base - disc));
};

const onDiscountChange = (val: string | number | null) => {
  const raw = Number(val);
  const disc = Number.isFinite(raw) ? round2(Math.min(Math.max(raw, 0), safeBase.value)) : 0;
  finalInput.value = round2(Math.max(0, safeBase.value - disc));
};

const onFinalChange = (val: string | number | null) => {
  const raw = Number(val);
  const fin = Number.isFinite(raw) ? round2(Math.min(Math.max(raw, 0), safeBase.value)) : 0;
  discountInput.value = round2(Math.max(0, safeBase.value - fin));
};

const onApply = () => {
  emit('save', clampedDiscount.value);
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

.bill-discount-popover__minus {
  color: var(--tf-error);
  font-weight: 600;
}
</style>
