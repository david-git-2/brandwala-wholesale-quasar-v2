<template>
  <q-dialog
    :model-value="modelValue"
    @update:model-value="emit('update:modelValue', $event)"
  >
    <q-card class="stock-label-dialog">
      <q-card-section class="row items-center justify-between q-py-sm q-px-md stock-label-dialog__header">
        <div class="row items-center q-gutter-x-sm">
          <q-icon name="ph ph-barcode" size="20px" color="primary" />
          <div>
            <div class="text-subtitle1 text-weight-semibold">Print Stock Labels</div>
            <div class="text-caption stock-label-dialog__muted">
              {{ items.length }} {{ items.length === 1 ? 'lot' : 'lots' }} · {{ totalLabels }}
              {{ totalLabels === 1 ? 'label' : 'labels' }} total
            </div>
          </div>
        </div>
        <q-btn
          flat
          round
          dense
          :ripple="false"
          icon="ph ph-x"
          aria-label="Close"
          @click="emit('update:modelValue', false)"
        />
      </q-card-section>

      <q-separator />

      <q-card-section class="q-pa-md column q-gutter-y-md">
        <div class="row q-col-gutter-sm items-end">
          <div class="col-12 col-sm-4">
            <div class="text-caption text-weight-medium q-mb-xs">Symbology</div>
            <q-select
              v-model="symbology"
              :options="symbologyOptions"
              outlined
              dense
              hide-bottom-space
              emit-value
              map-options
            />
          </div>

          <div class="col-12 col-sm-4">
            <div class="text-caption text-weight-medium q-mb-xs">Label Size</div>
            <q-select
              v-model="sizePreset"
              :options="sizePresetOptions"
              outlined
              dense
              hide-bottom-space
              emit-value
              map-options
            />
          </div>

          <div class="col-12 col-sm-4">
            <div class="text-caption text-weight-medium q-mb-xs">Copies / Lot</div>
            <q-input
              v-model.number="copiesPerLot"
              type="number"
              outlined
              dense
              hide-bottom-space
              :min="1"
              :max="200"
              :disable="matchLotQuantity"
            />
          </div>
        </div>

        <div class="row items-center q-gutter-x-md q-gutter-y-xs">
          <q-checkbox v-model="matchLotQuantity" dense label="Match each lot's on-hand qty" />
          <q-checkbox v-model="showMeta" dense label="Show condition & bin" />
        </div>

        <div>
          <div class="row items-center justify-between q-mb-xs">
            <span class="text-caption text-weight-medium">Label Preview</span>
            <span class="text-caption stock-label-dialog__muted">
              {{ previewEntries.length }} of {{ items.length }} lot(s) shown
            </span>
          </div>

          <div class="stock-label-preview-grid">
            <div
              v-for="entry in previewEntries"
              :key="entry.row.id"
              class="stock-label-card"
              :class="`stock-label-card--${sizePreset}`"
            >
              <div class="stock-label-card__name">{{ entry.row.item_name }}</div>
              <div v-if="showMeta" class="stock-label-card__meta">
                <span>{{ entry.gradeLabel }}</span>
                <span v-if="entry.locationText">· {{ entry.locationText }}</span>
              </div>

              <div
                class="stock-label-card__codes"
                :class="{ 'stock-label-card__codes--both': symbology === 'both' }"
              >
                <div v-if="symbology === 'code128' || symbology === 'both'" class="stock-label-card__bar">
                  <Code128Barcode :value="entry.sku" :height="34" :width="1.3" :margin="2" />
                </div>
                <QrCodeSvg
                  v-if="symbology === 'qr' || symbology === 'both'"
                  :value="entry.sku"
                  :size="symbology === 'both' ? 52 : 70"
                  :margin="1"
                />
              </div>

              <div class="stock-label-card__sku font-mono">{{ entry.sku }}</div>
              <div class="stock-label-card__copies">
                × {{ resolveCopies(entry.row) }}
              </div>
            </div>
          </div>
        </div>
      </q-card-section>

      <q-separator />

      <q-card-actions align="right" class="q-pa-sm q-px-md">
        <q-btn
          flat
          no-caps
          :ripple="false"
          label="Cancel"
          @click="emit('update:modelValue', false)"
        />
        <q-btn
          color="primary"
          unelevated
          no-caps
          :ripple="false"
          icon="ph ph-printer"
          :label="`Print ${totalLabels} ${totalLabels === 1 ? 'Label' : 'Labels'}`"
          :loading="printing"
          :disable="totalLabels <= 0"
          @click="onPrint"
        />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useQuasar } from 'quasar';
import Code128Barcode from 'src/components/barcode/Code128Barcode.vue';
import QrCodeSvg from 'src/components/barcode/QrCodeSvg.vue';
import {
  generateCode128SvgMarkup,
  generateQrSvgMarkup,
} from 'src/components/barcode/barcodeSvgExport';
import type { GlobalStock } from '../repositories/globalStockRepository';
import { formatGlobalStockSku } from '../utils/globalStockSku';

type LabelSymbology = 'code128' | 'qr' | 'both';
type LabelSizePreset = '50x30' | '58x40' | 'a4';

const props = defineProps<{
  modelValue: boolean;
  items: GlobalStock[];
  gradeLabel: (row: GlobalStock) => string;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
}>();

const $q = useQuasar();

const symbology = ref<LabelSymbology>('code128');
const sizePreset = ref<LabelSizePreset>('50x30');
const copiesPerLot = ref<number>(1);
const matchLotQuantity = ref(false);
const showMeta = ref(true);
const printing = ref(false);

const symbologyOptions = [
  { label: 'Code 128 (ISO 15417)', value: 'code128' },
  { label: 'QR Code (ISO 18004)', value: 'qr' },
  { label: 'Code 128 + QR', value: 'both' },
];

const sizePresetOptions = [
  { label: '50 × 30 mm (Thermal)', value: '50x30' },
  { label: '58 × 40 mm (Thermal)', value: '58x40' },
  { label: 'A4 Sticker Sheet (3-col)', value: 'a4' },
];

watch(
  () => props.modelValue,
  (open) => {
    if (open) {
      copiesPerLot.value = 1;
      matchLotQuantity.value = false;
    }
  },
);

const resolveSku = (row: GlobalStock): string =>
  row.stock_sku?.trim() ||
  formatGlobalStockSku({
    id: row.id,
    shipment_id: row.shipment_id,
    product_id: row.product_id ?? null,
    shipment_item_id: row.shipment_item_id,
    grade_slug: row.grade_slug ?? null,
    grade_name: row.grade_name ?? props.gradeLabel(row),
    grade_tag_id: row.grade_tag_id ?? null,
  });

const resolveLocationText = (row: GlobalStock): string => {
  if (row.location_code && row.location_name) {
    return `${row.location_code} (${row.location_name})`;
  }
  return row.location_code || row.location_name || '';
};

const resolveCopies = (row: GlobalStock): number => {
  if (matchLotQuantity.value) {
    return Math.max(1, Math.min(200, Math.floor(row.quantity || 1)));
  }
  const n = Number(copiesPerLot.value);
  if (!Number.isFinite(n) || n < 1) return 1;
  return Math.min(200, Math.floor(n));
};

const previewEntries = computed(() =>
  props.items.slice(0, 6).map((row) => ({
    row,
    sku: resolveSku(row),
    gradeLabel: props.gradeLabel(row),
    locationText: resolveLocationText(row),
  })),
);

const totalLabels = computed(() =>
  props.items.reduce((sum, row) => sum + resolveCopies(row), 0),
);

const escapeHtml = (input: string): string =>
  input
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');

const buildPrintStyles = (preset: LabelSizePreset): string => {
  if (preset === 'a4') {
    return `
      @page { size: A4 portrait; margin: 8mm; }
      body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; color: #000; }
      .sheet { display: grid; grid-template-columns: repeat(3, 1fr); gap: 4mm; }
      .label { border: 0.5pt dashed #cbd5e1; padding: 2.5mm; height: 34mm; box-sizing: border-box; display: flex; flex-direction: column; justify-content: space-between; align-items: center; text-align: center; page-break-inside: avoid; break-inside: avoid; }
    `;
  }

  const widthMm = preset === '58x40' ? 58 : 50;
  const heightMm = preset === '58x40' ? 40 : 30;
  return `
    @page { size: ${widthMm}mm ${heightMm}mm; margin: 0; }
    body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; color: #000; }
    .sheet { display: block; }
    .label { width: ${widthMm}mm; height: ${heightMm}mm; padding: 2mm; box-sizing: border-box; display: flex; flex-direction: column; justify-content: space-between; align-items: center; text-align: center; page-break-after: always; break-after: page; overflow: hidden; }
    .label:last-child { page-break-after: auto; break-after: auto; }
  `;
};

const onPrint = async () => {
  if (!props.items.length) return;
  printing.value = true;
  try {
    const labelHtmlParts: string[] = [];

    for (const row of props.items) {
      const sku = resolveSku(row);
      const copies = resolveCopies(row);
      const grade = props.gradeLabel(row);
      const loc = resolveLocationText(row);
      const metaText = [grade, loc].filter(Boolean).join(' · ');

      const code128Svg =
        symbology.value === 'code128' || symbology.value === 'both'
          ? generateCode128SvgMarkup(sku, { height: 34, width: 1.3, margin: 2 })
          : '';
      const qrSvg =
        symbology.value === 'qr' || symbology.value === 'both'
          ? await generateQrSvgMarkup(sku, { margin: 1, errorCorrectionLevel: 'M' })
          : '';

      const codesHtml =
        symbology.value === 'both'
          ? `<div class="codes codes--both"><div class="code-bar">${code128Svg}</div><div class="code-qr">${qrSvg}</div></div>`
          : symbology.value === 'qr'
            ? `<div class="codes"><div class="code-qr code-qr--lg">${qrSvg}</div></div>`
            : `<div class="codes"><div class="code-bar">${code128Svg}</div></div>`;

      const singleLabel = `
        <div class="label">
          <div class="title">${escapeHtml(row.item_name)}</div>
          ${showMeta.value && metaText ? `<div class="meta">${escapeHtml(metaText)}</div>` : ''}
          ${codesHtml}
          <div class="sku">${escapeHtml(sku)}</div>
        </div>
      `;

      for (let i = 0; i < copies; i++) {
        labelHtmlParts.push(singleLabel);
      }
    }

    const printWin = window.open('', '_blank', 'width=820,height=640');
    if (!printWin) {
      $q.notify({
        type: 'warning',
        message: 'Pop-up blocked. Allow pop-ups to print stock labels.',
      });
      return;
    }

    const html = `<!doctype html>
<html>
  <head>
    <meta charset="utf-8" />
    <title>Stock Labels</title>
    <style>
      ${buildPrintStyles(sizePreset.value)}
      .title { font-size: 8.5pt; font-weight: 700; line-height: 1.15; max-width: 100%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
      .meta { font-size: 7pt; color: #334155; max-width: 100%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
      .codes { width: 100%; display: flex; align-items: center; justify-content: center; gap: 2mm; flex: 1 1 auto; min-height: 0; }
      .codes--both .code-bar { flex: 1 1 auto; min-width: 0; }
      .code-bar svg { width: 100%; height: auto; max-height: 13mm; display: block; }
      .code-qr { width: 13mm; height: 13mm; flex-shrink: 0; }
      .code-qr--lg { width: 17mm; height: 17mm; }
      .code-qr svg { width: 100%; height: 100%; display: block; }
      .sku { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 8pt; font-weight: 700; letter-spacing: 0.03em; }
    </style>
  </head>
  <body>
    <div class="sheet">${labelHtmlParts.join('')}</div>
  </body>
</html>`;

    printWin.document.open();
    printWin.document.write(html);
    printWin.document.close();
    setTimeout(() => {
      printWin.focus();
      printWin.print();
    }, 150);
  } finally {
    printing.value = false;
  }
};
</script>

<style scoped>
.stock-label-dialog {
  width: min(680px, 94vw);
  max-width: 94vw;
}

.stock-label-dialog__muted {
  color: var(--tf-neutral-muted);
}

.stock-label-preview-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(195px, 1fr));
  gap: 10px;
  max-height: 290px;
  overflow-y: auto;
  padding: 8px;
  border: 1px solid var(--tf-neutral-border);
  border-radius: var(--tf-radius-sm, 8px);
  background: var(--tf-neutral-surface-alt, var(--tf-neutral-surface));
}

.stock-label-card {
  position: relative;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: space-between;
  gap: 4px;
  padding: 8px 10px;
  border: 1px dashed var(--tf-neutral-border);
  border-radius: 6px;
  background: #ffffff;
  color: #0f172a;
  text-align: center;
  min-height: 112px;
}

.stock-label-card__name {
  font-size: 11px;
  font-weight: 700;
  line-height: 1.2;
  max-width: 100%;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.stock-label-card__meta {
  font-size: 10px;
  color: #475569;
  max-width: 100%;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.stock-label-card__codes {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 6px;
}

.stock-label-card__codes--both .stock-label-card__bar {
  flex: 1 1 auto;
  min-width: 0;
}

.stock-label-card__bar {
  width: 100%;
}

.stock-label-card__sku {
  font-size: 10.5px;
  font-weight: 700;
  letter-spacing: 0.03em;
}

.stock-label-card__copies {
  position: absolute;
  top: 4px;
  right: 6px;
  font-size: 10px;
  font-weight: 600;
  color: #64748b;
}
</style>
