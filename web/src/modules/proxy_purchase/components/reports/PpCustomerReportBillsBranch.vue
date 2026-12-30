<template>
  <div class="pp-git-branch">
    <div v-if="detailQuery.isPending.value" class="pp-git-branch__item q-py-xs q-pl-xs">
      <q-skeleton type="text" width="55%" />
      <q-skeleton type="text" width="40%" />
    </div>

    <div
      v-else-if="detailQuery.isError.value"
      class="pp-git-branch__item text-caption text-negative q-py-xs q-pl-xs"
    >
      Failed to load AR bills for {{ customerName }}.
    </div>

    <div
      v-else-if="!sortedBills.length"
      class="pp-git-branch__item text-caption pp-muted q-py-xs q-pl-xs"
    >
      No {{ statusFilter === 'all' ? '' : statusFilter }} AR bills for {{ customerName }}.
    </div>

    <div
      v-for="bill in sortedBills"
      v-else
      :key="bill.bill_id"
      class="pp-git-branch__item"
    >
      <div
        class="pp-tree-grid pp-git-bill-row cursor-pointer"
        @click="openBillInNewTab(bill.bill_id)"
      >
        <div class="pp-tree-grid__label row items-center no-wrap q-gutter-x-sm min-w-0">
          <span
            class="pp-git-node pp-git-node--bill shrink-0"
            :class="`pp-git-node--${billTone(bill)}`"
          />
          <span class="font-mono text-weight-medium pp-nowrap shrink-0">
            {{ bill.invoice_no || `Bill #${bill.bill_id}` }}
          </span>
          <TfStatusBadge :status="bill.status" :label="billStatusLabel(bill)" class="shrink-0" />
        </div>

        <div class="pp-tree-grid__meta row items-center no-wrap q-gutter-x-xs min-w-0">
          <span v-if="bill.kind === 'proxy_purchase_ar_cargo'" class="pp-pill shrink-0">
            Cargo
          </span>
          <span
            v-else-if="bill.kind === 'proxy_purchase_ar_store_charges'"
            class="pp-pill shrink-0"
          >
            Store fees
          </span>
          <span v-if="bill.store_host" class="text-body2 text-weight-medium ellipsis">
            {{ bill.store_host }}
          </span>
          <span v-if="bill.invoice_date" class="text-caption pp-muted pp-nowrap shrink-0">
            · {{ fmtShortDate(bill.invoice_date) }}
          </span>
        </div>

        <div class="pp-tree-grid__num font-mono text-weight-medium">
          <span>{{ fmtNum(bill.total_amount) }}</span>
          <span v-if="bill.extras_amount > 0" class="pp-extras-hint">
            +{{ fmtNum(bill.extras_amount) }}
            <q-tooltip>Items {{ fmtNum(bill.items_amount) }} + Store fees {{ fmtNum(bill.extras_amount) }}</q-tooltip>
          </span>
        </div>

        <div
          class="pp-tree-grid__num font-mono"
          :class="bill.paid_amount > 0 ? 'text-positive text-weight-medium' : 'pp-muted-faint'"
        >
          {{ bill.paid_amount > 0 ? fmtNum(bill.paid_amount) : '—' }}
        </div>

        <div
          class="pp-tree-grid__num font-mono"
          :class="bill.status !== 'draft' && bill.due_amount > 0 ? 'text-negative text-weight-bold' : 'pp-muted-faint'"
        >
          {{ bill.status !== 'draft' && bill.due_amount > 0 ? fmtNum(bill.due_amount) : '—' }}
        </div>

        <div class="pp-tree-grid__action">
          <TfBtn
            variant="icon"
            size="sm"
            icon="ph ph-arrow-square-out"
            class="pp-row-hover-action"
            aria-label="Open bill in new tab"
            @click.stop="openBillInNewTab(bill.bill_id)"
          >
            <q-tooltip>Open bill in new tab</q-tooltip>
          </TfBtn>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import {
  ppBillsRepository,
  type PpCustomerReportBill,
} from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';

export type CustomerBillStatusFilter = 'all' | 'due' | 'paid' | 'draft';

const props = withDefaults(
  defineProps<{
    tenantId: number;
    customerGroupId: number | null;
    customerName: string;
    currencyCode: string;
    statusFilter?: CustomerBillStatusFilter;
    search?: string;
  }>(),
  {
    statusFilter: 'all',
    search: '',
  },
);

const router = useRouter();

const detailQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.customerReportDetail(
      props.tenantId,
      props.customerGroupId,
      props.currencyCode,
    ),
  ),
  queryFn: () =>
    ppBillsRepository.getCustomerReportDetail(
      props.tenantId,
      props.customerGroupId,
      props.currencyCode,
    ),
  enabled: computed(() => props.tenantId > 0),
});

const billPriority = (bill: PpCustomerReportBill): number => {
  if (bill.status !== 'draft' && bill.due_amount > 0) return 0;
  if (bill.status === 'draft') return 1;
  return 2;
};

const sortedBills = computed(() => {
  const bills = detailQuery.data.value ?? [];
  const q = props.search.trim().toLowerCase();
  const customerMatches =
    !q ||
    props.customerName.toLowerCase().includes(q) ||
    props.currencyCode.toLowerCase().includes(q);

  const filtered = bills.filter((bill) => {
    if (props.statusFilter === 'draft' && bill.status !== 'draft') return false;
    if (props.statusFilter === 'due' && (bill.status === 'draft' || bill.due_amount <= 0)) {
      return false;
    }
    if (props.statusFilter === 'paid' && (bill.status === 'draft' || bill.due_amount > 0)) {
      return false;
    }
    if (customerMatches || !q) return true;
    return (
      (bill.invoice_no ?? '').toLowerCase().includes(q) ||
      (bill.store_host ?? '').toLowerCase().includes(q) ||
      bill.kind.toLowerCase().includes(q)
    );
  });

  return [...filtered].sort((a, b) => {
    const pDiff = billPriority(a) - billPriority(b);
    if (pDiff !== 0) return pDiff;
    const dateCmp = (b.invoice_date ?? '').localeCompare(a.invoice_date ?? '');
    if (dateCmp !== 0) return dateCmp;
    return b.bill_id - a.bill_id;
  });
});

const billTone = (bill: PpCustomerReportBill): 'draft' | 'paid' | 'due' => {
  if (bill.status === 'draft') return 'draft';
  if (bill.due_amount <= 0) return 'paid';
  return 'due';
};

const billStatusLabel = (bill: PpCustomerReportBill): string => {
  if (bill.status === 'draft') return 'Draft';
  if (bill.due_amount <= 0) return 'Paid';
  if (bill.paid_amount > 0) return 'Partial';
  return 'Due';
};

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

const fmtShortDate = (iso: string): string => {
  const parts = iso.split('-');
  if (parts.length !== 3) return iso;
  const m = Number(parts[1]);
  const d = Number(parts[2]);
  const monthLabel = MONTHS[m - 1];
  if (!monthLabel || Number.isNaN(d)) return iso;
  return `${monthLabel} ${d}`;
};

const fmtNum = (val: number): string =>
  val.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

const openBillInNewTab = (billId: number) => {
  const resolved = router.resolve(billDetailRoute(billId));
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};
</script>
