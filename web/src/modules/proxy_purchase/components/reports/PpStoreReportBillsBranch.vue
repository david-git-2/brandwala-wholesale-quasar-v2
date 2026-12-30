<template>
  <div class="pp-tree-branch q-mt-xs q-mb-xs">
    <!-- Filter header as first branch controls -->
    <div class="pp-tree-branch__controls row items-center justify-between q-gutter-xs wrap q-mb-xs">
      <div class="row items-center q-gutter-xs">
        <span class="text-caption text-grey-7">
          Bills ({{ filteredBills.length }} of {{ bills.length }})
        </span>
        <q-btn
          v-if="filteredBills.length"
          flat
          dense
          no-caps
          size="xs"
          color="primary"
          :label="allBillsExpanded ? 'Collapse bills' : 'Expand all bills'"
          @click="toggleAllBills"
        />
      </div>

      <q-btn-toggle
        v-model="statusFilter"
        dense
        no-caps
        unelevated
        size="xs"
        toggle-color="primary"
        color="grey-3"
        text-color="dark"
        :options="[
          { label: 'All', value: 'all' },
          { label: 'Due', value: 'due' },
          { label: 'Paid', value: 'paid' },
          { label: 'Draft', value: 'draft' },
        ]"
        aria-label="Filter store bills by status"
      />
    </div>

    <div v-if="detailQuery.isPending.value" class="pp-tree-branch__item q-py-xs">
      <q-skeleton type="rect" height="34px" class="q-mb-xs" />
      <q-skeleton type="rect" height="34px" />
    </div>

    <div v-else-if="detailQuery.isError.value" class="pp-tree-branch__item text-caption text-negative q-py-xs">
      Failed to load bills for {{ storeHost }}.
    </div>

    <div v-else-if="!filteredBills.length" class="pp-tree-branch__item text-caption text-grey-7 q-py-xs">
      No bills match the current filter.
    </div>

    <div
      v-for="bill in filteredBills"
      v-else
      :key="bill.bill_id"
      class="pp-tree-branch__item"
    >
      <div
        class="pp-tree-bill-row row items-center justify-between q-gutter-x-sm wrap cursor-pointer"
        @click="toggleBill(bill.bill_id)"
      >
        <div class="row items-center q-gutter-x-xs wrap min-w-0">
          <q-btn
            size="xs"
            flat
            round
            dense
            :icon="isBillExpanded(bill.bill_id) ? 'ph ph-caret-down' : 'ph ph-caret-right'"
            :aria-label="isBillExpanded(bill.bill_id) ? 'Collapse bill details' : 'Expand bill details'"
            @click.stop="toggleBill(bill.bill_id)"
          />

          <span class="font-mono text-weight-medium text-body2">
            {{ bill.invoice_no || `Bill #${bill.bill_id}` }}
          </span>

          <span class="text-caption text-grey-7">
            {{ billDate(bill) }}
          </span>

          <span v-if="bill.supplier_name" class="text-caption text-weight-medium ellipsis" style="max-width: 180px">
            {{ bill.supplier_name }}
          </span>

          <TfStatusBadge :status="billStatusBadge(bill)" :label="bill.status" />

          <q-badge outline color="grey-7" :label="`${bill.line_count} lines`" class="font-mono" />
        </div>

        <div class="row items-center q-gutter-x-md text-caption font-mono no-wrap">
          <span class="text-grey-7">
            Items {{ fmtNum(bill.items_amount) }}
          </span>
          <span v-if="bill.extras_amount > 0" class="text-grey-7">
            Extras {{ fmtNum(bill.extras_amount) }}
          </span>
          <span class="text-weight-medium">
            Total {{ fmtCcy(bill.currency_code, bill.total_amount) }}
          </span>
          <span class="text-positive">
            Paid {{ fmtNum(bill.paid_amount) }}
          </span>
          <span :class="bill.due_amount > 0 ? 'text-negative text-weight-medium' : 'text-grey-7'">
            Due {{ fmtNum(bill.due_amount) }}
          </span>
          <q-btn
            flat
            round
            dense
            size="xs"
            icon="ph ph-arrow-square-out"
            aria-label="Open bill page"
            @click.stop="openBill(bill.bill_id)"
          >
            <q-tooltip>Open bill</q-tooltip>
          </q-btn>
        </div>
      </div>

      <PpStoreReportBillLinesBranch
        v-if="isBillExpanded(bill.bill_id)"
        :bill="bill"
      />
    </div>
  </div>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed, ref } from 'vue';
import { useRouter } from 'vue-router';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import {
  ppBillsRepository,
  type PpStoreReportBill,
} from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';
import PpStoreReportBillLinesBranch from './PpStoreReportBillLinesBranch.vue';

type BillStatusFilter = 'all' | 'due' | 'paid' | 'draft';

const props = defineProps<{
  tenantId: number;
  storeHost: string;
  currencyCode: string;
}>();

const router = useRouter();
const statusFilter = ref<BillStatusFilter>('all');
const expandedBillIds = ref<Record<number, boolean>>({});

const detailQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.storeReportDetail(props.tenantId, props.storeHost),
  ),
  queryFn: () => ppBillsRepository.getStoreReportDetail(props.tenantId, props.storeHost),
  enabled: computed(() => props.tenantId > 0 && Boolean(props.storeHost)),
});

const bills = computed(() =>
  (detailQuery.data.value?.bills ?? []).filter(
    (b) => b.currency_code === props.currencyCode,
  ),
);

const filteredBills = computed(() =>
  bills.value.filter((bill) => {
    if (statusFilter.value === 'draft') return bill.status === 'draft';
    if (statusFilter.value === 'due') return bill.status !== 'draft' && bill.due_amount > 0;
    if (statusFilter.value === 'paid') return bill.status !== 'draft' && bill.due_amount <= 0;
    return true;
  }),
);

const isBillExpanded = (billId: number) => Boolean(expandedBillIds.value[billId]);

const allBillsExpanded = computed(
  () =>
    filteredBills.value.length > 0 &&
    filteredBills.value.every((b) => Boolean(expandedBillIds.value[b.bill_id])),
);

const toggleBill = (billId: number) => {
  expandedBillIds.value = {
    ...expandedBillIds.value,
    [billId]: !expandedBillIds.value[billId],
  };
};

const toggleAllBills = () => {
  const next = !allBillsExpanded.value;
  const updated: Record<number, boolean> = { ...expandedBillIds.value };
  for (const bill of filteredBills.value) {
    updated[bill.bill_id] = next;
  }
  expandedBillIds.value = updated;
};

const billDate = (bill: PpStoreReportBill) =>
  bill.invoice_date ?? bill.created_at?.slice(0, 10) ?? '—';

const billStatusBadge = (bill: PpStoreReportBill) => {
  if (bill.status === 'draft') return 'draft';
  if (bill.due_amount <= 0 || bill.status === 'paid') return 'completed';
  if (bill.paid_amount > 0) return 'pending';
  return 'warning';
};

const fmtNum = (val: number) =>
  Number(val ?? 0).toLocaleString('en-US', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });

const fmtCcy = (ccy: string, val: number) => `${ccy} ${fmtNum(val)}`;

const openBill = (billId: number) => {
  void router.push(billDetailRoute(billId));
};
</script>

<style scoped>
.pp-tree-branch {
  position: relative;
  padding-left: 24px;
}

.pp-tree-branch__controls {
  padding-left: 2px;
}

.pp-tree-branch__item {
  position: relative;
  padding-top: 4px;
  padding-bottom: 4px;
}

.pp-tree-branch__item::before {
  content: '';
  position: absolute;
  left: -15px;
  top: 0;
  bottom: 0;
  border-left: 1.5px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.35));
}

.pp-tree-branch__item:last-child::before {
  bottom: auto;
  height: 22px;
}

.pp-tree-branch__item::after {
  content: '';
  position: absolute;
  left: -15px;
  top: 22px;
  width: 14px;
  border-top: 1.5px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.35));
}

.pp-tree-bill-row {
  padding: 6px 10px;
  border: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.25));
  border-radius: 6px;
  transition: background-color 0.15s ease;
}

.pp-tree-bill-row:hover {
  background: var(--tf-disabled-bg, rgba(128, 128, 128, 0.08));
}
</style>
