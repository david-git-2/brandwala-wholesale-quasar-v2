<template>
  <div class="pp-git-branch">
    <div v-if="detailQuery.isPending.value" class="pp-git-branch__item q-py-xs q-pl-xs">
      <q-skeleton type="text" width="55%" />
      <q-skeleton type="text" width="40%" />
    </div>

    <div v-else-if="detailQuery.isError.value" class="pp-git-branch__item text-caption text-negative q-py-xs q-pl-xs">
      Failed to load bills for {{ storeHost }}.
    </div>

    <div v-else-if="!filteredBills.length" class="pp-git-branch__item text-caption text-grey-6 q-py-xs q-pl-xs">
      No {{ statusFilter === 'all' ? '' : statusFilter }} bills for {{ storeHost }}.
    </div>

    <div
      v-for="bill in filteredBills"
      v-else
      :key="bill.bill_id"
      class="pp-git-branch__item"
    >
      <div
        class="pp-tree-grid pp-git-bill-row cursor-pointer"
        @click="openBillInNewTab(bill.bill_id)"
      >
        <div class="pp-tree-grid__label row items-center no-wrap q-gutter-x-xs min-w-0">
          <span
            class="pp-git-node pp-git-node--bill shrink-0"
            :class="`pp-git-node--${billNodeTone(bill)}`"
          />
          <span class="font-mono text-weight-medium">
            {{ bill.invoice_no || `Bill #${bill.bill_id}` }}
          </span>
          <span
            class="pp-status-pill shrink-0"
            :class="`pp-status-pill--${billNodeTone(bill)}`"
          >
            {{ billLabel(bill) }}
          </span>
          <span class="text-caption text-grey-6 ellipsis">
            {{ billSubtitle(bill) }}
          </span>
        </div>

        <div class="pp-tree-grid__num font-mono text-weight-medium">
          {{ fmtNum(bill.total_amount) }}
        </div>
        <div class="pp-tree-grid__num font-mono text-positive">
          {{ fmtNum(bill.paid_amount) }}
        </div>
        <div
          class="pp-tree-grid__num font-mono"
          :class="bill.due_amount > 0 ? 'text-negative text-weight-medium' : 'text-grey-6'"
        >
          {{ fmtNum(bill.due_amount) }}
        </div>
        <div class="pp-tree-grid__action">
          <q-btn
            flat
            round
            dense
            size="xs"
            icon="ph ph-arrow-square-out"
            class="pp-row-hover-action"
            aria-label="Open bill in new tab"
            @click.stop="openBillInNewTab(bill.bill_id)"
          >
            <q-tooltip>Open bill in new tab</q-tooltip>
          </q-btn>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useRouter } from 'vue-router';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import {
  ppBillsRepository,
  type PpStoreReportBill,
} from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';

export type StoreBillStatusFilter = 'all' | 'due' | 'paid' | 'draft';

const props = withDefaults(
  defineProps<{
    tenantId: number;
    storeHost: string;
    currencyCode: string;
    statusFilter?: StoreBillStatusFilter;
  }>(),
  {
    statusFilter: 'all',
  },
);

const router = useRouter();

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
    if (props.statusFilter === 'draft') return bill.status === 'draft';
    if (props.statusFilter === 'due') return bill.status !== 'draft' && bill.due_amount > 0;
    if (props.statusFilter === 'paid') return bill.status !== 'draft' && bill.due_amount <= 0;
    return true;
  }),
);

const billNodeTone = (bill: PpStoreReportBill): 'draft' | 'paid' | 'due' => {
  if (bill.status === 'draft') return 'draft';
  if (bill.due_amount <= 0 || bill.status === 'paid') return 'paid';
  return 'due';
};

const billLabel = (bill: PpStoreReportBill) => {
  if (bill.status === 'draft') return 'Draft';
  if (bill.due_amount <= 0 || bill.status === 'paid') return 'Paid';
  return 'Due';
};

const billSubtitle = (bill: PpStoreReportBill) => {
  const parts: string[] = [];
  const rawDate = bill.invoice_date ?? bill.created_at?.slice(0, 10);
  if (rawDate) parts.push(rawDate);
  if (bill.supplier_name) parts.push(bill.supplier_name);
  parts.push(`${bill.line_count} ${bill.line_count === 1 ? 'item' : 'items'}`);
  return parts.join(' · ');
};

const fmtNum = (val: number) =>
  Number(val ?? 0).toLocaleString('en-US', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });

const openBillInNewTab = (billId: number) => {
  const resolved = router.resolve(billDetailRoute(billId));
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};
</script>

<style scoped>
.pp-git-branch {
  position: relative;
  padding-left: 28px;
  padding-bottom: 4px;
}

.pp-git-branch__item {
  position: relative;
}

.pp-git-branch__item::before {
  content: '';
  position: absolute;
  left: -15px;
  top: 0;
  bottom: 0;
  border-left: 2px solid #93c5fd;
}

.pp-git-branch__item:last-child::before {
  bottom: auto;
  height: 17px;
}

.pp-git-branch__item::after {
  content: '';
  position: absolute;
  left: -15px;
  top: 17px;
  width: 13px;
  border-top: 2px solid #93c5fd;
}

:global(body.body--dark) .pp-git-branch__item::before,
:global(body.body--dark) .pp-git-branch__item::after {
  border-color: #1d4ed8;
}

.pp-git-bill-row {
  min-height: 34px;
  padding: 4px 8px 4px 4px;
  font-size: 13px;
  border-radius: 5px;
  transition: background-color 0.12s ease;
}

.pp-git-bill-row:hover {
  background: #f8fafc;
}

:global(body.body--dark) .pp-git-bill-row:hover {
  background: #1e293b;
}

.pp-git-bill-row:hover :deep(.pp-row-hover-action) {
  opacity: 1;
}

.pp-git-node--bill {
  width: 10px;
  height: 10px;
  border-radius: 50%;
  display: inline-block;
}

.pp-git-node--paid {
  background: #16a34a;
}

.pp-git-node--due {
  background: #dc2626;
}

.pp-git-node--draft {
  background: #d97706;
}

.pp-status-pill {
  font-size: 10.5px;
  font-weight: 600;
  padding: 1px 7px;
  border-radius: 999px;
  line-height: 1.4;
}

.pp-status-pill--paid {
  background: #dcfce7;
  color: #15803d;
}

.pp-status-pill--due {
  background: #fee2e2;
  color: #b91c1c;
}

.pp-status-pill--draft {
  background: #fef3c7;
  color: #b45309;
}

:global(body.body--dark) .pp-status-pill--paid {
  background: #14532d;
  color: #86efac;
}

:global(body.body--dark) .pp-status-pill--due {
  background: #7f1d1d;
  color: #fca5a5;
}

:global(body.body--dark) .pp-status-pill--draft {
  background: #78350f;
  color: #fcd34d;
}
</style>
