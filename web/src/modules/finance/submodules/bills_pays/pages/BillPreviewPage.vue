<template>
  <q-page class="bill-preview-page q-pa-sm">
    <div class="row items-center justify-between q-mb-md no-print">
      <q-btn flat dense no-caps icon="ph ph-arrow-left" label="Back" @click="goBack" />
      <div class="row items-center q-gutter-sm">
        <q-select
          v-model="selectedBrandId"
          :options="brandOptions"
          option-value="id"
          option-label="name"
          emit-value
          map-options
          outlined
          dense
          label="Letterhead brand"
          style="min-width: 200px"
        />
        <q-select
          v-model="selectedTermIds"
          :options="termOptions"
          option-value="id"
          option-label="title"
          emit-value
          map-options
          outlined
          dense
          multiple
          use-chips
          label="Terms on print"
          style="min-width: 240px"
          :disable="!selectedBrandId"
        />
        <q-toggle v-model="showLineImages" dense label="Show images" />
        <q-btn
          unelevated
          dense
          no-caps
          color="primary"
          icon="ph ph-file-arrow-down"
          label="Download PDF"
          :loading="pdfDownloading"
          :disable="pdfDownloading || detailQuery.isPending.value || !detailQuery.data.value"
          @click="onDownloadPdf"
        />
        <q-btn flat dense no-caps label="Manage brands" @click="goBrands" />
      </div>
    </div>

    <div v-if="detailQuery.isPending.value" class="preview-sheet q-pa-md" aria-busy="true">
      <q-skeleton type="text" width="28%" class="text-h6" />
      <q-skeleton type="text" width="18%" class="q-mt-sm q-mb-md" />
      <TfSkeletonRows :rows="8" :cols="5" />
    </div>

    <div v-else-if="bill" class="preview-sheet q-pa-md">
      <table class="print-doc">
        <thead v-if="selectedBrand?.name" class="print-only-thead">
          <tr>
            <td class="print-doc-head-cell text-center text-weight-medium">
              {{ selectedBrand.name }}
            </td>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td class="print-doc-body-cell">
      <template v-if="useFullPrintLayout">
        <div class="print-header-block q-mb-md">
          <div class="print-invoice-title text-weight-bold">INVOICE</div>
          <div v-if="documentTitle" class="text-subtitle1 text-weight-medium q-mt-xs">
            {{ documentTitle }}
          </div>
          <div class="text-h6 text-weight-bold q-mt-sm">{{ bill.invoice_no }}</div>
          <div v-if="parentInvoiceNo" class="text-caption text-grey-8">
            Against {{ parentInvoiceNo }}
          </div>
          <div class="row items-end justify-between q-mt-md gap-md">
            <div class="text-body1">{{ bill.invoice_date }}</div>
            <div v-if="bill.due_date" class="text-caption text-grey-7">Due {{ bill.due_date }}</div>
            <div class="text-h4 text-weight-bold print-hero-total">{{ printTotalLabel }}</div>
          </div>
        </div>

        <div class="q-mb-md issued-to-block">
          <div class="text-overline text-grey-7">Issued to</div>
          <div class="text-subtitle1 text-weight-bold">{{ issuedToName }}</div>
          <div v-if="issuedToPhone" class="text-body2 text-grey-8">{{ issuedToPhone }}</div>
        </div>
      </template>

      <div v-else-if="showLegacyPartyHeader" class="row justify-between q-mb-lg">
        <template v-if="isApBill">
          <div class="col-grow column q-gutter-y-sm">
            <ApBillPartiesBlock :bill="bill" />
            <BillKernelSourceChips
              :source-type="bill.source_type"
              :source-id="bill.source_id"
              :source-key="bill.source_key ?? bill.ap_kind"
              :ap-kind="bill.ap_kind"
              :shipment-id="billShipmentId"
            />
          </div>
          <div class="col-auto text-right">
            <div v-if="documentTitle" class="text-subtitle1 text-weight-bold">{{ documentTitle }}</div>
            <div class="text-h6 text-weight-bold">{{ bill.invoice_no }}</div>
            <div v-if="parentInvoiceNo" class="text-caption text-grey-8">
              Against {{ parentInvoiceNo }}
            </div>
            <div class="text-caption text-grey-7">{{ bill.invoice_date }}</div>
            <div v-if="bill.due_date" class="text-caption">Due {{ bill.due_date }}</div>
            <div v-if="billSettlementCurrencyLabel" class="text-caption text-grey-7">
              {{ billSettlementCurrencyLabel }}
            </div>
          </div>
        </template>
        <template v-else>
          <div class="col-5">
            <div class="text-overline text-grey-7">From</div>
            <div class="text-h6 text-weight-bold">{{ fromPartyName }}</div>
            <div v-if="fromPartyAddress" class="text-body2 text-grey-8 q-mt-xs whitespace-pre-line">
              {{ fromPartyAddress }}
            </div>
          </div>
          <div class="col-4">
            <div class="text-overline text-grey-7">To</div>
            <div class="text-subtitle1 text-weight-bold">{{ toPartyName }}</div>
            <div v-if="toPartyAddress" class="text-caption text-grey-7 whitespace-pre-line">
              {{ toPartyAddress }}
            </div>
            <div v-if="toPartyPhone" class="text-caption text-grey-7">{{ toPartyPhone }}</div>
          </div>
          <div class="col-auto text-right">
            <div v-if="documentTitle" class="text-subtitle1 text-weight-bold">{{ documentTitle }}</div>
            <div class="text-h6 text-weight-bold">{{ bill.invoice_no }}</div>
            <div v-if="parentInvoiceNo" class="text-caption text-grey-8">
              Against {{ parentInvoiceNo }}
            </div>
            <div class="text-caption text-grey-7">{{ bill.invoice_date }}</div>
            <div v-if="bill.due_date" class="text-caption">Due {{ bill.due_date }}</div>
          </div>
        </template>
      </div>

      <div
        v-if="!useFullPrintLayout && selectedBrand && showPrintLetterhead"
        class="row justify-between q-mb-lg print-brand-strip"
      >
        <div class="col-grow">
          <div class="text-h6 text-weight-bold">{{ selectedBrand.name }}</div>
          <div v-if="selectedBrand.address" class="text-body2 text-grey-8 whitespace-pre-line">
            {{ selectedBrand.address }}
          </div>
        </div>
        <div class="col-auto text-right">
          <div v-if="documentTitle" class="text-subtitle1 text-weight-bold">{{ documentTitle }}</div>
          <div class="text-h6 text-weight-bold">{{ bill.invoice_no }}</div>
          <div class="text-caption text-grey-7">{{ bill.invoice_date }}</div>
        </div>
      </div>

      <BillKernelSourceChips
        v-if="showArKernelSource && bill"
        class="q-mb-md no-print"
        :source-type="bill.source_type"
        :source-id="bill.source_id != null ? String(bill.source_id) : null"
        :source-key="bill.source_key"
        :shop-order-id="deliveryPaperShopOrderId"
      />

      <div v-if="isAdjustmentBill && adjustmentReason" class="q-mb-md">
        <div class="text-overline text-grey-7">Reason</div>
        <div class="text-body2">{{ adjustmentReason }}</div>
      </div>

      <template v-if="isAdjustmentBill">
        <BillAdjustmentLinesTable
          :lines="adjustmentLineRows"
          :header-total-bdt="bill.total_amount"
        />
        <div class="row justify-end q-mt-md">
          <div class="totals-panel">
            <div class="total-row text-weight-bold">
              <span>Total (books)</span>
              <span>{{ formatAmountBdt(bill.total_amount) }}</span>
            </div>
            <div class="total-row">
              <span>Paid</span>
              <span>{{ formatAmountBdt(bill.paid_amount) }}</span>
            </div>
            <div class="total-row text-weight-bold">
              <span>Due</span>
              <span>{{ formatAmountBdt(bill.due_amount) }}</span>
            </div>
          </div>
        </div>
      </template>

      <template v-else-if="isApBill && !isManualComposeApBill && !isProxyPurchaseApBill">
        <ApBillPaper
          :channel-meta="bill.channel_meta"
          :ap-kind="bill.source_key ?? bill.ap_kind"
          :total-amount="bill.total_amount"
        />
        <div class="row justify-end q-mt-md">
          <div class="totals-panel">
            <template v-if="apCurrencyBalances">
              <div
                v-for="(group, gIdx) in apCurrencyBalances"
                :key="group.currency_code"
                :class="{ 'ap-bill-balance-group--spaced': gIdx > 0 }"
              >
                <div
                  v-if="apCurrencyBalances.length > 1"
                  class="text-caption text-weight-bold text-grey-8 q-mb-xs text-uppercase"
                  style="letter-spacing: 0.04em"
                >
                  {{ settlementCurrencyDisplayLabel(group.currency_code) }}
                </div>
                <div class="total-row">
                  <span>Total</span><span class="font-mono">{{ group.totalLabel }}</span>
                </div>
                <div v-if="group.conversionRate" class="total-row text-caption text-grey-7">
                  <span>Rate</span>
                  <span class="font-mono">
                    {{ group.conversionRate }} BDT per 1 {{ settlementCurrencyDisplayLabel(group.currency_code) }}
                  </span>
                </div>
                <div class="total-row">
                  <span>Paid</span>
                  <div class="column items-end">
                    <span class="font-mono">{{ group.paidLabel }}</span>
                    <span v-if="group.paidBdtLabel" class="text-caption text-grey-7 font-mono">
                      {{ group.paidBdtLabel }} BDT
                    </span>
                  </div>
                </div>
                <div class="total-row text-weight-bold">
                  <span>Due</span>
                  <div class="column items-end">
                    <span class="font-mono">{{ group.dueLabel }}</span>
                    <span v-if="group.dueBdtLabel" class="text-caption text-grey-7 font-mono">
                      {{ group.dueBdtLabel }} BDT
                    </span>
                  </div>
                </div>
              </div>
            </template>
            <div v-else class="total-row text-weight-bold">
              <span>Total</span><span>{{ formatAmountBdt(bill.total_amount) }}</span>
            </div>
          </div>
        </div>
      </template>

      <template v-else>
        <PpArBillLinesTable
          v-if="isProxyPurchaseAr && deskBillLines.length"
          :lines="deskBillLines"
          :channel-meta="(bill?.channel_meta as Record<string, unknown> | null) ?? null"
        />
        <q-markup-table v-else flat dense class="preview-lines">
          <thead>
            <tr>
              <th class="text-left" style="width: 40px">SL</th>
              <th v-if="showLineImages" class="text-left" style="width: 56px">Image</th>
              <th class="text-left">Item</th>
              <th class="text-right">Qty</th>
              <th class="text-right">{{ isProxyPurchaseApBill ? 'Rate' : 'Sell' }}</th>
              <th v-if="totalLineDiscounts > 0" class="text-right">Discount</th>
              <th class="text-right">Total</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="(line, idx) in lines" :key="line.id">
              <td class="text-left text-grey-7">{{ idx + 1 }}</td>
              <td v-if="showLineImages" class="preview-line-image-cell">
                <SmartImage
                  :src="line.image_url ?? null"
                  :alt="line.name_snapshot"
                  img-class="preview-line-thumb"
                  fallback-class="preview-line-thumb preview-line-thumb--fallback"
                  :enable-lightbox="false"
                  :enable-edit="false"
                />
              </td>
              <td class="preview-line-item-cell">
                <BillLineItemDisplay
                  :name="line.name_snapshot"
                  :show-refs="showLineRefs"
                  :sku="line.sku ?? null"
                  :global-stock-id="line.global_stock_id > 0 ? line.global_stock_id : null"
                  :shipment-item-id="line.shipment_item_id ?? null"
                  :shipment-id="line.shipment_id ?? null"
                />
              </td>
              <td class="text-right font-mono">{{ line.quantity }}</td>
              <td class="text-right font-mono">{{ formatDeskAmount(line.sell_price_amount) }}</td>
              <td v-if="totalLineDiscounts > 0" class="text-right font-mono">
                <span v-if="Number(line.line_discount_amount ?? 0) > 0" class="text-negative">
                  -{{ formatDeskAmount(line.line_discount_amount) }}
                </span>
                <span v-else class="text-grey-6">—</span>
              </td>
              <td class="text-right font-mono">{{ formatDeskAmount(line.line_total_amount) }}</td>
            </tr>
          </tbody>
        </q-markup-table>

        <div class="row justify-end q-mt-md">
          <div class="totals-panel">
            <div v-if="billLinesQuantityTotal > 0" class="total-row">
              <span>Total qty</span>
              <span class="font-mono">{{ formatBillQuantityTotal(billLinesQuantityTotal) }}</span>
            </div>
            <div v-if="totalLineDiscounts > 0" class="total-row text-negative">
              <span>Line discounts</span><span>-{{ formatDeskAmount(totalLineDiscounts) }}</span>
            </div>
            <div v-if="bill.discount_amount" class="total-row">
              <span>Subtotal</span><span>{{ formatDeskAmount(linesSubtotal) }}</span>
            </div>
            <div v-if="bill.discount_amount" class="total-row text-negative">
              <span>Discount</span><span>-{{ formatDeskAmount(bill.discount_amount) }}</span>
            </div>
            <div v-if="bill.shipping_charge" class="total-row">
              <span>Shipping</span><span>{{ formatDeskAmount(bill.shipping_charge) }}</span>
            </div>
            <div v-if="bill.wrapping_charge" class="total-row">
              <span>Wrapping</span><span>{{ formatDeskAmount(bill.wrapping_charge) }}</span>
            </div>
            <div v-if="bill.print_charge" class="total-row">
              <span>Print</span><span>{{ formatDeskAmount(bill.print_charge) }}</span>
            </div>
            <div class="total-row text-weight-bold">
              <span>Total</span><span>{{ formatDeskAmount(bill.total_amount) }}</span>
            </div>
          </div>
        </div>
        <div v-if="billTotalInWords" class="text-caption text-italic text-grey-8 q-mt-sm text-right">
          In words: {{ billTotalInWords }}
        </div>
      </template>

      <div v-if="printTermGroups.length" class="q-mt-lg print-terms-block">
        <div class="text-overline text-grey-7">Terms and conditions</div>
        <div v-for="group in printTermGroups" :key="group.id" class="q-mt-md print-term-group">
          <div class="text-subtitle2 text-weight-bold">{{ group.title }}</div>
          <div
            v-if="group.body_html?.trim()"
            class="rich-text-body text-body2 text-grey-9 q-mt-xs"
            v-html="group.body_html"
          />
        </div>
      </div>

      <div v-if="hasBillComment" class="q-mt-md bill-preview-note">
        <div class="text-overline text-grey-7">Note</div>
        <div class="rich-text-body text-caption text-grey-9" v-html="billCommentHtml" />
      </div>

            </td>
          </tr>
        </tbody>
        <tfoot v-if="hasPrintFooter">
          <tr>
            <td class="print-doc-foot-cell">
              <div class="bill-print-footer">
                <div v-if="printFooterContact" class="bill-print-footer__contact">
                  {{ printFooterContact }}
                </div>
                <div
                  v-if="printFooterAddress"
                  class="bill-print-footer__address whitespace-pre-line"
                >
                  {{ printFooterAddress }}
                </div>
              </div>
            </td>
          </tr>
        </tfoot>
      </table>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuery, useQueryClient } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  formatAmountBdt,
  formatSettlementCurrencyAmount,
  settlementCurrencyDisplayLabel,
} from 'src/utils/currency';
import { formatAmountInWords } from 'src/utils/amountInWords';
import { parseBillPrintMeta } from '../utils/billPrintMeta';
import { useBillDetailBundleQuery } from '../composables/useBillDetailBundleQuery';
import { kernelBillLinesToStockRows } from '../utils/kernelBillLinesToStockRows';
import {
  billPreviewLineRefsCaption,
  isProxyPurchaseArBill,
} from '../utils/billLineMeta';
import { isInvWsWholesaleBill } from '../utils/wholesaleKernelBill';
import PpArBillLinesTable from '../components/PpArBillLinesTable.vue';
import { formatBillQuantityTotal, sumBillLineQuantities } from '../utils/billLineQuantityTotal';
import { isDeliveryPaperOutcomeBillSource } from '../utils/billRoutes';
import type { GlobalInvoiceDetail, GlobalInvoiceItemRow } from 'src/modules/finance/submodules/bills_pays/types/invoice';
import { billsRepository, type InvoiceBrand } from '../repositories/billsRepository';
import BillLineItemDisplay from '../components/BillLineItemDisplay.vue';
import SmartImage from 'src/components/SmartImage.vue';
import { fetchImageForExcel } from 'src/modules/shop_order/submodules/product_based_costing/utils/excelImageExport';
import ApBillPaper from '../components/ApBillPaper.vue';
import BillAdjustmentLinesTable from '../components/BillAdjustmentLinesTable.vue';
import type { BillLineDisplayRow } from '../repositories/billLinesRepository';
import ApBillPartiesBlock from '../components/ApBillPartiesBlock.vue';
import BillKernelSourceChips from '../components/BillKernelSourceChips.vue';
import { useBillDetailQuery } from '../composables/useBillDetailQuery';
import { billsQueryKeys } from '../services/billsQueryKeys';
import { apBillCurrencyBalances } from '../utils/parseApBillPaper';
import { shipmentIdFromBill } from '../utils/shipmentApBillSource';
import {
  billNoteHasVisibleContent,
  billNoteHtml,
} from '../utils/billNoteDisplay';
import {
  downloadBillInvoicePdf,
  type BillInvoicePdfInput,
  type BillPdfLine,
} from '../utils/buildBillInvoicePdf';

const BRAND_STORAGE_KEY = 'bills_pays_last_invoice_brand_id';

const authStore = useAuthStore();
const route = useRoute();
const router = useRouter();
const queryClient = useQueryClient();

const billId = computed(() => {
  const raw = route.params.billId;
  const id = Number(typeof raw === 'string' ? raw : '');
  return Number.isFinite(id) && id > 0 ? id : null;
});

const { detailQuery, itemsQuery, billLinesQuery } = useBillDetailQuery(billId);

const bill = computed(() => detailQuery.data.value as GlobalInvoiceDetail | undefined);

const tenantId = computed(() => {
  const t = authStore.selectedTenant;
  if (!t) return null;
  return t.parent_id ?? t.id;
});

const bundleQuery = useBillDetailBundleQuery(billId, tenantId);

const brandsQuery = useQuery({
  queryKey: computed(() => billsQueryKeys.brands(tenantId.value)),
  queryFn: () =>
    billsRepository.listBillBrands({ tenant_id: tenantId.value! }),
  enabled: computed(() => tenantId.value != null),
  staleTime: 60_000,
});

const brandOptions = computed(() => brandsQuery.data.value ?? []);
const selectedBrandId = ref<number | null>(null);
const selectedTermIds = ref<number[]>([]);
const showLineImages = ref(false);
const pdfDownloading = ref(false);
const printSelectionBootstrapped = ref(false);
let printPersistTimer: ReturnType<typeof setTimeout> | null = null;

const selectedBrand = computed(() =>
  brandOptions.value.find((b) => b.id === selectedBrandId.value) ?? brandOptions.value[0],
);

const brandTermsQuery = useQuery({
  queryKey: computed(() => billsQueryKeys.brandTerms(selectedBrandId.value)),
  queryFn: () =>
    billsRepository.listBillBrandTerms({ invoice_brand_id: selectedBrandId.value! }),
  enabled: computed(() => selectedBrandId.value != null),
  staleTime: 60_000,
});

const termOptions = computed(() => brandTermsQuery.data.value ?? []);

const printTermGroups = computed(() => {
  const ids = new Set(selectedTermIds.value);
  return termOptions.value.filter((t) => ids.has(t.id));
});

const bootstrapPrintSelection = () => {
  if (printSelectionBootstrapped.value) return;
  const brands = brandOptions.value;
  if (!brands.length) return;
  const inv = detailQuery.data.value;
  const meta = parseBillPrintMeta(inv?.channel_meta as Record<string, unknown> | null);
  if (meta.invoice_brand_id && brands.some((b) => b.id === meta.invoice_brand_id)) {
    selectedBrandId.value = meta.invoice_brand_id;
    selectedTermIds.value = meta.term_ids ?? [];
    printSelectionBootstrapped.value = true;
    return;
  }
  const storageKey = `${BRAND_STORAGE_KEY}_${tenantId.value ?? 0}`;
  const stored = localStorage.getItem(storageKey);
  const storedId = stored ? Number(stored) : NaN;
  if (Number.isFinite(storedId) && brands.some((b) => b.id === storedId)) {
    selectedBrandId.value = storedId;
  } else {
    selectedBrandId.value = brands[0].id;
  }
  printSelectionBootstrapped.value = true;
};

watch(
  [brandOptions, () => detailQuery.data.value],
  () => bootstrapPrintSelection(),
  { immediate: true },
);

watch(selectedBrandId, (id, prev) => {
  if (id == null || tenantId.value == null) return;
  localStorage.setItem(`${BRAND_STORAGE_KEY}_${tenantId.value}`, String(id));
  if (prev != null && prev !== id) {
    const allowed = new Set((brandTermsQuery.data.value ?? []).map((t) => t.id));
    selectedTermIds.value = selectedTermIds.value.filter((tid) => allowed.has(tid));
  }
});

const persistPrintSelection = async () => {
  if (!tenantId.value || billId.value == null) return;
  try {
    await billsRepository.patchBillPrintFromDesk({
      tenantId: tenantId.value,
      billId: billId.value,
      invoiceBrandId: selectedBrandId.value,
      termIds: selectedTermIds.value,
    });
    await queryClient.invalidateQueries({ queryKey: billsQueryKeys.detail(billId.value) });
  } catch {
    // preview still works from local picks
  }
};

const schedulePrintPersist = () => {
  if (!printSelectionBootstrapped.value) return;
  if (printPersistTimer) clearTimeout(printPersistTimer);
  printPersistTimer = setTimeout(() => {
    void persistPrintSelection();
  }, 450);
};

watch([selectedBrandId, selectedTermIds], () => schedulePrintPersist(), { deep: true });

const billCommentHtml = computed(() => billNoteHtml(bill.value?.note));
const hasBillComment = computed(() => billNoteHasVisibleContent(bill.value?.note));
const billShipmentId = computed(() => shipmentIdFromBill(bill.value) ?? null);
const isApBill = computed(() => bill.value?.invoice_type === 'ap');
const isManualComposeApBill = computed(
  () => isApBill.value && bill.value?.source_type === 'compose',
);
const isProxyPurchaseApBill = computed(
  () =>
    isApBill.value &&
    String(bill.value?.source_type ?? '').trim().toLowerCase() === 'proxy_purchase',
);

const billDocumentKind = computed(() => {
  const b = bill.value as { document_kind?: string } | undefined;
  return b?.document_kind ?? 'standard';
});
const isAdjustmentBill = computed(() => billDocumentKind.value !== 'standard');

const useFullPrintLayout = computed(
  () => Boolean(bill.value) && !isApBill.value && !isAdjustmentBill.value,
);
const showLegacyPartyHeader = computed(() => !useFullPrintLayout.value);
const showPrintLetterhead = computed(() => selectedBrandId.value != null);

const issuedToName = computed(() => {
  const p = bill.value?.profiles;
  const groupName = p?.customer_group_name?.trim();
  if (groupName) return groupName;
  return p?.name || bill.value?.recipient_name || '—';
});

const issuedToPhone = computed(
  () =>
    bill.value?.profiles?.phone?.trim()
    || bill.value?.recipient_phone?.trim()
    || null,
);

const printTotalLabel = computed(() => {
  if (!bill.value) return '—';
  const code = String(bill.value.currency_code ?? 'BDT').trim().toUpperCase();
  return formatSettlementCurrencyAmount(bill.value.total_amount, code);
});

const printFooterContact = computed(() => {
  const brand = selectedBrand.value;
  if (!brand) return '';
  const parts: string[] = [];
  if (brand.phone?.trim()) parts.push(brand.phone.trim());
  if (brand.whatsapp?.trim()) parts.push(`WhatsApp: ${brand.whatsapp.trim()}`);
  if (brand.email?.trim()) parts.push(brand.email.trim());
  return parts.join(' · ');
});

const printFooterAddress = computed(() => selectedBrand.value?.address?.trim() || '');

const hasPrintFooter = computed(
  () => Boolean(printFooterContact.value || printFooterAddress.value),
);

const isProxyPurchaseAr = computed(() => isProxyPurchaseArBill(bill.value));
const showLineRefs = computed(() => !isInvWsWholesaleBill(bill.value));
const deskBillLines = computed(() => bundleQuery.data.value?.billLines ?? []);
const documentTitle = computed(() => {
  if (billDocumentKind.value === 'credit_note') return 'Credit note';
  if (billDocumentKind.value === 'debit_note') return 'Debit note';
  return null;
});
const parentInvoiceNo = computed(() => {
  const meta = bill.value?.channel_meta as Record<string, unknown> | null;
  const adj = meta?.adjustment as Record<string, unknown> | undefined;
  const fromMeta = adj?.parent_invoice_no;
  if (typeof fromMeta === 'string' && fromMeta.trim()) return fromMeta.trim();
  return null;
});
const apCurrencyBalances = computed(() => {
  if (!isApBill.value || !bill.value) return null;
  return apBillCurrencyBalances(
    bill.value.channel_meta as Record<string, unknown> | null,
    bill.value.paid_amount,
    bill.value.due_amount,
  );
});

const billSettlementCurrencyLabel = computed(() => {
  const code = apCurrencyBalances.value?.[0]?.currency_code ?? bill.value?.currency_code;
  if (!code) return null;
  return settlementCurrencyDisplayLabel(code);
});
const lines = computed((): GlobalInvoiceItemRow[] => {
  const bundle = bundleQuery.data.value;
  const stockItems = bundle?.stockItems;
  if (stockItems?.length) return stockItems;
  const fromQuery = itemsQuery.data.value;
  if (fromQuery?.length) return fromQuery;
  const id = billId.value;
  if (
    bundle?.billLines?.length &&
    id != null &&
    (!isApBill.value || isProxyPurchaseApBill.value) &&
    !isAdjustmentBill.value
  ) {
    return kernelBillLinesToStockRows(bundle.billLines, id);
  }
  return fromQuery ?? [];
});

const billLinesQuantityTotal = computed(() => sumBillLineQuantities(lines.value));
const linesSubtotal = computed(() =>
  lines.value.reduce((sum, l) => sum + Number(l.line_total_amount ?? 0), 0),
);
const totalLineDiscounts = computed(() =>
  lines.value.reduce((sum, l) => sum + Number(l.line_discount_amount ?? 0), 0),
);

const showArKernelSource = computed(() => {
  if (isApBill.value || !bill.value) return false;
  return isDeliveryPaperOutcomeBillSource(bill.value.source_type, bill.value.source_key ?? null);
});

const deliveryPaperShopOrderId = computed(() => {
  const b = bill.value;
  if (!b) return null;
  const meta = b.channel_meta as Record<string, unknown> | null;
  const fromMeta = meta?.shop_order_id;
  if (fromMeta != null && Number(fromMeta) > 0) return Number(fromMeta);
  if (b.source_type === 'shop_order' && b.source_id != null) {
    const id = Number(b.source_id);
    return Number.isFinite(id) && id > 0 ? id : null;
  }
  return null;
});

const billCurrencyCode = computed(() =>
  String(bill.value?.currency_code ?? 'BDT').trim().toUpperCase(),
);

const billTotalInWords = computed(() =>
  bill.value ? formatAmountInWords(Number(bill.value.total_amount ?? 0), billCurrencyCode.value) : null,
);

function formatDeskAmount(value: number | string | null | undefined): string {
  if (isApBill.value && !isProxyPurchaseApBill.value) return formatAmountBdt(value);
  return formatSettlementCurrencyAmount(value, billCurrencyCode.value);
}

const adjustmentLineRows = computed((): BillLineDisplayRow[] => {
  if (!isAdjustmentBill.value) return [];
  const fromQuery = billLinesQuery.data.value;
  if (fromQuery?.length) {
    return fromQuery;
  }
  if (isApBill.value) {
    return [];
  }
  return lines.value.map((line) => ({
    id: line.id,
    name_snapshot: line.name_snapshot ?? 'Line',
    currency_code: 'BDT',
    line_total_amount: Number(line.line_total_amount ?? 0),
    books_amount: Number(line.line_total_amount ?? 0),
    quantity: Number(line.quantity ?? 1),
  }));
});

const adjustmentReason = computed(() => {
  const meta = bill.value?.channel_meta as Record<string, unknown> | null;
  const adj = meta?.adjustment as Record<string, unknown> | undefined;
  const fromMeta = adj?.reason;
  if (typeof fromMeta === 'string' && fromMeta.trim()) return fromMeta.trim();
  const note = bill.value?.note?.trim();
  return note || null;
});

const profileName = computed(
  () => bill.value?.profiles?.name || bill.value?.recipient_name || '—',
);

const fromPartyName = computed(
  () =>
    bill.value?.to_profile?.name
    || selectedBrand.value?.name
    || '—',
);
const fromPartyAddress = computed(
  () => bill.value?.to_profile?.address ?? selectedBrand.value?.address ?? null,
);
const toPartyName = computed(
  () =>
    bill.value?.from_profile?.name
    || bill.value?.profiles?.name
    || bill.value?.recipient_name
    || '—',
);
const toPartyAddress = computed(
  () =>
    bill.value?.from_profile?.address
    ?? bill.value?.profiles?.address
    ?? bill.value?.recipient_address
    ?? null,
);
const toPartyPhone = computed(
  () =>
    bill.value?.from_profile?.phone
    ?? bill.value?.profiles?.phone
    ?? bill.value?.recipient_phone
    ?? null,
);

const goBack = () => {
  if (typeof window !== 'undefined' && window.history.length > 1) {
    router.back();
    return;
  }
  const tenantSlug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  router.push({ name: 'app-bills-page', params: tenantSlug ? { tenantSlug } : {} });
};

const goBrands = () => {
  const tenantSlug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  router.push({
    name: 'app-bill-brands-page',
    params: tenantSlug ? { tenantSlug } : {},
  });
};

function formatPdfAmount(value: number | string | null | undefined): string {
  const formatted = formatDeskAmount(value);
  if (formatted.includes('৳')) {
    return `${formatted.replace('৳', '')}/-`;
  }
  return formatted;
}

function formatAdjustmentLineAmount(line: BillLineDisplayRow): string {
  const code = (line.currency_code || 'BDT').toUpperCase();
  const amt = Number(line.line_total_amount ?? 0);
  if (code === 'BDT') return `${formatAmountBdt(amt)}/-`;
  const formatted = amt.toLocaleString(undefined, {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
  return `${code} ${formatted}`;
}

const buildBillPdfInput = (): BillInvoicePdfInput => {
  const b = bill.value!;
  let pdfLines: BillPdfLine[] = [];
  if (isAdjustmentBill.value) {
    pdfLines = adjustmentLineRows.value.map((line) => ({
      kind: 'adjustment' as const,
      name: line.name_snapshot ?? 'Line',
      amount: formatAdjustmentLineAmount(line),
      booksBdt: `${formatAmountBdt(line.books_amount)}/-`,
    }));
  } else if (lines.value.length) {
    pdfLines = lines.value.map((line) => ({
      kind: 'standard' as const,
      name: line.name_snapshot ?? 'Line',
      refs: billPreviewLineRefsCaption(b, {
        sku: line.sku ?? null,
        globalStockId: line.global_stock_id > 0 ? line.global_stock_id : null,
        shipmentItemId: line.shipment_item_id ?? null,
        shipmentId: line.shipment_id ?? null,
      }),
      quantity: String(line.quantity ?? ''),
      sell: formatPdfAmount(line.sell_price_amount),
      discount: formatPdfAmount(line.line_discount_amount),
      total: formatPdfAmount(line.line_total_amount),
    }));
  }

  return {
    brandName: selectedBrand.value?.name,
    documentTitle: documentTitle.value,
    invoiceNo: b.invoice_no,
    invoiceDate: b.invoice_date,
    dueDate: b.due_date ?? null,
    parentInvoiceNo: parentInvoiceNo.value,
    heroTotal: formatPdfAmount(b.total_amount),
    issuedToName: issuedToName.value,
    issuedToPhone: issuedToPhone.value,
    adjustmentReason: isAdjustmentBill.value ? adjustmentReason.value : null,
    showDiscounts: totalLineDiscounts.value > 0,
    lines: pdfLines,
    totalQty:
      !isAdjustmentBill.value && billLinesQuantityTotal.value > 0
        ? formatBillQuantityTotal(billLinesQuantityTotal.value)
        : null,
    discountAmount: b.discount_amount ? formatPdfAmount(b.discount_amount) : null,
    shippingCharge: b.shipping_charge ? formatPdfAmount(b.shipping_charge) : null,
    wrappingCharge: b.wrapping_charge ? formatPdfAmount(b.wrapping_charge) : null,
    printCharge: b.print_charge ? formatPdfAmount(b.print_charge) : null,
    billTotal: formatPdfAmount(b.total_amount),
    amountInWords: billTotalInWords.value,
    paidAmount:
      isAdjustmentBill.value && b.paid_amount != null
        ? `${formatAmountBdt(b.paid_amount)}/-`
        : null,
    dueAmount:
      isAdjustmentBill.value && b.due_amount != null
        ? `${formatAmountBdt(b.due_amount)}/-`
        : null,
    showBooksTotals: isAdjustmentBill.value,
    terms: printTermGroups.value.map((t) => ({
      title: t.title,
      bodyHtml: t.body_html ?? '',
    })),
    footerContact: printFooterContact.value,
    footerAddress: printFooterAddress.value,
  };
};

function arrayBufferToDataUrl(buffer: ArrayBuffer, extension: string): string {
  const bytes = new Uint8Array(buffer);
  let binary = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return `data:image/${extension};base64,${btoa(binary)}`;
}

const onDownloadPdf = async () => {
  if (!bill.value || pdfDownloading.value) return;
  pdfDownloading.value = true;
  try {
    const pdfInput = buildBillPdfInput();
    if (showLineImages.value && !isAdjustmentBill.value && lines.value.length) {
      const images = await Promise.all(
        lines.value.map(async (line) => {
          const url = line.image_url?.trim();
          if (!url) return null;
          const img = await fetchImageForExcel(url);
          return img ? arrayBufferToDataUrl(img.buffer, img.extension) : null;
        }),
      );
      pdfInput.showImages = true;
      pdfInput.lines = pdfInput.lines.map((line, i) =>
        line.kind === 'standard' ? { ...line, imageDataUrl: images[i] ?? null } : line,
      );
    }
    await downloadBillInvoicePdf(pdfInput);
  } finally {
    pdfDownloading.value = false;
  }
};
</script>

<style scoped>
.preview-sheet {
  max-width: 800px;
  margin: 0 auto;
  background: #fff;
  border: 1px solid var(--tf-neutral-border, #e7e1d8);
  border-radius: 8px;
}
.print-doc {
  width: 100%;
  border-collapse: collapse;
  table-layout: fixed;
}
.print-doc-body-cell,
.print-doc-foot-cell,
.print-doc-head-cell {
  padding: 0;
  vertical-align: top;
}
.print-only-thead {
  display: none;
}
.print-invoice-title {
  font-size: 2rem;
  line-height: 1.1;
  letter-spacing: 0.04em;
}
.print-hero-total {
  white-space: nowrap;
}
.bill-print-footer {
  padding: 10px 4px 4px;
  text-align: center;
  font-size: 11px;
  line-height: 1.4;
  color: #64748b;
  border-top: 1px solid var(--tf-neutral-border, #e7e1d8);
}
.bill-print-footer__contact {
  margin-bottom: 2px;
}
.bill-print-footer__address {
  font-size: 10px;
}
.totals-panel {
  min-width: 200px;
  font-size: 13px;
}
.total-row {
  display: flex;
  justify-content: space-between;
  gap: 1rem;
  margin-bottom: 4px;
}

.ap-bill-balance-group--spaced {
  margin-top: 0.65rem;
  padding-top: 0.65rem;
  border-top: 1px solid var(--tf-neutral-border, #e2e8f0);
}
.preview-lines {
  width: 100%;
}
.preview-lines th {
  font-size: 11px;
  color: #64748b;
}
.preview-line-item-cell {
  vertical-align: top;
  max-width: 300px;
}
.preview-line-image-cell {
  vertical-align: top;
  width: 56px;
}
:deep(.preview-line-thumb) {
  width: 40px;
  height: 40px;
  min-width: 40px;
  object-fit: contain;
  border-radius: 4px;
  background: #f1f5f9;
}
:deep(.preview-line-thumb--fallback) {
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 9px;
  color: #94a3b8;
  text-align: center;
}
@media print {
  .no-print {
    display: none !important;
  }
  .print-only-thead {
    display: table-header-group;
  }
  .print-doc {
    width: 100%;
  }
  .print-doc thead {
    display: table-header-group;
  }
  .print-doc tfoot {
    display: table-footer-group;
  }
  .print-doc tbody {
    display: table-row-group;
  }
  .print-doc-head-cell {
    font-size: 9px;
    padding-bottom: 4px;
    color: #475569;
  }
  .preview-sheet {
    border: none;
    box-shadow: none;
    border-radius: 0;
    max-width: none;
    padding: 0 !important;
    margin: 0;
  }
  .print-invoice-title {
    font-size: 1.75rem;
  }
  .print-hero-total {
    font-size: 1.35rem !important;
  }
  .print-header-block {
    margin-bottom: 0.5rem !important;
  }
  .issued-to-block {
    margin-bottom: 0.5rem !important;
  }
  .print-terms-block {
    margin-top: 0.75rem !important;
  }
  .print-term-group {
    margin-top: 0.35rem !important;
  }
  .bill-print-footer {
    padding: 5px 0 0;
    font-size: 9px;
    border-top: 1px solid #cbd5e1;
  }
  .bill-print-footer__address {
    font-size: 8px;
  }
  .preview-lines th,
  .preview-lines td {
    font-size: 10px;
    padding: 4px 6px;
  }
  .preview-line-item-cell {
    max-width: none;
  }
  .preview-line-item-cell img {
    print-color-adjust: exact;
    -webkit-print-color-adjust: exact;
  }
}
</style>

<style lang="scss" scoped>
.bill-preview-note .rich-text-body :deep(p) {
  margin-top: 0;
  margin-bottom: 6px;
  line-height: 1.45;
}

.bill-preview-note .rich-text-body :deep(ul),
.bill-preview-note .rich-text-body :deep(ol) {
  padding-left: 18px;
  margin-top: 0;
  margin-bottom: 6px;
}

.print-term-group .rich-text-body :deep(p) {
  margin-top: 0;
  margin-bottom: 6px;
  line-height: 1.45;
}

.print-term-group .rich-text-body :deep(ul),
.print-term-group .rich-text-body :deep(ol) {
  padding-left: 18px;
  margin-top: 0;
  margin-bottom: 6px;
}
</style>

<style lang="scss">
@media print {
  @page {
    margin: 8mm 8mm 10mm;
  }
  .q-header,
  .q-drawer,
  .q-footer,
  .workspace-shell-toolbar {
    display: none !important;
  }
  .q-page-container {
    padding-top: 0 !important;
  }
  .bill-preview-page {
    padding: 0 !important;
  }
}
</style>
