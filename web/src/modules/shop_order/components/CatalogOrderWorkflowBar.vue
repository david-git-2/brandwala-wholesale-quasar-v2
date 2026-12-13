<template>
  <div>
    <q-card v-if="isLoading" flat bordered class="q-pa-sm">
      <q-skeleton type="rect" height="40px" />
    </q-card>

    <div v-else-if="order" class="column q-gutter-y-xs">
      <div class="catalog-workflow-header-grid">
        <div class="row items-center q-gutter-x-xs no-wrap ellipsis min-width-0 catalog-workflow-header-grid__identity">
          <span
            class="text-subtitle2 text-weight-bolder text-grey-8 font-mono bg-grey-2 q-px-xs rounded-borders"
            style="font-size: 12px"
          >
            {{ order.order_no }}
          </span>
          <OrderPricingModeBadge
            :is-negotiable="!!order.is_negotiable_snapshot"
            :shop-type="order.shop_type_snapshot"
          />
          <q-badge
            v-if="order.catalog_manual_price_entry"
            outline
            color="grey-7"
            class="text-caption q-px-xs"
          >
            {{ $t('shop_admin.catalog_manual_price_entry', 'Manual prices') }}
          </q-badge>
        </div>

        <div class="row items-center justify-end q-gutter-x-xs no-wrap workflow-trailing catalog-workflow-header-grid__actions">
        <q-btn
          outline
          dense
          color="grey-8"
          icon="ph ph-arrows-clockwise"
          size="sm"
          class="rounded-sq-btn"
          aria-label="Reload order"
          :loading="isRefreshing"
          @click="emit('refresh')"
        >
          <q-tooltip>Reload order</q-tooltip>
        </q-btn>
        <q-btn
          outline
          dense
          no-caps
          color="grey-8"
          class="text-weight-bold q-px-sm rounded-sq-btn"
          icon="ph ph-chat-circle-dots"
          label="Comments"
          size="sm"
          @click="emit('open-comments')"
        >
          <q-tooltip>Notes for this order</q-tooltip>
        </q-btn>
        <q-btn
          outline
          dense
          no-caps
          color="grey-8"
          class="text-weight-bold q-px-sm rounded-sq-btn"
          icon="ph ph-sliders-horizontal"
          label="Rates"
          size="sm"
          @click="emit('open-settings', 'rates')"
        >
          <q-tooltip>Edit conversion, cargo, and profit rates</q-tooltip>
        </q-btn>
        <q-btn
          outline
          dense
          no-caps
          color="grey-8"
          class="text-weight-bold q-px-sm rounded-sq-btn"
          icon="ph ph-clipboard-text"
          label="Bulk Paste"
          size="sm"
          :disable="!canBulkPaste"
          @click="emit('open-bulk-paste')"
        >
          <q-tooltip>Paste barcode, product code, and values from Excel</q-tooltip>
        </q-btn>
        <CatalogOrderColumnSelectorButton
          :visible-columns="visibleColumns"
          @update:visible-columns="emit('update:visible-columns', $event)"
        />
        <q-btn-dropdown
          outline
          dense
          no-caps
          color="grey-8"
          icon="ph ph-file-xls"
          label="XLS"
          size="sm"
          class="text-weight-bold q-px-sm rounded-sq-btn"
          auto-close
          :disable="!canDownloadExcel"
        >
          <q-tooltip>Download Excel</q-tooltip>
          <q-list dense class="q-py-xs" style="min-width: 200px">
            <q-item clickable v-ripple @click="emit('download-excel', { includeImages: true })">
              <q-item-section avatar style="min-width: 28px">
                <q-icon name="ph ph-image" size="16px" color="positive" />
              </q-item-section>
              <q-item-section>
                <q-item-label class="text-caption text-weight-medium">With images</q-item-label>
                <q-item-label caption>Product pictures in column B</q-item-label>
              </q-item-section>
            </q-item>
            <q-item clickable v-ripple @click="emit('download-excel', { includeImages: false })">
              <q-item-section avatar style="min-width: 28px">
                <q-icon name="ph ph-table" size="16px" color="grey-8" />
              </q-item-section>
              <q-item-section>
                <q-item-label class="text-caption text-weight-medium">Without images</q-item-label>
                <q-item-label caption>Faster export, compact rows</q-item-label>
              </q-item-section>
            </q-item>
          </q-list>
        </q-btn-dropdown>
        <q-btn
          v-if="canFillWtsExcel"
          outline
          dense
          no-caps
          color="positive"
          icon="ph ph-file-arrow-up"
          label="WTS Excel"
          size="sm"
          class="text-weight-bold q-px-sm rounded-sq-btn"
          :disable="!canDownloadExcel"
          @click="emit('fill-wts-excel')"
        >
          <q-tooltip>Upload WTS Excel/CSV and fill Qty Req from confirmed quantities</q-tooltip>
        </q-btn>
        <q-btn
          v-if="canCopyToPbc"
          outline
          dense
          no-caps
          color="indigo"
          icon="ph ph-copy"
          label="Copy to PBC"
          size="sm"
          class="text-weight-bold q-px-sm rounded-sq-btn"
          :disable="!canDownloadExcel"
          :loading="copyingToPbc"
          @click="emit('copy-to-pbc')"
        >
          <q-tooltip>Create a PBC file from this order (qty 1 per line)</q-tooltip>
        </q-btn>
        <q-btn
          outline
          dense
          no-caps
          color="primary"
          icon="ph ph-gear"
          label="Details"
          size="sm"
          class="text-weight-bold q-px-sm rounded-sq-btn"
          @click="emit('open-settings', 'summary')"
        >
          <q-tooltip>Order settings and totals</q-tooltip>
        </q-btn>
        </div>
      </div>

      <CatalogOrderStatusWorkflowBar
        :status="order.status"
        :is-negotiable="!!order.is_negotiable_snapshot"
        :updating="updating"
        :target-status="targetStatus"
        @update-status="emit('update-status', $event)"
      />
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import type { ShopOrder, ShopOrderItem } from '../types';
import CatalogOrderColumnSelectorButton from './CatalogOrderColumnSelectorButton.vue';
import CatalogOrderStatusWorkflowBar from './CatalogOrderStatusWorkflowBar.vue';
import type { CatalogOrderSettingsTab } from './CatalogOrderSettingsDialog.vue';
import OrderPricingModeBadge from './OrderPricingModeBadge.vue';
import { isCatalogStaffReadOnly } from '../utils/catalogOrderStatus';

const props = defineProps<{
  order: ShopOrder | null;
  items?: ShopOrderItem[];
  isLoading?: boolean;
  visibleColumns?: string[];
  canDownloadExcel?: boolean;
  canFillWtsExcel?: boolean;
  canCopyToPbc?: boolean;
  copyingToPbc?: boolean;
  isRefreshing?: boolean;
  updating?: boolean;
  targetStatus?: string | null;
}>();

const emit = defineEmits<{
  (e: 'update:visible-columns', columns: string[]): void;
  (e: 'download-excel', payload: { includeImages: boolean }): void;
  (e: 'fill-wts-excel'): void;
  (e: 'copy-to-pbc'): void;
  (e: 'refresh'): void;
  (e: 'open-settings', tab?: CatalogOrderSettingsTab): void;
  (e: 'open-bulk-paste'): void;
  (e: 'open-comments'): void;
  (e: 'update-status', status: string): void;
}>();

const canBulkPaste = computed(() => !isCatalogStaffReadOnly(props.order?.status));
</script>

<style scoped>
.catalog-workflow-header-grid {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  flex-wrap: wrap;
}

.catalog-workflow-header-grid__identity {
  min-width: 0;
}

.catalog-workflow-header-grid__actions {
  margin-left: auto;
}

.workflow-trailing {
  flex-shrink: 0;
}

.rounded-sq-btn {
  border-radius: 8px !important;
}

@media (max-width: 599px) {
  .workflow-trailing {
    flex-wrap: wrap;
    row-gap: 4px;
  }
}
</style>
