<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import type { OrderItemPickStockRow } from 'src/modules/shop_order/repositories/shopOrderRepository';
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
const rows = ref<OrderItemPickStockRow[]>([]);
const search = ref('');
/** User edits only. Prefill comes from bill lines via displayQtyForRow (not copied here). */
const qtyEditsByStockId = ref<Record<string, number>>({});
/** Only accept input updates after focus — Quasar can emit empty on mount and wipe prefill. */
const qtyTouchedByStockId = ref<Record<string, boolean>>({});
const saving = ref(false);

const stockKey = (stockId: number | string | null | undefined): string => {
  const n = Number(stockId ?? 0);
  return n > 0 ? String(n) : '';
};

const lineBelongsToCostingItem = (
  line: CatalogBillLineSourceRow,
  item: ProductBasedCostingItem,
): boolean => pbcBillLineCostingItemId(line) === item.id;

const lineMatchesShownStock = (line: CatalogBillLineSourceRow, stockId: number): boolean => {
  if (stockId <= 0) return false;
  const sourceStock = catalogBillLineSourceStockId(line);
  const lineStock = Number(line.global_stock_id ?? 0);
  return sourceStock === stockId || lineStock === stockId;
};

const billQtyForItemAndStock = (
  stockId: number | string | null | undefined,
): number | null => {
  const item = props.costingItem;
  const sid = Number(stockId ?? 0);
  if (!item || sid <= 0) return null;

  let found = false;
  let sum = 0;
  for (const line of props.billLines) {
    if (!lineBelongsToCostingItem(line, item)) continue;
    if (!lineMatchesShownStock(line, sid)) continue;
    found = true;
    sum += Math.max(0, Math.trunc(Number(line.quantity ?? 0)));
  }
  return found ? sum : null;
};

const billQtyOnThisBill = (sourceGlobalStockId: number | string) =>
  billQtyForItemAndStock(sourceGlobalStockId) ?? 0;

const billLinesForItem = computed(() => {
  const item = props.costingItem;
  if (!item) return [];
  return props.billLines.filter((line) => lineBelongsToCostingItem(line, item));
});

const tableRows = computed(() => {
  const item = props.costingItem;
  const activeBase = rows.value.filter(
    (row) =>
      row.available_atp > 0 ||
      (row.already_picked ?? 0) > 0 ||
      billQtyOnThisBill(row.global_stock_id) > 0,
  );
  const base = activeBase.length > 0 ? activeBase : rows.value;
  if (!item) return base;

  const seen = new Set(base.map((row) => stockKey(row.global_stock_id)));
  const extras: OrderItemPickStockRow[] = [];
  for (const line of billLinesForItem.value) {
    const stockId = catalogBillLineSourceStockId(line);
    const onBill = Number(line.quantity ?? 0);
    const key = stockKey(stockId);
    if (!key || onBill <= 0 || seen.has(key)) continue;
    seen.add(key);
    const shipmentId = Number(
      line.shipment_id ??
        line.line_meta?.shipment_id ??
        (line.line_meta?.shipment_ref as Record<string, unknown> | undefined)?.shipment_id ??
        0,
    );
    extras.push({
      global_stock_id: stockId,
      shipment_item_id: line.shipment_item_id ?? 0,
      shipment_id: shipmentId,
      shipment_name:
        line.shipment_name?.trim() || (shipmentId > 0 ? `Shipment #${shipmentId}` : ''),
      item_name: line.name_snapshot ?? item.name ?? '',
      product_id: line.product_id ?? item.product_id ?? 0,
      product_code: null,
      barcode: null,
      available_atp: 0,
      unit_cost_amount: 0,
      already_picked: 0,
      pick_id: null,
    });
  }
  return [...base, ...extras];
});

const draftBillTotal = computed(() => {
  if (!props.costingItem) return 0;
  return tableRows.value.reduce(
    (sum, row) => sum + parseQtyInput(row.global_stock_id),
    0,
  );
});

const loadRows = async (allowNameFallback = false) => {
  const item = props.costingItem;
  if (!item) return;
  loading.value = true;
  try {
    const trimmedSearch = search.value.trim() || null;
    const result = await pbcBillRepository.listStockForPbcItemPick(item.id, {
      productId: item.product_id ?? undefined,
      search: trimmedSearch,
      limit: 50,
    });
    let list = Array.isArray(result.data) ? result.data : [];
    const hasSellable = list.some((r) => (r.available_atp ?? 0) > 0);
    if (allowNameFallback && !trimmedSearch && !hasSellable && item.name?.trim()) {
      search.value = item.name.trim();
      const fallbackRes = await pbcBillRepository.listStockForPbcItemPick(item.id, {
        productId: item.product_id ?? undefined,
        search: search.value,
        limit: 50,
      });
      const fallbackList = Array.isArray(fallbackRes.data) ? fallbackRes.data : [];
      if (fallbackList.length > 0) {
        list = fallbackList;
      }
    }
    rows.value = list;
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
      rows.value = [];
      void loadRows(true);
    }
  },
);

const close = () => emit('update:modelValue', false);

const shipmentLabel = (row: OrderItemPickStockRow): string => {
  const product = (props.costingItem?.name ?? row.item_name ?? '').trim();
  const ship = (row.shipment_name ?? '').trim();
  if (ship && ship !== product && !/^stock #\d+$/i.test(ship)) return ship;
  const shipmentId = Number(row.shipment_id ?? 0);
  if (shipmentId > 0) return `Shipment #${shipmentId}`;
  return ship || `Stock #${row.global_stock_id}`;
};

const parseQtyInput = (stockId: number | string): number => {
  const key = stockKey(stockId);
  if (key && Object.prototype.hasOwnProperty.call(qtyEditsByStockId.value, key)) {
    const raw = qtyEditsByStockId.value[key];
    const parsed = Math.trunc(Number(raw));
    return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
  }
  return billQtyForItemAndStock(stockId) ?? 0;
};

/** Empty string when no bill qty so the input stays blank (not 0). */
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

const rowsNeedingUpdate = (): OrderItemPickStockRow[] =>
  tableRows.value.filter((row) => {
    const targetQty = parseQtyInput(row.global_stock_id);
    const current = billQtyOnThisBill(row.global_stock_id);
    return targetQty !== current;
  });

const applyStockQty = async (row: OrderItemPickStockRow, quantity: number) => {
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

const onRemoveRow = async (row: OrderItemPickStockRow) => {
  if (props.readOnly === true) return;
  saving.value = true;
  try {
    const ok = await applyStockQty(row, 0);
    if (!ok) return;
    const key = stockKey(row.global_stock_id);
    if (key) {
      qtyEditsByStockId.value = { ...qtyEditsByStockId.value, [key]: 0 };
    }
    emit('updated');
  } catch (err) {
    showErrorNotification(parseSupabaseError(err, 'Failed to remove stock'));
  } finally {
    saving.value = false;
  }
};

const onRemoveAll = async () => {
  if (props.readOnly === true) return;
  const toClear = tableRows.value.filter((row) => billQtyOnThisBill(row.global_stock_id) > 0);
  if (toClear.length === 0) {
    close();
    return;
  }
  saving.value = true;
  try {
    for (const row of toClear) {
      await applyStockQty(row, 0);
      const key = stockKey(row.global_stock_id);
      if (key) {
        qtyEditsByStockId.value = { ...qtyEditsByStockId.value, [key]: 0 };
      }
    }
    emit('updated');
    close();
  } catch (err) {
    showErrorNotification(parseSupabaseError(err, 'Failed to remove stock'));
  } finally {
    saving.value = false;
  }
};

const onDone = async () => {
  if (props.readOnly === true) {
    close();
    return;
  }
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
</script>

<template>
  <q-dialog :model-value="modelValue" persistent @update:model-value="emit('update:modelValue', $event)">
    <q-card class="pbc-bill-stock-dialog" style="width: min(640px, 94vw); border-radius: 12px">
      <q-card-section class="row items-start no-wrap q-pb-sm">
        <div class="col min-width-0">
          <div class="text-subtitle1 text-weight-bold">
            {{ costingItem?.name ?? 'Bill stock' }}
          </div>
          <div class="text-caption text-grey-7 q-mt-xs">
            Need {{ neededQuantity }}
            · {{ onThisBillQuantity }} on this bill
            <span v-if="draftBillTotal > 0"> · {{ draftBillTotal }} in form</span>
          </div>
        </div>
        <q-btn flat round dense icon="ph ph-x" class="q-ml-sm" aria-label="Close" @click="close" />
      </q-card-section>

      <q-separator />

      <q-card-section class="q-pt-sm">
        <q-input
          v-model="search"
          dense
          outlined
          clearable
          placeholder="Search stock by name, code, barcode, or shipment"
          class="q-mb-sm"
          @keyup.enter="loadRows()"
          @clear="loadRows()"
        >
          <template #append>
            <q-btn flat dense icon="ph ph-magnifying-glass" :loading="loading" @click="loadRows()" aria-label="Search" />
          </template>
        </q-input>

        <q-table
          flat
          dense
          row-key="global_stock_id"
          :rows="tableRows"
          :columns="[
            {
              name: 'shipment',
              label: 'Shipment',
              field: 'shipment_name',
              align: 'left',
              style: 'width: auto',
            },
            {
              name: 'avail',
              label: 'Avail',
              field: 'available_atp',
              align: 'center',
              headerStyle: 'width: 4.5rem',
              style: 'width: 4.5rem',
            },
            {
              name: 'qty',
              label: 'Qty',
              field: 'global_stock_id',
              align: 'center',
              headerStyle: 'width: 5.5rem',
              style: 'width: 5.5rem',
            },
            {
              name: 'actions',
              label: '',
              field: 'global_stock_id',
              align: 'center',
              headerStyle: 'width: 2.75rem',
              style: 'width: 2.75rem',
            },
          ]"
          :loading="loading"
          hide-pagination
          :pagination="{ rowsPerPage: 0 }"
          class="pbc-bill-stock-dialog__table"
        >
          <template #body-cell-shipment="cell">
            <q-td :props="cell">
              <div class="text-body2">{{ shipmentLabel(cell.row) }}</div>
              <div class="text-caption text-grey-6">
                Stock #{{ cell.row.global_stock_id }}
                <template v-if="cell.row.product_code"> · {{ cell.row.product_code }}</template>
                <template v-if="cell.row.barcode"> · {{ cell.row.barcode }}</template>
              </div>
              <div
                v-if="billQtyOnThisBill(cell.row.global_stock_id) > 0"
                class="text-caption text-positive"
              >
                {{ billQtyOnThisBill(cell.row.global_stock_id) }} on this bill
              </div>
            </q-td>
          </template>

          <template #body-cell-avail="cell">
            <q-td :props="cell" class="text-center text-body2 pbc-bill-stock-dialog__num">
              {{ cell.row.available_atp }}
            </q-td>
          </template>

          <template #body-cell-qty="cell">
            <q-td :props="cell" class="text-center">
              <q-input
                :model-value="displayQtyForRow(cell.row.global_stock_id)"
                type="number"
                dense
                outlined
                min="0"
                hide-bottom-space
                class="pbc-bill-stock-dialog__qty-input"
                input-class="text-center"
                :disable="readOnly === true || (cell.row.available_atp <= 0 && billQtyOnThisBill(cell.row.global_stock_id) <= 0)"
                @focus="markQtyTouched(cell.row.global_stock_id)"
                @update:model-value="onQtyChange(cell.row.global_stock_id, $event)"
              />
            </q-td>
          </template>

          <template #body-cell-actions="cell">
            <q-td :props="cell" class="text-center">
              <q-btn
                v-if="billQtyOnThisBill(cell.row.global_stock_id) > 0"
                flat
                dense
                round
                icon="ph ph-trash"
                color="negative"
                aria-label="Remove this stock"
                :disable="saving || readOnly === true"
                @click="onRemoveRow(cell.row)"
              />
            </q-td>
          </template>

          <template #no-data>
            <div class="text-caption text-grey-6 q-pa-md text-center">
              {{ loading ? 'Loading…' : 'No sellable stock for this product.' }}
            </div>
          </template>
        </q-table>
      </q-card-section>

      <q-separator />

      <q-card-actions align="between" class="q-px-md q-py-sm">
        <q-btn
          flat
          no-caps
          color="negative"
          icon="ph ph-trash"
          label="Remove all"
          :disable="saving || onThisBillQuantity <= 0 || readOnly === true"
          @click="onRemoveAll"
        />
        <div class="row q-gutter-sm">
          <q-btn flat no-caps color="grey-8" label="Cancel" @click="close" />
          <q-btn
            unelevated
            no-caps
            color="primary"
            label="Update quantity"
            style="border-radius: 8px"
            :loading="saving"
            :disable="readOnly === true"
            @click="onDone"
          />
        </div>
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<style scoped>
.pbc-bill-stock-dialog__table :deep(thead tr) {
  height: 36px;
}

.pbc-bill-stock-dialog__table :deep(tbody tr) {
  height: 52px;
}

.pbc-bill-stock-dialog__table :deep(thead th) {
  vertical-align: middle;
}

.pbc-bill-stock-dialog__table :deep(tbody td) {
  vertical-align: middle;
}

.pbc-bill-stock-dialog__num {
  white-space: nowrap;
}

.pbc-bill-stock-dialog__qty-input {
  width: 4.25rem;
  margin: 0 auto;
}

.pbc-bill-stock-dialog__qty-input :deep(input[type='number']) {
  -moz-appearance: textfield;
  appearance: textfield;
}

.pbc-bill-stock-dialog__qty-input :deep(input[type='number']::-webkit-outer-spin-button),
.pbc-bill-stock-dialog__qty-input :deep(input[type='number']::-webkit-inner-spin-button) {
  -webkit-appearance: none;
  margin: 0;
}
</style>
