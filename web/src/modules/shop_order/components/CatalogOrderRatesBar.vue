<template>
  <div v-if="variant === 'card'" class="column q-gutter-y-md catalog-rates-drawer">
    <div class="text-subtitle2 text-weight-bold text-grey-9 row items-center q-gutter-x-xs">
      <q-icon name="ph ph-sliders-horizontal" size="18px" color="primary" />
      <span>Order calculation rates</span>
    </div>

    <div>
      <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">
        Conversion rate (FX)
      </div>
      <q-input
        v-model.number="conversion_rate"
        dense
        outlined
        type="number"
        step="0.01"
        :prefix="sellCurrency"
        class="bg-white soft-input font-mono"
        hide-bottom-space
        @update:model-value="onRateChange"
      />
    </div>

    <div>
      <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">
        Cargo rate (per kg)
      </div>
      <q-input
        v-model.number="cargo_rate"
        dense
        outlined
        type="number"
        step="0.01"
        :prefix="buyCurrency"
        suffix="/kg"
        class="bg-white soft-input font-mono"
        hide-bottom-space
        @update:model-value="onRateChange"
      />
    </div>

    <div>
      <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">
        1st offer profit rate
      </div>
      <q-input
        v-model.number="first_offer_rate"
        dense
        outlined
        type="number"
        step="0.01"
        suffix="%"
        class="bg-white soft-input font-mono"
        hide-bottom-space
        @update:model-value="onRateChange"
      />
    </div>

    <div v-if="showFinalOfferRate">
      <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">
        Final offer profit rate
      </div>
      <q-input
        v-model.number="final_offer_rate"
        dense
        outlined
        type="number"
        step="0.01"
        suffix="%"
        class="bg-white soft-input font-mono"
        hide-bottom-space
        @update:model-value="onRateChange"
      />
    </div>

    <div>
      <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">Profit basis</div>
      <q-select
        v-model="profit_basis"
        dense
        outlined
        emit-value
        map-options
        :options="basisOptions"
        class="bg-white soft-input"
        hide-bottom-space
        @update:model-value="onRateChange"
      />
    </div>

    <div class="text-caption text-grey-6">
      Formula: {{ formulaExplanation }}
    </div>

    <div class="q-pt-sm">
      <q-btn
        unelevated
        color="primary"
        icon="ph ph-check"
        no-caps
        label="Save rate changes"
        class="full-width rounded-sq-btn text-weight-bold"
        :loading="saving"
        @click="onSave"
      />
    </div>
  </div>

  <div
    v-else
    :class="
      compactLayout === 'header'
        ? 'catalog-rates-compact--header'
        : 'catalog-rates-compact q-pb-xs'
    "
  >
    <div
      :class="
        compactLayout === 'header'
          ? 'catalog-rates-compact__pill-row'
          : 'row items-center'
      "
    >
      <div class="rates-pill row items-center no-wrap bg-grey-2 rounded-borders text-caption text-grey-8 font-mono">
        <span class="rates-pill__segment">
          <span class="rates-pill__lbl">FX:</span>
          <span class="rates-pill__val">{{ conversion_rate ?? '—' }}</span>
        </span>
        <span class="rates-pill__segment">
          <span class="rates-pill__lbl">Cargo:</span>
          <span class="rates-pill__val">{{ buyCurrency }}{{ cargo_rate ?? '—' }}/kg</span>
        </span>
        <span class="rates-pill__segment">
          <span class="rates-pill__lbl">1st Offer:</span>
          <span class="rates-pill__val">{{ first_offer_rate ?? profit_rate ?? '—' }}%</span>
        </span>
        <span class="rates-pill__segment rates-pill__segment--basis">
          <span class="rates-pill__lbl">Basis:</span>
          <span class="rates-pill__val">{{ profitBasisLabel }}</span>
          <q-btn
            flat
            round
            dense
            size="xs"
            icon="ph ph-sliders-horizontal"
            color="primary"
            class="rates-pill__edit"
            @click="ratesExpanded = !ratesExpanded"
            aria-label="Edit rates (FX, Cargo, Profit)"
          >
            <q-tooltip>Edit rates (FX, Cargo, Profit)</q-tooltip>
          </q-btn>
        </span>
      </div>
    </div>

    <div
      v-if="ratesExpanded"
      :class="
        compactLayout === 'header'
          ? 'catalog-rates-compact__editor q-pt-sm q-pb-xs border-top'
          : 'q-pt-sm q-pb-xs border-top q-mt-xs'
      "
    >
      <div class="row items-center justify-between q-col-gutter-sm">
        <div class="col-12 col-md-2">
          <q-input
            v-model.number="conversion_rate"
            dense
            outlined
            type="number"
            step="0.01"
            prefix="৳"
            label="FX Rate"
            hide-bottom-space
            @update:model-value="onRateChange"
          />
        </div>
        <div class="col-12 col-md-2">
          <q-input
            v-model.number="cargo_rate"
            dense
            outlined
            type="number"
            step="0.01"
            :prefix="buyCurrency"
            suffix="/kg"
            label="Cargo Rate"
            hide-bottom-space
            @update:model-value="onRateChange"
          />
        </div>
        <div class="col-12 col-md-2">
          <q-input
            v-model.number="first_offer_rate"
            dense
            outlined
            type="number"
            step="0.01"
            suffix="%"
            label="1st Offer Profit %"
            hide-bottom-space
            @update:model-value="onRateChange"
          />
        </div>
        <div v-if="showFinalOfferRate" class="col-12 col-md-2">
          <q-input
            v-model.number="final_offer_rate"
            dense
            outlined
            type="number"
            step="0.01"
            suffix="%"
            label="Final Offer Profit %"
            hide-bottom-space
            @update:model-value="onRateChange"
          />
        </div>
        <div class="col-12 col-md-2">
          <q-select
            v-model="profit_basis"
            dense
            outlined
            emit-value
            map-options
            :options="basisOptions"
            label="Profit Basis"
            hide-bottom-space
            @update:model-value="onRateChange"
          />
        </div>
        <div class="col-12 col-md-2 row justify-end q-gutter-xs">
          <q-btn flat dense no-caps label="Cancel" class="rounded-sq-btn" @click="cancelCompactEdit" />
          <q-btn
            unelevated
            dense
            no-caps
            color="primary"
            label="Save Rates"
            class="rounded-sq-btn q-px-sm"
            :loading="saving"
            @click="onSave"
          />
        </div>
      </div>
      <div class="text-caption text-grey-6 q-mt-xs">Formula: {{ formulaExplanation }}</div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { ref, computed, watch } from 'vue';
import type { ShopOrder, ShopOrderItem } from '../types';
import { normalizeCatalogOrderStatus } from '../utils/catalogOrderStatus';
import {
  resolveCatalogPurchaseCurrencySymbol,
  resolveCatalogSellCurrencySymbol,
} from '../utils/resolveCatalogOrderCurrency';

const props = withDefaults(
  defineProps<{
    order: ShopOrder | null;
    items?: ShopOrderItem[];
    saving?: boolean;
    variant?: 'card' | 'compact';
    /** `header`: pill sits in order header row; editor spans full width below. */
    compactLayout?: 'stack' | 'header';
  }>(),
  { variant: 'card', compactLayout: 'stack' },
);

const emit = defineEmits<{
  (
    e: 'save-rates',
    payload: {
      conversion_rate: number | null;
      cargo_rate: number | null;
      profit_rate: number | null;
      first_offer_rate: number | null;
      final_offer_rate: number | null;
      profit_basis: 'purchase' | 'total_cost';
    },
  ): void;
  (
    e: 'change-rates',
    payload: {
      conversion_rate: number | null;
      cargo_rate: number | null;
      profit_rate: number | null;
      first_offer_rate: number | null;
      final_offer_rate: number | null;
      profit_basis: 'purchase' | 'total_cost';
    },
  ): void;
}>();

const conversion_rate = ref<number | null>(null);
const cargo_rate = ref<number | null>(null);
const profit_rate = ref<number | null>(null);
const first_offer_rate = ref<number | null>(null);
const final_offer_rate = ref<number | null>(null);
const profit_basis = ref<'purchase' | 'total_cost'>('total_cost');
const ratesExpanded = ref(false);

const buyCurrency = computed(() =>
  resolveCatalogPurchaseCurrencySymbol(props.order, props.items ?? []),
);

const sellCurrency = computed(() => resolveCatalogSellCurrencySymbol(props.order));

const showFinalOfferRate = computed(
  () => normalizeCatalogOrderStatus(props.order?.status) !== 'submitted',
);

const basisOptions = [
  { label: 'Total Cost', value: 'total_cost' },
  { label: 'Purchase Only', value: 'purchase' },
];

const profitBasisLabel = computed(() =>
  profit_basis.value === 'purchase' ? 'Purchase' : 'Total Cost',
);

watch(
  () => props.order,
  (newOrder) => {
    if (newOrder) {
      conversion_rate.value = newOrder.conversion_rate ?? 140;
      cargo_rate.value = newOrder.cargo_rate ?? 0;
      profit_rate.value = newOrder.profit_rate ?? 25;
      first_offer_rate.value = newOrder.first_offer_rate ?? null;
      final_offer_rate.value = newOrder.final_offer_rate ?? null;
      profit_basis.value = (newOrder.profit_basis as 'purchase' | 'total_cost') || 'total_cost';
    }
  },
  { immediate: true },
);

const formulaExplanation = computed(() => {
  if (profit_basis.value === 'purchase') {
    return 'Round5(ceil((Cost × FX) × (1 + Profit%)))';
  }
  return 'Round5(ceil((Cost × FX + Weight × Cargo × FX) × (1 + Profit%)))';
});

function ratePayload() {
  return {
    conversion_rate: conversion_rate.value,
    cargo_rate: cargo_rate.value,
    profit_rate: profit_rate.value,
    first_offer_rate: first_offer_rate.value,
    final_offer_rate: final_offer_rate.value,
    profit_basis: profit_basis.value,
  };
}

function onRateChange() {
  emit('change-rates', ratePayload());
}

function onSave() {
  emit('save-rates', ratePayload());
  ratesExpanded.value = false;
}

function cancelCompactEdit() {
  if (props.order) {
    conversion_rate.value = props.order.conversion_rate ?? 140;
    cargo_rate.value = props.order.cargo_rate ?? 0;
    profit_rate.value = props.order.profit_rate ?? 25;
    first_offer_rate.value = props.order.first_offer_rate ?? null;
    final_offer_rate.value = props.order.final_offer_rate ?? null;
    profit_basis.value = (props.order.profit_basis as 'purchase' | 'total_cost') || 'total_cost';
  }
  ratesExpanded.value = false;
}
</script>

<style scoped lang="scss">
.soft-input :deep(.q-field__control) {
  border-radius: 8px;
}

.border-top {
  border-top: 1px solid rgba(0, 0, 0, 0.08);
}

.rounded-sq-btn {
  border-radius: 8px !important;
}

.catalog-rates-drawer {
  min-width: 0;
}

.rates-pill {
  gap: 0;
  padding: 4px 6px;
  max-width: 100%;
  overflow-x: auto;
}

.rates-pill__segment {
  display: inline-flex;
  align-items: baseline;
  gap: 4px;
  padding: 0 10px;
  border-right: 1px solid rgba(0, 0, 0, 0.12);
  white-space: nowrap;
}

.rates-pill__segment:first-child {
  padding-left: 4px;
}

.rates-pill__segment:last-child {
  border-right: none;
  padding-right: 4px;
}

.rates-pill__segment--basis {
  align-items: center;
  gap: 6px;
}

.rates-pill__lbl {
  font-weight: 600;
  font-size: 11px;
}

.rates-pill__val {
  font-size: 13px;
  font-weight: 700;
}

.rates-pill__edit {
  flex-shrink: 0;
}

.catalog-rates-compact--header {
  display: contents;
}

.catalog-rates-compact__pill-row {
  grid-column: 2;
  grid-row: 1;
  display: flex;
  justify-content: center;
  min-width: 0;
  max-width: 100%;
}

.catalog-rates-compact__editor {
  grid-column: 1 / -1;
  grid-row: 2;
}
</style>
