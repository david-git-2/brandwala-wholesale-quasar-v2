<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap">
    <header class="row items-center q-gutter-sm q-pb-sm flex-shrink-0">
      <span class="text-h6 col-auto">Store AP bills</span>
      <q-select
        v-model="selectedStore"
        class="pp-store-ap-bill__store-select"
        dense
        outlined
        options-dense
        clearable
        use-input
        input-debounce="0"
        label="Select store"
        :options="filteredStoreOptions"
        :loading="filterOptionsQuery.isPending.value"
        @filter="onFilterStores"
      />
      <q-space />
      <TfBtn
        variant="primary"
        size="md"
        icon="ph ph-plus"
        label="Create bill"
        :disable="!selectedStore"
        @click="openCreatePage"
      />
    </header>

    <TfEmptyState
      v-if="!selectedStore"
      class="col"
      title="Select a store"
      message="Choose a store from the dropdown above to view its AP bills or create a new bill."
      icon="ph ph-storefront"
    />

    <div v-else-if="isLoadingStoreBills" class="col flex flex-center">
      <q-spinner color="primary" size="32px" />
    </div>

    <q-banner
      v-else-if="storeBillsError"
      rounded
      dense
      class="bg-negative text-white q-mb-sm"
    >
      {{ storeBillsError }}
    </q-banner>

    <TfEmptyState
      v-else-if="!storeBills.length"
      class="col"
      title="No AP bills for this store"
      message="Click Create bill to create a draft AP bill from processing items."
      icon="ph ph-receipt"
    />

    <q-card v-else flat bordered class="col min-h-0 column no-wrap">
      <q-markup-table flat dense class="col-scroll">
        <thead>
          <tr>
            <th class="text-left">Invoice #</th>
            <th class="text-left">Status</th>
            <th class="text-left">Note</th>
            <th class="text-right">Total</th>
            <th class="text-right">Paid</th>
            <th class="text-right">Due</th>
            <th class="text-right">Actions</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="bill in storeBills" :key="bill.bill_id">
            <td class="font-mono">{{ bill.invoice_no || `#${bill.bill_id}` }}</td>
            <td>
              <q-badge outline color="primary" :label="statusLabel(bill.status)" />
            </td>
            <td class="text-body2">{{ bill.note || '—' }}</td>
            <td class="text-right font-mono">
              {{ bill.currency_code }} {{ bill.total_amount.toFixed(2) }}
            </td>
            <td class="text-right font-mono">
              {{ bill.currency_code }} {{ bill.paid_amount.toFixed(2) }}
            </td>
            <td class="text-right font-mono text-weight-medium">
              {{ bill.currency_code }} {{ bill.due_amount.toFixed(2) }}
            </td>
            <td class="text-right">
              <div class="row items-center justify-end no-wrap q-gutter-xs">
                <TfBtn
                  v-if="bill.status === 'draft'"
                  variant="ghost"
                  size="sm"
                  icon="ph ph-pencil-simple"
                  label="Edit"
                  @click="editApBill(bill.bill_id)"
                />
                <TfBtn
                  variant="ghost"
                  size="sm"
                  icon="ph ph-arrow-square-out"
                  label="Open"
                  @click="openBill(bill.bill_id)"
                />
              </div>
            </td>
          </tr>
        </tbody>
      </q-markup-table>
    </q-card>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuery } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import type { PpOrderLine } from '../types/ppPurchaseRequest';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const initialStore =
  typeof route.query.store === 'string' && route.query.store.trim()
    ? route.query.store.trim()
    : null;

const selectedStore = ref<string | null>(initialStore);
const storeSearch = ref('');

const filterOptionsQuery = useQuery({
  queryKey: computed(() => ['pp-store-ap-bill-filter-options', tenantId.value] as const),
  queryFn: () => {
    const id = tenantId.value;
    if (id == null) return Promise.resolve({ customers: [], suppliers: [], url_hosts: [] });
    return ppPurchaseRequestRepository.listStaffOrderLineFilterOptions(id);
  },
  enabled: computed(() => tenantId.value != null),
});

const allStoreOptions = computed(() => filterOptionsQuery.data.value?.url_hosts ?? []);

const filteredStoreOptions = computed(() => {
  const q = storeSearch.value.trim().toLowerCase();
  if (!q) return allStoreOptions.value;
  return allStoreOptions.value.filter((host) => host.toLowerCase().includes(q));
});

const onFilterStores = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    storeSearch.value = val;
  });
};

const billsQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.configApBills(tenantId.value, 'all', 'ap')),
  queryFn: () => {
    const id = tenantId.value;
    if (id == null) return Promise.resolve([]);
    return ppBillsRepository.listProxyPurchaseApBills(id, {
      limit: 200,
      statusFilter: 'all',
      sideFilter: 'ap',
    });
  },
  enabled: computed(() => tenantId.value != null && selectedStore.value != null),
});

const storeLinesQuery = useQuery({
  queryKey: computed(
    () => ['pp-store-ap-bill-store-lines', tenantId.value, selectedStore.value] as const,
  ),
  queryFn: () => {
    const id = tenantId.value;
    const store = selectedStore.value;
    if (id == null || !store) return Promise.resolve([] as PpOrderLine[]);
    return ppPurchaseRequestRepository.listLinesForStaff(id, {
      url_hosts: [store],
    });
  },
  enabled: computed(() => tenantId.value != null && selectedStore.value != null),
});

const storeBillIds = computed(() => {
  const ids = new Set<number>();
  for (const line of storeLinesQuery.data.value ?? []) {
    if (line.bill_id != null) ids.add(line.bill_id);
    for (const refBill of line.ap_bills ?? []) {
      ids.add(refBill.bill_id);
    }
  }
  return ids;
});

const storeBills = computed(() => {
  const store = selectedStore.value?.toLowerCase() ?? '';
  if (!store) return [];
  const ids = storeBillIds.value;
  return (billsQuery.data.value ?? []).filter((bill) => {
    if ((bill.store_host ?? '').toLowerCase() === store) return true;
    if (ids.has(bill.bill_id)) return true;
    return (bill.note ?? '').toLowerCase().includes(store);
  });
});

const isLoadingStoreBills = computed(
  () =>
    !storeBills.value.length &&
    (billsQuery.isPending.value ||
      billsQuery.isFetching.value ||
      storeLinesQuery.isPending.value ||
      storeLinesQuery.isFetching.value),
);

const storeBillsError = computed(() => {
  const err = billsQuery.error.value ?? storeLinesQuery.error.value;
  if (!err) return null;
  return err instanceof Error ? err.message : 'Failed to load store AP bills.';
});

const statusLabel = (status: string) => status.replace(/_/g, ' ');

const openBill = (billId: number) => {
  const slug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  const resolved = router.resolve(billDetailRoute(billId, slug));
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};

const editApBill = (billId: number) => {
  void router.push({
    name: 'proxy-purchase-store-ap-bill-edit-page',
    params: { billId: String(billId) },
    query: selectedStore.value ? { store: selectedStore.value } : undefined,
  });
};

const openCreatePage = () => {
  if (!selectedStore.value) return;
  void router.push({
    name: 'proxy-purchase-store-ap-bill-create-page',
    query: { store: selectedStore.value },
  });
};
</script>

<style scoped>
.pp-store-ap-bill__store-select {
  min-width: 240px;
}
</style>
