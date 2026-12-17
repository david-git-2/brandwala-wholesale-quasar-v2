<template>
  <div v-if="enabled" class="pbc-bills-panel column q-gutter-y-sm">
    <div class="text-subtitle2 text-weight-bold text-grey-9 row items-center q-gutter-x-xs">
      <q-icon name="ph ph-receipt" size="18px" color="primary" />
      <span>{{ $t('product_based_costing.bills_tab', 'Bills') }}</span>
    </div>
    <div class="row items-center justify-between q-mb-xs gap-sm wrap">
      <p class="text-caption text-grey-7 q-ma-none col">
        {{ $t('product_based_costing.bills_hint', 'Sales invoices linked to this costing file.') }}
      </p>
      <q-btn
        dense
        no-caps
        unelevated
        color="primary"
        icon="ph ph-plus"
        :label="$t('shop_admin.catalog_create_bill', 'Create bill')"
        class="shrink-0"
        :loading="creatingBill"
        :disable="creatingBill || !canCreateBill"
        @click="emit('create-bill')"
      >
        <q-tooltip v-if="!canCreateBill" :delay="400">
          {{ $t('product_based_costing.bills_need_profile', 'Set a billing profile on this file first.') }}
        </q-tooltip>
      </q-btn>
    </div>

    <q-spinner-dots
      v-if="isLoading && bills.length === 0"
      size="18px"
      color="primary"
      class="self-center q-py-sm"
    />

    <div v-if="!isLoading && bills.length === 0" class="text-caption text-grey-6 q-py-xs">
      {{ $t('product_based_costing.bills_empty', 'No bills yet for this file.') }}
    </div>

    <div v-if="bills.length" class="column q-gutter-y-xs full-width">
      <button
        v-for="bill in bills"
        :key="bill.id"
        type="button"
        class="pbc-bills-panel__row row items-center justify-between no-wrap q-gutter-x-sm"
        @click="emit('open-bill', bill)"
      >
        <div class="col min-width-0">
          <div class="row items-center no-wrap q-gutter-x-xs">
            <span class="font-mono text-caption text-weight-bold ellipsis">{{ bill.invoice_no }}</span>
            <q-badge
              v-if="channelLabel(bill)"
              dense
              :color="channelTone(bill)?.color ?? 'grey-2'"
              :text-color="channelTone(bill)?.textColor ?? 'grey-9'"
              class="text-weight-medium"
              :label="channelLabel(bill)!"
            />
          </div>
        </div>
        <div class="column items-end shrink-0 q-gutter-y-xs">
          <span class="text-caption text-weight-bold">{{ formatAmountBdt(bill.total_amount) }}</span>
          <span class="pbc-bills-panel__status text-caption">{{ statusLabel(bill) }}</span>
        </div>
        <q-icon name="ph ph-caret-right" size="14px" color="grey-6" class="shrink-0" />
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import type { GlobalInvoiceRow } from 'src/modules/finance/submodules/bills_pays/types/invoice';
import {
  invoiceChannelLabel,
  invoiceChannelTone,
  invoiceListStatusLabel,
} from 'src/modules/finance/submodules/bills_pays/utils/invoiceListDisplay';
import { formatAmountBdt } from 'src/utils/currency';
import type { ShopOrderBillListItem } from 'src/modules/shop_order/types/shopOrderBillList';
import { usePbcFileBills } from '../composables/usePbcFileBills';

const props = defineProps<{
  tenantId: number | null;
  fileId: number;
  enabled?: boolean;
  canCreateBill?: boolean;
  creatingBill?: boolean;
}>();

const emit = defineEmits<{
  (e: 'open-bill', bill: ShopOrderBillListItem): void;
  (e: 'create-bill'): void;
}>();

const creatingBill = computed(() => props.creatingBill === true);
const canCreateBill = computed(() => props.canCreateBill === true);

const enabled = computed(
  () => (props.enabled ?? true) && props.tenantId != null && props.fileId > 0,
);

const { bills, isLoading } = usePbcFileBills({
  tenantId: computed(() => props.tenantId),
  fileId: computed(() => props.fileId),
  enabled,
});

const asInvoiceRow = (bill: ShopOrderBillListItem) => bill as unknown as GlobalInvoiceRow;

const channelLabel = (bill: ShopOrderBillListItem) => invoiceChannelLabel(asInvoiceRow(bill));
const channelTone = (bill: ShopOrderBillListItem) => invoiceChannelTone(asInvoiceRow(bill));
const statusLabel = (bill: ShopOrderBillListItem) => invoiceListStatusLabel(asInvoiceRow(bill));
</script>

<style scoped>
.pbc-bills-panel__row {
  width: 100%;
  margin: 0;
  padding: 8px 10px;
  border: 1px solid rgba(0, 0, 0, 0.08);
  border-radius: 8px;
  background: #fff;
  cursor: pointer;
  text-align: left;
}

.pbc-bills-panel__row:hover {
  background: #f5f5f5;
}

.pbc-bills-panel__status {
  color: rgba(0, 0, 0, 0.54);
}
</style>