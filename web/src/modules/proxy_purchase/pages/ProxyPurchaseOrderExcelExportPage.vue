<template>
  <q-page class="q-pa-md tf-page-fill">
    <header class="row items-center justify-between wrap q-gutter-sm q-mb-md">
      <div class="row items-center q-gutter-sm">
        <TfBtn
          variant="tertiary"
          size="sm"
          icon="ph ph-arrow-left"
          label="Back"
          :to="{ name: 'proxy-purchase-home-page', query: { tab: 'lines' } }"
        />
        <div>
          <h1 class="text-h6 q-ma-none">Export Customer Orders (Excel)</h1>
          <p class="text-caption text-grey-7 q-ma-none">
            Select a customer and status to download one Excel per store (with one sheet per Order ID).
          </p>
        </div>
      </div>

      <div class="row items-center q-gutter-xs">
        <TfBtn
          v-if="selectedCustomerId != null"
          variant="secondary"
          size="sm"
          icon="ph ph-arrows-clockwise"
          label="Refresh"
          :loading="isRefreshing"
          @click="refreshAll"
        />
        <TfBtn
          variant="primary"
          size="md"
          icon="ph ph-download-simple"
          :label="exportingAll ? 'Generating...' : 'Download All Excels'"
          :disable="!storeGroups.length || exportingAll || exportingStoreHost !== null"
          :loading="exportingAll"
          @click="downloadAllStores"
        />
      </div>
    </header>

    <q-card flat bordered class="q-mb-md">
      <q-card-section class="row items-center q-col-gutter-md">
        <div class="col-12 col-sm-6 col-md-5">
          <q-select
            v-model="selectedCustomerId"
            outlined
            dense
            use-input
            input-debounce="0"
            clearable
            emit-value
            map-options
            label="Customer"
            :options="filteredCustomerOptions"
            :loading="filterOptionsQuery.isPending.value"
            @filter="onFilterCustomers"
          >
            <template #no-option>
              <q-item>
                <q-item-section class="text-grey-6">No matching customers</q-item-section>
              </q-item>
            </template>
          </q-select>
        </div>

        <div class="col-12 col-sm-6 col-md-3">
          <q-select
            v-model="selectedStatus"
            outlined
            dense
            emit-value
            map-options
            label="Item Status"
            :options="PP_ORDER_EXCEL_STATUS_OPTIONS"
          />
        </div>

        <div v-if="selectedCustomerId != null && !isLoadingData" class="col-12 col-md-4 text-caption text-grey-7">
          <template v-if="storeGroups.length">
            <strong>{{ storeGroups.length }}</strong> store{{ storeGroups.length === 1 ? '' : 's' }} ·
            <strong>{{ totalOrderCount }}</strong> order{{ totalOrderCount === 1 ? '' : 's' }} ·
            <strong>{{ totalItemCount }}</strong> line{{ totalItemCount === 1 ? '' : 's' }}
          </template>
          <template v-else>
            No matching items for the selected customer and status.
          </template>
        </div>
      </q-card-section>
    </q-card>

    <TfEmptyState
      v-if="selectedCustomerId == null"
      icon="ph ph-user-circle"
      title="Select a customer"
      message="Choose a customer and status above to preview their stores, Order IDs, and Store AP bill status."
    />

    <TfSkeletonRows v-else-if="isLoadingData" :rows="5" :cols="3" />

    <TfEmptyState
      v-else-if="linesQuery.isError.value"
      icon="ph ph-warning-circle"
      title="Could not load customer order lines"
      :message="linesErrorMessage"
    />

    <TfEmptyState
      v-else-if="!storeGroups.length"
      icon="ph ph-file-xls"
      title="No matching orders"
      :message="`No ${selectedStatusLabel.toLowerCase()} items with an Order ID were found for ${selectedCustomerName}.`"
    />

    <div v-else class="column q-gutter-y-md">
      <q-card v-for="store in storeGroups" :key="store.storeHost" flat bordered>
        <q-card-section class="row items-center justify-between wrap q-gutter-sm q-py-sm">
          <div class="row items-center q-gutter-sm">
            <q-icon name="ph ph-storefront" size="20px" color="primary" />
            <div>
              <div class="text-subtitle1 text-weight-bold">{{ store.storeHost }}</div>
              <div class="text-caption text-grey-7">
                {{ store.orders.length }} Order ID sheet{{ store.orders.length === 1 ? '' : 's' }} ·
                {{ store.totalItems }} item{{ store.totalItems === 1 ? '' : 's' }} ·
                Qty: {{ store.totalQty }}
              </div>
            </div>
          </div>

          <TfBtn
            variant="primary"
            size="sm"
            icon="ph ph-file-xls"
            :label="exportingStoreHost === store.storeHost ? 'Generating...' : 'Download Excel'"
            :loading="exportingStoreHost === store.storeHost"
            :disable="exportingAll || (exportingStoreHost !== null && exportingStoreHost !== store.storeHost)"
            @click="downloadStoreExcel(store)"
          />
        </q-card-section>

        <q-separator />

        <q-markup-table flat dense>
          <thead>
            <tr>
              <th class="text-left">Order ID (Sheet)</th>
              <th class="text-right">Items</th>
              <th class="text-right">Ordered Qty</th>
              <th class="text-right">Subtotal</th>
              <th class="text-right">Shipping</th>
              <th class="text-right">Other</th>
              <th class="text-right">Grand Total</th>
              <th class="text-center">Store AP Bill</th>
              <th class="text-right">Action</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="order in store.orders" :key="order.orderNumber">
              <td class="text-left font-mono text-weight-medium">#{{ order.orderNumber }}</td>
              <td class="text-right font-mono">{{ order.items.length }}</td>
              <td class="text-right font-mono">{{ order.totalQty }}</td>
              <td class="text-right font-mono">{{ order.currencyCode }} {{ order.subtotal.toFixed(2) }}</td>
              <td class="text-right font-mono">{{ order.currencyCode }} {{ order.shippingFee.toFixed(2) }}</td>
              <td class="text-right font-mono">{{ order.currencyCode }} {{ order.otherFee.toFixed(2) }}</td>
              <td class="text-right font-mono text-weight-bold">
                {{ order.currencyCode }} {{ order.grandTotal.toFixed(2) }}
              </td>
              <td class="text-center">
                <q-badge
                  v-if="order.billId != null"
                  :color="billStatusColor(order.billStatus)"
                  :label="`${order.invoiceNo || `Bill #${order.billId}`} · ${order.billStatus || 'draft'}`"
                />
                <q-badge v-else color="grey-4" text-color="grey-9" label="No Bill" />
              </td>
              <td class="text-right">
                <TfBtn
                  v-if="order.billId != null"
                  variant="secondary"
                  size="sm"
                  icon="ph ph-pencil-simple"
                  label="Edit Bill"
                  @click="openBillEditor(order.billId)"
                />
                <TfBtn
                  v-else
                  variant="primary"
                  size="sm"
                  icon="ph ph-receipt"
                  label="Generate Bill"
                  :loading="generatingOrderKey === `${store.storeHost}::${order.orderNumber}`"
                  :disable="generatingOrderKey !== null"
                  @click="generateBill(order)"
                />
              </td>
            </tr>
          </tbody>
        </q-markup-table>
      </q-card>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { Notify } from 'quasar';
import { computed, ref } from 'vue';
import { useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { usePpPeopleGroupsQuery } from '../composables/usePpPeopleGroupsQuery';
import { usePpStaffOrderLineFilterOptionsQuery } from '../composables/usePpStaffOrderLineFilterOptionsQuery';
import { usePpStaffOrderLinesQuery } from '../composables/usePpStaffOrderLinesQuery';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import {
  emptyPpAppOrderLineListFilters,
  type PpAppOrderLineListFilters,
} from '../types/ppAppOrderLineFilters';
import {
  buildPpStoreExcelWorkbook,
  groupPpCustomerLinesByStoreAndOrder,
  PP_ORDER_EXCEL_STATUS_OPTIONS,
  type PpExcelOrderGroup,
  type PpExcelStoreGroup,
  type PpOrderBillCharges,
  type PpOrderExcelStatus,
} from '../utils/buildPpCustomerOrderExcel';

const router = useRouter();
const queryClient = useQueryClient();
const authStore = useAuthStore();
const tenantId = computed(() => authStore.tenantId);

const selectedCustomerId = ref<number | null>(null);
const selectedStatus = ref<PpOrderExcelStatus>('ordered');
const customerSearch = ref('');

const exportingAll = ref(false);
const exportingStoreHost = ref<string | null>(null);
const generatingOrderKey = ref<string | null>(null);

const filterOptionsQuery = usePpStaffOrderLineFilterOptionsQuery(computed(() => true));
const customerGroupsQuery = usePpPeopleGroupsQuery(computed(() => 'customer' as const));

const selectedCustomerProfitRate = computed(() => {
  const id = selectedCustomerId.value;
  if (id == null) return 8;
  const group = (customerGroupsQuery.data.value ?? []).find((g) => g.id === id);
  return Number(group?.profit_rate ?? 8);
});

const customerOptions = computed(() =>
  (filterOptionsQuery.data.value?.customer_groups ?? []).map((c) => ({
    label: c.name,
    value: c.id,
  })),
);

const filteredCustomerOptions = computed(() => {
  const needle = customerSearch.value.trim().toLowerCase();
  if (!needle) return customerOptions.value;
  return customerOptions.value.filter((o) => o.label.toLowerCase().includes(needle));
});

function onFilterCustomers(val: string, update: (fn: () => void) => void) {
  update(() => {
    customerSearch.value = val;
  });
}

const selectedCustomerName = computed(() => {
  const id = selectedCustomerId.value;
  if (id == null) return '';
  return customerOptions.value.find((c) => c.value === id)?.label ?? `Customer #${id}`;
});

const selectedStatusLabel = computed(
  () =>
    PP_ORDER_EXCEL_STATUS_OPTIONS.find((s) => s.value === selectedStatus.value)?.label ?? 'Ordered',
);

const lineFilters = computed<PpAppOrderLineListFilters>(() => ({
  ...emptyPpAppOrderLineListFilters(),
  pp_customer_group_id: selectedCustomerId.value,
}));

const linesQuery = usePpStaffOrderLinesQuery(
  computed(() => selectedCustomerId.value != null),
  lineFilters,
);

const apBillsQuery = useQuery({
  queryKey: computed(() => ['pp-excel-ap-bills', tenantId.value]),
  queryFn: () => {
    const tid = tenantId.value;
    if (tid == null) throw new Error('Tenant not ready.');
    return ppBillsRepository.listProxyPurchaseApBills(tid, { limit: 500, sideFilter: 'ap' });
  },
  enabled: computed(() => tenantId.value != null && selectedCustomerId.value != null),
});

const baseStoreGroups = computed(() =>
  groupPpCustomerLinesByStoreAndOrder(
    linesQuery.data.value ?? [],
    selectedStatus.value,
    new Map(),
  ),
);

const matchedBillIds = computed(() => {
  const orderSet = new Set<string>();
  for (const store of baseStoreGroups.value) {
    for (const order of store.orders) {
      orderSet.add(order.orderNumber);
    }
  }
  const bills = apBillsQuery.data.value ?? [];
  const ids: number[] = [];
  for (const b of bills) {
    const orderNo = b.origin_order_number?.trim();
    if (orderNo && orderSet.has(orderNo)) {
      ids.push(b.bill_id);
    }
  }
  return ids.sort((a, b) => a - b);
});

const billBundlesQuery = useQuery({
  queryKey: computed(() => [
    'pp-excel-ap-bill-bundles',
    tenantId.value,
    matchedBillIds.value.join(','),
  ]),
  queryFn: async () => {
    const tid = tenantId.value;
    if (tid == null) return new Map<string, PpOrderBillCharges>();
    const map = new Map<string, PpOrderBillCharges>();
    const bundles = await Promise.all(
      matchedBillIds.value.map((billId) => ppBillsRepository.getApBill(tid, billId)),
    );
    const billsById = new Map((apBillsQuery.data.value ?? []).map((b) => [b.bill_id, b]));
    for (const bundle of bundles) {
      const listRow = billsById.get(bundle.bill.bill_id);
      const orderNo = listRow?.origin_order_number?.trim();
      if (!orderNo || map.has(orderNo)) continue;
      map.set(orderNo, {
        billId: bundle.bill.bill_id,
        invoiceNo: bundle.bill.invoice_no,
        billStatus: bundle.bill.status,
        currencyCode: bundle.bill.currency_code,
        shippingFee: Number(bundle.bill.shipping_fee ?? 0),
        taxFee: Number(bundle.bill.tax_fee ?? 0),
        otherFee: Number(bundle.bill.other_fee ?? 0),
      });
    }
    return map;
  },
  enabled: computed(
    () =>
      tenantId.value != null &&
      selectedCustomerId.value != null &&
      matchedBillIds.value.length > 0,
  ),
});

const storeGroups = computed(() =>
  groupPpCustomerLinesByStoreAndOrder(
    linesQuery.data.value ?? [],
    selectedStatus.value,
    billBundlesQuery.data.value ?? new Map(),
  ),
);

const totalOrderCount = computed(() =>
  storeGroups.value.reduce((s, g) => s + g.orders.length, 0),
);
const totalItemCount = computed(() =>
  storeGroups.value.reduce((s, g) => s + g.totalItems, 0),
);

const isLoadingData = computed(
  () =>
    linesQuery.isPending.value ||
    apBillsQuery.isPending.value ||
    (matchedBillIds.value.length > 0 && billBundlesQuery.isPending.value),
);

const isRefreshing = computed(
  () =>
    linesQuery.isFetching.value ||
    apBillsQuery.isFetching.value ||
    billBundlesQuery.isFetching.value,
);

const linesErrorMessage = computed(() => {
  const err = linesQuery.error.value;
  return err instanceof Error ? err.message : 'Unexpected error loading order lines.';
});

function billStatusColor(status: string | null): string {
  if (status === 'paid' || status === 'written_off') return 'positive';
  if (status === 'issued' || status === 'partial') return 'warning';
  return 'grey-7';
}

function triggerFileDownload(buffer: ArrayBuffer, filename: string) {
  const blob = new Blob([buffer], {
    type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement('a');
  anchor.href = url;
  anchor.download = filename;
  document.body.appendChild(anchor);
  anchor.click();
  document.body.removeChild(anchor);
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

async function downloadStoreExcel(store: PpExcelStoreGroup) {
  exportingStoreHost.value = store.storeHost;
  try {
    const { buffer, filename } = await buildPpStoreExcelWorkbook({
      customerName: selectedCustomerName.value,
      statusLabel: selectedStatusLabel.value,
      store,
      profitRatePct: selectedCustomerProfitRate.value,
    });
    triggerFileDownload(buffer, filename);
    Notify.create({ type: 'positive', message: `Downloaded ${filename}` });
  } catch (err) {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to generate Excel file.',
    });
  } finally {
    exportingStoreHost.value = null;
  }
}

async function downloadAllStores() {
  if (!storeGroups.value.length) return;
  exportingAll.value = true;
  try {
    for (let i = 0; i < storeGroups.value.length; i += 1) {
      const store = storeGroups.value[i]!;
      const { buffer, filename } = await buildPpStoreExcelWorkbook({
        customerName: selectedCustomerName.value,
        statusLabel: selectedStatusLabel.value,
        store,
        profitRatePct: selectedCustomerProfitRate.value,
      });
      triggerFileDownload(buffer, filename);
      if (i < storeGroups.value.length - 1) {
        await new Promise((resolve) => setTimeout(resolve, 250));
      }
    }
    Notify.create({
      type: 'positive',
      message: `Downloaded ${storeGroups.value.length} store Excel file${storeGroups.value.length === 1 ? '' : 's'}.`,
    });
  } catch (err) {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to generate Excel files.',
    });
  } finally {
    exportingAll.value = false;
  }
}

function openBillEditor(billId: number) {
  const slug = authStore.tenant?.slug ?? undefined;
  const resolved = router.resolve(billDetailRoute(billId, slug));
  const popup = window.open(resolved.href, '_blank', 'noopener');
  if (!popup) {
    void router.push(billDetailRoute(billId, slug));
  }
}

const generateBillMutation = useMutation({
  mutationFn: async (order: PpExcelOrderGroup) => {
    const tid = tenantId.value;
    if (tid == null) throw new Error('Tenant not ready.');

    const missingPrice = order.items.some((item) => item.webPrice <= 0);
    if (missingPrice) {
      throw new Error('MISSING_PRICE');
    }

    const quantities: Record<string, number> = {};
    for (const item of order.items) {
      quantities[String(item.lineId)] = (quantities[String(item.lineId)] ?? 0) + item.quantity;
    }

    return ppBillsRepository.createApBillFromLines(
      tid,
      order.lineIds,
      order.currencyCode,
      null,
      quantities,
      null,
      0,
      0,
      0,
    );
  },
  onSuccess: async () => {
    await queryClient.invalidateQueries({ queryKey: ['pp-excel-ap-bills', tenantId.value] });
    await queryClient.invalidateQueries({ queryKey: ['pp-purchase-staff-order-lines', tenantId.value] });
    Notify.create({ type: 'positive', message: 'Draft Store AP bill generated' });
  },
  onError: (err: unknown, order: PpExcelOrderGroup) => {
    if (err instanceof Error && err.message === 'MISSING_PRICE') {
      void router.push({
        name: 'proxy-purchase-store-ap-bill-create-page',
        query: { store: order.storeHost },
      });
      Notify.create({
        type: 'warning',
        message: 'Some items have no web price; please enter prices on the create page.',
      });
      return;
    }
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to create Store AP bill.',
    });
  },
  onSettled: () => {
    generatingOrderKey.value = null;
  },
});

function generateBill(order: PpExcelOrderGroup) {
  generatingOrderKey.value = `${order.storeHost}::${order.orderNumber}`;
  generateBillMutation.mutate(order);
}

async function refreshAll() {
  await Promise.all([
    linesQuery.refetch(),
    apBillsQuery.refetch(),
    matchedBillIds.value.length > 0 ? billBundlesQuery.refetch() : Promise.resolve(),
  ]);
}
</script>
