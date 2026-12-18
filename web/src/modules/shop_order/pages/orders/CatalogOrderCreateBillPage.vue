<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuery, useQueryClient } from '@tanstack/vue-query';
import { useI18n } from 'vue-i18n';
import SmartImage from 'src/components/SmartImage.vue';
import TfDrawerSectionTabs, {
  type TfDrawerSectionTab,
} from 'src/components/ui/TfDrawerSectionTabs.vue';
import CatalogOrderBillStockDialog from '../../components/CatalogOrderBillStockDialog.vue';
import CatalogOrderBillChargesSheet from '../../components/CatalogOrderBillChargesSheet.vue';
import {
  shopOrderRepository,
  type CatalogBillStockQtysResult,
} from '../../repositories/shopOrderRepository';
import { qtyOnBillForOrderItem } from '../../utils/catalogBillKernelLines';
import { useShopOrderBillItemCoverage } from '../../composables/useShopOrderBillItemCoverage';
import { useShopOrderBills } from '../../composables/useShopOrderBills';
import { shopOrderQueryKeys } from '../../shared/queryKeys/shopOrderQueryKeys';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { usePageBreadcrumbs } from 'src/composables/useBreadcrumbs';
import { catalogOrderCustomerQuantity } from '../../utils/catalogOrderStatus';
import type { ShopOrderItem } from '../../types';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import {
  showErrorNotification,
  showSuccessNotification,
  parseSupabaseError,
  requestConfirmation,
} from 'src/utils/appFeedback';
import type { Database } from 'src/types/database.types';

type BillSettlementKind = Database['public']['Enums']['bill_settlement_kind'];

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const orderId = computed(() => Number(route.params.id || 0));
const billId = computed(() => Number(route.query.bill || 0));
const deskTenantId = computed(() => authStore.tenantId ?? null);
const booksTenantId = computed(
  () => authStore.selectedTenant?.parent_id ?? authStore.tenantId ?? null,
);

const billLinesQuery = useQuery({
  queryKey: computed(() => ['shopOrder', 'catalogBillLines', billId.value]),
  queryFn: () => shopOrderRepository.loadCatalogDraftBillLineRows(billId.value),
  enabled: computed(() => billId.value > 0),
});

const billLines = computed(() => billLinesQuery.data.value ?? []);

const settlementKind = ref<BillSettlementKind>('take');
const settlementHydrating = ref(false);
const settlementSaving = ref(false);
const deleteBillLoading = ref(false);

const billSettlementQuery = useQuery({
  queryKey: computed(() => ['shopOrder', 'catalogBillSettlement', deskTenantId.value, billId.value]),
  queryFn: () =>
    shopOrderRepository.getCatalogDraftBillSettlement(deskTenantId.value!, billId.value),
  enabled: computed(() => billId.value > 0 && deskTenantId.value != null),
  staleTime: 0,
  refetchOnMount: 'always',
});

const billInvoiceStatus = computed(
  () => billSettlementQuery.data.value?.invoice_status ?? null,
);

const isBillIssued = computed(() => billInvoiceStatus.value === 'issued');

const isDraftBill = computed(() => {
  const status = billInvoiceStatus.value;
  return status === 'draft' || status === 'proforma_generated';
});

const settlementKindLabel = computed(() =>
  settlementKind.value === 'condition'
    ? t('shop_admin.catalog_bill_condition', 'Condition')
    : t('shop_admin.catalog_bill_take', 'Take'),
);

watch(
  () => billSettlementQuery.data.value?.settlement_kind,
  (kind) => {
    if (kind == null) return;
    settlementHydrating.value = true;
    settlementKind.value = kind;
    queueMicrotask(() => {
      settlementHydrating.value = false;
    });
  },
);

const orderQuery = useQuery({
  queryKey: computed(() => ['shopOrder', 'createBill', deskTenantId.value, orderId.value]),
  queryFn: () =>
    shopOrderRepository.getShopOrderById(deskTenantId.value!, orderId.value, { itemsLimit: 500 }),
  enabled: computed(() => deskTenantId.value != null && orderId.value > 0),
});

const order = computed(() => orderQuery.data.value?.order ?? null);
const items = computed(() => orderQuery.data.value?.items ?? []);

const coverageQuery = useShopOrderBillItemCoverage({
  tenantId: deskTenantId,
  orderId,
  enabled: computed(
    () =>
      order.value?.shop_type_snapshot === 'vendor_catalog' && deskTenantId.value != null,
  ),
});

const orderBillsQuery = useShopOrderBills({
  tenantId: booksTenantId,
  orderId,
  enabled: computed(() => booksTenantId.value != null && orderId.value > 0),
});

const billInvoiceNo = computed(() => {
  const row = orderBillsQuery.bills.value.find((b) => b.id === billId.value);
  const no = row?.invoice_no?.trim();
  return no || null;
});

const pickDialogOpen = ref(false);
const chargesSheetOpen = ref(false);
const pickTargetItem = ref<ShopOrderItem | null>(null);
const selectedItemIds = ref<number[]>([]);
const bulkBusy = ref(false);
const bulkPickConfirmOpen = ref(false);
const bulkClearConfirmOpen = ref(false);
const bulkPickReportOpen = ref(false);
const bulkPickPendingCount = ref(0);
const bulkClearPendingCount = ref(0);
const pendingBulkPickOrderItemIds = ref<number[]>([]);
const pendingBulkClearOrderItemIds = ref<number[]>([]);

type BulkPickReportRow = {
  orderItemId: number;
  label: string;
  pickedDelta: number;
  shortRemaining: number | null;
};

const bulkPickReportAdded = ref<BulkPickReportRow[]>([]);
const bulkPickReportShort = ref<BulkPickReportRow[]>([]);
const bulkPickReportNoChange = ref<BulkPickReportRow[]>([]);

type CreateBillTableRow = {
  item: ShopOrderItem;
  sl: number;
  customerQty: number;
  onBills: number;
  remaining: number;
  picked: number;
};

const pickDialogQuantities = computed(() => {
  const item = pickTargetItem.value;
  if (!item) {
    return { neededQuantity: 0, onThisBill: 0 };
  }
  const row = tableRows.value.find((r) => r.item.id === item.id);
  const neededQuantity = row?.customerQty ?? catalogOrderCustomerQuantity(item);
  const onThisBill = row?.picked ?? qtyOnBillForOrderItem(billLines.value, item.id);
  return { neededQuantity, onThisBill };
});

type BillItemFilter = 'all' | 'picked' | 'fulfilled' | 'remaining';
const rowFilter = ref<BillItemFilter>('all');

const tableRows = computed(() =>
  items.value.map((item, index) => {
    const cov = coverageQuery.coverageByItemId.value.get(item.id);
    const customerQty = catalogOrderCustomerQuantity(item);
    const onBills = cov?.billed_quantity ?? 0;
    const remaining = Math.max(customerQty - onBills, 0);
    const picked = qtyOnBillForOrderItem(billLines.value, item.id);
    return {
      item,
      sl: index + 1,
      customerQty,
      onBills,
      remaining,
      picked,
    };
  }),
);

const filterCounts = computed(() => {
  let picked = 0;
  let fulfilled = 0;
  let remaining = 0;
  for (const r of tableRows.value) {
    if (r.picked > 0) picked += 1;
    if (r.remaining <= 0) fulfilled += 1;
    else remaining += 1;
  }
  return {
    all: tableRows.value.length,
    picked,
    fulfilled,
    remaining,
  };
});

const settlementTabs = computed<TfDrawerSectionTab[]>(() => [
  {
    name: 'take',
    label: t('shop_admin.catalog_bill_take', 'Take'),
    icon: 'ph ph-arrow-circle-down',
    activeColor: 'positive',
    disable: settlementSaving.value,
  },
  {
    name: 'condition',
    label: t('shop_admin.catalog_bill_condition', 'Condition'),
    icon: 'ph ph-seal-check',
    activeColor: 'warning',
    disable: settlementSaving.value,
  },
]);

const filterTabs = computed<TfDrawerSectionTab[]>(() => [
  { name: 'all', label: 'All', count: filterCounts.value.all },
  { name: 'picked', label: 'Picked', count: filterCounts.value.picked },
  { name: 'fulfilled', label: 'Fulfilled', count: filterCounts.value.fulfilled },
  { name: 'remaining', label: 'Remaining', count: filterCounts.value.remaining },
]);

const filteredTableRows = computed(() => {
  const f = rowFilter.value;
  if (f === 'picked') return tableRows.value.filter((r) => r.picked > 0);
  if (f === 'fulfilled') return tableRows.value.filter((r) => r.remaining <= 0);
  if (f === 'remaining') return tableRows.value.filter((r) => r.remaining > 0);
  return tableRows.value;
});

const totalOnBill = computed(() => tableRows.value.reduce((s, r) => s + r.picked, 0));

const pickHint = computed(() => {
  if (billId.value <= 0) {
    return t(
      'shop_admin.catalog_bill_pick_requires_draft',
      'Open a draft bill from the order Bills tab first.',
    );
  }
  return t(
    'shop_admin.catalog_bill_pick_adds_line',
    'Update qty per shipment to add or change lines on this draft bill.',
  );
});

const selectColumn = {
  name: 'select',
  label: '',
  field: 'select',
  align: 'center' as const,
  headerClasses: 'catalog-create-bill-select-col',
  classes: 'catalog-create-bill-select-col',
};

const baseColumns = [
  {
    name: 'sl',
    label: 'SL',
    field: 'sl',
    align: 'center' as const,
    classes: 'catalog-create-bill-sl-col',
    headerClasses: 'catalog-create-bill-sl-col',
    style: 'width: 36px; min-width: 36px; max-width: 36px',
    headerStyle: 'width: 36px; min-width: 36px; max-width: 36px',
  },
  {
    name: 'image',
    label: '',
    field: 'image',
    align: 'center' as const,
    headerClasses: 'catalog-create-bill-image-col',
    classes: 'catalog-create-bill-image-col',
    headerStyle: 'width: 1in; min-width: 1in',
    style: 'width: 1in; min-width: 1in',
  },
  {
    name: 'name',
    label: 'Product',
    field: 'name',
    align: 'left' as const,
    classes: 'catalog-create-bill-name-col',
    headerClasses: 'catalog-create-bill-name-col',
  },
  {
    name: 'customerQty',
    label: t('shop_admin.catalog_bill_customer_qty', 'Customer qty'),
    field: 'customerQty',
    align: 'center' as const,
  },
  { name: 'on_bills', label: t('shop_admin.catalog_bill_on_bills', 'On bills'), field: 'onBills', align: 'center' as const },
  { name: 'remaining', label: t('shop_admin.catalog_bill_remaining', 'Remaining'), field: 'remaining', align: 'center' as const },
  {
    name: 'picked',
    label: t('shop_admin.catalog_bill_on_this_bill', 'This bill'),
    field: 'picked',
    align: 'center' as const,
  },
  { name: 'actions', label: '', field: 'actions', align: 'right' as const },
];

const columns = computed(() => {
  if (!isDraftBill.value) {
    return baseColumns.filter((col) => col.name !== 'actions');
  }
  return [selectColumn, ...baseColumns];
});

const selectableRows = computed(() =>
  filteredTableRows.value.filter((row) => row.remaining > 0 || row.picked > 0),
);

const pickableRows = computed(() => tableRows.value.filter((row) => row.remaining > 0));

const allSelectableSelected = computed(() => {
  const selectable = selectableRows.value;
  if (selectable.length === 0) return false;
  return selectable.every((row) => selectedItemIds.value.includes(row.item.id));
});

const selectedHasRemaining = computed(() =>
  tableRows.value.some(
    (row) => selectedItemIds.value.includes(row.item.id) && row.remaining > 0,
  ),
);

const selectedHasPickedOnBill = computed(() =>
  tableRows.value.some((row) => selectedItemIds.value.includes(row.item.id) && row.picked > 0),
);

const isRowSelected = (itemId: number) => selectedItemIds.value.includes(itemId);

const toggleRowSelected = (itemId: number, checked: boolean) => {
  if (checked) {
    if (!selectedItemIds.value.includes(itemId)) {
      selectedItemIds.value = [...selectedItemIds.value, itemId];
    }
    return;
  }
  selectedItemIds.value = selectedItemIds.value.filter((id) => id !== itemId);
};

const toggleSelectAllSelectable = (checked: boolean) => {
  if (!checked) {
    selectedItemIds.value = [];
    return;
  }
  selectedItemIds.value = selectableRows.value.map((row) => row.item.id);
};

const clearSelection = () => {
  selectedItemIds.value = [];
};

const pageTitle = computed(() => {
  if (billId.value <= 0) {
    return t('shop_admin.catalog_create_bill', 'Create bill');
  }
  if (billInvoiceNo.value) {
    return billInvoiceNo.value;
  }
  return orderBillsQuery.isLoading.value ? '…' : t('shop_admin.catalog_bill_draft', 'Draft bill');
});

const breadcrumbItems = computed(() => [
  { label: t('shop_admin.orders', 'Orders'), to: { name: 'app-shop-orders-page' } },
  {
    label: order.value?.order_no ?? `#${orderId.value}`,
    to: { name: 'app-shop-order-detail-page', params: { id: String(orderId.value) } },
  },
  { label: pageTitle.value },
]);
usePageBreadcrumbs(() => breadcrumbItems.value);

const invalidateAll = async () => {
  const booksId = booksTenantId.value;
  const deskId = deskTenantId.value;
  if (booksId != null && orderId.value > 0) {
    await queryClient.invalidateQueries({
      queryKey: shopOrderQueryKeys.billsForShopOrder(booksId, orderId.value),
    });
    await queryClient.invalidateQueries({
      queryKey: shopOrderQueryKeys.billItemCoverage(deskId ?? booksId, orderId.value),
    });
  }
  await coverageQuery.refetch();
  if (billId.value > 0) {
    await queryClient.invalidateQueries({
      queryKey: ['shopOrder', 'catalogBillLines', billId.value],
    });
  }
};

const refreshPickMeta = async () => {
  await invalidateAll();
  await billLinesQuery.refetch();
};

const openPick = (row: CreateBillTableRow) => {
  if (!isDraftBill.value || billId.value <= 0) return;
  if (row.remaining <= 0 && row.picked <= 0) return;
  pickTargetItem.value = row.item;
  pickDialogOpen.value = true;
};

const rowLabelForOrderItem = (orderItemId: number): string => {
  const row = tableRows.value.find((r) => r.item.id === orderItemId);
  return row?.item.name?.trim() || `#${orderItemId}`;
};

const buildBulkPickReport = (
  orderItemIds: number[],
  pickedBefore: Map<number, number>,
  shortfalls: Array<{ order_item_id: number; remaining: number }>,
) => {
  const shortById = new Map(shortfalls.map((sf) => [sf.order_item_id, sf.remaining]));
  const added: BulkPickReportRow[] = [];
  const short: BulkPickReportRow[] = [];
  const noChange: BulkPickReportRow[] = [];

  for (const orderItemId of orderItemIds) {
    const row = tableRows.value.find((r) => r.item.id === orderItemId);
    const pickedAfter = row?.picked ?? 0;
    const before = pickedBefore.get(orderItemId) ?? 0;
    const pickedDelta = pickedAfter - before;
    const shortRemaining = shortById.get(orderItemId) ?? null;
    const line: BulkPickReportRow = {
      orderItemId,
      label: rowLabelForOrderItem(orderItemId),
      pickedDelta,
      shortRemaining,
    };

    if (pickedDelta > 0) {
      added.push(line);
    }
    if (shortRemaining != null && shortRemaining > 0) {
      short.push(line);
    }
    if (pickedDelta <= 0 && (shortRemaining == null || shortRemaining <= 0)) {
      noChange.push(line);
    }
  }

  bulkPickReportAdded.value = added;
  bulkPickReportShort.value = short;
  bulkPickReportNoChange.value = noChange;
};

const onBulkPickStock = () => {
  if (!isDraftBill.value || deskTenantId.value == null || billId.value <= 0) return;

  const orderItemIds = tableRows.value
    .filter((row) => selectedItemIds.value.includes(row.item.id) && row.remaining > 0)
    .map((row) => row.item.id);

  if (orderItemIds.length === 0) {
    showErrorNotification(
      t('shop_admin.catalog_bulk_pick_none', 'Select lines with remaining quantity to pick.'),
    );
    return;
  }

  pendingBulkPickOrderItemIds.value = orderItemIds;
  bulkPickPendingCount.value = orderItemIds.length;
  bulkPickConfirmOpen.value = true;
};

const onConfirmBulkPick = async () => {
  const deskId = deskTenantId.value;
  const draftBillId = billId.value;
  const orderItemIds = [...pendingBulkPickOrderItemIds.value];
  if (!isDraftBill.value || deskId == null || draftBillId <= 0 || orderItemIds.length === 0) {
    bulkPickConfirmOpen.value = false;
    return;
  }

  const pickedBefore = new Map<number, number>();
  for (const id of orderItemIds) {
    const row = tableRows.value.find((r) => r.item.id === id);
    pickedBefore.set(id, row?.picked ?? 0);
  }

  bulkBusy.value = true;
  try {
    const res = await shopOrderRepository.bulkFifoPickCatalogDraftBill({
      deskTenantId: deskId,
      billId: draftBillId,
      orderItemIds,
    });
    await refreshPickMeta();
    await billLinesQuery.refetch();
    buildBulkPickReport(orderItemIds, pickedBefore, res.shortfalls ?? []);
    bulkPickConfirmOpen.value = false;
    clearSelection();
    bulkPickReportOpen.value = true;
  } catch (err) {
    showErrorNotification(parseSupabaseError(err, 'Bulk pick failed'));
    await refreshPickMeta();
  } finally {
    bulkBusy.value = false;
  }
};

const onBulkRemovePicked = () => {
  if (!isDraftBill.value || deskTenantId.value == null || billId.value <= 0) return;

  const orderItemIds = tableRows.value
    .filter((row) => selectedItemIds.value.includes(row.item.id) && row.picked > 0)
    .map((row) => row.item.id);

  if (orderItemIds.length === 0) {
    showErrorNotification(
      t(
        'shop_admin.catalog_bulk_remove_none',
        'Select lines with quantity on this bill to remove.',
      ),
    );
    return;
  }

  pendingBulkClearOrderItemIds.value = orderItemIds;
  bulkClearPendingCount.value = orderItemIds.length;
  bulkClearConfirmOpen.value = true;
};

const onConfirmBulkClear = async () => {
  const deskId = deskTenantId.value;
  const draftBillId = billId.value;
  const orderItemIds = [...pendingBulkClearOrderItemIds.value];
  if (!isDraftBill.value || deskId == null || draftBillId <= 0 || orderItemIds.length === 0) {
    bulkClearConfirmOpen.value = false;
    return;
  }

  bulkBusy.value = true;
  try {
    await shopOrderRepository.bulkClearCatalogDraftBillPicks({
      deskTenantId: deskId,
      billId: draftBillId,
      orderItemIds,
    });
    await refreshPickMeta();
    clearSelection();
    bulkClearConfirmOpen.value = false;
    showSuccessNotification(
      t('shop_admin.catalog_bulk_remove_done', 'Removed picked stock from this bill.'),
    );
  } catch (err) {
    showErrorNotification(parseSupabaseError(err, 'Remove picked stock failed'));
    await refreshPickMeta();
  } finally {
    bulkBusy.value = false;
  }
};

const onBillStockUpdated = (payload: CatalogBillStockQtysResult) => {
  if (billId.value > 0) {
    queryClient.setQueryData(['shopOrder', 'catalogBillLines', billId.value], payload.catalogLines);
  }
  const deskId = deskTenantId.value;
  if (deskId != null && orderId.value > 0) {
    queryClient.setQueryData(
      shopOrderQueryKeys.billItemCoverage(deskId, orderId.value),
      payload.coverage,
    );
  }
};

const canDeleteDraftBill = computed(
  () =>
    billId.value > 0 &&
    (billSettlementQuery.data.value?.invoice_status == null ||
      billSettlementQuery.data.value?.invoice_status === 'draft'),
);

const onDeleteDraftBill = async () => {
  if (billId.value <= 0) return;
  const confirmed = await requestConfirmation(
    t(
      'shop_admin.catalog_delete_draft_bill_confirm',
      'Delete this draft bill? Stock held for its lines will be released back to sellable.',
    ),
    t('shop_admin.catalog_delete_draft_bill', 'Delete draft bill'),
    t('common.delete', 'Delete'),
  );
  if (!confirmed) return;

  deleteBillLoading.value = true;
  try {
    await shopOrderRepository.deleteCatalogShopOrderDraftBill(billId.value);
    showSuccessNotification(
      t('shop_admin.catalog_delete_draft_bill_done', 'Draft bill deleted.'),
    );
    await invalidateAll();
    await router.push({
      name: 'app-shop-order-detail-page',
      params: { id: String(orderId.value) },
    });
  } catch (err) {
    showErrorNotification(parseSupabaseError(err, 'Failed to delete draft bill'));
  } finally {
    deleteBillLoading.value = false;
  }
};

const onSettlementKindChange = async (kind: BillSettlementKind) => {
  if (settlementHydrating.value) {
    settlementKind.value = kind;
    return;
  }
  const deskId = deskTenantId.value;
  if (deskId == null || billId.value <= 0) return;

  const persisted = billSettlementQuery.data.value?.settlement_kind;
  if (persisted === kind) {
    settlementKind.value = kind;
    return;
  }

  const previous = settlementKind.value;
  settlementKind.value = kind;
  settlementSaving.value = true;
  try {
    const res = await shopOrderRepository.patchCatalogDraftBillSettlement(
      deskId,
      billId.value,
      kind,
    );
    if (!res.success) {
      throw new Error(res.error ?? 'Failed to update settlement');
    }
    queryClient.setQueryData(
      ['shopOrder', 'catalogBillSettlement', billId.value],
      (old: { settlement_kind: BillSettlementKind; invoice_status: string | null } | undefined) => ({
        settlement_kind: res.settlement_kind ?? kind,
        invoice_status: old?.invoice_status ?? 'draft',
      }),
    );
  } catch (err) {
    settlementKind.value = previous;
    showErrorNotification(parseSupabaseError(err, 'Failed to update settlement'));
  } finally {
    settlementSaving.value = false;
  }
};

watch(order, (o) => {
  if (o && o.shop_type_snapshot !== 'vendor_catalog') {
    void router.replace({ name: 'app-shop-order-detail-page', params: { id: String(orderId.value) } });
  }
});

watch(
  () => tableRows.value.map((r) => `${r.item.id}:${r.remaining}:${r.picked}`).join('|'),
  () => {
    const selectableIds = new Set(selectableRows.value.map((r) => r.item.id));
    selectedItemIds.value = selectedItemIds.value.filter((id) => selectableIds.has(id));
  },
);
</script>

<template>
  <q-page class="catalog-create-bill-page q-px-md q-pb-md q-pt-xs column no-wrap">
    <div v-if="orderQuery.isLoading.value" class="row justify-center q-pa-xl">
      <q-spinner color="primary" size="32px" />
    </div>

    <template v-else-if="order && billId <= 0">
      <q-banner dense rounded class="bg-orange-1 text-orange-10">
        {{ pickHint }}
      </q-banner>
      <q-btn
        flat
        no-caps
        icon="ph ph-arrow-left"
        :label="$t('common.back', 'Back')"
        @click="router.push({ name: 'app-shop-order-detail-page', params: { id: String(orderId) } })"
      />
    </template>

    <div
      v-else-if="order && billId > 0 && billSettlementQuery.isPending.value"
      class="row justify-center q-pa-xl"
    >
      <q-spinner color="primary" size="32px" />
    </div>

    <div v-else-if="order" class="catalog-create-bill-body column col no-wrap q-gutter-y-xs">
      <div class="catalog-create-bill-chrome shrink-0 row items-center justify-between wrap q-gutter-sm">
        <div>
          <div class="text-h6 text-weight-bold font-mono">{{ pageTitle }}</div>
          <div class="text-caption text-grey-7">
            {{ order.order_no }} · {{ order.name }}
          </div>
        </div>
        <div class="row items-center q-gutter-x-sm">
          <TfBtn
            v-if="isDraftBill"
            variant="tertiary"
            icon="ph ph-plus-circle"
            :label="$t('shop_admin.catalog_bill_extra_charges', 'Additional charges')"
            @click="chargesSheetOpen = true"
          />
          <q-btn
            v-if="billId > 0"
            flat
            no-caps
            color="primary"
            icon="ph ph-receipt"
            :label="$t('shop_admin.catalog_open_bill_detail', 'Open bill')"
            @click="router.push(billDetailRoute(billId, authStore.tenantSlug || undefined))"
          />
          <q-btn
            v-if="canDeleteDraftBill"
            flat
            no-caps
            color="negative"
            icon="ph ph-trash"
            :label="$t('shop_admin.catalog_delete_draft_bill', 'Delete draft bill')"
            :loading="deleteBillLoading"
            :disable="deleteBillLoading"
            @click="onDeleteDraftBill"
          />
        </div>
      </div>

      <q-banner
        v-if="isBillIssued"
        dense
        rounded
        class="catalog-create-bill-chrome shrink-0 bg-grey-2 text-grey-9"
      >
        {{
          $t(
            'shop_admin.catalog_bill_issued_read_only',
            'This bill is issued. Line quantities and settlement cannot be changed here.',
          )
        }}
      </q-banner>

      <div class="catalog-create-bill-chrome shrink-0 row items-end justify-between wrap q-gutter-md">
        <div v-if="isBillIssued" class="column q-gutter-y-xs">
          <div class="text-caption text-weight-bold text-grey-8">
            {{ $t('shop_admin.catalog_bill_settlement', 'Settlement') }}
          </div>
          <div class="text-body1 text-weight-medium">{{ settlementKindLabel }}</div>
        </div>

        <div
          v-else-if="isDraftBill"
          class="compose-kind-group row items-center no-wrap q-gutter-x-sm"
        >
          <div class="column">
            <div class="text-caption text-weight-bold text-grey-8 q-mb-xs">
              {{ $t('shop_admin.catalog_bill_settlement', 'Settlement') }}
            </div>
            <TfDrawerSectionTabs
              :model-value="settlementKind"
              :tabs="settlementTabs"
              aria-label="Settlement"
              @update:model-value="(v) => onSettlementKindChange(String(v) as 'take' | 'condition')"
            />
          </div>
          <q-spinner v-if="settlementSaving" size="16px" color="primary" class="q-mt-lg" />
        </div>

        <div class="column">
          <div class="text-caption text-weight-bold text-grey-8 q-mb-xs">Filter</div>
          <TfDrawerSectionTabs
            v-model="rowFilter"
            :tabs="filterTabs"
            aria-label="Filter items"
            data-test="catalog-create-bill-filter"
          />
        </div>
      </div>

      <div
        v-if="isDraftBill && selectedItemIds.length > 0"
        class="catalog-create-bill-chrome shrink-0 catalog-create-bill-bulk-bar row items-center justify-between"
      >
        <div class="text-body2 text-weight-medium">
          {{
            t('shop_admin.catalog_bulk_pick_selected', {
              count: selectedItemIds.length,
            })
          }}
        </div>
        <div class="row items-center q-gutter-sm">
          <q-btn
            flat
            no-caps
            color="grey-8"
            :label="t('shop_admin.clear_selection', 'Clear selection')"
            :disable="bulkBusy"
            @click="clearSelection"
          />
          <q-btn
            flat
            no-caps
            color="negative"
            icon="ph ph-package"
            :label="t('shop_admin.catalog_bulk_remove_picked', 'Remove picked stock')"
            :disable="!selectedHasPickedOnBill || bulkBusy"
            @click="onBulkRemovePicked"
          />
          <q-btn
            unelevated
            no-caps
            color="primary"
            icon="ph ph-package"
            :label="t('shop_admin.catalog_bulk_pick_stock', 'Bulk pick stock')"
            :disable="!selectedHasRemaining || bulkBusy"
            @click="onBulkPickStock"
          />
        </div>
      </div>

      <div class="catalog-create-bill-table-wrap col column no-wrap min-height-0">
        <q-table
          flat
          bordered
          class="catalog-create-bill-table col"
          :rows="filteredTableRows"
          :row-key="(row) => row.item.id"
          :columns="columns"
          :loading="coverageQuery.isLoading.value || bulkBusy"
          hide-pagination
          :pagination="{ rowsPerPage: 0 }"
        >
        <template v-if="isDraftBill" #header-cell-select="props">
          <q-th :props="props" class="catalog-create-bill-select-col text-center">
            <q-checkbox
              dense
              size="xs"
              :model-value="allSelectableSelected"
              :disable="selectableRows.length === 0 || bulkBusy"
              color="primary"
              @update:model-value="toggleSelectAllSelectable"
            />
          </q-th>
        </template>
        <template v-if="isDraftBill" #body-cell-select="props">
          <q-td :props="props" class="catalog-create-bill-select-col text-center" @click.stop>
            <q-checkbox
              dense
              size="xs"
              :model-value="isRowSelected(props.row.item.id)"
              :disable="(props.row.remaining <= 0 && props.row.picked <= 0) || bulkBusy"
              color="primary"
              @update:model-value="(v: boolean) => toggleRowSelected(props.row.item.id, v)"
            />
          </q-td>
        </template>
        <template #body-cell-image="props">
          <q-td :props="props" class="catalog-create-bill-image-col text-center">
            <SmartImage
              :src="props.row.item.image_url || props.row.item.product_image_url || null"
              :alt="props.row.item.name || 'Product image'"
              img-class="catalog-create-bill-row-img"
              fallback-class="catalog-create-bill-row-img-placeholder"
            />
          </q-td>
        </template>
        <template #body-cell-name="props">
          <q-td :props="props">
            <div class="catalog-create-bill-name-text text-body2 text-weight-medium">
              {{ props.row.item.name }}
            </div>
          </q-td>
        </template>
        <template #body-cell-actions="props">
          <q-td v-if="isDraftBill" :props="props">
            <q-btn
              dense
              no-caps
              unelevated
              :color="props.row.picked > 0 ? 'negative' : 'primary'"
              :disable="(props.row.remaining <= 0 && props.row.picked <= 0) || billId <= 0"
              :label="
                props.row.picked > 0
                  ? $t('shop_admin.catalog_remove_stock', 'Remove stock')
                  : $t('shop_admin.catalog_pick_stock', 'Pick stock')
              "
              @click="openPick(props.row)"
            />
          </q-td>
        </template>
        </q-table>
      </div>

      <div v-if="isDraftBill" class="catalog-create-bill-chrome shrink-0 text-caption text-grey-7">
        {{ pickHint }}
      </div>
    </div>

    <CatalogOrderBillStockDialog
      v-if="isDraftBill"
      v-model="pickDialogOpen"
      :order-item="pickTargetItem"
      :order-id="orderId"
      :desk-tenant-id="deskTenantId"
      :bill-id="billId"
      :books-tenant-id="booksTenantId"
      :bill-lines="billLines"
      :needed-quantity="pickDialogQuantities.neededQuantity"
      :on-this-bill-quantity="pickDialogQuantities.onThisBill"
      @updated="onBillStockUpdated"
    />

    <CatalogOrderBillChargesSheet
      v-model="chargesSheetOpen"
      :books-tenant-id="booksTenantId"
      :bill-id="billId"
      :lines="billLines"
      @saved="refreshPickMeta"
    />

    <TfConfirmDialog
      v-model="bulkPickConfirmOpen"
      :title="t('shop_admin.catalog_bulk_pick_stock', 'Bulk pick stock')"
      :message="
        t(
          'shop_admin.catalog_bulk_pick_confirm_lead',
          { count: bulkPickPendingCount },
        )
      "
      success-confirm
      :confirm-label="t('shop_admin.catalog_bulk_pick_confirm_action', 'Pick stock')"
      :confirm-loading="bulkBusy"
      @confirm="onConfirmBulkPick"
    >
      <ul class="q-pl-md q-mb-none q-mt-sm catalog-bulk-confirm-list text-body2">
        <li>
          {{
            t(
              'shop_admin.catalog_bulk_pick_bullet_fifo',
              'Uses oldest sellable stock first (FIFO) for checked lines only.',
            )
          }}
        </li>
        <li>
          {{
            t(
              'shop_admin.catalog_bulk_pick_bullet_holds',
              'Creates or updates holds and draft bill lines on this bill.',
            )
          }}
        </li>
        <li>
          {{
            t(
              'shop_admin.catalog_bulk_pick_bullet_lots',
              'May split across multiple lots; partial pick if ATP is insufficient.',
            )
          }}
        </li>
        <li>
          {{
            t(
              'shop_admin.catalog_bulk_pick_bullet_no_issue',
              'Does not issue the bill.',
            )
          }}
        </li>
      </ul>
    </TfConfirmDialog>

    <TfConfirmDialog
      v-model="bulkClearConfirmOpen"
      :title="t('shop_admin.catalog_bulk_remove_picked', 'Remove picked stock')"
      :message="
        t(
          'shop_admin.catalog_bulk_clear_confirm_lead',
          { count: bulkClearPendingCount },
        )
      "
      destructive
      :confirm-label="t('common.remove', 'Remove')"
      :confirm-loading="bulkBusy"
      @confirm="onConfirmBulkClear"
    >
      <ul class="q-pl-md q-mb-none q-mt-sm catalog-bulk-confirm-list text-body2">
        <li>
          {{
            t(
              'shop_admin.catalog_bulk_clear_bullet_lines',
              'Applies to checked lines that have quantity on this bill.',
            )
          }}
        </li>
        <li>
          {{
            t(
              'shop_admin.catalog_bulk_clear_bullet_draft',
              'Removes draft bill stock lines for those order items.',
            )
          }}
        </li>
        <li>
          {{
            t(
              'shop_admin.catalog_bulk_clear_bullet_release',
              'Releases holds so stock becomes sellable again.',
            )
          }}
        </li>
        <li>
          {{
            t(
              'shop_admin.catalog_bulk_clear_bullet_keep_bill',
              'Does not delete the draft bill header.',
            )
          }}
        </li>
      </ul>
    </TfConfirmDialog>

    <q-dialog v-model="bulkPickReportOpen">
      <q-card flat bordered class="catalog-bulk-pick-report">
        <q-card-section>
          <div class="tf-confirm-dialog__title">
            {{ t('shop_admin.catalog_bulk_report_title', 'Bulk pick report') }}
          </div>
          <p class="q-mt-xs q-mb-none text-body2 text-grey-8">
            {{
              t(
                'shop_admin.catalog_bulk_report_lead',
                'Summary for the lines you selected.',
              )
            }}
          </p>

          <div v-if="bulkPickReportAdded.length > 0" class="q-mt-md">
            <p class="text-caption text-weight-medium text-positive q-mb-xs">
              {{ t('shop_admin.catalog_bulk_report_added', 'Added to this bill') }}
            </p>
            <ul class="q-pl-md q-my-none catalog-bulk-report-list">
              <li v-for="row in bulkPickReportAdded" :key="`add-${row.orderItemId}`">
                {{ row.label }} —
                {{
                  t('shop_admin.catalog_bulk_report_added_qty', {
                    qty: row.pickedDelta,
                  })
                }}
              </li>
            </ul>
          </div>

          <div v-if="bulkPickReportShort.length > 0" class="q-mt-md">
            <p class="text-caption text-weight-medium text-warning q-mb-xs">
              {{ t('shop_admin.catalog_bulk_report_short', 'Could not fully pick') }}
            </p>
            <ul class="q-pl-md q-my-none catalog-bulk-report-list">
              <li v-for="row in bulkPickReportShort" :key="`short-${row.orderItemId}`">
                {{ row.label }} —
                {{
                  t('shop_admin.catalog_bulk_report_short_qty', {
                    qty: row.shortRemaining ?? 0,
                  })
                }}
                <template v-if="row.pickedDelta > 0">
                  {{
                    t('shop_admin.catalog_bulk_report_short_partial', {
                      added: row.pickedDelta,
                    })
                  }}
                </template>
              </li>
            </ul>
          </div>

          <div v-if="bulkPickReportNoChange.length > 0" class="q-mt-md">
            <p class="text-caption text-weight-medium text-grey-8 q-mb-xs">
              {{ t('shop_admin.catalog_bulk_report_none', 'No change') }}
            </p>
            <ul class="q-pl-md q-my-none catalog-bulk-report-list">
              <li v-for="row in bulkPickReportNoChange" :key="`none-${row.orderItemId}`">
                {{ row.label }} —
                {{
                  t(
                    'shop_admin.catalog_bulk_report_none_reason',
                    'No quantity added (already on bill or no ATP).',
                  )
                }}
              </li>
            </ul>
          </div>
        </q-card-section>
        <q-card-actions align="right" class="tf-confirm-dialog__actions row q-gutter-sm">
          <TfBtn
            variant="primary"
            size="md"
            :label="t('common.close', 'Close')"
            @click="bulkPickReportOpen = false"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>
  </q-page>
</template>

<style scoped>
.catalog-create-bill-page {
  min-height: inherit;
  height: 100%;
}

.catalog-create-bill-body {
  min-height: 0;
}

.catalog-bulk-confirm-list,
.catalog-bulk-report-list {
  color: var(--tf-neutral-muted, #5f6b7a);
}

.catalog-bulk-pick-report {
  min-width: 320px;
  max-width: 480px;
  border-radius: var(--tf-radius-sm);
}

.catalog-create-bill-bulk-bar {
  padding: 10px 12px;
  border: 1px solid var(--tf-primary-border, rgba(25, 118, 210, 0.35));
  border-radius: 10px;
  background: color-mix(in srgb, var(--tf-primary, #1976d2) 8%, var(--tf-neutral-surface, #fff));
}

.catalog-create-bill-table-wrap {
  width: 100%;
  max-width: 100%;
  min-height: 0;
}

.catalog-create-bill-table {
  width: 100%;
  max-width: 100%;
  min-height: 0;
  background: var(--tf-theme-base, var(--tf-neutral-canvas, #eef2f5));
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table) {
  display: flex;
  flex-direction: column;
  min-height: 0;
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table .q-table__container) {
  flex: 1 1 auto;
  min-height: 0;
  display: flex;
  flex-direction: column;
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table .q-table__middle) {
  flex: 1 1 auto;
  min-height: 0;
  max-height: 100% !important;
  overflow: auto !important;
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table table) {
  table-layout: fixed;
  width: 100%;
  min-width: 100%;
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table thead tr th) {
  position: sticky;
  top: 0;
  z-index: 10;
  background: var(--tf-theme-surface, var(--tf-neutral-surface));
  white-space: normal !important;
  vertical-align: middle;
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table td.catalog-create-bill-name-col),
.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table th.catalog-create-bill-name-col) {
  min-width: 180px;
  width: auto;
  white-space: normal !important;
  word-break: break-word;
  overflow-wrap: anywhere;
}

.catalog-create-bill-name-text {
  white-space: normal;
  word-break: break-word;
  overflow-wrap: anywhere;
  line-height: 1.3;
  min-width: 0;
}

.catalog-create-bill-image-col {
  padding: 2px !important;
  vertical-align: middle;
}

.catalog-create-bill-row-img {
  width: 1in;
  height: 1in;
  display: block;
  margin: 0 auto;
  border-radius: 6px;
  border: 1px solid var(--tf-neutral-border);
  background: #fff;
  overflow: hidden;
}

.catalog-create-bill-row-img :deep(.smart-image__img) {
  width: 100%;
  height: 100%;
  object-fit: contain;
  object-position: center;
}

.catalog-create-bill-row-img-placeholder {
  width: 1in;
  height: 1in;
  display: block;
  margin: 0 auto;
  border-radius: 6px;
  border: 1px dashed var(--tf-neutral-border-strong);
  background-color: var(--tf-neutral-canvas);
  overflow: hidden;
}

.catalog-create-bill-select-col {
  width: 30px;
  min-width: 30px;
  max-width: 30px;
  padding: 0 2px !important;
  text-align: center;
  vertical-align: middle !important;
}

.catalog-create-bill-table-wrap :deep(td.catalog-create-bill-select-col),
.catalog-create-bill-table-wrap :deep(th.catalog-create-bill-select-col) {
  vertical-align: middle !important;
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-select-col .q-checkbox) {
  margin: 0 auto;
  display: inline-flex;
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-select-col .q-checkbox__inner) {
  margin: 0;
}

.catalog-create-bill-sl-col {
  width: 36px !important;
  min-width: 36px !important;
  max-width: 36px !important;
  padding-left: 2px !important;
  padding-right: 2px !important;
  font-size: 12px;
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table td:first-child),
.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table th:first-child) {
  position: sticky;
  left: 0;
  z-index: 2;
  background: var(--tf-theme-surface, var(--tf-neutral-surface));
}

.catalog-create-bill-table-wrap :deep(.catalog-create-bill-table thead tr th:first-child) {
  z-index: 11;
}
</style>