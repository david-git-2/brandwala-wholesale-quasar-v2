<script setup lang="ts">
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useQuery, useQueryClient } from '@tanstack/vue-query';
import SmartImage from 'src/components/SmartImage.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import PbcBillStockDialog from '../components/PbcBillStockDialog.vue';
import { productBasedCostingRepository } from '../repositories/productBasedCostingRepository';
import {
  shopOrderRepository,
  type CatalogBillStockQtysResult,
} from 'src/modules/shop_order/repositories/shopOrderRepository';
import { qtyOnBillForPbcItem } from '../utils/pbcBillKernelLines';
import { usePbcFileBills } from '../composables/usePbcFileBills';
import { productBasedCostingQueryKeys } from '../shared/queryKeys/productBasedCostingQueryKeys';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { usePageBreadcrumbs } from 'src/composables/useBreadcrumbs';
import { pbcFileSellCurrencyCode } from '../utils/pbcFileCurrencies';
import type { ProductBasedCostingItem } from '../types';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const fileId = computed(() => Number(route.params.id || 0));
const billId = computed(() => Number(route.query.bill || 0));
const deskTenantId = computed(() => authStore.tenantId ?? null);
const booksTenantId = computed(
  () => authStore.selectedTenant?.parent_id ?? authStore.tenantId ?? null,
);

const bundleQuery = useQuery({
  queryKey: computed(() => ['productBasedCosting', 'createBillBundle', fileId.value]),
  queryFn: () =>
    productBasedCostingRepository.getProductBasedCostingFileDetailsBundle(fileId.value, {
      limit: 500,
    }),
  enabled: computed(() => fileId.value > 0),
});

const file = computed(() => bundleQuery.data.value?.file ?? null);
const items = computed(() => bundleQuery.data.value?.items.data ?? []);

const sellCurrencyCode = computed(() =>
  pbcFileSellCurrencyCode(file.value ?? {}),
);

const billLinesQuery = useQuery({
  queryKey: computed(() => productBasedCostingQueryKeys.billLines(billId.value)),
  queryFn: () => shopOrderRepository.loadCatalogDraftBillLineRows(billId.value),
  enabled: computed(() => billId.value > 0),
});

const billLines = computed(() => billLinesQuery.data.value ?? []);

const billSettlementQuery = useQuery({
  queryKey: computed(() => ['productBasedCosting', 'billSettlement', deskTenantId.value, billId.value]),
  queryFn: () =>
    shopOrderRepository.getCatalogDraftBillSettlement(deskTenantId.value!, billId.value),
  enabled: computed(() => billId.value > 0 && deskTenantId.value != null),
});

const billInvoiceStatus = computed(
  () => billSettlementQuery.data.value?.invoice_status ?? null,
);

const isBillIssued = computed(() => billInvoiceStatus.value === 'issued');

const isDraftBill = computed(() => {
  const status = billInvoiceStatus.value;
  return status === 'draft' || status === 'proforma_generated';
});

const fileBillsQuery = usePbcFileBills({
  tenantId: booksTenantId,
  fileId,
  enabled: computed(() => booksTenantId.value != null && fileId.value > 0),
});

const billInvoiceNo = computed(() => {
  const row = fileBillsQuery.bills.value.find((b) => b.id === billId.value);
  return row?.invoice_no?.trim() || null;
});

const pageTitle = computed(() => {
  if (billId.value <= 0) {
    return t('product_based_costing.create_bill_page_title', 'Create bill');
  }
  if (billInvoiceNo.value) return billInvoiceNo.value;
  return fileBillsQuery.isLoading.value
    ? '…'
    : t('shop_admin.catalog_bill_draft', 'Draft bill');
});

const breadcrumbItems = computed(() => [
  {
    label: t('product_based_costing.title', 'Product costing'),
    to: { name: 'product-based-costing-page' },
  },
  {
    label: file.value?.name?.trim() || `PBC-${fileId.value}`,
    to: { name: 'product-based-costing-file-details-page', params: { id: String(fileId.value) } },
  },
  { label: pageTitle.value },
]);
usePageBreadcrumbs(() => breadcrumbItems.value);

type TableRow = {
  item: ProductBasedCostingItem;
  sl: number;
  confirmedQty: number;
  picked: number;
  canPick: boolean;
};

const tableRows = computed((): TableRow[] =>
  items.value.map((item, index) => {
    const confirmedQty = Math.max(0, Math.trunc(Number(item.confirmed_quantity ?? 0)));
    const offer = Number(item.offer_price ?? 0);
    const productId = Number(item.product_id ?? 0);
    const canPick = productId > 0 && Number.isFinite(offer) && offer >= 0;
    return {
      item,
      sl: index + 1,
      confirmedQty,
      picked: qtyOnBillForPbcItem(billLines.value, item.id),
      canPick,
    };
  }),
);

const pickDialogOpen = ref(false);
const pickTargetItem = ref<ProductBasedCostingItem | null>(null);

const pickDialogQuantities = computed(() => {
  const item = pickTargetItem.value;
  if (!item) return { neededQuantity: 0, onThisBill: 0 };
  const row = tableRows.value.find((r) => r.item.id === item.id);
  return {
    neededQuantity: row?.confirmedQty ?? 0,
    onThisBill: row?.picked ?? qtyOnBillForPbcItem(billLines.value, item.id),
  };
});

const onPbcBillStockUpdated = (payload?: CatalogBillStockQtysResult) => {
  if (payload && billId.value > 0) {
    queryClient.setQueryData(productBasedCostingQueryKeys.billLines(billId.value), payload.catalogLines);
    return;
  }
  if (billId.value > 0) {
    void queryClient.invalidateQueries({
      queryKey: productBasedCostingQueryKeys.billLines(billId.value),
      refetchType: 'none',
    });
    void billLinesQuery.refetch();
  }
  if (booksTenantId.value != null && fileId.value > 0) {
    void queryClient.invalidateQueries({
      queryKey: productBasedCostingQueryKeys.billsForFile(booksTenantId.value, fileId.value),
      refetchType: 'none',
    });
  }
};

const openPick = (row: TableRow) => {
  if (!isDraftBill.value || billId.value <= 0 || !row.canPick) return;
  pickTargetItem.value = row.item;
  pickDialogOpen.value = true;
};

const columns = [
  { name: 'sl', label: 'SL', field: 'sl', align: 'center' as const },
  { name: 'name', label: 'Product', field: 'name', align: 'left' as const },
  {
    name: 'confirmedQty',
    label: t('product_based_costing.confirmed_qty', 'Confirmed qty'),
    field: 'confirmedQty',
    align: 'center' as const,
  },
  {
    name: 'picked',
    label: t('shop_admin.catalog_bill_on_this_bill', 'This bill'),
    field: 'picked',
    align: 'center' as const,
  },
  { name: 'actions', label: '', field: 'actions', align: 'right' as const },
];
</script>

<template>
  <q-page class="q-px-md q-pb-md q-pt-xs column no-wrap">
    <div
      v-if="bundleQuery.isPending.value"
      class="row justify-center q-pa-xl col"
    >
      <q-spinner color="primary" size="32px" />
    </div>

    <div v-else-if="!file" class="text-center q-pa-xl text-grey-7 col">
      File not found.
    </div>

    <div v-else-if="billId <= 0" class="q-pa-md text-grey-7">
      {{ $t('shop_admin.catalog_bill_pick_requires_draft', 'Open a draft bill from the Bills tab first.') }}
    </div>

    <div v-else class="column col no-wrap q-gutter-y-sm">
      <div class="shrink-0 row items-center justify-between wrap q-gutter-sm">
        <div>
          <div class="text-h6 text-weight-bold font-mono">{{ pageTitle }}</div>
          <p class="text-caption text-grey-7 q-ma-none">
            {{ file.name }} · PBC-{{ fileId }}
          </p>
        </div>
        <div class="row items-center q-gutter-x-sm">
          <q-btn
            flat
            no-caps
            color="primary"
            icon="ph ph-receipt"
            :label="$t('shop_admin.catalog_open_bill_detail', 'Open bill')"
            @click="router.push(billDetailRoute(billId, authStore.tenantSlug || undefined))"
          />
        </div>
      </div>

      <q-banner
        v-if="isBillIssued"
        dense
        rounded
        class="shrink-0 bg-grey-2 text-grey-9"
      >
        {{
          $t(
            'shop_admin.catalog_bill_issued_read_only',
            'This bill is issued. Line quantities cannot be changed here.',
          )
        }}
      </q-banner>

      <div class="col min-height-0">
        <q-table
          :rows="tableRows"
          :columns="columns"
          :row-key="(row: TableRow) => row.item.id"
          flat
          bordered
          dense
          :pagination="{ rowsPerPage: 0 }"
          hide-pagination
          class="sticky-header-table"
        >
          <template #body-cell-name="props">
            <q-td :props="props">
              <div class="row items-center no-wrap q-gutter-x-sm">
                <SmartImage
                  v-if="props.row.item.image"
                  :src="props.row.item.image"
                  width="40px"
                  height="40px"
                  class="rounded-borders"
                />
                <span class="ellipsis">{{ props.row.item.name }}</span>
              </div>
            </q-td>
          </template>
          <template #body-cell-actions="props">
            <q-td :props="props">
              <TfBtn
                v-if="isDraftBill"
                variant="tertiary"
                size="sm"
                :label="$t('product_based_costing.pick_stock', 'Pick stock')"
                :disable="!props.row.canPick"
                @click="openPick(props.row)"
              >
                <q-tooltip v-if="!props.row.canPick" :delay="400">
                  {{ $t('product_based_costing.no_product_for_pick') }}
                </q-tooltip>
              </TfBtn>
            </q-td>
          </template>
        </q-table>
      </div>
    </div>

    <PbcBillStockDialog
      v-model="pickDialogOpen"
      :costing-item="pickTargetItem"
      :desk-tenant-id="deskTenantId"
      :bill-id="billId"
      :books-tenant-id="booksTenantId"
      :bill-lines="billLines"
      :currency-code="sellCurrencyCode"
      :needed-quantity="pickDialogQuantities.neededQuantity"
      :on-this-bill-quantity="pickDialogQuantities.onThisBill"
      :read-only="!isDraftBill"
      @updated="onPbcBillStockUpdated"
    />
  </q-page>
</template>

<style scoped>
.min-height-0 {
  min-height: 0;
}
</style>