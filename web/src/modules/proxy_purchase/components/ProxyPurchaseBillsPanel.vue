<template>
  <div class="column q-gutter-y-sm">
    <p class="text-body2 text-grey-8 q-ma-none">
      Supplier AP bills for proxy purchase (draft through paid).
    </p>

    <TfSkeletonRows v-if="billsQuery.isPending.value" :rows="5" :cols="1" />

    <TfEmptyState
      v-else-if="!rows.length"
      title="No bills yet"
      message="Create a bill from selected order lines on the Proxy Purchase home page."
      icon="ph ph-receipt"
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
          <span>{{ row.currency_code }} {{ row.total_amount.toFixed(2) }}</span>
          <span v-if="row.note"> · {{ row.note }}</span>
          <span v-if="row.invoice_date"> · {{ row.invoice_date }}</span>
        </template>
        <template #aside>
          <span v-if="row.due_amount > 0" class="text-caption text-grey-7">
            Due {{ row.due_amount.toFixed(2) }}
          </span>
        </template>
      </TfEntityListRow>
    </TfEntityListShell>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuery } from '@tanstack/vue-query';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfEntityListRow from 'src/components/ui/TfEntityListRow.vue';
import TfEntityListShell from 'src/components/ui/TfEntityListShell.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const authStore = useAuthStore();
const route = useRoute();
const router = useRouter();

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const billsQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.configApBills(tenantId.value)),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null) return [];
    return ppBillsRepository.listProxyPurchaseApBills(id);
  },
  enabled: computed(() => tenantId.value != null),
});

const rows = computed(() => billsQuery.data.value ?? []);

const statusLabel = (status: string) => status.replace(/_/g, ' ');

const openBill = (billId: number) => {
  const slug =
    typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  void router.push(billDetailRoute(billId, slug));
};
</script>