<template>
  <q-page class="q-pa-md excel-export-page tf-page-full-width theme-app">
    <PageInitialLoader v-if="initialLoading" />
    <section v-else class="excel-export-page__stack">
      <q-card flat class="floating-surface shadow-1 q-py-xs q-px-md">
        <div class="row items-center justify-between q-gutter-sm no-wrap">
          <div class="row items-baseline q-gutter-sm col min-width-0">
            <h1 class="text-subtitle1 text-weight-bold q-my-none ellipsis">
              Excel Export &amp; Preview
            </h1>
            <span class="text-caption text-grey-7 ellipsis">{{ subtitle }}</span>
          </div>

          <div class="row items-center q-gutter-sm col-auto">
            <q-badge color="primary" :label="`${activeColumns.length} columns selected`" />
            <TfBtn
              variant="primary"
              size="sm"
              icon="ph ph-file-xls"
              label="Download Excel"
              :loading="downloadingExcel"
              :disable="!selectedFile || reviewRows.length === 0"
              @click="handleDownloadExcel"
            />
          </div>
        </div>
      </q-card>

      <div v-if="!selectedFile" class="q-pa-md text-grey-7">Loading costing file...</div>

      <div v-else class="excel-export-workspace">
        <!-- Left: Column Selector -->
        <q-card flat class="floating-surface shadow-1 excel-export-sidebar column no-wrap">
          <q-card-section class="q-py-sm q-px-md">
            <div class="row items-center justify-between">
              <div class="text-subtitle2 text-weight-bold">Columns</div>
              <div class="row items-center q-gutter-xs">
                <q-btn flat dense no-caps size="xs" color="primary" label="All" @click="selectAll" />
                <q-btn
                  flat
                  dense
                  no-caps
                  size="xs"
                  color="grey-7"
                  label="Reset"
                  @click="clearOptional"
                />
              </div>
            </div>
            <q-toggle
              v-model="includeImages"
              dense
              size="sm"
              label="Embed images in Excel"
              class="q-mt-xs text-caption"
            />
          </q-card-section>

          <q-separator />

          <q-card-section class="col overflow-auto q-py-sm q-px-md">
            <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">Fixed Columns</div>
            <div class="column q-gutter-y-xs q-mb-md">
              <div
                v-for="col in fixedColumns"
                :key="col.key"
                class="row items-center justify-between q-py-xs"
              >
                <q-checkbox :model-value="true" dense disable :label="col.label" />
                <q-icon name="ph ph-lock" size="14px" color="grey-6" />
              </div>
            </div>

            <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">
              Optional Columns ({{ selectedOptionalCount }}/{{ optionalColumns.length }})
            </div>
            <div class="column q-gutter-y-xs">
              <q-checkbox
                v-for="col in optionalColumns"
                :key="col.key"
                v-model="selectedColumnKeys"
                :val="col.key"
                dense
                :label="col.label"
              />
            </div>
          </q-card-section>
        </q-card>

        <!-- Right: Excel-Style Preview -->
        <q-card flat class="floating-surface shadow-1 excel-export-preview column no-wrap">
          <q-card-section class="q-py-sm q-px-md row items-center justify-between shrink-0">
            <div class="text-subtitle2 text-weight-bold">
              Excel Preview ({{ reviewRows.length }} item{{ reviewRows.length === 1 ? '' : 's' }})
            </div>
            <div class="text-caption text-grey-7">Matches downloaded .xlsx layout &amp; colors</div>
          </q-card-section>

          <q-separator />

          <q-card-section class="col overflow-auto q-pa-sm excel-sheet-scroll">
            <div v-if="reviewRows.length === 0" class="q-pa-lg text-center text-grey-7">
              No items in this costing file to preview.
            </div>
            <table v-else class="excel-sheet-table">
              <thead>
                <tr class="excel-sheet-spacer-row">
                  <th
                    v-for="col in activeColumns"
                    :key="`spacer-${col.key}`"
                    :class="stickyClass(col.key)"
                    :style="columnWidthStyle(col)"
                  />
                </tr>
                <tr class="excel-sheet-header-row">
                  <th
                    v-for="col in activeColumns"
                    :key="col.key"
                    :class="stickyClass(col.key)"
                    :style="headerCellStyle(col)"
                  >
                    {{ col.label }}
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="row in reviewRows" :key="row.id" class="excel-sheet-data-row">
                  <td
                    v-for="col in activeColumns"
                    :key="`${row.id}-${col.key}`"
                    :class="stickyClass(col.key)"
                    :style="dataCellStyle(col)"
                  >
                    <template v-if="col.key === 'picture'">
                      <img
                        v-if="includeImages && row.imageUrl"
                        :src="toExternalUrl(row.imageUrl)"
                        :alt="row.name"
                        class="excel-sheet-thumb"
                      />
                      <span v-else class="text-grey-5">—</span>
                    </template>
                    <template v-else-if="col.key === 'websiteUrl'">
                      <span class="excel-sheet-url" :title="row.websiteUrl ?? ''">
                        {{ row.websiteUrl || '' }}
                      </span>
                    </template>
                    <template v-else>
                      {{ formatCellValue(col.key, row) }}
                    </template>
                  </td>
                </tr>
              </tbody>
              <tfoot>
                <tr class="excel-sheet-footer-row">
                  <td
                    v-for="col in activeColumns"
                    :key="`total-${col.key}`"
                    :class="stickyClass(col.key)"
                    :style="footerCellStyle(col)"
                  >
                    {{ formatFooterValue(col.key) }}
                  </td>
                </tr>
              </tfoot>
            </table>
          </q-card-section>
        </q-card>
      </div>
    </section>
  </q-page>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import { useQuasar } from 'quasar';

import PageInitialLoader from 'src/components/PageInitialLoader.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import {
  buildAdminReviewRows,
  summarizeAdminReviewRows,
  type AdminReviewRow,
} from 'src/modules/preorder_costing_file/composables/useCostingFileDetailRows';
import { useCostingFileDetailBreadcrumbs } from 'src/modules/preorder_costing_file/composables/useCostingFileDetailBreadcrumbs';
import { useCostingFileStore } from 'src/modules/preorder_costing_file/stores/costingFileStore';
import { useMembershipColumnPreference } from 'src/modules/tenant/submodules/membership/composables/useMembershipColumnPreference';
import {
  buildPreorderCostingExcelWorkbook,
  FIXED_PREORDER_EXCEL_COLUMN_KEYS,
  PREORDER_EXCEL_COLUMNS,
  resolveSelectedPreorderExcelColumns,
  type PreorderExcelColumnDef,
  type PreorderExcelColumnKey,
} from 'src/modules/preorder_costing_file/utils/buildPreorderCostingExcelWorkbook';

const route = useRoute();
const $q = useQuasar();
const costingFileStore = useCostingFileStore();

const selectedFile = computed(() => costingFileStore.selectedItem);
useCostingFileDetailBreadcrumbs('admin', () => selectedFile.value);

const initialLoading = ref(true);
const downloadingExcel = ref(false);
const includeImages = ref(true);

const fixedColumns = PREORDER_EXCEL_COLUMNS.filter((c) => c.fixed);
const optionalColumns = PREORDER_EXCEL_COLUMNS.filter((c) => !c.fixed);
const allColumnKeys = PREORDER_EXCEL_COLUMNS.map((c) => c.key);

const { visibleColumns: selectedColumnKeys } = useMembershipColumnPreference<PreorderExcelColumnKey>({
  preferencePath: 'preorderCostingExcelExportColumns',
  allColumnNames: allColumnKeys,
  alwaysVisibleColumns: FIXED_PREORDER_EXCEL_COLUMN_KEYS,
  defaultVisibleColumns: allColumnKeys,
});

const selectedOptionalCount = computed(
  () =>
    selectedColumnKeys.value.filter((k) => !FIXED_PREORDER_EXCEL_COLUMN_KEYS.includes(k)).length,
);

const activeColumns = computed(() =>
  resolveSelectedPreorderExcelColumns(selectedColumnKeys.value),
);

const selectAll = () => {
  selectedColumnKeys.value = [...allColumnKeys];
};

const clearOptional = () => {
  selectedColumnKeys.value = [...FIXED_PREORDER_EXCEL_COLUMN_KEYS];
};

const fileId = computed(() => Number(route.params.id));

const subtitle = computed(() => {
  if (!selectedFile.value) return '';
  return `${selectedFile.value.name ?? `Costing File #${selectedFile.value.id}`} · Select columns & download`;
});

const reviewRows = computed(() =>
  buildAdminReviewRows(costingFileStore.costingFileItems, {
    conversionRate: selectedFile.value?.conversion_rate ?? 0,
    adminProfitRate: selectedFile.value?.admin_profit_rate ?? 0,
  }),
);

const reviewTotals = computed(() => summarizeAdminReviewRows(reviewRows.value));

const toExternalUrl = (value: string) =>
  /^https?:\/\//i.test(value) ? value : `https://${value}`;

const argbToCss = (argb?: string) => {
  if (!argb || argb.length !== 8) return '#ffffff';
  return `#${argb.slice(2)}`;
};

const columnWidthStyle = (col: PreorderExcelColumnDef) => {
  const px = Math.round(col.width * 7.5);
  return {
    width: `${px}px`,
    minWidth: `${px}px`,
    maxWidth: `${px}px`,
  };
};

const stickyClass = (key: PreorderExcelColumnKey) => {
  if (key === 'sl') return 'excel-col-sticky excel-col-sticky--sl';
  if (key === 'picture') return 'excel-col-sticky excel-col-sticky--picture';
  if (key === 'name') return 'excel-col-sticky excel-col-sticky--name';
  return '';
};

const headerCellStyle = (col: PreorderExcelColumnDef) => ({
  ...columnWidthStyle(col),
  backgroundColor: argbToCss(col.fillArgb),
});

const dataCellStyle = (col: PreorderExcelColumnDef) => ({
  ...columnWidthStyle(col),
  backgroundColor: argbToCss(col.fillArgb),
  color: col.fontColorArgb ? argbToCss(col.fontColorArgb) : '#111111',
  fontWeight: col.bold ? '700' : '400',
  fontSize: col.fontSize ? `${col.fontSize}px` : '11px',
});

const footerCellStyle = (col: PreorderExcelColumnDef) => {
  const isBold = col.key === 'name' || col.summable || col.key === 'averageProfitRate';
  return {
    ...columnWidthStyle(col),
    backgroundColor: argbToCss(col.footerFillArgb ?? col.fillArgb),
    fontWeight: isBold ? '700' : '400',
  };
};

const formatCellValue = (key: PreorderExcelColumnKey, row: AdminReviewRow): string => {
  switch (key) {
    case 'sl':
      return String(row.sl);
    case 'name':
      return row.name;
    case 'itemType':
      return row.itemType;
    case 'size':
      return row.size;
    case 'color':
      return row.color;
    case 'quantity':
      return String(row.quantity);
    case 'productWeight':
      return String(row.productWeightValue ?? 0);
    case 'packageWeight':
      return String(row.packageWeightValue ?? 0);
    case 'totalWeight':
      return String(row.totalWeight ?? 0);
    case 'priceInWebGbp':
      return row.priceInWebGbpValue == null ? '' : Number(row.priceInWebGbpValue).toFixed(2);
    case 'totalWebPriceGbp':
      return row.totalWebPriceGbpValue == null ? '' : Number(row.totalWebPriceGbpValue).toFixed(2);
    case 'deliveryPriceGbp':
      return row.deliveryPriceGbpValue == null ? '' : Number(row.deliveryPriceGbpValue).toFixed(2);
    case 'auxiliaryPriceGbp':
      return Number(row.auxiliaryPriceGbpValue ?? 0).toFixed(2);
    case 'purchasePriceGbp':
      return Number(row.purchasePriceGbpValue ?? 0).toFixed(2);
    case 'totalPurchasePriceGbp':
      return Number(row.totalPurchasePriceGbpValue ?? 0).toFixed(2);
    case 'cargoRate':
      return Number(row.cargoRateValue ?? 0).toFixed(2);
    case 'costingPriceGbp':
      return Number(row.costingPriceGbpValue ?? 0).toFixed(2);
    case 'totalCostGbp':
      return Number(row.totalCostGbpValue ?? 0).toFixed(2);
    case 'costingPriceBdt':
      return String(Math.round(row.costingPriceBdtValue ?? 0));
    case 'totalCostBdt':
      return String(Math.round(row.totalCostBdtValue ?? 0));
    case 'offerPriceBdt':
      return String(Math.round(row.offerPriceBdtValue ?? 0));
    case 'totalOfferPriceBdt':
      return String(Math.round(row.totalOfferPriceBdtValue ?? 0));
    case 'profitRate':
      return Number(row.profitRateValue ?? 0).toFixed(2);
    case 'profitAmount':
      return String(Math.round(row.profitAmountValue ?? 0));
    case 'totalProfitBdt':
      return String(Math.round(row.totalProfitBdtValue ?? 0));
    case 'averageProfitRate':
      return Number(row.averageProfitRateValue ?? 0).toFixed(2);
    default:
      return '';
  }
};

const formatFooterValue = (key: PreorderExcelColumnKey): string => {
  const totals = reviewTotals.value;
  switch (key) {
    case 'name':
      return 'TOTAL';
    case 'quantity':
      return String(totals.quantity ?? 0);
    case 'totalWeight':
      return String(totals.totalWeight ?? 0);
    case 'totalWebPriceGbp':
      return Number(totals.totalWebPriceGbp ?? 0).toFixed(2);
    case 'totalPurchasePriceGbp':
      return Number(totals.totalPurchasePriceGbp ?? 0).toFixed(2);
    case 'totalCostGbp':
      return Number(totals.totalCostGbp ?? 0).toFixed(2);
    case 'totalCostBdt':
      return String(Math.round(totals.totalCostBdt ?? 0));
    case 'totalOfferPriceBdt':
      return String(Math.round(totals.totalOfferPriceBdt ?? 0));
    case 'totalProfitBdt':
      return String(Math.round(totals.totalProfitBdt ?? 0));
    case 'averageProfitRate':
      return Number(totals.averageProfitRate ?? 0).toFixed(2);
    default:
      return '';
  }
};

const handleDownloadExcel = async () => {
  if (!selectedFile.value || reviewRows.value.length === 0 || downloadingExcel.value) return;

  downloadingExcel.value = true;
  const dismissLoading = $q.loading.show({ message: 'Generating Excel...' });

  try {
    const workbook = await buildPreorderCostingExcelWorkbook({
      sheetName: 'Costing Items',
      rows: reviewRows.value,
      conversionRate: selectedFile.value.conversion_rate,
      adminProfitRate: selectedFile.value.admin_profit_rate,
      includeImages: includeImages.value,
      selectedColumns: activeColumns.value.map((c) => c.key),
    });
    const buffer = await workbook.xlsx.writeBuffer();
    const blob = new Blob([buffer], {
      type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement('a');
    const safeTitle = (selectedFile.value.name ?? `costing_file_${selectedFile.value.id}`)
      .trim()
      .replace(/[^a-z0-9_-]+/gi, '_')
      .replace(/^_+|_+$/g, '');
    anchor.href = url;
    anchor.download = `${safeTitle || `costing_file_${selectedFile.value.id}`}.xlsx`;
    anchor.click();
    URL.revokeObjectURL(url);
  } catch (error) {
    $q.notify({
      type: 'negative',
      message: error instanceof Error ? error.message : 'Failed to generate Excel.',
    });
  } finally {
    dismissLoading();
    downloadingExcel.value = false;
  }
};

const loadData = async () => {
  if (!Number.isFinite(fileId.value)) return;
  initialLoading.value = true;
  try {
    await costingFileStore.fetchCostingFileWithItems(fileId.value);
  } finally {
    initialLoading.value = false;
  }
};

onMounted(() => {
  void loadData();
});

watch(fileId, () => {
  void loadData();
});
</script>

<style scoped>
.excel-export-page {
  height: calc(100vh - 55px);
  display: flex;
  flex-direction: column;
  overflow: hidden;
}

.excel-export-page__stack {
  flex: 1;
  min-height: 0;
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.excel-export-workspace {
  flex: 1;
  min-height: 0;
  display: flex;
  gap: 12px;
}

.excel-export-sidebar {
  width: 280px;
  flex-shrink: 0;
  min-height: 0;
}

.excel-export-preview {
  flex: 1;
  min-width: 0;
  min-height: 0;
}

.excel-sheet-scroll {
  background: #f5f5f5;
}

.excel-sheet-table {
  border-collapse: separate;
  border-spacing: 0;
  font-family: Arial, sans-serif;
  font-size: 11px;
  color: #111111;
  background: #ffffff;
}

.excel-sheet-table th,
.excel-sheet-table td {
  border-right: 1px solid #9e9e9e;
  border-bottom: 1px solid #9e9e9e;
  text-align: center;
  vertical-align: middle;
  padding: 4px 6px;
  white-space: normal;
  word-break: break-word;
}

.excel-sheet-table tr:first-child th {
  border-top: 1px solid #9e9e9e;
}

.excel-sheet-table th:first-child,
.excel-sheet-table td:first-child {
  border-left: 1px solid #9e9e9e;
}

.excel-sheet-spacer-row th {
  height: 28px;
  background: #ffffff;
}

.excel-sheet-header-row th {
  height: 80px;
  font-weight: 700;
}

.excel-sheet-data-row td {
  height: 84px;
}

.excel-sheet-footer-row td {
  height: 32px;
}

.excel-sheet-thumb {
  width: 68px;
  height: 68px;
  object-fit: contain;
  display: block;
  margin: 0 auto;
}

.excel-sheet-url {
  display: -webkit-box;
  -webkit-line-clamp: 3;
  -webkit-box-orient: vertical;
  overflow: hidden;
  font-size: 10px;
  color: #1565c0;
}

.excel-col-sticky {
  position: sticky;
  z-index: 2;
}

.excel-col-sticky--sl {
  left: 0;
}

.excel-col-sticky--picture {
  left: 34px;
}

.excel-col-sticky--name {
  left: 133px;
}

@media (max-width: 900px) {
  .excel-export-page {
    height: auto;
    overflow: visible;
  }

  .excel-export-workspace {
    flex-direction: column;
  }

  .excel-export-sidebar {
    width: 100%;
    max-height: 320px;
  }
}
</style>
