<template>
  <q-dialog
    :model-value="modelValue"
    persistent
    @update:model-value="emit('update:modelValue', $event)"
  >
    <q-card class="costing-import-csv-dialog column no-wrap">
      <q-card-section class="row items-center justify-between q-pb-sm">
        <div class="col min-width-0">
          <div class="text-h6 ellipsis">Import costing items from CSV</div>
          <div class="text-caption text-grey-7 ellipsis">
            Upload a .csv file with required product &amp; weight fields to bulk add items.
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
        <div
          class="costing-import-csv-dialog__demo row items-center justify-between q-gutter-sm q-pa-sm rounded-borders"
        >
          <div class="col min-width-0">
            <div class="text-body2 text-weight-medium">Need a template?</div>
            <div class="text-caption text-grey-7">
              Download the demo CSV file (.csv) with sample rows and required headers (Name,
              Website URL, Image URL, Quantity, Web Price (GBP), Delivery Charge (GBP)).
            </div>
          </div>
          <TfBtn
            variant="secondary"
            size="sm"
            icon="ph ph-download-simple"
            label="Demo CSV"
            :disable="loading"
            @click="onDownloadDemo"
          />
        </div>

        <q-file
          v-model="selectedFile"
          outlined
          dense
          hide-bottom-space
          accept=".csv,text/csv"
          label="Choose CSV file (.csv)"
          :loading="parsing"
          :disable="loading"
          clearable
          @update:model-value="onFileChange"
        >
          <template #prepend>
            <q-icon name="ph ph-file-csv" />
          </template>
        </q-file>

        <q-banner v-if="parseError" dense rounded class="bg-negative text-white" role="alert">
          {{ parseError }}
        </q-banner>

        <q-banner
          v-else-if="parsedResult && parsedResult.missingRequiredHeaders.length > 0"
          dense
          rounded
          class="bg-negative text-white"
          role="alert"
        >
          Missing required column(s): {{ parsedResult.missingRequiredHeaders.join(', ') }}. Download
          the demo CSV file to check the expected headers.
        </q-banner>

        <template v-else-if="parsedResult">
          <div class="row items-center q-gutter-xs">
            <q-badge
              color="primary"
              :label="`${parsedResult.rows.length} row${parsedResult.rows.length === 1 ? '' : 's'}`"
            />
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
            class="costing-import-csv-dialog__table"
          >
            <thead>
              <tr>
                <th class="text-left">Row</th>
                <th class="text-left">Name</th>
                <th class="text-right">Qty</th>
                <th class="text-right">Web (GBP)</th>
                <th class="text-right">Delivery (GBP)</th>
                <th class="text-right">Prod Wt</th>
                <th class="text-right">Pkg Wt</th>
                <th class="text-left">Type</th>
                <th class="text-left">Check</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="row in parsedResult.rows" :key="row.rowNumber">
                <td class="text-left text-grey-7">{{ row.rowNumber }}</td>
                <td class="text-left costing-import-csv-dialog__name ellipsis">
                  {{ row.name || '—' }}
                </td>
                <td class="text-right">{{ row.quantity ?? '—' }}</td>
                <td class="text-right">
                  {{ row.priceInWebGbp != null ? row.priceInWebGbp : '—' }}
                </td>
                <td class="text-right">
                  {{ row.deliveryPriceGbp != null ? row.deliveryPriceGbp : '—' }}
                </td>
                <td class="text-right">
                  {{ row.productWeight != null ? row.productWeight : '—' }}
                </td>
                <td class="text-right">
                  {{ row.packageWeight != null ? row.packageWeight : '—' }}
                </td>
                <td class="text-left">{{ row.itemType || '—' }}</td>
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
            No data rows found in the CSV file.
          </div>
        </template>
      </q-card-section>

      <q-separator />

      <q-card-actions align="right" class="q-pa-md">
        <TfBtn variant="tertiary" label="Cancel" :disable="loading" @click="closeDialog" />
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
import {
  downloadDemoPreorderCostingItemsCsv,
  parsePreorderCostingItemsCsvFile,
  type ParsedPreorderCostingCsvResult,
  type PreorderCostingItemCsvPayload,
} from '../utils/preorderCostingItemCsv';

const props = defineProps<{
  modelValue: boolean;
  loading?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  import: [items: PreorderCostingItemCsvPayload[]];
}>();

const selectedFile = ref<File | null>(null);
const parsing = ref(false);
const parseError = ref<string | null>(null);
const parsedResult = ref<ParsedPreorderCostingCsvResult | null>(null);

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
    .map((r) => r.payload)
    .filter((item): item is PreorderCostingItemCsvPayload => item != null),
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

const onDownloadDemo = () => {
  try {
    downloadDemoPreorderCostingItemsCsv();
  } catch (err) {
    showErrorNotification(
      err instanceof Error ? err.message : 'Could not generate demo CSV file.',
    );
  }
};

const onFileChange = async (file: File | null) => {
  parseError.value = null;
  parsedResult.value = null;
  if (!file) return;

  parsing.value = true;
  try {
    parsedResult.value = await parsePreorderCostingItemsCsvFile(file);
  } catch (err) {
    parseError.value =
      err instanceof Error
        ? err.message
        : 'Could not read CSV file. Make sure it is a valid .csv file.';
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
.costing-import-csv-dialog {
  width: min(920px, 94vw);
  max-width: 94vw;
  max-height: 88vh;
}

.costing-import-csv-dialog__demo {
  border: 1px solid var(--tf-border, rgba(128, 128, 128, 0.25));
}

.costing-import-csv-dialog__table {
  max-height: 44vh;
}

.costing-import-csv-dialog__name {
  max-width: 220px;
}
</style>
