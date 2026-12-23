<template>
  <q-page class="delivery-paper-preview-page q-pa-sm">
    <div class="row items-center justify-between q-mb-md no-print">
      <q-btn flat dense no-caps icon="ph ph-arrow-left" label="Back" @click="goBack" />
      <div class="row items-center q-gutter-sm">
        <span v-if="saveStatus === 'saved' && !hasUnsavedChanges" class="text-caption text-positive">Saved</span>
        <span v-else-if="saveStatus === 'error'" class="text-caption text-negative">Save failed</span>
        <q-btn
          v-if="hasUnsavedChanges"
          unelevated
          dense
          no-caps
          color="positive"
          icon="ph ph-floppy-disk"
          label="Save"
          :loading="saveStatus === 'saving'"
          :disable="saveStatus === 'saving'"
          @click="persistLineBatches"
        />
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
        <q-toggle v-model="showLineImages" dense label="Show images" />
        <q-toggle v-model="showBatchCodes" dense label="Show batch codes" />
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
      </div>
    </div>

    <div v-if="detailQuery.isPending.value" class="preview-sheet q-pa-md" aria-busy="true">
      <q-skeleton type="text" width="32%" class="text-h6" />
      <q-skeleton type="text" width="22%" class="q-mt-sm q-mb-md" />
      <TfSkeletonRows :rows="8" :cols="showLineImages ? 5 : 4" />
    </div>

    <div v-else-if="bill" class="preview-sheet q-pa-md">
      <div v-if="selectedBrand?.name" class="text-center text-subtitle2 text-weight-medium q-mb-md">
        {{ selectedBrand.name }}
      </div>

      <div class="q-mb-md">
        <div class="text-h5 text-weight-bold">DELIVERY NOTE</div>
        <div class="row items-center justify-between q-mt-xs">
          <div class="text-subtitle1 text-weight-bold">Invoice: {{ bill.invoice_no }}</div>
          <div class="text-body2 text-grey-8">Date: {{ bill.invoice_date }}</div>
        </div>
      </div>

      <div class="q-mb-md">
        <div class="text-overline text-grey-7">Deliver to</div>
        <div class="text-subtitle1 text-weight-bold">{{ deliverToName }}</div>
        <div v-if="deliverToPhone" class="text-body2 text-grey-8">{{ deliverToPhone }}</div>
        <div v-if="deliverToAddress" class="text-body2 text-grey-8">{{ deliverToAddress }}</div>
      </div>

      <q-markup-table flat dense class="preview-lines">
        <thead>
          <tr>
            <th class="text-left" style="width: 40px">SL</th>
            <th v-if="showLineImages" class="text-left" style="width: 56px">Image</th>
            <th class="text-left">Item</th>
            <th class="text-right" style="width: 72px">Qty</th>
            <th class="text-center" style="width: 56px">Check</th>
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
              <div class="delivery-item-name">{{ line.name_snapshot }}</div>
              <q-input
                v-if="showBatchCodes"
                :model-value="getLineBatchText(line.id)"
                dense
                outlined
                autogrow
                hide-bottom-space
                prefix="Batch:"
                placeholder="Comma-separated batch codes"
                class="q-mt-xs batch-input"
                @update:model-value="(val) => onUpdateLineBatchText(line.id, val)"
              />
            </td>
            <td class="text-right text-weight-bold text-subtitle1 font-mono">{{ line.quantity }}</td>
            <td class="text-center">
              <div class="delivery-check-box" aria-hidden="true" />
            </td>
          </tr>
        </tbody>
      </q-markup-table>

      <div v-if="billLinesQuantityTotal > 0" class="row justify-end q-mt-md">
        <div class="text-subtitle2 text-weight-bold">
          Total qty: <span class="font-mono">{{ formatBillQuantityTotal(billLinesQuantityTotal) }}</span>
        </div>
      </div>

      <div v-if="hasPrintFooter" class="q-mt-xl text-center text-caption text-grey-7">
        <div v-if="printFooterContact">{{ printFooterContact }}</div>
        <div v-if="printFooterAddress" class="q-mt-xs">{{ printFooterAddress }}</div>
      </div>
    </div>

    <TfEmptyState
      v-else
      icon="ph ph-receipt"
      title="Bill not found"
      message="This bill could not be loaded."
    />
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuery, useQueryClient } from '@tanstack/vue-query';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import SmartImage from 'src/components/SmartImage.vue';
import { supabase } from 'src/boot/supabase';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { fetchImageForExcel } from 'src/modules/shop_order/submodules/product_based_costing/utils/excelImageExport';
import type { GlobalInvoiceDetail, GlobalInvoiceItemRow } from '../types/invoice';
import { billsRepository } from '../repositories/billsRepository';
import { billsQueryKeys } from '../services/billsQueryKeys';
import { useBillDetailQuery } from '../composables/useBillDetailQuery';
import { useBillDetailBundleQuery } from '../composables/useBillDetailBundleQuery';
import { kernelBillLinesToStockRows } from '../utils/kernelBillLinesToStockRows';
import { formatBillQuantityTotal, sumBillLineQuantities } from '../utils/billLineQuantityTotal';
import { parseBillPrintMeta } from '../utils/billPrintMeta';
import {
  normalizeBatchCodeList,
  parseBillDeliveryNoteMeta,
  resolveLineBatchCodes,
} from '../utils/billDeliveryNoteMeta';
import {
  downloadBillDeliveryNotePdf,
  type BillDeliveryNotePdfInput,
} from '../utils/buildBillDeliveryNotePdf';

const BRAND_STORAGE_KEY = 'bills_pays_last_invoice_brand_id';

const route = useRoute();
const router = useRouter();
const queryClient = useQueryClient();
const authStore = useAuthStore();

const billId = computed(() => {
  const raw = route.params.billId;
  const id = Number(typeof raw === 'string' ? raw : '');
  return Number.isFinite(id) && id > 0 ? id : null;
});

const tenantId = computed(() => {
  const t = authStore.selectedTenant;
  if (!t) return null;
  return t.parent_id ?? t.id;
});

const { detailQuery, itemsQuery } = useBillDetailQuery(billId);
const bundleQuery = useBillDetailBundleQuery(billId, tenantId);
const bill = computed(() => detailQuery.data.value as GlobalInvoiceDetail | undefined);

const brandsQuery = useQuery({
  queryKey: computed(() => billsQueryKeys.brands(tenantId.value)),
  queryFn: () => billsRepository.listBillBrands({ tenant_id: tenantId.value! }),
  enabled: computed(() => tenantId.value != null),
  staleTime: 60_000,
});

const brandOptions = computed(() => brandsQuery.data.value ?? []);
const selectedBrandId = ref<number | null>(null);
const showLineImages = ref(true);
const showBatchCodes = ref(true);
const pdfDownloading = ref(false);
const saveStatus = ref<'idle' | 'saving' | 'saved' | 'error'>('idle');
const lineBatchTextMap = ref<Record<string, string>>({});
const savedLineBatchesSnapshot = ref<string>('{}');
const batchesBootstrapped = ref(false);
const editedLineIds = ref<Set<number>>(new Set());

const selectedBrand = computed(
  () => brandOptions.value.find((b) => b.id === selectedBrandId.value) ?? brandOptions.value[0],
);

watch(
  [brandOptions, () => detailQuery.data.value],
  () => {
    if (selectedBrandId.value != null) return;
    const brands = brandOptions.value;
    if (!brands.length) return;
    const meta = parseBillPrintMeta(bill.value?.channel_meta as Record<string, unknown> | null);
    if (meta.invoice_brand_id && brands.some((b) => b.id === meta.invoice_brand_id)) {
      selectedBrandId.value = meta.invoice_brand_id;
      return;
    }
    const stored = localStorage.getItem(`${BRAND_STORAGE_KEY}_${tenantId.value ?? 0}`);
    const storedId = stored ? Number(stored) : NaN;
    selectedBrandId.value =
      Number.isFinite(storedId) && brands.some((b) => b.id === storedId) ? storedId : brands[0].id;
  },
  { immediate: true },
);

const lines = computed((): GlobalInvoiceItemRow[] => {
  const bundle = bundleQuery.data.value;
  const stockItems = bundle?.stockItems;
  if (stockItems?.length) return stockItems;
  const fromQuery = itemsQuery.data.value;
  if (fromQuery?.length) return fromQuery;
  const id = billId.value;
  if (bundle?.billLines?.length && id != null && bill.value?.invoice_type !== 'ap') {
    return kernelBillLinesToStockRows(bundle.billLines, id);
  }
  return fromQuery ?? [];
});

const billLinesQuantityTotal = computed(() => sumBillLineQuantities(lines.value));

const lineProductIdMap = computed(() => {
  const map = new Map<number, number>();
  for (const bl of bundleQuery.data.value?.billLines ?? []) {
    if (bl.product_id != null && bl.product_id > 0) {
      map.set(bl.id, bl.product_id);
    }
  }
  return map;
});

const productIds = computed(() => [
  ...new Set([...lineProductIdMap.value.values()]),
]);

const shipmentIds = computed(() => [
  ...new Set(
    lines.value
      .map((l) => l.shipment_id)
      .filter((id): id is number => id != null && Number.isFinite(id) && id > 0),
  ),
]);

const productBatchesQuery = useQuery({
  queryKey: computed(() => ['delivery-paper-product-batches', ...productIds.value]),
  queryFn: async () => {
    const { data, error } = await supabase
      .from('products')
      .select('id, batch_code_manufacture_date')
      .in('id', productIds.value);
    if (error) throw error;
    const map: Record<number, string> = {};
    for (const row of data ?? []) {
      const code = row.batch_code_manufacture_date?.trim();
      if (code) map[row.id] = code;
    }
    return map;
  },
  enabled: computed(() => productIds.value.length > 0),
  staleTime: 60_000,
});

const shipmentBatchesQuery = useQuery({
  queryKey: computed(() => ['delivery-paper-shipment-batches', ...shipmentIds.value]),
  queryFn: async () => {
    const { data: lists, error: listErr } = await supabase
      .from('batch_code_lists')
      .select('id, shipment_id')
      .in('shipment_id', shipmentIds.value);
    if (listErr) throw listErr;
    const listIds = (lists ?? []).map((l) => l.id);
    if (!listIds.length) return [] as Array<{ shipment_id: number; batch_code_no: string; barcode: string | null; product_code: string | null }>;
    const listToShipment = new Map<number, number>();
    for (const l of lists ?? []) {
      if (l.shipment_id != null) listToShipment.set(l.id, l.shipment_id);
    }
    const { data: items, error: itemErr } = await supabase
      .from('batch_code_items')
      .select('list_id, batch_code_no, barcode, product_code')
      .in('list_id', listIds);
    if (itemErr) throw itemErr;
    return (items ?? [])
      .map((it) => ({
        shipment_id: listToShipment.get(it.list_id) ?? 0,
        batch_code_no: (it.batch_code_no ?? '').trim(),
        barcode: it.barcode?.trim() || null,
        product_code: it.product_code?.trim() || null,
      }))
      .filter((it) => it.shipment_id > 0 && Boolean(it.batch_code_no));
  },
  enabled: computed(() => shipmentIds.value.length > 0),
  staleTime: 60_000,
});

const matchingShipmentBatchCodes = (line: GlobalInvoiceItemRow): string[] => {
  const shipId = line.shipment_id;
  if (!shipId) return [];
  const items = (shipmentBatchesQuery.data.value ?? []).filter((it) => it.shipment_id === shipId);
  const sku = line.sku?.trim().toLowerCase();
  if (!sku) return [];
  return normalizeBatchCodeList(
    items
      .filter(
        (it) =>
          it.barcode?.toLowerCase() === sku || it.product_code?.toLowerCase() === sku,
      )
      .map((it) => it.batch_code_no),
  );
};

watch(
  [
    lines,
    () => bill.value?.channel_meta,
    () => productBatchesQuery.data.value,
    () => shipmentBatchesQuery.data.value,
    () => productBatchesQuery.isPending.value,
    () => shipmentBatchesQuery.isPending.value,
  ],
  () => {
    if (batchesBootstrapped.value) return;
    if (!bill.value || !lines.value.length) return;
    if (productIds.value.length > 0 && productBatchesQuery.isPending.value) return;
    if (shipmentIds.value.length > 0 && shipmentBatchesQuery.isPending.value) return;

    const saved = parseBillDeliveryNoteMeta(
      bill.value.channel_meta as Record<string, unknown> | null,
    ).line_batches;
    const prodMap = productBatchesQuery.data.value ?? {};
    const snapshotPayload: Record<string, string[]> = {};
    const next: Record<string, string> = {};
    for (const line of lines.value) {
      const pid = lineProductIdMap.value.get(line.id);
      const codes = resolveLineBatchCodes({
        lineId: line.id,
        savedLineBatches: saved,
        productBatchCode: pid ? prodMap[pid] ?? null : null,
        shipmentBatchCodes: matchingShipmentBatchCodes(line),
      });
      const key = String(line.id);
      snapshotPayload[key] = codes;
      next[key] = editedLineIds.value.has(line.id)
        ? (lineBatchTextMap.value[key] ?? '')
        : codes.join(', ');
    }
    lineBatchTextMap.value = next;
    savedLineBatchesSnapshot.value = JSON.stringify(snapshotPayload);
    batchesBootstrapped.value = true;
  },
  { immediate: true },
);

const getLineBatchText = (lineId: number): string => lineBatchTextMap.value[String(lineId)] ?? '';

const getLineBatches = (lineId: number): string[] =>
  normalizeBatchCodeList(getLineBatchText(lineId));

const buildLineBatchesPayload = (): Record<string, string[]> => {
  const out: Record<string, string[]> = {};
  for (const [key, text] of Object.entries(lineBatchTextMap.value)) {
    out[key] = normalizeBatchCodeList(text);
  }
  return out;
};

const hasUnsavedChanges = computed(() => {
  if (!batchesBootstrapped.value) {
    return editedLineIds.value.size > 0;
  }
  return JSON.stringify(buildLineBatchesPayload()) !== savedLineBatchesSnapshot.value;
});

const persistLineBatches = async () => {
  if (!tenantId.value || billId.value == null) return;
  saveStatus.value = 'saving';
  try {
    const payload = buildLineBatchesPayload();
    await billsRepository.patchBillDeliveryNoteFromDesk({
      tenantId: tenantId.value,
      billId: billId.value,
      lineBatches: payload,
    });
    savedLineBatchesSnapshot.value = JSON.stringify(payload);
    editedLineIds.value = new Set();
    await queryClient.invalidateQueries({
      queryKey: billsQueryKeys.detail(billId.value),
      refetchType: 'none',
    });
    saveStatus.value = 'saved';
  } catch {
    saveStatus.value = 'error';
  }
};

const onUpdateLineBatchText = (lineId: number, value: string | number | null) => {
  if (!editedLineIds.value.has(lineId)) {
    const nextEdited = new Set(editedLineIds.value);
    nextEdited.add(lineId);
    editedLineIds.value = nextEdited;
  }
  lineBatchTextMap.value = {
    ...lineBatchTextMap.value,
    [String(lineId)]: value == null ? '' : String(value),
  };
  if (saveStatus.value === 'saved' || saveStatus.value === 'error') {
    saveStatus.value = 'idle';
  }
};

const deliverToName = computed(() => {
  const p = bill.value?.profiles;
  const groupName = p?.customer_group_name?.trim();
  if (groupName) return groupName;
  return p?.name || bill.value?.recipient_name || '—';
});

const deliverToPhone = computed(
  () => bill.value?.profiles?.phone?.trim() || bill.value?.recipient_phone?.trim() || null,
);

const deliverToAddress = computed(
  () =>
    bill.value?.from_profile?.address
    ?? bill.value?.profiles?.address
    ?? bill.value?.recipient_address
    ?? null,
);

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
const hasPrintFooter = computed(() => Boolean(printFooterContact.value || printFooterAddress.value));

const goBack = () => {
  if (typeof window !== 'undefined' && window.history.length > 1) {
    router.back();
    return;
  }
  const tenantSlug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  if (billId.value != null) {
    void router.push({
      name: 'app-bill-detail-page',
      params: { ...(tenantSlug ? { tenantSlug } : {}), billId: String(billId.value) },
    });
    return;
  }
  void router.push({ name: 'app-bills-page', params: tenantSlug ? { tenantSlug } : {} });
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
  const b = bill.value;
  if (!b || pdfDownloading.value) return;
  pdfDownloading.value = true;
  try {
    const images =
      showLineImages.value && lines.value.length
        ? await Promise.all(
            lines.value.map(async (line) => {
              const url = line.image_url?.trim();
              if (!url) return null;
              const img = await fetchImageForExcel(url);
              return img ? arrayBufferToDataUrl(img.buffer, img.extension) : null;
            }),
          )
        : [];
    const input: BillDeliveryNotePdfInput = {
      brandName: selectedBrand.value?.name,
      invoiceNo: b.invoice_no,
      invoiceDate: b.invoice_date,
      deliverToName: deliverToName.value,
      deliverToPhone: deliverToPhone.value,
      deliverToAddress: deliverToAddress.value,
      showImages: showLineImages.value,
      showBatchCodes: showBatchCodes.value,
      lines: lines.value.map((line, i) => ({
        name: line.name_snapshot ?? 'Line',
        imageDataUrl: showLineImages.value ? (images[i] ?? null) : null,
        quantity: String(line.quantity ?? ''),
        batchCodes: showBatchCodes.value ? getLineBatches(line.id) : [],
      })),
      totalQty:
        billLinesQuantityTotal.value > 0
          ? formatBillQuantityTotal(billLinesQuantityTotal.value)
          : null,
      footerContact: printFooterContact.value,
      footerAddress: printFooterAddress.value,
    };
    await downloadBillDeliveryNotePdf(input);
  } finally {
    pdfDownloading.value = false;
  }
};
</script>

<style scoped>
.preview-sheet {
  max-width: 820px;
  margin: 0 auto;
  background: #fff;
  border: 1px solid var(--tf-neutral-border, #e7e1d8);
  border-radius: 8px;
}

.preview-lines th {
  font-size: 11px;
  font-weight: 600;
  color: var(--tf-muted, #6b7280);
  text-transform: uppercase;
  letter-spacing: 0.04em;
}

.preview-line-image-cell {
  width: 56px;
}

.preview-line-item-cell {
  min-width: 240px;
}

.delivery-item-name {
  white-space: normal;
  word-break: break-word;
  overflow-wrap: anywhere;
  line-height: 1.35;
}

.batch-input :deep(.q-field__prefix) {
  font-size: 12px;
  color: var(--tf-muted, #6b7280);
}

.delivery-check-box {
  width: 18px;
  height: 18px;
  border: 1.5px solid #444;
  border-radius: 2px;
  margin: 0 auto;
}

:deep(.preview-line-thumb) {
  width: 44px;
  height: 44px;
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
  width: 44px;
  height: 44px;
  border-radius: 4px;
  background: #f1f5f9;
}
</style>
