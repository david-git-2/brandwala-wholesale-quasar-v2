<template>
  <AppResizableOverlayPanel
    :model-value="open"
    storage-key="shop_order.catalog-bill-charges-width"
    :default-width="480"
    :min-width="360"
    :max-width="800"
    :aria-label="t('shop_admin.catalog_bill_extra_charges', 'Additional charges')"
    @update:model-value="open = $event"
  >
    <header class="row items-center justify-between q-px-md q-py-sm shrink-0">
      <span class="text-subtitle1 text-weight-bold">
        {{ t('shop_admin.catalog_bill_extra_charges', 'Additional charges') }}
      </span>
      <q-btn
        flat
        round
        dense
        icon="ph ph-x"
        aria-label="Close"
        @click="open = false"
      />
    </header>

    <table class="catalog-bill-charges">
      <thead>
        <tr>
          <th>{{ t('shop_admin.catalog_bill_charge_description', 'Description') }}</th>
          <th>{{ t('shop_admin.catalog_bill_charge_amount', 'Amount') }}</th>
          <th />
        </tr>
      </thead>
      <tbody>
        <tr v-for="line in chargeLines" :key="line.id ?? line.name_snapshot ?? undefined">
          <td>{{ line.name_snapshot }}</td>
          <td class="font-mono text-right">{{ formatAmount(line.sell_price_amount) }}</td>
          <td>
            <q-btn
              flat
              dense
              round
              icon="ph ph-trash"
              color="negative"
              aria-label="Remove charge"
              :loading="removingId === line.id"
              :disable="busy"
              @click="onRemove(line)"
            />
          </td>
        </tr>
        <tr>
          <td class="catalog-bill-charges__cell">
            <q-input
              v-model="description"
              borderless
              dense
              hide-bottom-space
              class="catalog-bill-charges__input"
              :placeholder="t('shop_admin.catalog_bill_charge_description', 'Description')"
              :disable="busy"
            />
          </td>
          <td class="catalog-bill-charges__cell">
            <q-input
              v-model.number="amount"
              type="number"
              borderless
              dense
              hide-bottom-space
              min="0"
              step="0.01"
              class="catalog-bill-charges__input catalog-bill-charges__input--amount"
              :placeholder="t('shop_admin.catalog_bill_charge_amount', 'Amount')"
              :disable="busy"
            />
          </td>
          <td />
        </tr>
      </tbody>
    </table>

    <q-btn
      class="q-ma-md"
      outline
      no-caps
      dense
      icon="ph ph-plus"
      :label="t('shop_admin.catalog_bill_add_row', 'Add row')"
      :loading="adding"
      :disable="!canAdd || busy"
      @click="onAdd"
    />
  </AppResizableOverlayPanel>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import { shopOrderRepository } from '../repositories/shopOrderRepository';
import type { CatalogBillLineSourceRow } from '../utils/catalogBillKernelLines';
import { isCatalogBillChargeLine } from '../utils/catalogBillKernelLines';
import { showErrorNotification, showSuccessNotification, parseSupabaseError } from 'src/utils/appFeedback';

const props = defineProps<{
  booksTenantId: number | null;
  billId: number;
  lines: CatalogBillLineSourceRow[];
}>();

const emit = defineEmits<{
  saved: [];
}>();

const open = defineModel<boolean>({ required: true });
const { t } = useI18n();

const description = ref('');
const amount = ref<number | null>(null);
const adding = ref(false);
const removingId = ref<number | null>(null);

const busy = computed(() => adding.value || removingId.value != null);

const chargeLines = computed(() =>
  props.lines.filter((row) => isCatalogBillChargeLine(row) && row.id != null),
);

const canAdd = computed(() => {
  if (!description.value.trim()) return false;
  const n = Number(amount.value);
  return Number.isFinite(n) && n >= 0;
});

const formatAmount = (value: number) => {
  const n = Number(value);
  if (!Number.isFinite(n)) return '—';
  return new Intl.NumberFormat(undefined, { style: 'decimal', minimumFractionDigits: 0 }).format(n);
};

watch(open, (isOpen) => {
  if (!isOpen) return;
  description.value = '';
  amount.value = null;
});

const onAdd = async () => {
  const booksId = props.booksTenantId;
  if (booksId == null || props.billId <= 0 || !canAdd.value) return;
  adding.value = true;
  try {
    await shopOrderRepository.appendCatalogDraftBillChargeLine({
      booksTenantId: booksId,
      billId: props.billId,
      description: description.value.trim(),
      amount: Number(amount.value),
    });
    description.value = '';
    amount.value = null;
    showSuccessNotification(t('shop_admin.catalog_bill_charge_added', 'Charge added.'));
    emit('saved');
  } catch (err) {
    showErrorNotification(parseSupabaseError(err));
  } finally {
    adding.value = false;
  }
};

const onRemove = async (line: CatalogBillLineSourceRow) => {
  const booksId = props.booksTenantId;
  const lineId = Number(line.id);
  if (booksId == null || props.billId <= 0 || !Number.isFinite(lineId) || lineId <= 0) return;
  removingId.value = lineId;
  try {
    await shopOrderRepository.removeCatalogDraftBillChargeLine({
      booksTenantId: booksId,
      billId: props.billId,
      lineId,
    });
    showSuccessNotification(t('shop_admin.catalog_bill_charge_removed', 'Charge removed.'));
    emit('saved');
  } catch (err) {
    showErrorNotification(parseSupabaseError(err));
  } finally {
    removingId.value = null;
  }
};
</script>

<style scoped>
.catalog-bill-charges {
  width: calc(100% - 32px);
  margin: 0 16px;
  border-collapse: collapse;
  table-layout: fixed;
}
.catalog-bill-charges th,
.catalog-bill-charges td {
  padding: 6px 8px;
  border: 1px solid var(--tf-neutral-border);
  text-align: left;
  vertical-align: middle;
  background: var(--tf-neutral-surface);
}
.catalog-bill-charges th {
  font-size: 11px;
  font-weight: 600;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--tf-neutral-muted);
  background: var(--tf-neutral-bg, #f4f5f7);
}
.catalog-bill-charges th:nth-child(2),
.catalog-bill-charges td:nth-child(2) {
  width: 120px;
}
.catalog-bill-charges th:nth-child(3),
.catalog-bill-charges td:nth-child(3) {
  width: 40px;
  padding: 2px;
  text-align: center;
}
.catalog-bill-charges__cell {
  padding: 0;
}
.catalog-bill-charges__input :deep(.q-field__control) {
  min-height: 36px;
  height: 36px;
  padding: 0 8px;
  border-radius: 0;
  box-shadow: none;
  background: transparent;
}
.catalog-bill-charges__input :deep(.q-field__native) {
  padding: 0;
  min-height: 36px;
}
.catalog-bill-charges__input--amount :deep(.q-field__native) {
  text-align: right;
  font-family: var(--tf-font-mono);
}
</style>
