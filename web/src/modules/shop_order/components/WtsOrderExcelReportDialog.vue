<template>
  <q-dialog v-model="open" persistent>
    <q-card style="min-width: 600px; max-width: 900px; width: 94vw">
      <q-card-section class="row items-center justify-between q-pb-sm">
        <div class="row items-center q-gutter-sm">
          <q-icon name="ph ph-file-xls" size="22px" color="positive" />
          <div class="text-subtitle1 text-weight-bold">WTS Excel Fill Report</div>
        </div>
        <q-btn flat round dense icon="ph ph-x" @click="open = false" aria-label="Close" />
      </q-card-section>

      <q-separator />

      <q-card-section v-if="report" class="q-gutter-md">
        <div class="row q-col-gutter-sm">
          <div class="col-6 col-sm-2">
            <q-card flat bordered class="q-pa-sm text-center">
              <div class="text-h6 text-positive text-weight-bold">
                {{ report.matchedRowCount }}
              </div>
              <div class="text-caption text-grey-7">Rows Updated</div>
            </q-card>
          </div>
          <div class="col-6 col-sm-2">
            <q-card flat bordered class="q-pa-sm text-center">
              <div class="text-h6 text-primary text-weight-bold">
                {{ report.matchedItemCount }}
              </div>
              <div class="text-caption text-grey-7">Items Added</div>
            </q-card>
          </div>
          <div class="col-6 col-sm-2">
            <q-card flat bordered class="q-pa-sm text-center">
              <div class="text-h6 text-info text-weight-bold">
                {{ report.orderedMoreItems.length }}
              </div>
              <div class="text-caption text-grey-7">Ordered More</div>
            </q-card>
          </div>
          <div class="col-6 col-sm-2">
            <q-card flat bordered class="q-pa-sm text-center">
              <div class="text-h6 text-warning text-weight-bold">
                {{ report.orderedLessItems.length }}
              </div>
              <div class="text-caption text-grey-7">Ordered Less</div>
            </q-card>
          </div>
          <div class="col-6 col-sm-2">
            <q-card flat bordered class="q-pa-sm text-center">
              <div class="text-h6 text-negative text-weight-bold">
                {{ report.notFoundItems.length }}
              </div>
              <div class="text-caption text-grey-7">Not Found</div>
            </q-card>
          </div>
          <div class="col-6 col-sm-2">
            <q-card flat bordered class="q-pa-sm text-center">
              <div class="text-h6 text-grey-8 text-weight-bold">
                {{ report.notOrderedItems.length }}
              </div>
              <div class="text-caption text-grey-7">Not Ordered</div>
            </q-card>
          </div>
        </div>

        <q-banner dense rounded class="bg-positive-1 text-positive-9">
          <template #avatar>
            <q-icon name="ph ph-download-simple" color="positive" />
          </template>
          Downloaded <strong>{{ report.fileName }}</strong> and report
          <strong>{{ report.reportFileName }}</strong>.
        </q-banner>

        <q-tabs
          v-model="activeTab"
          dense
          align="left"
          active-color="primary"
          indicator-color="primary"
          narrow-indicator
        >
          <q-tab name="ordered_more" :label="`Ordered More (${report.orderedMoreItems.length})`" />
          <q-tab name="ordered_less" :label="`Ordered Less (${report.orderedLessItems.length})`" />
          <q-tab name="not_found" :label="`Not Found (${report.notFoundItems.length})`" />
          <q-tab name="not_ordered" :label="`Not Ordered (${report.notOrderedItems.length})`" />
        </q-tabs>

        <q-separator />

        <q-tab-panels v-model="activeTab" animated>
          <q-tab-panel name="ordered_more" class="q-pa-none">
            <div v-if="report.orderedMoreItems.length === 0" class="text-body2 text-grey-7 q-pa-md">
              No items were rounded up above confirmed quantity.
            </div>
            <q-markup-table v-else flat bordered dense separator="horizontal" style="max-height: 280px">
              <thead>
                <tr>
                  <th class="text-left">Item</th>
                  <th class="text-left">ProdCode</th>
                  <th class="text-left">Barcode</th>
                  <th class="text-right">Confirmed</th>
                  <th class="text-right">Pack</th>
                  <th class="text-right">Qty Req (Packs)</th>
                  <th class="text-right">Final Units</th>
                  <th class="text-right">Extra Added</th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="item in report.orderedMoreItems" :key="`${item.prodCode}-${item.barcode}`">
                  <td class="text-left" style="max-width: 240px; white-space: normal">
                    <div class="text-weight-medium">{{ item.name }}</div>
                    <div
                      v-if="item.sheetDescription && item.sheetDescription !== item.name"
                      class="text-caption text-grey-6"
                    >
                      {{ item.sheetDescription }}
                    </div>
                  </td>
                  <td class="text-left text-mono">{{ item.prodCode || '—' }}</td>
                  <td class="text-left text-mono">{{ item.barcode || '—' }}</td>
                  <td class="text-right">{{ item.confirmedUnits }}</td>
                  <td class="text-right">{{ item.pack }}</td>
                  <td class="text-right text-weight-bold">{{ item.actualPacks }}</td>
                  <td class="text-right">{{ item.finalUnits }}</td>
                  <td class="text-right text-info text-weight-bold">+{{ item.extraUnits }}</td>
                </tr>
              </tbody>
            </q-markup-table>
          </q-tab-panel>

          <q-tab-panel name="ordered_less" class="q-pa-none">
            <div v-if="report.orderedLessItems.length === 0" class="text-body2 text-grey-7 q-pa-md">
              No items were capped below confirmed quantity.
            </div>
            <q-markup-table v-else flat bordered dense separator="horizontal" style="max-height: 280px">
              <thead>
                <tr>
                  <th class="text-left">Item</th>
                  <th class="text-left">ProdCode</th>
                  <th class="text-left">Barcode</th>
                  <th class="text-right">Confirmed</th>
                  <th class="text-right">Pack</th>
                  <th class="text-right">Available</th>
                  <th class="text-right">Qty Req (Packs)</th>
                  <th class="text-right">Final Units</th>
                  <th class="text-right">Short Qty</th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="item in report.orderedLessItems" :key="`${item.prodCode}-${item.barcode}`">
                  <td class="text-left" style="max-width: 220px; white-space: normal">
                    <div class="text-weight-medium">{{ item.name }}</div>
                    <div
                      v-if="item.sheetDescription && item.sheetDescription !== item.name"
                      class="text-caption text-grey-6"
                    >
                      {{ item.sheetDescription }}
                    </div>
                  </td>
                  <td class="text-left text-mono">{{ item.prodCode || '—' }}</td>
                  <td class="text-left text-mono">{{ item.barcode || '—' }}</td>
                  <td class="text-right">{{ item.confirmedUnits }}</td>
                  <td class="text-right">{{ item.pack }}</td>
                  <td class="text-right">{{ item.availablePacks }}</td>
                  <td class="text-right text-weight-bold">{{ item.actualPacks }}</td>
                  <td class="text-right">{{ item.finalUnits }}</td>
                  <td class="text-right text-warning text-weight-bold">-{{ item.shortUnits }}</td>
                </tr>
              </tbody>
            </q-markup-table>
          </q-tab-panel>

          <q-tab-panel name="not_found" class="q-pa-none">
            <div v-if="report.notFoundItems.length === 0" class="text-body2 text-grey-7 q-pa-md">
              All confirmed WTS items were found in the uploaded sheet.
            </div>
            <q-markup-table v-else flat bordered dense separator="horizontal" style="max-height: 280px">
              <thead>
                <tr>
                  <th class="text-left">Item</th>
                  <th class="text-left">SKU / ProdCode</th>
                  <th class="text-left">Barcode</th>
                  <th class="text-right">Confirmed Qty</th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="item in report.notFoundItems" :key="item.id">
                  <td class="text-left" style="max-width: 240px; white-space: normal">{{ item.name }}</td>
                  <td class="text-left text-mono">{{ item.sku || '—' }}</td>
                  <td class="text-left text-mono">{{ item.barcode || '—' }}</td>
                  <td class="text-right">{{ item.confirmed_quantity }}</td>
                </tr>
              </tbody>
            </q-markup-table>
          </q-tab-panel>

          <q-tab-panel name="not_ordered" class="q-pa-none">
            <div v-if="report.notOrderedItems.length === 0" class="text-body2 text-grey-7 q-pa-md">
              No items were skipped or out of stock.
            </div>
            <q-markup-table v-else flat bordered dense separator="horizontal" style="max-height: 280px">
              <thead>
                <tr>
                  <th class="text-left">Item</th>
                  <th class="text-left">SKU / ProdCode</th>
                  <th class="text-right">Confirmed Qty</th>
                  <th class="text-right">Available</th>
                  <th class="text-left">Reason</th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="item in report.notOrderedItems" :key="item.id">
                  <td class="text-left" style="max-width: 220px; white-space: normal">{{ item.name }}</td>
                  <td class="text-left text-mono">{{ item.sku || '—' }}</td>
                  <td class="text-right">
                    {{ item.confirmed_quantity == null ? '—' : item.confirmed_quantity }}
                  </td>
                  <td class="text-right">
                    {{ item.available_packs == null ? '—' : item.available_packs }}
                  </td>
                  <td class="text-left">
                    <q-badge
                      :color="reasonColor(item.reason)"
                      :label="formatWtsNotOrderedReason(item.reason)"
                      outline
                    />
                  </td>
                </tr>
              </tbody>
            </q-markup-table>
          </q-tab-panel>
        </q-tab-panels>
      </q-card-section>

      <q-separator />

      <q-card-actions align="between" class="q-pa-sm">
        <q-btn
          flat
          no-caps
          color="positive"
          icon="ph ph-download-simple"
          label="Download Report Excel"
          :disable="!report"
          @click="emit('download-report')"
        />
        <q-btn flat color="primary" label="Close" @click="open = false" />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import type { WtsExcelFillReport } from '../composables/useWtsOrderExcelFill';
import { formatWtsNotOrderedReason } from '../utils/buildWtsReportExcelWorkbook';
import type { WtsNotOrderedReason } from '../utils/fillWtsOrderExcel';

const props = defineProps<{
  modelValue: boolean;
  report: WtsExcelFillReport | null;
}>();

const emit = defineEmits<{
  (e: 'update:modelValue', value: boolean): void;
  (e: 'download-report'): void;
}>();

const open = computed({
  get: () => props.modelValue,
  set: (val: boolean) => emit('update:modelValue', val),
});

const activeTab = ref<'ordered_more' | 'ordered_less' | 'not_found' | 'not_ordered'>('ordered_more');

watch(
  () => props.report,
  (rep) => {
    if (!rep) return;
    if (rep.orderedMoreItems.length > 0) activeTab.value = 'ordered_more';
    else if (rep.orderedLessItems.length > 0) activeTab.value = 'ordered_less';
    else if (rep.notFoundItems.length > 0) activeTab.value = 'not_found';
    else activeTab.value = 'not_ordered';
  },
);

function reasonColor(reason: WtsNotOrderedReason): string {
  switch (reason) {
    case 'out_of_stock':
      return 'negative';
    case 'invalid_pack':
      return 'warning';
    case 'missing_identifier':
      return 'warning';
    case 'zero_or_unconfirmed_qty':
      return 'grey-7';
  }
}
</script>
