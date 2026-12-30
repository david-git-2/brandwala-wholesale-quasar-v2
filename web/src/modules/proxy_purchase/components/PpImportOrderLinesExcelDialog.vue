<template>
  <q-dialog
    :model-value="modelValue"
    persistent
    @update:model-value="emit('update:modelValue', $event)"
  >
    <q-card class="pp-import-excel-dialog column no-wrap">
      <q-card-section class="row items-center justify-between q-pb-sm">
        <div class="col min-width-0">
          <div class="text-h6 ellipsis">Import order lines from Excel</div>
          <div v-if="requestLabel" class="text-caption text-grey-7 ellipsis">
            Target request: {{ requestLabel }}
          </div>
        </div>
        <TfBtn
          variant="icon"
          icon="ph ph-x"
          aria-label="Close"
          :disable="loading"
          @click="closeDialog"
        />
      </q-card-section>

      <q-separator />

      <q-card-section class="col overflow-auto q-gutter-y-md">
        <div class="pp-import-excel-dialog__demo row items-center justify-between q-gutter-sm q-pa-sm rounded-borders">
          <div class="col min-width-0">
            <div class="text-body2 text-weight-medium">Need a template?</div>
            <div class="text-caption text-grey-7">
              Download the demo Excel file (.xlsx) with sample rows and required headers (Product URL, Quantity).
            </div>
          </div>
          <TfBtn
            variant="secondary"
            size="sm"
            icon="ph ph-download-simple"
            label="Demo Excel"
            :loading="downloadingDemo"
            :disable="loading"
            @click="onDownloadDemo"
          />
        </div>

        <div
          v-if="supplierGroups.length > 0"
          class="column q-gutter-y-xs"
        >
          <div class="text-caption text-grey-7">
            Supplier IDs (required in Excel if Order Number is filled):
          </div>
          <div class="row wrap q-gutter-xs">
            <q-chip
              v-for="sg in supplierGroups"
              :key="sg.id"
              dense
              size="sm"
              outline
              color="grey-8"
            >
              <span class="font-mono text-weight-bold q-mr-xs">{{ sg.id }}</span>
              <span>{{ sg.name }}</span>
            </q-chip>
          </div>
        </div>

        <q-file
          v-model="selectedFile"
          outlined
          dense
          accept=".xlsx"
          label="Choose Excel file (.xlsx)"
          :loading="parsing"
          :disable="loading"
          clearable
          @update:model-value="onFileChange"
        >
          <template #prepend>
            <q-icon name="ph ph-file-xls" />
          </template>
        </q-file>

        <q-banner
          v-if="parseError"
          dense
          rounded
          class="bg-negative text-white"
          role="alert"
        >
          {{ parseError }}
        </q-banner>

        <q-banner
          v-else-if="parsedResult && parsedResult.missingRequiredHeaders.length > 0"
          dense
          rounded
          class="bg-negative text-white"
          role="alert"
        >
          Missing required column(s): {{ parsedResult.missingRequiredHeaders.join(', ') }}.
          Download the demo Excel file to check the expected headers.
        </q-banner>

        <template v-else-if="parsedResult">
          <div class="row items-center q-gutter-xs">
            <q-badge color="primary" :label="`${parsedResult.rows.length} row${parsedResult.rows.length === 1 ? '' : 's'}`" />
            <q-badge color="positive" :label="`${parsedResult.validCount} valid`" />
            <q-badge
              v-if="parsedResult.invalidCount > 0"
              color="negative"
              :label="`${parsedResult.invalidCount} invalid`"
            />
          </div>

          <q-markup-table
            v-if="parsedResult.rows.length > 0"
            dense
            flat
            bordered
            class="pp-import-excel-dialog__table"
          >
            <thead>
              <tr>
                <th class="text-left">Row</th>
                <th class="text-left">Product URL</th>
                <th class="text-right">Qty</th>
                <th class="text-left">Product Name</th>
                <th class="text-right">Price</th>
                <th class="text-right">Supplier ID</th>
                <th class="text-left">Order #</th>
                <th class="text-left">Packages</th>
                <th class="text-left">Check</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="row in parsedResult.rows" :key="row.rowNumber">
                <td class="text-left text-grey-7">{{ row.rowNumber }}</td>
                <td class="text-left pp-import-excel-dialog__url ellipsis">{{ row.url || '—' }}</td>
                <td class="text-right">{{ row.neededQty ?? '—' }}</td>
                <td class="text-left ellipsis">{{ row.productName || '—' }}</td>
                <td class="text-right">{{ row.unitPrice != null ? row.unitPrice : '—' }}</td>
                <td class="text-right font-mono">{{ row.supplierGroupId ?? '—' }}</td>
                <td class="text-left font-mono">{{ row.originOrderNumber || '—' }}</td>
                <td class="text-left ellipsis">{{ row.trackingIds.join(', ') || '—' }}</td>
                <td class="text-left">
                  <span v-if="row.errors.length === 0" class="text-positive text-weight-medium">
                    Ready
                  </span>
                  <span v-else class="text-negative text-caption">
                    {{ row.errors.join(' ') }}
                  </span>
                </td>
              </tr>
            </tbody>
          </q-markup-table>

          <div v-else class="text-caption text-grey-7">
            No data rows found in the first worksheet.
          </div>
        </template>
      </q-card-section>

      <q-separator />

      <q-card-actions align="right" class="q-pa-md">
        <TfBtn
          variant="tertiary"
          label="Cancel"
          :disable="loading"
          @click="closeDialog"
        />
        <TfBtn
          variant="primary"
          icon="ph ph-upload-simple"
          :label="importButtonLabel"
          :loading="loading"
          :disable="!canImport"
          @click="onConfirmImport"
        />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { showErrorNotification } from 'src/utils/appFeedback';
import { usePpPeopleGroupsQuery } from '../composables/usePpPeopleGroupsQuery';
import {
  downloadDemoOrderLinesExcel,
  parseOrderLinesExcelFile,
  type PpOrderLineExcelImportItem,
  type PpParsedOrderLineExcelResult,
} from '../utils/ppOrderLineExcel';

const props = defineProps<{
  modelValue: boolean;
  requestLabel?: string | null;
  loading?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  import: [items: PpOrderLineExcelImportItem[]];
}>();

const supplierType = ref<'supplier'>('supplier');
const supplierGroupsQuery = usePpPeopleGroupsQuery(supplierType);
const supplierGroups = computed(() => supplierGroupsQuery.data.value ?? []);

const selectedFile = ref<File | null>(null);
const parsing = ref(false);
const downloadingDemo = ref(false);
const parseError = ref<string | null>(null);
const parsedResult = ref<PpParsedOrderLineExcelResult | null>(null);

const resetState = () => {
  selectedFile.value = null;
  parsing.value = false;
  parseError.value = null;
  parsedResult.value = null;
};

watch(
  () => props.modelValue,
  (open) => {
    if (open) resetState();
  },
);

const validPayloads = computed(() =>
  (parsedResult.value?.rows ?? [])
    .map((r) => r.importItem)
    .filter((item): item is PpOrderLineExcelImportItem => item != null),
);

const canImport = computed(
  () => !parsing.value && !props.loading && validPayloads.value.length > 0,
);

const importButtonLabel = computed(() => {
  const count = validPayloads.value.length;
  if (count === 0) return 'Import';
  return count === 1 ? 'Import 1 item' : `Import ${count} items`;
});

const closeDialog = () => {
  if (props.loading) return;
  emit('update:modelValue', false);
};

const onDownloadDemo = async () => {
  downloadingDemo.value = true;
  try {
    await downloadDemoOrderLinesExcel();
  } catch (err) {
    showErrorNotification(
      err instanceof Error ? err.message : 'Could not generate demo Excel file.',
    );
  } finally {
    downloadingDemo.value = false;
  }
};

const onFileChange = async (file: File | null) => {
  parseError.value = null;
  parsedResult.value = null;
  if (!file) return;

  parsing.value = true;
  try {
    parsedResult.value = await parseOrderLinesExcelFile(file);
  } catch (err) {
    parseError.value =
      err instanceof Error ? err.message : 'Could not read Excel file. Make sure it is a valid .xlsx file.';
  } finally {
    parsing.value = false;
  }
};

const onConfirmImport = () => {
  if (!canImport.value) return;
  emit('import', validPayloads.value);
};
</script>

<style scoped>
.pp-import-excel-dialog {
  width: min(820px, 94vw);
  max-width: 94vw;
  max-height: 88vh;
}

.pp-import-excel-dialog__demo {
  border: 1px solid var(--tf-border, rgba(128, 128, 128, 0.25));
}

.pp-import-excel-dialog__table {
  max-height: 44vh;
}

.pp-import-excel-dialog__url {
  max-width: 240px;
}
</style>
