<template>
  <div class="column q-gutter-y-sm">
    <p class="text-body2 text-grey-8 q-ma-none">
      Proxy purchase AP and AR bills (draft through paid).
    </p>

    <TfDrawerSectionTabs
      v-model="sideFilter"
      :tabs="sideFilterTabs"
      aria-label="Bill side filter"
    />

    <TfDrawerSectionTabs
      v-model="statusFilter"
      :tabs="statusFilterTabs"
      aria-label="Bill status filter"
    />

    <TfSkeletonRows v-if="billsQuery.isPending.value" :rows="5" :cols="1" />

    <TfEmptyState
      v-else-if="billsQuery.isError.value"
      title="Could not load bills"
      :message="billsQuery.error.value?.message ?? 'Try again later.'"
      icon="ph ph-warning-circle"
    />

    <TfEmptyState
      v-else-if="!rows.length"
      :title="emptyTitle"
      :message="emptyMessage"
      :icon="statusFilter === 'all' ? 'ph ph-receipt' : 'ph ph-funnel'"
    />

    <TfEntityListShell v-else>
      <TfEntityListRow
        v-for="row in rows"
        :key="row.bill_id"
        clickable
        show-chevron
        @click="openBill(row.bill_id)"
      >
        <template #title>
          <span class="text-weight-medium">{{ row.invoice_no || `Bill #${row.bill_id}` }}</span>
          <TfStatusBadge class="q-ml-xs" :status="row.status" :label="statusLabel(row.status)" />
        </template>
        <template #meta>
          <span>{{ sideLabel(row.kind) }} · {{ row.currency_code }} {{ row.total_amount.toFixed(2) }}</span>
          <span v-if="row.note"> · {{ row.note }}</span>
          <span v-if="row.invoice_date"> · {{ row.invoice_date }}</span>
        </template>
        <template #aside>
          <div class="row items-center no-wrap q-gutter-xs">
            <TfBtn
              v-if="row.status === 'draft' && row.kind === 'proxy_purchase_ap'"
              variant="secondary"
              size="sm"
              icon="ph ph-pencil-simple"
              label="Edit"
              aria-label="Edit draft AP bill"
              @click.stop="editApBill(row.bill_id)"
            />
            <TfBtn
              v-if="row.status === 'draft' && row.kind === 'proxy_purchase_ar'"
              variant="secondary"
              size="sm"
              icon="ph ph-pencil-simple"
              label="Edit"
              aria-label="Edit draft AR bill"
              @click.stop="editArBill(row.bill_id)"
            />
            <span v-if="row.due_amount > 0" class="text-caption text-grey-7">
              Due {{ row.due_amount.toFixed(2) }}
            </span>
          </div>
        </template>
      </TfEntityListRow>
    </TfEntityListShell>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuery } from '@tanstack/vue-query';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfEntityListRow from 'src/components/ui/TfEntityListRow.vue';
import TfEntityListShell from 'src/components/ui/TfEntityListShell.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import type { PpApBillStatusFilter, PpBillSideFilter } from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const statusFilterTabs = [
  { name: 'all', label: 'All' },
  { name: 'draft', label: 'Draft' },
  { name: 'issued', label: 'Issued' },
  { name: 'paid', label: 'Paid' },
] as const satisfies readonly { name: PpApBillStatusFilter; label: string }[];

const sideFilterTabs = [
  { name: 'all', label: 'All' },
  { name: 'ar', label: 'AR' },
  { name: 'ap', label: 'AP' },
  { name: 'cargo', label: 'Cargo' },
] as const satisfies readonly { name: PpBillSideFilter; label: string }[];

const authStore = useAuthStore();
const route = useRoute();
const router = useRouter();

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const statusFilter = ref<PpApBillStatusFilter>('all');
const sideFilter = ref<PpBillSideFilter>('all');

const billsQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.configApBills(tenantId.value, statusFilter.value, sideFilter.value),
  ),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null) return [];
    return ppBillsRepository.listProxyPurchaseApBills(id, {
      statusFilter: statusFilter.value,
      sideFilter: sideFilter.value,
    });
  },
  enabled: computed(() => tenantId.value != null),
});

const rows = computed(() => billsQuery.data.value ?? []);

const emptyTitle = computed(() =>
  statusFilter.value === 'all' ? 'No bills yet' : 'No matching bills',
);

const emptyMessage = computed(() => {
  if (statusFilter.value === 'all') {
    return 'Create AP or AR bills from selected order lines on the Proxy Purchase home page.';
  }
  const label = statusFilterTabs.find((t) => t.name === statusFilter.value)?.label ?? 'filter';
  return `No ${label.toLowerCase()} bills. Try another status or create a bill from order lines.`;
});

const statusLabel = (status: string) => status.replace(/_/g, ' ');

const sideLabel = (kind: string) => {
  if (kind === 'proxy_purchase_ar') return 'AR';
  if (kind === 'proxy_purchase_cargo') return 'Cargo';
  return 'AP';
};

const openBill = (billId: number) => {
  const slug =
    typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  const resolved = router.resolve(billDetailRoute(billId, slug));
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};

const editApBill = (billId: number) => {
  void router.push({
    name: 'proxy-purchase-edit-ap-bill-page',
    params: { billId: String(billId) },
  });
};

const editArBill = (billId: number) => {
  void router.push({
    name: 'proxy-purchase-edit-ar-bill-page',
    params: { billId: String(billId) },
  });
};
</script>