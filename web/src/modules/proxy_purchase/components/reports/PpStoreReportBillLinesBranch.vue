<template>
  <div class="pp-git-branch pp-git-branch--nested">
    <!-- Loading / Error -->
    <div v-if="linesQuery.isPending.value" class="pp-git-branch__item pp-git-line-row text-caption text-grey-6">
      <span class="pp-git-leaf-dot" />
      <q-skeleton type="text" width="220px" />
    </div>

    <div v-else-if="linesQuery.isError.value" class="pp-git-branch__item pp-git-line-row text-caption text-negative">
      <span class="pp-git-leaf-dot pp-git-leaf-dot--error" />
      Failed to load bill lines.
    </div>

    <template v-else>
      <!-- Bill lines -->
      <div
        v-for="ln in lines"
        :key="ln.id"
        class="pp-git-branch__item pp-tree-grid pp-git-line-row"
      >
        <div class="pp-tree-grid__label row items-center no-wrap q-gutter-x-xs min-w-0">
          <span class="pp-git-leaf-dot shrink-0" :class="`pp-git-leaf-dot--${lineKindTone(ln)}`" />
          <span class="pp-kind-pill shrink-0" :class="`pp-kind-pill--${lineKindTone(ln)}`">
            {{ lineKindLabel(ln) }}
          </span>
          <span class="pp-line-desc">{{ ln.name_snapshot }}</span>
          <span class="text-caption text-grey-6 font-mono shrink-0">
            {{ ln.quantity }} × {{ fmtNum(unitPrice(ln)) }}
          </span>
        </div>

        <div class="pp-tree-grid__num font-mono text-weight-medium">
          {{ fmtNum(ln.line_total_amount) }}
        </div>
        <div class="pp-tree-grid__num" />
        <div class="pp-tree-grid__num" />
        <div class="pp-tree-grid__action" />
      </div>

      <div v-if="!lines.length" class="pp-git-branch__item pp-git-line-row text-caption text-grey-6">
        <span class="pp-git-leaf-dot" />
        No bill lines found.
      </div>

      <!-- Summary breakdown & Open bill leaf -->
      <div class="pp-git-branch__item pp-git-line-footer row items-center justify-between q-gutter-x-sm wrap">
        <div class="row items-center q-gutter-x-sm text-caption text-grey-6 min-w-0 wrap">
          <span class="pp-git-leaf-dot shrink-0" />
          <span>Items <strong class="font-mono">{{ fmtNum(bill.items_amount) }}</strong></span>
          <span v-if="bill.shipping_amount > 0">
            · Shipping <strong class="font-mono">{{ fmtNum(bill.shipping_amount) }}</strong>
          </span>
          <span v-if="bill.tax_amount > 0">
            · Tax <strong class="font-mono">{{ fmtNum(bill.tax_amount) }}</strong>
          </span>
          <span v-if="bill.other_amount > 0">
            · Other <strong class="font-mono">{{ fmtNum(bill.other_amount) }}</strong>
          </span>
          <span v-if="bill.note" class="text-italic ellipsis">· "{{ bill.note }}"</span>
        </div>

        <q-btn
          flat
          dense
          no-caps
          size="xs"
          color="primary"
          icon="ph ph-arrow-square-out"
          label="Open full bill"
          @click.stop="openBill"
        />
      </div>
    </template>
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

const lineKindTone = (ln: BillLineDisplayRow): 'item' | 'shipping' | 'tax' | 'other' => {
  const metaKind = typeof ln.line_meta?.kind === 'string' ? ln.line_meta.kind : '';
  if (metaKind === 'store_shipping_fee') return 'shipping';
  if (metaKind === 'store_tax_fee') return 'tax';
  if (metaKind === 'store_other_fee' || ln.line_kind === 'fee' || ln.line_kind === 'service') {
    return 'other';
  }
  return 'item';
};

const openBill = () => {
  void router.push(billDetailRoute(props.bill.bill_id));
};
</script>

<style scoped>
.pp-git-branch--nested {
  position: relative;
  padding-left: 34px;
  padding-bottom: 4px;
}

.pp-git-branch__item {
  position: relative;
}

.pp-git-branch__item::before {
  content: '';
  position: absolute;
  left: -18px;
  top: 0;
  bottom: 0;
  border-left: 2px solid rgba(100, 116, 139, 0.35);
}

.pp-git-branch__item:last-child::before {
  bottom: auto;
  height: 15px;
}

.pp-git-branch__item::after {
  content: '';
  position: absolute;
  left: -18px;
  top: 15px;
  width: 14px;
  border-top: 2px solid rgba(100, 116, 139, 0.35);
}

.pp-git-line-row {
  min-height: 28px;
  padding: 3px 8px 3px 2px;
  font-size: 12.5px;
  border-radius: 4px;
}

.pp-git-line-row:hover {
  background: rgba(100, 116, 139, 0.08);
}

.pp-git-line-footer {
  min-height: 28px;
  padding: 3px 8px 3px 2px;
}

.pp-git-leaf-dot {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: #64748b;
  display: inline-block;
}

.pp-git-leaf-dot--item {
  background: #3b82f6;
}

.pp-git-leaf-dot--shipping {
  background: #0d9488;
}

.pp-git-leaf-dot--tax {
  background: #d97706;
}

.pp-git-leaf-dot--other {
  background: #8b5cf6;
}

.pp-git-leaf-dot--error {
  background: var(--q-negative);
}

.pp-kind-pill {
  font-size: 10px;
  font-weight: 600;
  text-transform: uppercase;
  letter-spacing: 0.03em;
  padding: 1px 6px;
  border-radius: 4px;
}

.pp-kind-pill--item {
  background: rgba(59, 130, 246, 0.12);
  color: #2563eb;
}

.pp-kind-pill--shipping {
  background: rgba(13, 148, 136, 0.12);
  color: #0f766e;
}

.pp-kind-pill--tax {
  background: rgba(217, 119, 6, 0.14);
  color: #b45309;
}

.pp-kind-pill--other {
  background: rgba(139, 92, 246, 0.12);
  color: #6d28d9;
}

:global(body.body--dark) .pp-kind-pill--item {
  color: #93c5fd;
}

:global(body.body--dark) .pp-kind-pill--shipping {
  color: #5eead4;
}

:global(body.body--dark) .pp-kind-pill--tax {
  color: #fcd34d;
}

:global(body.body--dark) .pp-kind-pill--other {
  color: #c4b5fd;
}

.pp-line-desc {
  white-space: normal;
  word-break: break-word;
}
</style>
