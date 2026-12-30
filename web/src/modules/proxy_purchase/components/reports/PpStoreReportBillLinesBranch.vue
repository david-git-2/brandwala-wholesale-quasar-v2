<template>
  <div class="pp-tree-branch q-mt-xs q-mb-xs">
    <!-- Bill summary / meta branch node -->
    <div class="pp-tree-branch__item q-pb-xs">
      <div class="pp-tree-detail-meta row items-center justify-between q-gutter-xs wrap">
        <div class="row items-center q-gutter-x-sm wrap text-caption text-grey-7">
          <span>Items: <strong class="font-mono">{{ fmtCcy(bill.currency_code, bill.items_amount) }}</strong></span>
          <span v-if="bill.shipping_amount > 0">
            · Shipping: <strong class="font-mono">{{ fmtCcy(bill.currency_code, bill.shipping_amount) }}</strong>
          </span>
          <span v-if="bill.tax_amount > 0">
            · Tax: <strong class="font-mono">{{ fmtCcy(bill.currency_code, bill.tax_amount) }}</strong>
          </span>
          <span v-if="bill.other_amount > 0">
            · Other: <strong class="font-mono">{{ fmtCcy(bill.currency_code, bill.other_amount) }}</strong>
          </span>
          <span v-if="bill.note" class="text-italic">· "{{ bill.note }}"</span>
        </div>

        <q-btn
          flat
          dense
          no-caps
          size="xs"
          color="primary"
          icon="ph ph-arrow-square-out"
          label="Open Bill"
          @click.stop="openBill"
        />
      </div>
    </div>

    <div v-if="linesQuery.isPending.value" class="pp-tree-branch__item q-py-xs">
      <q-skeleton type="text" width="60%" />
      <q-skeleton type="text" width="45%" />
    </div>

    <div v-else-if="linesQuery.isError.value" class="pp-tree-branch__item text-caption text-negative q-py-xs">
      Failed to load bill lines.
    </div>

    <div v-else-if="!lines.length" class="pp-tree-branch__item text-caption text-grey-7 q-py-xs">
      No bill lines found.
    </div>

    <div
      v-for="ln in lines"
      v-else
      :key="ln.id"
      class="pp-tree-branch__item"
    >
      <div class="pp-tree-line-row row items-center justify-between q-gutter-x-sm wrap">
        <div class="row items-center q-gutter-x-xs min-w-0 col-grow">
          <q-badge outline color="grey-7" :label="lineKindLabel(ln)" class="shrink-0" />
          <span class="text-body2 pp-tree-line-row__desc">{{ ln.name_snapshot }}</span>
        </div>

        <div class="row items-center q-gutter-x-md text-caption font-mono no-wrap shrink-0">
          <span class="text-grey-7">Qty {{ ln.quantity }}</span>
          <span class="text-grey-7">× {{ fmtCcy(ln.currency_code, unitPrice(ln)) }}</span>
          <span class="text-weight-medium">{{ fmtCcy(ln.currency_code, ln.line_total_amount) }}</span>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useRouter } from 'vue-router';
import {
  listBillLinesForInvoice,
  type BillLineDisplayRow,
} from 'src/modules/finance/submodules/bills_pays/repositories/billLinesRepository';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import type { PpStoreReportBill } from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';

const props = defineProps<{
  bill: PpStoreReportBill;
}>();

const router = useRouter();

const linesQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.storeReportBillLines(props.bill.bill_id)),
  queryFn: () => listBillLinesForInvoice(props.bill.bill_id),
  enabled: computed(() => props.bill.bill_id > 0),
});

const lines = computed(() => linesQuery.data.value ?? []);

const fmtNum = (val: number) =>
  Number(val ?? 0).toLocaleString('en-US', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });

const fmtCcy = (ccy: string, val: number) => `${ccy} ${fmtNum(val)}`;

const unitPrice = (ln: BillLineDisplayRow) => {
  if (ln.sell_price_amount && ln.sell_price_amount > 0) return ln.sell_price_amount;
  if (ln.quantity > 0) return ln.line_total_amount / ln.quantity;
  return ln.line_total_amount;
};

const lineKindLabel = (ln: BillLineDisplayRow) => {
  const metaKind = typeof ln.line_meta?.kind === 'string' ? ln.line_meta.kind : '';
  if (metaKind === 'store_shipping_fee') return 'Shipping';
  if (metaKind === 'store_tax_fee') return 'Tax';
  if (metaKind === 'store_other_fee') return 'Other';
  if (ln.line_kind === 'service') return 'Service';
  if (ln.line_kind === 'fee') return 'Fee';
  return 'Item';
};

const openBill = () => {
  void router.push(billDetailRoute(props.bill.bill_id));
};
</script>

<style scoped>
.pp-tree-branch {
  position: relative;
  padding-left: 22px;
}

.pp-tree-branch__item {
  position: relative;
  padding-top: 3px;
  padding-bottom: 3px;
}

.pp-tree-branch__item::before {
  content: '';
  position: absolute;
  left: -14px;
  top: 0;
  bottom: 0;
  border-left: 1.5px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.35));
}

.pp-tree-branch__item:last-child::before {
  bottom: auto;
  height: 18px;
}

.pp-tree-branch__item::after {
  content: '';
  position: absolute;
  left: -14px;
  top: 18px;
  width: 12px;
  border-top: 1.5px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.35));
}

.pp-tree-detail-meta {
  padding: 4px 8px;
  border-radius: 6px;
  background: var(--tf-disabled-bg, rgba(128, 128, 128, 0.06));
}

.pp-tree-line-row {
  padding: 5px 8px;
  border: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.2));
  border-radius: 6px;
}

.pp-tree-line-row__desc {
  white-space: normal;
  word-break: break-word;
}
</style>
