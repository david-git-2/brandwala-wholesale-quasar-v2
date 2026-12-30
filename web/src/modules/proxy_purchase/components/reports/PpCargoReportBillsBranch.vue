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
      Failed to load bills for {{ cargoPartnerName }}.
    </div>

    <div
      v-else-if="!filteredBills.length"
      class="pp-git-branch__item text-caption pp-muted q-py-xs q-pl-xs"
    >
      No {{ statusFilter === 'all' ? '' : statusFilter }} bills for {{ cargoPartnerName }}.
    </div>

    <div
      v-for="bill in filteredBills"
      v-else
      :key="bill.ap_bill_id"
      class="pp-git-branch__item"
    >
      <div
        class="pp-tree-grid pp-git-bill-row cursor-pointer"
        @click="openBillInNewTab(bill.ap_bill_id)"
      >
        <div class="pp-tree-grid__label row items-center no-wrap q-gutter-x-xs min-w-0">
          <span
            class="pp-git-node pp-git-node--bill shrink-0"
            :class="`pp-git-node--${billTone(bill)}`"
          />
          <span class="font-mono text-weight-medium shrink-0">
            {{ bill.invoice_no || `Bill #${bill.ap_bill_id}` }}
          </span>
          <TfStatusBadge :status="bill.status" :label="billStatusLabel(bill)" />
          <span v-if="bill.cargo_invoice_no" class="pp-pill shrink-0">
            {{ bill.cargo_invoice_no }}
          </span>
          <span class="text-caption pp-muted ellipsis">
            {{ billSubtitle(bill) }}
          </span>
        </div>

        <div class="pp-tree-grid__num font-mono pp-muted">
          {{ fmtNum(bill.weight_kg) }}
        </div>
        <div class="pp-tree-grid__num font-mono text-weight-medium">
          {{ fmtNum(bill.total_amount) }}
        </div>
        <div class="pp-tree-grid__num font-mono text-positive">
          {{ fmtNum(bill.paid_amount) }}
        </div>
        <div
          class="pp-tree-grid__num font-mono"
          :class="bill.due_amount > 0 ? 'text-negative text-weight-medium' : 'pp-muted'"
        >
          {{ fmtNum(bill.due_amount) }}
        </div>
        <div class="pp-tree-grid__action">
          <TfBtn
            variant="icon"
            size="sm"
            icon="ph ph-arrow-square-out"
            class="pp-row-hover-action"
            aria-label="Open bill in new tab"
            @click.stop="openBillInNewTab(bill.ap_bill_id)"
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
  type PpCargoReportDetailBill,
} from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';

export type CargoBillStatusFilter = 'all' | 'due' | 'paid' | 'draft';

const props = withDefaults(
  defineProps<{
    tenantId: number;
    cargoGroupId: number | null;
    cargoPartnerName: string;
    currencyCode: string;
    statusFilter?: CargoBillStatusFilter;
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
    ppPurchaseQueryKeys.cargoReportDetail(props.tenantId, props.cargoGroupId, props.currencyCode),
  ),
  queryFn: () =>
    ppBillsRepository.getCargoReportDetail(props.tenantId, props.cargoGroupId, props.currencyCode),
  enabled: computed(() => props.tenantId > 0),
});

const filteredBills = computed(() => {
  const bills = detailQuery.data.value ?? [];
  const q = props.search.trim().toLowerCase();
  const partnerMatches =
    !q ||
    props.cargoPartnerName.toLowerCase().includes(q) ||
    props.currencyCode.toLowerCase().includes(q);

  return bills.filter((bill) => {
    if (props.statusFilter === 'draft' && bill.status !== 'draft') return false;
    if (props.statusFilter === 'due' && (bill.status === 'draft' || bill.due_amount <= 0)) return false;
    if (props.statusFilter === 'paid' && (bill.status === 'draft' || bill.due_amount > 0)) return false;
    if (partnerMatches || !q) return true;
    return (
      (bill.invoice_no ?? '').toLowerCase().includes(q) ||
      (bill.cargo_invoice_no ?? '').toLowerCase().includes(q) ||
      (bill.shipment_code ?? '').toLowerCase().includes(q) ||
      (bill.shipment_name ?? '').toLowerCase().includes(q)
    );
  });
});

const billTone = (bill: PpCargoReportDetailBill): 'draft' | 'paid' | 'due' => {
  if (bill.status === 'draft') return 'draft';
  if (bill.due_amount <= 0) return 'paid';
  return 'due';
};

const billStatusLabel = (bill: PpCargoReportDetailBill): string => {
  if (bill.status === 'draft') return 'Draft';
  if (bill.due_amount <= 0) return 'Paid';
  if (bill.paid_amount > 0) return 'Partial';
  return 'Due';
};

const billSubtitle = (bill: PpCargoReportDetailBill): string => {
  const parts = [bill.shipment_code, bill.shipment_name, bill.invoice_date].filter(Boolean);
  return parts.join(' · ') || '—';
};

const fmtNum = (val: number): string =>
  val.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

const openBillInNewTab = (billId: number) => {
  const resolved = router.resolve(billDetailRoute(billId));
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};
</script>
