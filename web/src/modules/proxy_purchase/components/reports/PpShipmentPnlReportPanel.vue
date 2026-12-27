<template>
  <div class="column no-wrap full-width full-height shipment-list-panel">
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <q-input
        v-model="search"
        dense
        outlined
        clearable
        debounce="250"
        placeholder="Search shipment code, name, or cargo invoice..."
        style="min-width: 240px"
      >
        <template #prepend>
          <q-icon name="ph ph-magnifying-glass" />
        </template>
      </q-input>

      <TfDrawerSectionTabs
        v-model="statusFilter"
        :tabs="statusTabs"
        aria-label="Shipment status filter"
      />
    </div>

    <TfSkeletonRows v-if="shipmentsQuery.isPending.value" :rows="6" :cols="1" />

    <TfEmptyState
      v-else-if="!shipments.length"
      title="No shipments found"
      message="Create shipments in Proxy Purchase to see them listed here."
      icon="ph ph-package"
    />

    <div v-else class="col min-h-0 overflow-auto">
      <q-infinite-scroll
        :offset="120"
        :disable="!shipmentsQuery.hasNextPage.value || shipmentsQuery.isFetchingNextPage.value"
        @load="onLoadMore"
      >
        <TfEntityListShell>
          <TfEntityListRow
            v-for="s in shipments"
            :key="s.id"
            clickable
            show-chevron
            @click="openShipmentReport(s.id)"
          >
            <template #title>
              <span class="text-weight-medium">{{ s.shipment_code }}</span>
              <span class="text-grey-7 q-ml-xs">— {{ s.name }}</span>
            </template>
            <template #meta>
              <span v-if="s.total_weight_kg != null">{{ s.total_weight_kg.toFixed(2) }} kg</span>
              <span v-else>Weight —</span>
              <span v-if="s.cargo_bill_total_amount != null">
                · AP Cargo: {{ `${s.cargo_bill_currency_code ?? ''} ${s.cargo_bill_total_amount.toFixed(2)}`.trim() }}
              </span>
              <span v-else> · AP Cargo —</span>
            </template>
            <template #aside>
              <TfStatusBadge
                :status="statusBadge(s.status)"
                :label="STATUS_LABELS[s.status] ?? s.status"
              />
            </template>
          </TfEntityListRow>
        </TfEntityListShell>

        <template #loading>
          <div class="row justify-center q-py-sm">
            <q-spinner-dots color="primary" size="24px" />
          </div>
        </template>
      </q-infinite-scroll>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useRouter } from 'vue-router';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfEntityListRow from 'src/components/ui/TfEntityListRow.vue';
import TfEntityListShell from 'src/components/ui/TfEntityListShell.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { usePpShipmentsInfiniteQuery } from '../../composables/usePpShipmentsQuery';
import type { PpShipmentStatus, PpShipmentStatusFilter } from '../../types/ppShipment';

const STATUS_LABELS: Record<PpShipmentStatus, string> = {
  draft: 'Draft',
  cargo_warehouse: 'Cargo Warehouse',
  in_flight: 'In Flight',
  local_warehouse: 'Local Warehouse',
  cancelled: 'Cancelled',
};

const statusBadge = (status: PpShipmentStatus): string => {
  if (status === 'local_warehouse') return 'completed';
  if (status === 'cancelled') return 'cancelled';
  if (status === 'in_flight') return 'info';
  if (status === 'cargo_warehouse') return 'pending';
  return 'draft';
};

const search = ref('');
const statusFilter = ref<PpShipmentStatusFilter>('all');

const statusTabs: { value: PpShipmentStatusFilter; label: string }[] = [
  { value: 'all', label: 'All' },
  { value: 'draft', label: 'Draft' },
  { value: 'cargo_warehouse', label: 'Cargo Warehouse' },
  { value: 'in_flight', label: 'In Flight' },
  { value: 'local_warehouse', label: 'Local Warehouse' },
  { value: 'cancelled', label: 'Cancelled' },
];

const router = useRouter();

const openShipmentReport = (shipmentId: number) => {
  void router.push({
    name: 'proxy-purchase-shipment-pnl-report-page',
    params: { shipmentId: String(shipmentId) },
  });
};

const shipmentsQuery = usePpShipmentsInfiniteQuery(search, statusFilter);
const shipments = computed(() => shipmentsQuery.items.value);

const onLoadMore = async (_index: number, done: (stop?: boolean) => void) => {
  if (!shipmentsQuery.hasNextPage.value) {
    done(true);
    return;
  }
  try {
    await shipmentsQuery.fetchNextPage();
  } finally {
    done(!shipmentsQuery.hasNextPage.value);
  }
};
</script>

<style scoped>
.shipment-list-panel {
  gap: 10px;
  min-width: 0;
  min-height: 0;
}
</style>
