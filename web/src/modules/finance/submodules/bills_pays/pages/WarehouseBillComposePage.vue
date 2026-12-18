<template>
  <q-page class="q-pa-md warehouse-bill-compose-page">
    <div class="compose-shell q-mx-auto column q-gutter-y-md">
      <!-- Header -->
      <q-card flat bordered class="q-pa-sm">
        <div class="row items-center justify-between q-gutter-sm">
          <div class="row items-center q-gutter-sm">
            <q-btn
              flat
              round
              dense
              icon="ph ph-arrow-left"
              aria-label="Back to bills"
              @click="goBack"
            />
            <div>
              <div class="text-subtitle1 text-weight-bold text-slate-900">
                {{ editingBillId != null ? 'Edit Warehouse Bill' : 'New Warehouse Bill' }}
              </div>
              <div class="text-caption text-grey-7">
                Sell items from warehouse stock in BDT (stock is deducted on issue)
              </div>
            </div>
          </div>

          <div class="row items-center q-gutter-sm">
            <q-btn
              outline
              no-caps
              color="primary"
              label="Save Draft"
              :loading="savingDraft"
              :disable="!canSubmit || issuing"
              @click="onSubmit(false)"
            />
            <q-btn
              unelevated
              no-caps
              color="primary"
              label="Issue Bill"
              icon="ph ph-check-circle"
              :loading="issuing"
              :disable="!canSubmit || savingDraft"
              @click="onSubmit(true)"
            />
          </div>
        </div>
      </q-card>

      <!-- Parties -->
      <q-card flat bordered class="q-pa-md">
        <div class="text-subtitle2 text-weight-bold text-slate-800 q-mb-sm">Parties</div>
        <div class="row q-col-gutter-md">
          <div class="col-12 col-md-6">
            <q-input
              :model-value="tenantProfile?.name ?? 'Tenant'"
              outlined
              dense
              readonly
              label="From (Seller / Tenant)"
            />
          </div>

          <div class="col-12 col-md-6 column q-gutter-y-sm">
            <div class="row items-center justify-between">
              <span class="text-caption text-weight-medium text-grey-7">To *</span>
              <q-btn-toggle
                v-model="toPartyMode"
                unelevated
                dense
                no-caps
                toggle-color="primary"
                :options="[
                  { label: 'Customer', value: 'customer' },
                  { label: 'External', value: 'external' },
                ]"
              />
            </div>

            <q-select
              v-if="toPartyMode === 'customer'"
              v-model="docToProfileId"
              :options="filteredCustomerOptions"
              outlined
              dense
              emit-value
              map-options
              use-input
              input-debounce="0"
              option-label="label"
              option-value="value"
              label="Select Customer *"
              @filter="filterCustomers"
            />
            <q-input
              v-else
              v-model="externalToDescription"
              outlined
              dense
              label="Who is this? (External buyer description) *"
              placeholder="e.g. Walk-in customer, name & phone"
            />
          </div>
        </div>

        <div class="row q-col-gutter-md q-mt-xs">
          <div class="col-12 col-sm-4">
            <q-input v-model="invoiceDate" type="date" outlined dense label="Bill date *" />
          </div>
          <div class="col-12 col-sm-4">
            <q-input v-model="dueDate" type="date" outlined dense clearable label="Due date" />
          </div>
          <div class="col-12 col-sm-4">
            <q-input v-model="note" outlined dense label="Note" placeholder="Optional memo" />
          </div>
        </div>
      </q-card>

      <!-- Warehouse Stock & Extra Charges -->
      <q-card flat bordered class="q-pa-md">
        <div class="row items-center justify-between q-mb-sm q-gutter-sm">
          <div class="text-subtitle2 text-weight-bold text-slate-800">
            Warehouse Items ({{ lines.length }})
          </div>
          <div class="row items-center q-gutter-xs">
            <q-btn
              unelevated
              dense
              no-caps
              color="primary"
              icon="ph ph-package"
              label="Add Warehouse Item"
              @click="stockPickerOpen = true"
            />
            <q-btn
              outline
              dense
              no-caps
              color="primary"
              icon="ph ph-plus"
              label="Add Charge / Fee"
              @click="addLineDialogOpen = true"
            />
          </div>
        </div>

        <div v-if="!lines.length" class="text-center q-pa-lg text-grey-6 bg-grey-1 rounded-borders">
          <q-icon name="ph ph-package" size="32px" class="q-mb-xs text-grey-5" />
          <div class="text-body2">Pick one or more warehouse stock items to sell.</div>
        </div>

        <q-markup-table v-else flat bordered dense separator="horizontal">
          <thead>
            <tr>
              <th class="text-left">Item</th>
              <th class="text-left">Kind</th>
              <th class="text-right" style="width: 110px">Qty</th>
              <th class="text-right" style="width: 130px">Unit Price</th>
              <th class="text-right" style="width: 120px">Discount</th>
              <th class="text-right" style="width: 130px">Line Total</th>
              <th class="text-center" style="width: 48px" />
            </tr>
          </thead>
          <tbody>
            <tr v-for="(line, idx) in lines" :key="line.key">
              <td>
                <div class="text-weight-medium text-slate-900">{{ line.name_snapshot }}</div>
                <div v-if="line.max_qty != null" class="text-caption text-grey-7">
                  Available: {{ line.max_qty }}
                  <span v-if="line.shipment_name"> · {{ line.shipment_name }}</span>
                </div>
              </td>
              <td>
                <q-badge
                  dense
                  outline
                  :color="line.line_kind === 'stock' ? 'primary' : 'grey-7'"
                  :label="line.line_kind"
                />
              </td>
              <td class="text-right">
                <q-input
                  v-model.number="line.quantity"
                  type="number"
                  dense
                  outlined
                  min="1"
                  :max="line.max_qty ?? undefined"
                  input-class="text-right"
                  @update:model-value="clampLineQty(line)"
                />
              </td>
              <td class="text-right">
                <q-input
                  v-model.number="line.sell_price_amount"
                  type="number"
                  dense
                  outlined
                  min="0"
                  prefix="BDT"
                  input-class="text-right"
                />
              </td>
              <td class="text-right">
                <q-input
                  v-model.number="line.line_discount_amount"
                  type="number"
                  dense
                  outlined
                  min="0"
                  prefix="BDT"
                  input-class="text-right"
                />
              </td>
              <td class="text-right text-weight-bold">
                {{ formatAmountBdt(computeComposeLineTotal(line)) }}
              </td>
              <td class="text-center">
                <q-btn
                  flat
                  round
                  dense
                  size="sm"
                  color="negative"
                  icon="ph ph-trash"
                  aria-label="Remove line"
                  @click="lines.splice(idx, 1)"
                />
              </td>
            </tr>
          </tbody>
        </q-markup-table>

        <!-- Totals -->
        <div class="row justify-end q-mt-md">
          <div class="column items-end q-gutter-y-xs" style="min-width: 260px">
            <div class="row full-width justify-between text-body2 text-grey-8">
              <span>Subtotal</span>
              <span>{{ formatAmountBdt(subtotalAmount) }}</span>
            </div>
            <div class="row full-width items-center justify-between q-gutter-x-sm">
              <span class="text-body2 text-grey-8">Bill Discount</span>
              <q-input
                v-model.number="billDiscount"
                type="number"
                dense
                outlined
                min="0"
                prefix="BDT"
                style="width: 150px"
                input-class="text-right"
              />
            </div>
            <q-separator class="full-width q-my-xs" />
            <div class="row full-width justify-between text-subtitle1 text-weight-bold text-slate-900">
              <span>Total</span>
              <span>{{ formatAmountBdt(grandTotal) }}</span>
            </div>
          </div>
        </div>
      </q-card>
    </div>

    <BillComposeAddLineDialog v-model="addLineDialogOpen" @add="onAddExtraLine" />

    <FilterSidebar
      v-model="stockPickerOpen"
      title="Pick Warehouse Stock"
      width="min(640px, 94vw)"
    >
      <NetworkStockSearchPanel
        v-if="tenantId"
        mode="invoice"
        :context-tenant-id="tenantId"
        :selectable="true"
        :load-on-empty="true"
        @select="onPickWarehouseStock"
      />
    </FilterSidebar>
  </q-page>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue';
import { useQuasar } from 'quasar';
import { formatAmountBdt } from 'src/utils/currency';
import {
  EXTERNAL_PARTY_SENTINEL,
  computeComposeLineTotal,
  useManualBillCompose,
  type ComposeLineRow,
} from '../composables/useManualBillCompose';
import FilterSidebar from 'src/components/FilterSidebar.vue';
import BillComposeAddLineDialog, {
  type ComposeLineDraft,
} from '../components/BillComposeAddLineDialog.vue';
import NetworkStockSearchPanel from '../components/NetworkStockSearchPanel.vue';
import { stockNetworkAvailableQty } from 'src/modules/procurement_stock/submodules/global_stock/utils/mapStockNetworkRow';
import type { StockNetworkRow } from 'src/modules/procurement_stock/submodules/global_stock/types';

const $q = useQuasar();
const {
  tenantId,
  tenantProfile,
  editingBillId,
  docFromProfileId,
  docToProfileId,
  externalToDescription,
  invoiceDate,
  dueDate,
  note,
  billDiscount,
  lines,
  savingDraft,
  issuing,
  customerPartyOptions,
  subtotalAmount,
  grandTotal,
  canSubmit,
  goBack,
  submitBill,
  loadDraftBill,
} = useManualBillCompose();

const toPartyMode = ref<'customer' | 'external'>('customer');
const selectedCustomerId = ref<number | null>(null);
const addLineDialogOpen = ref(false);
const stockPickerOpen = ref(false);
const customerFilter = ref('');

const pureCustomerOptions = computed(() =>
  customerPartyOptions.value.filter((o) => o.value !== EXTERNAL_PARTY_SENTINEL),
);

const filteredCustomerOptions = computed(() => {
  const q = customerFilter.value.trim().toLowerCase();
  if (!q) return pureCustomerOptions.value;
  return pureCustomerOptions.value.filter((o) => o.label.toLowerCase().includes(q));
});

watch(toPartyMode, (mode) => {
  if (mode === 'external') {
    if (docToProfileId.value !== EXTERNAL_PARTY_SENTINEL) {
      selectedCustomerId.value = docToProfileId.value;
    }
    docToProfileId.value = EXTERNAL_PARTY_SENTINEL;
  } else {
    docToProfileId.value = selectedCustomerId.value;
  }
});

const filterCustomers = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    customerFilter.value = val;
  });
};

watch(
  tenantProfile,
  (tp) => {
    if (tp && editingBillId.value == null) {
      docFromProfileId.value = tp.id;
    }
  },
  { immediate: true },
);

const clampLineQty = (line: ComposeLineRow) => {
  if (line.quantity < 1) line.quantity = 1;
  if (line.max_qty != null && line.quantity > line.max_qty) {
    line.quantity = line.max_qty;
  }
};

const onAddExtraLine = (draft: ComposeLineDraft) => {
  lines.value.push({
    key: `extra-${Date.now()}-${Math.random()}`,
    line_kind: draft.line_kind === 'charge' ? 'charge' : 'description',
    name_snapshot: draft.name,
    quantity: draft.quantity,
    sell_price_amount: draft.sell_price_amount,
    line_discount_amount: draft.line_discount_amount,
    line_meta: draft.line_kind === 'charge' ? { charge_type: draft.charge_type } : undefined,
  });
};

const onPickWarehouseStock = (row: StockNetworkRow) => {
  const avail = stockNetworkAvailableQty(row);
  if (avail <= 0) {
    $q.notify({ type: 'warning', message: 'Selected stock item has 0 available quantity.' });
    return;
  }
  const existing = lines.value.find((l) => l.global_stock_id === row.global_stock_id);
  if (existing) {
    existing.quantity = Math.min(avail, existing.quantity + 1);
    stockPickerOpen.value = false;
    return;
  }
  const rawCost = Number(
    (row as StockNetworkRow & { resolvedUnitCost?: number | null }).resolvedUnitCost ??
      row.landed_cost_bdt ??
      row.purchase_price ??
      0,
  );
  const unitCost = Number.isFinite(rawCost) ? Math.round(rawCost * 100) / 100 : 0;

  lines.value.push({
    key: `stock-${row.global_stock_id}-${Date.now()}`,
    line_kind: 'stock',
    name_snapshot: row.name || `Stock #${row.global_stock_id}`,
    quantity: 1,
    sell_price_amount: unitCost,
    line_discount_amount: 0,
    global_stock_id: row.global_stock_id,
    product_id: row.product_id,
    shipment_item_id: row.shipment_item_id,
    shipment_id: row.shipment_id,
    shipment_name: row.shipment_name,
    max_qty: avail,
  });
  stockPickerOpen.value = false;
};

const onSubmit = (autoIssue: boolean) =>
  submitBill({
    invoiceType: 'manual_warehouse_sale',
    composeMode: 'warehouse',
    autoIssue,
  });

onMounted(async () => {
  await loadDraftBill();
  if (docToProfileId.value === EXTERNAL_PARTY_SENTINEL) {
    toPartyMode.value = 'external';
  } else if (docToProfileId.value != null) {
    selectedCustomerId.value = docToProfileId.value;
    toPartyMode.value = 'customer';
  }
});
</script>

<style scoped lang="scss">
.compose-shell {
  max-width: 980px;
}
</style>
