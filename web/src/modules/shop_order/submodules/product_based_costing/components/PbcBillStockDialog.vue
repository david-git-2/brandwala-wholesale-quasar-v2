<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { globalRepository } from 'src/modules/procurement_stock/submodules/global_stock/repositories/globalRepository';
import type { StockNetworkRow } from 'src/modules/procurement_stock/submodules/global_stock/types';
import {
  catalogBillLineSourceStockId,
  type CatalogBillLineSourceRow,
} from 'src/modules/shop_order/utils/catalogBillKernelLines';
import { pbcBillRepository } from '../repositories/pbcBillRepository';
import { pbcBillLineCostingItemId } from '../utils/pbcBillKernelLines';
import type { ProductBasedCostingItem } from '../types';
import { showErrorNotification, parseSupabaseError } from 'src/utils/appFeedback';

const props = defineProps<{
  modelValue: boolean;
  costingItem: ProductBasedCostingItem | null;
  deskTenantId: number | null;
  billId: number;
  booksTenantId: number | null;
  billLines: CatalogBillLineSourceRow[];
  currencyCode: string;
  neededQuantity: number;
  onThisBillQuantity: number;
  readOnly?: boolean;
}>();

const emit = defineEmits<{
  (e: 'update:modelValue', value: boolean): void;
  (e: 'updated'): void;
}>();

const loading = ref(false);
const rows = ref<StockNetworkRow[]>([]);
const qtyEditsByStockId = ref<Record<string, number>>({});
const qtyTouchedByStockId = ref<Record<string, boolean>>({});
const saving = ref(false);
const search = ref('');

const stockKey = (stockId: number | string | null | undefined): string => {
  const n = Number(stockId ?? 0);
  return n > 0 ? String(n) : '';
};

const billLinesForItem = computed(() => {
  const item = props.costingItem;
  if (!item) return [];
  return props.billLines.filter((line) => pbcBillLineCostingItemId(line) === item.id);
});

const billQtyForItemAndStock = (stockId: number | string): number | null => {
  const sid = Number(stockId);
  if (!Number.isFinite(sid) || sid <= 0) return null;
  let total = 0;
  let found = false;
  for (const line of billLinesForItem.value) {
    const lineStock = catalogBillLineSourceStockId(line);
    if (lineStock !== sid) continue;
    found = true;
    total += Math.max(0, Math.trunc(Number(line.quantity ?? 0)));
  }
  return found ? total : null;
};

const billQtyOnThisBill = (sourceGlobalStockId: number | string) =>
  billQtyForItemAndStock(sourceGlobalStockId) ?? 0;

const tableRows = computed(() => {
  const base = rows.value.filter(
    (row) =>
      (row.available_atp ?? 0) > 0 ||
      billQtyOnThisBill(row.global_stock_id) > 0,
  );
  const seen = new Set(base.map((row) => stockKey(row.global_stock_id)));
  const extras: StockNetworkRow[] = [];
  for (const line of billLinesForItem.value) {
    const stockId = catalogBillLineSourceStockId(line);
    const onBill = Number(line.quantity ?? 0);
    const key = stockKey(stockId);
    if (!key || onBill <= 0 || seen.has(key)) continue;
    seen.add(key);
    extras.push({
      global_stock_id: stockId,
      product_id: props.costingItem?.product_id ?? null,
      name: line.name_snapshot ?? props.costingItem?.name ?? '',
      barcode: null,
      product_code: null,
      image_url: null,
      shipment_item_id: line.shipment_item_id ?? 0,
      shipment_id: line.shipment_id ?? 0,
      shipment_name: line.shipment_name,
      available_atp: 0,
    } as StockNetworkRow);
  }
  return [...base, ...extras];
});

const loadRows = async () => {
  const item = props.costingItem;
  const tenantId = props.deskTenantId;
  const productId = item?.product_id;
  if (!item || tenantId == null || productId == null || productId <= 0) {
    rows.value = [];
    return;
  }
  loading.value = true;
  try {
    const result = await globalRepository.searchStockNetwork({
      context_tenant_id: tenantId,
      mode: 'search',
      product_id: productId,
      search: search.value.trim() || null,
      page_size: 50,
      skip_count: true,
    });
    rows.value = result.data ?? [];
  } catch (err) {
    showErrorNotification(parseSupabaseError(err, 'Failed to load stock'));
  } finally {
    loading.value = false;
  }
};

watch(
  () => [props.modelValue, props.costingItem?.id] as const,
  ([open]) => {
    if (open && props.costingItem) {
      qtyEditsByStockId.value = {};
      qtyTouchedByStockId.value = {};
      search.value = '';
      void loadRows();
    }
  },
);

const close = () => emit('update:modelValue', false);

const displayQtyForRow = (stockId: number | string): number | '' => {
  const key = stockKey(stockId);
  if (key && Object.prototype.hasOwnProperty.call(qtyEditsByStockId.value, key)) {
    const raw = qtyEditsByStockId.value[key];
    if (raw == null || !Number.isFinite(Number(raw)) || Number(raw) <= 0) return '';
    return Number(raw);
  }
  const onBill = billQtyForItemAndStock(stockId);
  return onBill != null && onBill > 0 ? onBill : '';
};

const parseQtyInput = (stockId: number | string): number => {
  const key = stockKey(stockId);
  if (key && Object.prototype.hasOwnProperty.call(qtyEditsByStockId.value, key)) {
    const parsed = Math.trunc(Number(qtyEditsByStockId.value[key]));
    return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
  }
  return billQtyForItemAndStock(stockId) ?? 0;
};

const markQtyTouched = (stockId: number | string) => {
  const key = stockKey(stockId);
  if (!key) return;
  qtyTouchedByStockId.value = { ...qtyTouchedByStockId.value, [key]: true };
};

const onQtyChange = (stockId: number | string, value: number | string | null) => {
  const key = stockKey(stockId);
  if (!key || !qtyTouchedByStockId.value[key]) return;
  const parsed =
    value == null || (typeof value === 'string' && value.trim() === '')
      ? 0
      : Math.trunc(Number(value));
  qtyEditsByStockId.value = {
    ...qtyEditsByStockId.value,
    [key]: Number.isFinite(parsed) ? Math.max(0, parsed) : 0,
  };
};

const applyStockQty = async (row: StockNetworkRow, quantity: number) => {
  const item = props.costingItem;
  const booksId = props.booksTenantId;
  if (!item || booksId == null || props.billId <= 0) {
    showErrorNotification('Open a draft bill first.');
    return false;
  }
  await pbcBillRepository.setPbcDraftBillLineQtyFromStock({
    booksTenantId: booksId,
    billId: props.billId,
    costingItem: item,
    stockRow: row,
    quantity,
    currencyCode: props.currencyCode,
  });
  return true;
};

const rowsNeedingUpdate = () =>
  tableRows.value.filter((row) => {
    const targetQty = parseQtyInput(row.global_stock_id);
    const current = billQtyOnThisBill(row.global_stock_id);
    return targetQty !== current;
  });

const onDone = async () => {
  const booksId = props.booksTenantId;
  if (!props.costingItem || booksId == null || props.billId <= 0) {
    showErrorNotification('Open a draft bill first.');
    return;
  }
  const pending = rowsNeedingUpdate();
  if (pending.length === 0) {
    close();
    return;
  }
  saving.value = true;
  try {
    for (const row of pending) {
      await applyStockQty(row, parseQtyInput(row.global_stock_id));
    }
    emit('updated');
    close();
  } catch (err) {
    showErrorNotification(parseSupabaseError(err, 'Failed to update bill lines'));
  } finally {
    saving.value = false;
  }
};

const shipmentLabel = (row: StockNetworkRow): string => {
  const ship = (row.shipment_name ?? '').trim();
  if (ship) return ship;
  const shipmentId = Number(row.shipment_id ?? 0);
  if (shipmentId > 0) return `Shipment #${shipmentId}`;
  return `Stock #${row.global_stock_id}`;
};
</script>

<template>
  <q-dialog :model-value="modelValue" persistent @update:model-value="(v) => emit('update:modelValue', v)">
    <q-card style="min-width: min(640px, 95vw); max-width: 720px">
      <q-card-section class="row items-center q-pb-none">
        <div class="text-h6 col">{{ $t('product_based_costing.pick_stock', 'Pick stock') }}</div>
        <q-btn flat round dense icon="ph ph-x" @click="close" />
      </q-card-section>
      <q-card-section v-if="costingItem" class="q-pt-none">
        <div class="text-subtitle2 ellipsis">{{ costingItem.name }}</div>
        <div class="text-caption text-grey-7 q-mb-sm">
          {{ $t('product_based_costing.confirmed_qty', 'Confirmed qty') }}: {{ neededQuantity }}
          · {{ $t('shop_admin.catalog_bill_on_this_bill', 'This bill') }}: {{ onThisBillQuantity }}
        </div>
        <q-input
          v-model="search"
          dense
          outlined
          clearable
          placeholder="Search stock"
          class="q-mb-sm"
          @keyup.enter="loadRows"
        >
          <template #append>
            <q-btn flat dense icon="ph ph-magnifying-glass" :loading="loading" @click="loadRows" />
          </template>
        </q-input>
        <q-spinner v-if="loading" color="primary" class="q-mx-auto block q-my-md" />
        <div v-else class="column q-gutter-y-sm">
          <div
            v-for="row in tableRows"
            :key="row.global_stock_id"
            class="row items-center q-gutter-x-sm no-wrap"
          >
            <div class="col min-width-0">
              <div class="text-caption text-weight-medium ellipsis">{{ shipmentLabel(row) }}</div>
              <div class="text-caption text-grey-7">ATP {{ row.available_atp ?? 0 }}</div>
            </div>
            <q-input
              :model-value="displayQtyForRow(row.global_stock_id)"
              type="number"
              dense
              outlined
              style="width: 88px"
              min="0"
              :disable="readOnly === true"
              @focus="markQtyTouched(row.global_stock_id)"
              @update:model-value="(v) => onQtyChange(row.global_stock_id, v)"
            />
          </div>
          <div v-if="tableRows.length === 0" class="text-caption text-grey-6 q-py-sm">
            No stock lots found for this product.
          </div>
        </div>
      </q-card-section>
      <q-card-actions align="right">
        <q-btn flat no-caps :label="$t('common.cancel', 'Cancel')" @click="close" />
        <q-btn
          unelevated
          no-caps
          color="primary"
          :label="$t('common.done', 'Done')"
          :loading="saving"
          @click="onDone"
        />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>