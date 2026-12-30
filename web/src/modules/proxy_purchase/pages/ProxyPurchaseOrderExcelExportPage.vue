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
            Pick a customer, store, and Order IDs to download one Excel (one sheet per selected order).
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
          :label="isExporting ? 'Generating...' : 'Download selected'"
          :disable="!canDownloadSelected"
          :loading="isExporting"
          @click="downloadSelected"
        />
      </div>
    </header>

    <q-card flat bordered class="q-mb-md">
      <q-card-section class="row items-center q-col-gutter-md">
        <div class="col-12 col-sm-6 col-md-4">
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

        <div class="col-12 col-sm-6 col-md-8">
          <q-select
            v-model="selectedStoreHost"
            outlined
            dense
            emit-value
            map-options
            clearable
            label="Store"
            :disable="!storeOptions.length"
            :loading="customerStoresQuery.isPending.value"
            :options="storeOptions"
          />
        </div>

        <div
          v-if="selectedCustomerId != null && !isLoadingData && activeStore"
          class="col-12 text-caption text-grey-7"
        >
          <strong>{{ activeStore.orders.length }}</strong> order{{ activeStore.orders.length === 1 ? '' : 's' }} ·
          <strong>{{ selectedOrderCount }}</strong> selected ·
          <strong>{{ activeStore.totalItems }}</strong> line{{ activeStore.totalItems === 1 ? '' : 's' }}
        </div>
        <div
          v-else-if="selectedCustomerId != null && !isLoadingData && catalogStores.length && !selectedStoreHost"
          class="col-12 text-caption text-grey-7"
        >
          <strong>{{ catalogStores.length }}</strong> store{{ catalogStores.length === 1 ? '' : 's' }} — choose one
          above.
        </div>
        <div
          v-else-if="selectedCustomerId != null && !isLoadingData"
          class="col-12 text-caption text-grey-7"
        >
          No matching items for the selected customer.
        </div>
      </q-card-section>
    </q-card>

    <TfEmptyState
      v-if="selectedCustomerId == null"
      icon="ph ph-user-circle"
      title="Select a customer"
      message="Choose a customer, then pick a store and the Order IDs to include in the Excel file."
    />

    <TfSkeletonRows
      v-else-if="customerStoresQuery.isPending.value || isLoadingData"
      :rows="5"
      :cols="3"
    />

    <TfEmptyState
      v-else-if="!catalogStores.length"
      icon="ph ph-storefront"
      title="No stores for this customer"
      message="This customer has no registered store hosts yet. Stores are added when order lines with product URLs are saved."
    />

    <TfEmptyState
      v-else-if="linesQuery.isError.value"
      icon="ph ph-warning-circle"
      title="Could not load customer order lines"
      :message="linesErrorMessage"
    />

    <TfEmptyState
      v-else-if="!selectedStoreHost"
      icon="ph ph-storefront"
      title="Select a store"
      message="Choose a store above to preview Order IDs and Store AP bill status."
    />

    <TfEmptyState
      v-else-if="!activeStore?.orders.length"
      icon="ph ph-file-xls"
      title="No matching orders"
      :message="`No items with an Order ID were found for ${selectedCustomerName} at ${selectedStoreHost}.`"
    />

    <q-card v-else flat bordered>
      <q-card-section class="row items-center q-gutter-sm q-py-sm">
        <q-icon name="ph ph-storefront" size="20px" color="primary" />
        <div>
          <div class="text-subtitle1 text-weight-bold">{{ activeStore.storeHost }}</div>
          <div class="text-caption text-grey-7">
            {{ activeStore.orders.length }} Order ID sheet{{ activeStore.orders.length === 1 ? '' : 's' }} ·
            {{ activeStore.totalItems }} item{{ activeStore.totalItems === 1 ? '' : 's' }} · Qty:
            {{ activeStore.totalQty }}
          </div>
        </div>
      </q-card-section>

      <q-separator />

      <q-markup-table flat dense>
        <thead>
          <tr>
            <th class="text-left" style="width: 48px">
              <q-checkbox
                dense
                :model-value="allOrdersSelected"
                :indeterminate="someOrdersSelected && !allOrdersSelected"
                @update:model-value="toggleAllOrders"
              />
            </th>
            <th class="text-left">Order ID (Sheet)</th>
            <th class="text-left">Created</th>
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
          <tr v-for="order in activeStore.orders" :key="order.orderNumber">
            <td class="text-left">
              <q-checkbox
                dense
                :model-value="selectedOrderNumbers.has(order.orderNumber)"
                @update:model-value="(on) => toggleOrder(order.orderNumber, on)"
              />
            </td>
            <td class="text-left font-mono text-weight-medium">#{{ order.orderNumber }}</td>
            <td class="text-left text-caption">{{ formatOrderCreated(order.createdAt) }}</td>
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
            </td>
          </tr>
        </tbody>
      </q-markup-table>
    </q-card>
  </q-page>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { Notify } from 'quasar';
import { formatAppDate } from 'src/utils/dateTime';
import { computed, ref, watch } from 'vue';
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
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import {
  emptyPpAppOrderLineListFilters,
  type PpAppOrderLineListFilters,
} from '../types/ppAppOrderLineFilters';
import {
  buildPpStoreExcelWorkbook,
  groupPpCustomerLinesByStoreAndOrder,
  type PpExcelStoreGroup,
  type PpOrderBillCharges,
} from '../utils/buildPpCustomerOrderExcel';

const router = useRouter();
const authStore = useAuthStore();
const tenantId = computed(() => authStore.tenantId);

const selectedCustomerId = ref<number | null>(null);
const selectedStoreHost = ref<string | null>(null);
const selectedOrderNumbers = ref(new Set<string>());
const customerSearch = ref('');

const isExporting = ref(false);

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

const customerStoresQuery = useQuery({
  queryKey: computed(() => ['pp-excel-stores', tenantId.value, selectedCustomerId.value]),
  queryFn: () => {
    const tid = tenantId.value;
    const cid = selectedCustomerId.value;
    if (tid == null || cid == null) throw new Error('Tenant or customer not ready.');
    return ppPurchaseRequestRepository.listStoresForCustomer(tid, cid);
  },
  enabled: computed(() => tenantId.value != null && selectedCustomerId.value != null),
});

const catalogStores = computed(() => customerStoresQuery.data.value ?? []);

const storeOptions = computed(() =>
  catalogStores.value.map((s) => ({
    label: s.store_code,
    value: s.store_code,
  })),
);

const lineFilters = computed<PpAppOrderLineListFilters>(() => ({
  ...emptyPpAppOrderLineListFilters(),
  pp_customer_group_id: selectedCustomerId.value,
  url_hosts: selectedStoreHost.value ? [selectedStoreHost.value] : [],
}));

const linesQueryEnabled = computed(
  () => selectedCustomerId.value != null && selectedStoreHost.value != null,
);

const linesQuery = usePpStaffOrderLinesQuery(linesQueryEnabled, lineFilters);

watch(
  () =>
    [
      linesQuery.isPending.value,
      linesQuery.isFetchingNextPage.value,
      linesQuery.hasNextPage.value,
      selectedCustomerId.value,
      selectedStoreHost.value,
    ] as const,
  () => {
    if (!linesQueryEnabled.value) return;
    if (linesQuery.isPending.value || linesQuery.isFetchingNextPage.value) return;
    if (linesQuery.hasNextPage.value) {
      void linesQuery.fetchNextPage();
    }
  },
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
  groupPpCustomerLinesByStoreAndOrder(linesQuery.items.value, new Map()),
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
    linesQuery.items.value,
    billBundlesQuery.data.value ?? new Map(),
  ),
);

function storeHostMatches(label: string, storeCode: string | null): boolean {
  if (storeCode == null) return false;
  return label.trim().toLowerCase() === storeCode.trim().toLowerCase();
}

const activeStore = computed(() => {
  const code = selectedStoreHost.value;
  if (!code) return null;
  return storeGroups.value.find((g) => storeHostMatches(g.storeHost, code)) ?? null;
});

const selectedOrderCount = computed(() => selectedOrderNumbers.value.size);

const allOrdersSelected = computed(() => {
  const store = activeStore.value;
  if (!store?.orders.length) return false;
  return store.orders.every((o) => selectedOrderNumbers.value.has(o.orderNumber));
});

const someOrdersSelected = computed(() => selectedOrderCount.value > 0);

const canDownloadSelected = computed(
  () => activeStore.value != null && selectedOrderCount.value > 0 && !isExporting.value,
);

watch([selectedCustomerId], () => {
  selectedStoreHost.value = null;
  selectedOrderNumbers.value = new Set();
});

watch(selectedStoreHost, () => {
  selectedOrderNumbers.value = new Set();
});

watch(
  catalogStores,
  (stores) => {
    if (!stores.length) {
      selectedStoreHost.value = null;
      return;
    }
    const current = selectedStoreHost.value;
    if (current == null || !stores.some((s) => s.store_code === current)) {
      selectedStoreHost.value = stores[0]!.store_code;
    }
  },
  { immediate: true },
);

const isLinesLoadingAllPages = computed(
  () =>
    linesQueryEnabled.value &&
    (linesQuery.isPending.value ||
      linesQuery.isFetchingNextPage.value ||
      linesQuery.hasNextPage.value),
);

const isLoadingData = computed(
  () =>
    isLinesLoadingAllPages.value ||
    apBillsQuery.isPending.value ||
    (matchedBillIds.value.length > 0 && billBundlesQuery.isPending.value),
);

const isRefreshing = computed(
  () =>
    customerStoresQuery.isFetching.value ||
    linesQuery.isFetching.value ||
    apBillsQuery.isFetching.value ||
    billBundlesQuery.isFetching.value,
);

const linesErrorMessage = computed(() => {
  const err = linesQuery.error.value;
  return err instanceof Error ? err.message : 'Unexpected error loading order lines.';
});

function formatOrderCreated(iso: string | null): string {
  if (!iso) return '—';
  const formatted = formatAppDate(iso, '');
  return formatted || '—';
}

function billStatusColor(status: string | null): string {
  if (status === 'paid' || status === 'written_off') return 'positive';
  if (status === 'issued' || status === 'partial') return 'warning';
  return 'grey-7';
}

function toggleOrder(orderNumber: string, on: boolean) {
  const next = new Set(selectedOrderNumbers.value);
  if (on) next.add(orderNumber);
  else next.delete(orderNumber);
  selectedOrderNumbers.value = next;
}

function toggleAllOrders(on: boolean) {
  const store = activeStore.value;
  if (!store) return;
  if (on) {
    selectedOrderNumbers.value = new Set(store.orders.map((o) => o.orderNumber));
  } else {
    selectedOrderNumbers.value = new Set();
  }
}

function buildStoreGroupForExport(store: PpExcelStoreGroup): PpExcelStoreGroup {
  const selected = selectedOrderNumbers.value;
  const orders = store.orders.filter((o) => selected.has(o.orderNumber));
  return {
    storeHost: store.storeHost,
    orders,
    totalItems: orders.reduce((s, o) => s + o.items.length, 0),
    totalQty: orders.reduce((s, o) => s + o.totalQty, 0),
    totalAmount: Math.round(orders.reduce((s, o) => s + o.grandTotal, 0) * 100) / 100,
  };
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

async function downloadSelected() {
  const store = activeStore.value;
  if (!store || selectedOrderCount.value === 0) return;
  isExporting.value = true;
  try {
    const exportStore = buildStoreGroupForExport(store);
    const { buffer, filename } = await buildPpStoreExcelWorkbook({
      customerName: selectedCustomerName.value,
      statusLabel: 'All',
      store: exportStore,
      profitRatePct: selectedCustomerProfitRate.value,
    });
    triggerFileDownload(buffer, filename);
    Notify.create({
      type: 'positive',
      message: `Downloaded ${filename} (${exportStore.orders.length} order${exportStore.orders.length === 1 ? '' : 's'}).`,
    });
  } catch (err) {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to generate Excel file.',
    });
  } finally {
    isExporting.value = false;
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

async function refreshAll() {
  await Promise.all([
    customerStoresQuery.refetch(),
    linesQuery.refetch(),
    apBillsQuery.refetch(),
    matchedBillIds.value.length > 0 ? billBundlesQuery.refetch() : Promise.resolve(),
  ]);
}
</script>