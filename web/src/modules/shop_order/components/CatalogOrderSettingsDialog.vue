<template>
  <AppResizableOverlayPanel
    :model-value="modelValue"
    storage-key="shop_order.catalog-settings-drawer-width"
    :default-width="520"
    :min-width="360"
    :max-width="960"
    aria-label="Catalog order settings"
    @update:model-value="(val) => emit('update:modelValue', val)"
  >
    <div class="column full-height no-wrap overflow-hidden catalog-settings-drawer">
      <TfDrawerSectionTabsHeader
        v-model="activeTab"
        :tabs="visibleSettingsTabs"
        aria-label="Catalog order settings sections"
      >
        <template #trailing>
          <q-btn
            flat
            round
            dense
            icon="ph ph-x"
            color="grey-7"
            aria-label="Close settings"
            class="catalog-settings-drawer__close shrink-0"
            @click="emit('update:modelValue', false)"
          />
        </template>
      </TfDrawerSectionTabsHeader>

      <q-tab-panels v-model="activeTab" animated class="col bg-white catalog-settings-drawer-panels">
        <q-tab-panel name="summary" class="catalog-settings-tab-pane catalog-settings-tab-pane--summary">
          <CatalogOrderItemsSummaryCards
            :item-count="itemCount"
            :buy-currency-symbol="buyCurrencySymbol"
            :sell-currency-symbol="sellCurrencySymbol"
            :conversion-rate="conversionRate"
            :cargo-rate="cargoRate"
            :totals="totals"
          />
        </q-tab-panel>

        <q-tab-panel name="rates" class="catalog-settings-tab-pane q-pa-md">
          <CatalogOrderRatesBar
            variant="card"
            :order="order"
            :items="items"
            :saving="savingRates"
            @save-rates="(payload) => emit('save-rates', payload)"
            @change-rates="(payload) => emit('change-rates', payload)"
          />
        </q-tab-panel>

        <q-tab-panel name="bills" class="catalog-settings-tab-pane q-pa-md">
          <CatalogOrderBillsPanel
            v-if="order"
            :tenant-id="billsParentTenantId ?? null"
            :order-id="order.id"
            :enabled="billsTabActive"
            :can-create-bill="order?.shop_type_snapshot === 'vendor_catalog'"
            :creating-bill="creatingBill"
            @open-bill="(bill) => emit('open-bill', bill)"
            @create-bill="emit('create-bill')"
          />
        </q-tab-panel>

        <q-tab-panel name="actions" class="catalog-settings-tab-pane q-pa-md">
          <div class="column q-gutter-y-sm">
            <div class="text-subtitle2 text-weight-bold text-grey-9 row items-center q-gutter-x-xs q-mb-sm">
              <q-icon name="ph ph-dots-three-outline" size="18px" color="primary" />
              <span>Order actions</span>
            </div>

            <div
              v-if="order?.shop_type_snapshot === 'vendor_catalog'"
              class="q-pa-sm rounded-borders border-grey-3 q-mb-sm"
            >
              <q-toggle
                :model-value="!!order.hidden_from_customer"
                :disable="hiddenFromCustomerSaving"
                :label="$t('shop_admin.manual_catalog_hide_from_customer', 'Hide from customer storefront')"
                data-test="catalog-order-hidden-from-customer"
                @update:model-value="(val) => emit('update-hidden-from-customer', !!val)"
              />
              <div class="text-caption text-grey-7 q-mt-xs">
                {{
                  $t(
                    'shop_admin.order_hidden_from_customer_hint',
                    'When on, the customer does not see this order in their storefront.',
                  )
                }}
              </div>
            </div>

            <q-btn-dropdown
              flat
              no-caps
              align="left"
              icon="ph ph-file-xls"
              label="Download Excel"
              class="rounded-sq-btn action-list-btn"
              auto-close
              :disable="!canDownloadExcel"
            >
              <q-list dense class="q-py-xs" style="min-width: 220px">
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
              v-if="showCancel"
              flat
              no-caps
              align="left"
              color="negative"
              icon="ph ph-trash"
              label="Cancel order"
              class="rounded-sq-btn action-list-btn"
              :loading="isDeleting"
              @click="emit('cancel-order')"
            />
          </div>
        </q-tab-panel>
      </q-tab-panels>
    </div>
  </AppResizableOverlayPanel>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfDrawerSectionTabsHeader from 'src/components/ui/TfDrawerSectionTabsHeader.vue';
import CatalogOrderItemsSummaryCards from './CatalogOrderItemsSummaryCards.vue';
import CatalogOrderBillsPanel from './CatalogOrderBillsPanel.vue';
import CatalogOrderRatesBar from './CatalogOrderRatesBar.vue';
import type { ShopOrder, ShopOrderItem } from '../types';
import type { ShopOrderBillListItem } from '../types/shopOrderBillList';
import type { CostingTotalsSummary } from 'src/types/costingTotalsSummary';
import { canShowCatalogOrderBillsTab } from '../utils/catalogOrderStatus';

export type CatalogOrderSummaryTotals = CostingTotalsSummary;

export type CatalogOrderSettingsTab = 'summary' | 'rates' | 'bills' | 'actions';

export type CatalogOrderRatesPayload = {
  conversion_rate: number | null;
  cargo_rate: number | null;
  profit_rate: number | null;
  first_offer_rate: number | null;
  final_offer_rate: number | null;
  profit_basis: 'purchase' | 'total_cost';
};

const props = defineProps<{
  modelValue: boolean;
  order: ShopOrder | null;
  items?: ShopOrderItem[];
  initialTab?: CatalogOrderSettingsTab;
  savingRates?: boolean;
  itemCount: number;
  buyCurrencySymbol: string;
  sellCurrencySymbol: string;
  conversionRate: number;
  cargoRate: number;
  totals: CostingTotalsSummary;
  showCancel?: boolean;
  isDeleting?: boolean;
  canDownloadExcel?: boolean;
  billsParentTenantId?: number | null;
  hiddenFromCustomerSaving?: boolean;
  creatingBill?: boolean;
}>();

const emit = defineEmits<{
  (e: 'update:modelValue', value: boolean): void;
  (e: 'download-excel', payload: { includeImages: boolean }): void;
  (e: 'cancel-order'): void;
  (e: 'open-bill', bill: ShopOrderBillListItem): void;
  (e: 'create-bill'): void;
  (e: 'update-hidden-from-customer', hidden: boolean): void;
  (e: 'save-rates', payload: CatalogOrderRatesPayload): void;
  (e: 'change-rates', payload: CatalogOrderRatesPayload): void;
}>();

const settingsTabs = [
  { name: 'summary', label: 'Summary', icon: 'ph ph-chart-pie-slice' },
  { name: 'rates', label: 'Rates', icon: 'ph ph-percent' },
  { name: 'bills', label: 'Bills', icon: 'ph ph-receipt' },
  { name: 'actions', label: 'Actions', icon: 'ph ph-dots-three-outline' },
] as const;

const showBillsTab = computed(() => canShowCatalogOrderBillsTab(props.order?.status));

const visibleSettingsTabs = computed(() =>
  settingsTabs.filter((tab) => tab.name !== 'bills' || showBillsTab.value),
);

const activeTab = ref<(typeof settingsTabs)[number]['name']>('summary');

const billsTabActive = computed(
  () =>
    !!props.modelValue &&
    activeTab.value === 'bills' &&
    props.billsParentTenantId != null &&
    !!props.order?.id,
);

watch(showBillsTab, (visible) => {
  if (!visible && activeTab.value === 'bills') {
    activeTab.value = 'summary';
  }
});

function resolveInitialTab(tab: CatalogOrderSettingsTab | undefined): CatalogOrderSettingsTab {
  const next = tab ?? 'summary';
  if (next === 'bills' && !showBillsTab.value) return 'summary';
  return next;
}

watch(
  () => props.modelValue,
  (open) => {
    if (open) {
      activeTab.value = resolveInitialTab(props.initialTab);
    }
  },
);
</script>

<style scoped>
.catalog-settings-drawer-panels {
  min-height: 0;
  overflow: auto;
}

.catalog-settings-tab-pane {
  min-width: 0;
}

.catalog-settings-tab-pane--summary {
  padding: 0;
}

.rounded-sq-btn {
  border-radius: 8px !important;
}

.action-list-btn {
  width: 100%;
}
</style>
