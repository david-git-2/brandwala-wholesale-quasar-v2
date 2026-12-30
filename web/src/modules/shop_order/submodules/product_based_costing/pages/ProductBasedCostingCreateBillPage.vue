<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useQuery, useQueryClient } from '@tanstack/vue-query';
import SmartImage from 'src/components/SmartImage.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfDrawerSectionTabs, {
  type TfDrawerSectionTab,
} from 'src/components/ui/TfDrawerSectionTabs.vue';
import PbcBillStockDialog from '../components/PbcBillStockDialog.vue';
import { productBasedCostingRepository } from '../repositories/productBasedCostingRepository';
import { pbcBillRepository } from '../repositories/pbcBillRepository';
import {
  shopOrderRepository,
  type CatalogBillStockQtysResult,
} from 'src/modules/shop_order/repositories/shopOrderRepository';
import { qtyOnBillForPbcItem } from '../utils/pbcBillKernelLines';
import { usePbcFileBills } from '../composables/usePbcFileBills';
import { productBasedCostingQueryKeys } from '../shared/queryKeys/productBasedCostingQueryKeys';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { billsRepository } from 'src/modules/finance/submodules/bills_pays/repositories/billsRepository';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { usePageBreadcrumbs } from 'src/composables/useBreadcrumbs';
import { pbcFileSellCurrencyCode } from '../utils/pbcFileCurrencies';
import {
  showErrorNotification,
  showSuccessNotification,
  parseSupabaseError,
  requestConfirmation,
} from 'src/utils/appFeedback';
import type { Database } from 'src/types/database.types';
import type { ProductBasedCostingItem } from '../types';

type BillSettlementKind = Database['public']['Enums']['bill_settlement_kind'];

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
  staleTime: 0,
  refetchOnMount: 'always',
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
  staleTime: 0,
  refetchOnMount: 'always',
});

const billLines = computed(() => billLinesQuery.data.value ?? []);

const settlementKind = ref<BillSettlementKind>('take');
const settlementHydrating = ref(false);
const settlementSaving = ref(false);
const deleteBillLoading = ref(false);

const billSettlementQuery = useQuery({
  queryKey: computed(() => ['productBasedCosting', 'billSettlement', deskTenantId.value, billId.value]),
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

const fileBillsQuery = usePbcFileBills({
  tenantId: booksTenantId,
  fileId,
  enabled: computed(() => booksTenantId.value != null && fileId.value > 0),
});

const coverageQuery = useQuery({
  queryKey: computed(() => [
    ...productBasedCostingQueryKeys.fileBillCoverage(fileId.value),
    fileBillsQuery.bills.value.map((b) => `${b.id}:${b.invoice_status ?? ''}`).join(','),
  ]),
  queryFn: () => pbcBillRepository.getPbcFileBillItemCoverage(fileBillsQuery.bills.value),
  enabled: computed(() => fileId.value > 0 && !fileBillsQuery.isLoading.value),
  staleTime: 0,
  refetchOnMount: 'always',
});

const billInvoiceNo = computed(() => {
  const row = fileBillsQuery.bills.value.find((b) => b.id === billId.value);
  return row?.invoice_no?.trim() || null;
});

const canDeleteDraftBill = computed(
  () => billId.value > 0 && billInvoiceStatus.value === 'draft',
);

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

const pickDialogOpen = ref(false);
const pickTargetItem = ref<ProductBasedCostingItem | null>(null);
const selectedItemIds = ref<number[]>([]);
const bulkBusy = ref(false);
const bulkPickConfirmOpen = ref(false);
const bulkClearConfirmOpen = ref(false);
const bulkPickReportOpen = ref(false);
const bulkPickPendingCount = ref(0);
const bulkClearPendingCount = ref(0);
const pendingBulkPickItemIds = ref<number[]>([]);
const pendingBulkClearItemIds = ref<number[]>([]);

type BulkPickReportRow = {
  costingItemId: number;
  label: string;
  pickedDelta: number;
  shortRemaining: number | null;
};

const bulkPickReportAdded = ref<BulkPickReportRow[]>([]);
const bulkPickReportShort = ref<BulkPickReportRow[]>([]);
const bulkPickReportNoChange = ref<BulkPickReportRow[]>([]);

type TableRow = {
  item: ProductBasedCostingItem;
  sl: number;
  confirmedQty: number;
  onBills: number;
  remaining: number;
  picked: number;
  canPick: boolean;
};

type BillItemFilter = 'all' | 'picked' | 'fulfilled' | 'remaining';
const rowFilter = ref<BillItemFilter>('all');

const tableRows = computed((): TableRow[] => {
  const coverage = coverageQuery.data.value ?? {};
  return items.value.map((item, index) => {
    const confirmedQty = Math.max(
      0,
      Math.trunc(Number(item.confirmed_quantity ?? item.quantity ?? 0)),
    );
    const picked = qtyOnBillForPbcItem(billLines.value, item.id);
    const onBills = Math.max(picked, Math.trunc(Number(coverage[item.id] ?? 0)));
    const remaining = Math.max(confirmedQty - onBills, 0);
    const offer = Number(item.offer_price ?? 0);
    const canPick = Number.isFinite(offer) && offer >= 0;
    return {
      item,
      sl: index + 1,
      confirmedQty,
      onBills,
      remaining,
      picked,
      canPick,
    };
  });
});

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
    activeColor: '#16a34a',
    disable: settlementSaving.value,
  },
  {
    name: 'condition',
    label: t('shop_admin.catalog_bill_condition', 'Condition'),
    icon: 'ph ph-seal-check',
    activeColor: '#2563eb',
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

const pickHint = computed(() => {
  if (billId.value <= 0) {
    return t(
      'product_based_costing.bill_pick_requires_draft',
      'Open a draft bill from the Bills tab first.',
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
  headerClasses: 'pbc-create-bill-select-col',
  classes: 'pbc-create-bill-select-col',
};

const baseColumns = [
  {
    name: 'sl',
    label: 'SL',
    field: 'sl',
    align: 'center' as const,
    classes: 'pbc-create-bill-sl-col',
    headerClasses: 'pbc-create-bill-sl-col',
    style: 'width: 36px; min-width: 36px; max-width: 36px',
    headerStyle: 'width: 36px; min-width: 36px; max-width: 36px',
  },
  {
    name: 'image',
    label: '',
    field: 'image',
    align: 'center' as const,
    headerClasses: 'pbc-create-bill-image-col',
    classes: 'pbc-create-bill-image-col',
    headerStyle: 'width: 1in; min-width: 1in',
    style: 'width: 1in; min-width: 1in',
  },
  {
    name: 'name',
    label: 'Product',
    field: 'name',
    align: 'left' as const,
    classes: 'pbc-create-bill-name-col',
    headerClasses: 'pbc-create-bill-name-col',
  },
  {
    name: 'confirmedQty',
    label: t('product_based_costing.confirmed_qty', 'Confirmed qty'),
    field: 'confirmedQty',
    align: 'center' as const,
  },
  {
    name: 'on_bills',
    label: t('shop_admin.catalog_bill_on_bills', 'On bills'),
    field: 'onBills',
    align: 'center' as const,
  },
  {
    name: 'remaining',
    label: t('shop_admin.catalog_bill_remaining', 'Remaining'),
    field: 'remaining',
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

const columns = computed(() => {
  if (!isDraftBill.value) {
    return baseColumns.filter((col) => col.name !== 'actions');
  }
  return [selectColumn, ...baseColumns];
});

const selectableRows = computed(() =>
  filteredTableRows.value.filter(
    (row) => row.canPick && (row.remaining > 0 || row.picked > 0),
  ),
);

const allSelectableSelected = computed(() => {
  const selectable = selectableRows.value;
  if (selectable.length === 0) return false;
  return selectable.every((row) => selectedItemIds.value.includes(row.item.id));
});

const selectedHasRemaining = computed(() =>
  tableRows.value.some(
    (row) => selectedItemIds.value.includes(row.item.id) && row.canPick && row.remaining > 0,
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

const pickDialogQuantities = computed(() => {
  const item = pickTargetItem.value;
  if (!item) return { neededQuantity: 0, onThisBill: 0 };
  const row = tableRows.value.find((r) => r.item.id === item.id);
  return {
    neededQuantity: row?.confirmedQty ?? 0,
    onThisBill: row?.picked ?? qtyOnBillForPbcItem(billLines.value, item.id),
  };
});

const invalidateAll = async () => {
  if (booksTenantId.value != null && fileId.value > 0) {
    await queryClient.invalidateQueries({
      queryKey: productBasedCostingQueryKeys.billsForFile(booksTenantId.value, fileId.value),
      refetchType: 'none',
    });
  }
  if (fileId.value > 0) {
    await queryClient.invalidateQueries({
      queryKey: productBasedCostingQueryKeys.fileBillCoverage(fileId.value),
      refetchType: 'none',
    });
  }
  if (billId.value > 0) {
    await queryClient.invalidateQueries({
      queryKey: productBasedCostingQueryKeys.billLines(billId.value),
      refetchType: 'none',
    });
  }
};

const refreshPickMeta = async () => {
  await invalidateAll();
  await billLinesQuery.refetch();
  await coverageQuery.refetch();
};

const onPbcBillStockUpdated = (payload?: CatalogBillStockQtysResult) => {
  if (payload && billId.value > 0) {
    queryClient.setQueryData(productBasedCostingQueryKeys.billLines(billId.value), payload.catalogLines);
  }
  void refreshPickMeta();
};

const openPick = (row: TableRow) => {
  if (!isDraftBill.value || billId.value <= 0 || !row.canPick) return;
  if (row.remaining <= 0 && row.picked <= 0) return;
  pickTargetItem.value = row.item;
  pickDialogOpen.value = true;
};

const rowLabelForItem = (itemId: number): string => {
  const row = tableRows.value.find((r) => r.item.id === itemId);
  return row?.item.name?.trim() || `#${itemId}`;
};

const buildBulkPickReport = (
  itemIds: number[],
  pickedBefore: Map<number, number>,
  shortfalls: Array<{ costing_item_id: number; remaining: number }>,
) => {
  const shortById = new Map(shortfalls.map((sf) => [sf.costing_item_id, sf.remaining]));
  const added: BulkPickReportRow[] = [];
  const short: BulkPickReportRow[] = [];
  const noChange: BulkPickReportRow[] = [];

  for (const itemId of itemIds) {
    const row = tableRows.value.find((r) => r.item.id === itemId);
    const pickedAfter = row?.picked ?? 0;
    const before = pickedBefore.get(itemId) ?? 0;
    const pickedDelta = pickedAfter - before;
    const shortRemaining = shortById.get(itemId) ?? null;
    const line: BulkPickReportRow = {
      costingItemId: itemId,
      label: rowLabelForItem(itemId),
      pickedDelta,
      shortRemaining,
    };

    if (pickedDelta > 0) added.push(line);
    if (shortRemaining != null && shortRemaining > 0) short.push(line);
    if (pickedDelta <= 0 && (shortRemaining == null || shortRemaining <= 0)) noChange.push(line);
  }

  bulkPickReportAdded.value = added;
  bulkPickReportShort.value = short;
  bulkPickReportNoChange.value = noChange;
};

const onBulkPickStock = () => {
  if (!isDraftBill.value || deskTenantId.value == null || billId.value <= 0) return;
  const itemIds = tableRows.value
    .filter((row) => selectedItemIds.value.includes(row.item.id) && row.canPick && row.remaining > 0)
    .map((row) => row.item.id);

  if (itemIds.length === 0) {
    showErrorNotification(
      t('shop_admin.catalog_bulk_pick_none', 'Select lines with remaining quantity to pick.'),
    );
    return;
  }

  pendingBulkPickItemIds.value = itemIds;
  bulkPickPendingCount.value = itemIds.length;
  bulkPickConfirmOpen.value = true;
};

const onConfirmBulkPick = async () => {
  const deskId = deskTenantId.value;
  const booksId = booksTenantId.value;
  const draftBillId = billId.value;
  const itemIds = [...pendingBulkPickItemIds.value];
  if (!isDraftBill.value || deskId == null || booksId == null || draftBillId <= 0 || itemIds.length === 0) {
    bulkPickConfirmOpen.value = false;
    return;
  }

  const pickedBefore = new Map<number, number>();
  const batch: Array<{ costingItem: ProductBasedCostingItem; targetQty: number }> = [];
  for (const id of itemIds) {
    const row = tableRows.value.find((r) => r.item.id === id);
    if (!row) continue;
    pickedBefore.set(id, row.picked);
    if (row.remaining > 0) {
      batch.push({ costingItem: row.item, targetQty: row.remaining });
    }
  }

  bulkBusy.value = true;
  try {
    const res = await pbcBillRepository.bulkFifoPickPbcDraftBill({
      deskTenantId: deskId,
      booksTenantId: booksId,
      billId: draftBillId,
      items: batch,
      currencyCode: sellCurrencyCode.value,
    });
    await refreshPickMeta();
    buildBulkPickReport(itemIds, pickedBefore, res.shortfalls);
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
  const itemIds = tableRows.value
    .filter((row) => selectedItemIds.value.includes(row.item.id) && row.picked > 0)
    .map((row) => row.item.id);

  if (itemIds.length === 0) {
    showErrorNotification(
      t(
        'shop_admin.catalog_bulk_remove_none',
        'Select lines with quantity on this bill to remove.',
      ),
    );
    return;
  }

  pendingBulkClearItemIds.value = itemIds;
  bulkClearPendingCount.value = itemIds.length;
  bulkClearConfirmOpen.value = true;
};

const onConfirmBulkClear = async () => {
  const booksId = booksTenantId.value;
  const draftBillId = billId.value;
  const itemIds = [...pendingBulkClearItemIds.value];
  if (!isDraftBill.value || booksId == null || draftBillId <= 0 || itemIds.length === 0) {
    bulkClearConfirmOpen.value = false;
    return;
  }

  bulkBusy.value = true;
  try {
    await pbcBillRepository.bulkClearPbcDraftBillPicks({
      booksTenantId: booksId,
      billId: draftBillId,
      costingItemIds: itemIds,
      currencyCode: sellCurrencyCode.value,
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
    await billsRepository.deleteDraftBill(billId.value);
    showSuccessNotification(
      t('shop_admin.catalog_delete_draft_bill_done', 'Draft bill deleted.'),
    );
    await invalidateAll();
    await router.push({
      name: 'product-based-costing-file-details-page',
      params: { id: String(fileId.value) },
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
      ['productBasedCosting', 'billSettlement', deskId, billId.value],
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

watch(
  () => tableRows.value.map((r) => `${r.item.id}:${r.remaining}:${r.picked}:${r.canPick}`).join('|'),
  () => {
    const selectableIds = new Set(selectableRows.value.map((r) => r.item.id));
    selectedItemIds.value = selectedItemIds.value.filter((id) => selectableIds.has(id));
  },
);
</script>

<template>
  <q-page class="pbc-create-bill-page q-px-md q-pb-md q-pt-xs column no-wrap">
    <div
      v-if="bundleQuery.isPending.value"
      class="row justify-center q-pa-xl col"
    >
      <q-spinner color="primary" size="32px" />
    </div>

    <div v-else-if="!file" class="text-center q-pa-xl text-grey-7 col">
      File not found.
    </div>

    <template v-else-if="billId <= 0">
      <q-banner dense rounded class="bg-orange-1 text-orange-10">
        {{ pickHint }}
      </q-banner>
      <q-btn
        flat
        no-caps
        icon="ph ph-arrow-left"
        :label="$t('common.back', 'Back')"
        @click="router.push({ name: 'product-based-costing-file-details-page', params: { id: String(fileId) } })"
      />
    </template>

    <div
      v-else-if="billSettlementQuery.isPending.value"
      class="row justify-center q-pa-xl"
    >
      <q-spinner color="primary" size="32px" />
    </div>

    <q-banner
      v-else-if="billSettlementQuery.isError.value"
      dense
      rounded
      class="bg-negative-1 text-negative q-ma-md"
      role="alert"
    >
      {{
        parseSupabaseError(
          billSettlementQuery.error.value,
          'Failed to load bill details.',
        )
      }}
    </q-banner>

    <div v-else class="pbc-create-bill-body column col no-wrap q-gutter-y-xs">
      <div class="shrink-0 row items-center justify-between wrap q-gutter-sm">
        <div>
          <div class="text-h6 text-weight-bold font-mono">{{ pageTitle }}</div>
          <p class="text-caption text-grey-7 q-ma-none">
            {{ file.name }} · PBC-{{ fileId }}
          </p>
        </div>
        <div class="row items-center q-gutter-x-sm">
          <TfBtn
            v-if="billId > 0"
            variant="primary"
            size="sm"
            icon="ph ph-receipt"
            :label="$t('shop_admin.catalog_open_bill_detail', 'Open bill')"
            @click="router.push(billDetailRoute(billId, authStore.tenantSlug || undefined))"
          />
          <TfBtn
            v-if="canDeleteDraftBill"
            variant="danger-trigger"
            size="sm"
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
        class="shrink-0 bg-grey-2 text-grey-9"
      >
        {{
          $t(
            'shop_admin.catalog_bill_issued_read_only',
            'This bill is issued. Line quantities cannot be changed here.',
          )
        }}
      </q-banner>

      <div class="shrink-0 row items-center justify-between wrap q-gutter-sm q-py-xs">
        <TfDrawerSectionTabs
          v-model="rowFilter"
          :tabs="filterTabs"
          aria-label="Filter items"
          data-test="pbc-create-bill-filter"
        />

        <div v-if="isBillIssued" class="row items-center q-gutter-x-xs">
          <span class="text-caption text-weight-bold text-grey-7">
            {{ $t('shop_admin.catalog_bill_settlement', 'Settlement') }}:
          </span>
          <span class="text-body2 text-weight-medium">{{ settlementKindLabel }}</span>
        </div>

        <div
          v-else-if="isDraftBill"
          class="compose-kind-group row items-center no-wrap q-gutter-x-sm"
        >
          <span class="text-caption text-weight-bold text-grey-7">
            {{ $t('shop_admin.catalog_bill_settlement', 'Settlement') }}
          </span>
          <TfDrawerSectionTabs
            :model-value="settlementKind"
            :tabs="settlementTabs"
            aria-label="Settlement"
            @update:model-value="(v) => onSettlementKindChange(String(v) as 'take' | 'condition')"
          />
          <q-spinner v-if="settlementSaving" size="16px" color="primary" />
        </div>
      </div>

      <div
        v-if="isDraftBill && selectedItemIds.length > 0"
        class="shrink-0 pbc-create-bill-bulk-bar row items-center justify-between"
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

      <div class="pbc-create-bill-table-wrap col column no-wrap min-height-0">
        <q-table
          :rows="filteredTableRows"
          :columns="columns"
          :row-key="(row: TableRow) => row.item.id"
          :loading="coverageQuery.isLoading.value || bulkBusy"
          flat
          bordered
          :pagination="{ rowsPerPage: 0 }"
          hide-pagination
          class="pbc-create-bill-table col"
        >
          <template v-if="isDraftBill" #header-cell-select="props">
            <q-th :props="props" class="pbc-create-bill-select-col text-center">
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
            <q-td :props="props" class="pbc-create-bill-select-col text-center" @click.stop>
              <q-checkbox
                dense
                size="xs"
                :model-value="isRowSelected(props.row.item.id)"
                :disable="!props.row.canPick || (props.row.remaining <= 0 && props.row.picked <= 0) || bulkBusy"
                color="primary"
                @update:model-value="(v: boolean) => toggleRowSelected(props.row.item.id, v)"
              />
            </q-td>
          </template>
          <template #body-cell-image="props">
            <q-td :props="props" class="pbc-create-bill-image-col text-center">
              <SmartImage
                :src="props.row.item.image_url || null"
                :alt="props.row.item.name || 'Product image'"
                img-class="pbc-create-bill-row-img"
                fallback-class="pbc-create-bill-row-img-placeholder"
              />
            </q-td>
          </template>
          <template #body-cell-name="props">
            <q-td :props="props">
              <div class="pbc-create-bill-name-text text-body2 text-weight-medium">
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
                :disable="!props.row.canPick || (props.row.remaining <= 0 && props.row.picked <= 0) || billId <= 0"
                :label="
                  props.row.picked > 0
                    ? $t('shop_admin.catalog_remove_stock', 'Remove stock')
                    : $t('shop_admin.catalog_pick_stock', 'Pick stock')
                "
                @click="openPick(props.row)"
              >
                <q-tooltip v-if="!props.row.canPick" :delay="400">
                  {{ $t('product_based_costing.no_product_for_pick') }}
                </q-tooltip>
              </q-btn>
            </q-td>
          </template>
        </q-table>
      </div>

      <div v-if="isDraftBill" class="shrink-0 text-caption text-grey-7">
        {{ pickHint }}
      </div>
    </div>

    <PbcBillStockDialog
      v-if="isDraftBill"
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
      <ul class="q-pl-md q-mb-none q-mt-sm pbc-bulk-confirm-list text-body2">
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
      <ul class="q-pl-md q-mb-none q-mt-sm pbc-bulk-confirm-list text-body2">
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
              'Removes draft bill stock lines for those items.',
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
      <q-card flat bordered class="pbc-bulk-pick-report">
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
            <ul class="q-pl-md q-my-none pbc-bulk-report-list">
              <li v-for="row in bulkPickReportAdded" :key="`add-${row.costingItemId}`">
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
            <ul class="q-pl-md q-my-none pbc-bulk-report-list">
              <li v-for="row in bulkPickReportShort" :key="`short-${row.costingItemId}`">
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
            <ul class="q-pl-md q-my-none pbc-bulk-report-list">
              <li v-for="row in bulkPickReportNoChange" :key="`none-${row.costingItemId}`">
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
.pbc-create-bill-page {
  min-height: inherit;
  height: 100%;
}

.pbc-create-bill-body {
  min-height: 0;
}

.pbc-bulk-confirm-list,
.pbc-bulk-report-list {
  color: var(--tf-neutral-muted, #5f6b7a);
}

.pbc-bulk-pick-report {
  min-width: 320px;
  max-width: 480px;
  border-radius: var(--tf-radius-sm);
}

.pbc-create-bill-bulk-bar {
  padding: 10px 12px;
  border: 1px solid var(--tf-primary-border, rgba(25, 118, 210, 0.35));
  border-radius: 10px;
  background: color-mix(in srgb, var(--tf-primary, #1976d2) 8%, var(--tf-neutral-surface, #fff));
}

.pbc-create-bill-table-wrap {
  width: 100%;
  max-width: 100%;
  min-height: 0;
}

.pbc-create-bill-table {
  width: 100%;
  max-width: 100%;
  min-height: 0;
  background: var(--tf-theme-base, var(--tf-neutral-canvas, #eef2f5));
}

.pbc-create-bill-table-wrap :deep(.pbc-create-bill-table) {
  display: flex;
  flex-direction: column;
  min-height: 0;
}

.pbc-create-bill-table-wrap :deep(.pbc-create-bill-table .q-table__container) {
  flex: 1 1 auto;
  min-height: 0;
  display: flex;
  flex-direction: column;
}

.pbc-create-bill-table-wrap :deep(.pbc-create-bill-table .q-table__middle) {
  flex: 1 1 auto;
  min-height: 0;
  max-height: 100% !important;
  overflow: auto !important;
}

.pbc-create-bill-table-wrap :deep(.pbc-create-bill-table table) {
  table-layout: fixed;
  width: 100%;
  min-width: 100%;
}

.pbc-create-bill-table-wrap :deep(.pbc-create-bill-table thead tr th) {
  position: sticky;
  top: 0;
  z-index: 10;
  background: var(--tf-theme-surface, var(--tf-neutral-surface));
  white-space: normal !important;
  vertical-align: middle;
}

.pbc-create-bill-table-wrap :deep(.pbc-create-bill-table td.pbc-create-bill-name-col),
.pbc-create-bill-table-wrap :deep(.pbc-create-bill-table th.pbc-create-bill-name-col) {
  min-width: 180px;
  width: auto;
  white-space: normal !important;
  word-break: break-word;
  overflow-wrap: anywhere;
}

.pbc-create-bill-name-text {
  white-space: normal;
  word-break: break-word;
  overflow-wrap: anywhere;
  line-height: 1.3;
  min-width: 0;
}

.pbc-create-bill-image-col {
  padding: 2px !important;
  vertical-align: middle;
}

.pbc-create-bill-row-img {
  width: 1in;
  height: 1in;
  display: block;
  margin: 0 auto;
  border-radius: 6px;
  border: 1px solid var(--tf-neutral-border);
  background: #fff;
  overflow: hidden;
}

.pbc-create-bill-row-img :deep(.smart-image__img) {
  width: 100%;
  height: 100%;
  object-fit: contain;
  object-position: center;
}

.pbc-create-bill-row-img-placeholder {
  width: 1in;
  height: 1in;
  display: block;
  margin: 0 auto;
  border-radius: 6px;
  border: 1px dashed var(--tf-neutral-border-strong);
  background-color: var(--tf-neutral-canvas);
  overflow: hidden;
}

.pbc-create-bill-select-col {
  width: 30px;
  min-width: 30px;
  max-width: 30px;
  padding-left: 2px !important;
  padding-right: 2px !important;
}

.pbc-create-bill-sl-col {
  width: 36px;
  min-width: 36px;
  max-width: 36px;
  padding-left: 4px !important;
  padding-right: 4px !important;
}

.min-height-0 {
  min-height: 0;
}
</style>
