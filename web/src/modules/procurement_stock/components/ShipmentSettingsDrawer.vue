<template>
  <AppResizableOverlayPanel
    :model-value="modelValue"
    storage-key="procurement.shipment-settings-drawer-width"
    :default-width="680"
    :min-width="400"
    :max-width="1200"
    aria-label="Shipment settings"
    @update:model-value="(val) => emit('update:modelValue', val)"
  >
    <div class="column full-height no-wrap overflow-hidden shipment-settings-drawer">
      <!-- Segmented tabs -->
      <TfDrawerSectionTabsHeader
        v-model="activeTab"
        :tabs="settingsTabs"
        ariaLabel="Shipment settings sections"
      >
        <template #trailing>
          <q-btn
            flat
            round
            dense
            icon="ph ph-x"
            color="grey-7"
            aria-label="Close settings"
            class="shipment-settings-drawer__close shrink-0"
            @click="emit('update:modelValue', false)"
          />
        </template>
      </TfDrawerSectionTabsHeader>

      <!-- Tab Panels -->
      <q-tab-panels v-model="activeTab" animated class="col bg-white shipment-settings-drawer-panels">
        <!-- 1. Details Tab Panel -->
        <q-tab-panel name="details" class="bg-white">
          <div class="column q-gutter-y-md">
            <div class="text-subtitle2 text-weight-bold text-grey-9 row items-center q-gutter-x-xs">
              <q-icon name="ph ph-identification-badge" size="18px" color="primary" />
              <span>General Information</span>
            </div>

            <!-- Shipment Name -->
            <div>
              <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">Shipment Name</div>
              <q-input
                v-model="drawerShipmentName"
                outlined
                dense
                placeholder="e.g. Inbound Shipment #89 - Summer Collection"
                class="bg-white"
                :loading="updatingName"
                @blur="saveShipmentName"
                @keyup.enter="saveShipmentName"
              >
                <template #prepend>
                  <q-icon name="ph ph-tag" size="18px" color="grey-6" />
                </template>
              </q-input>
            </div>

            <!-- Shipment Type -->
            <div>
              <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">Shipment Type</div>
              <q-select
                v-model="drawerShipmentType"
                :options="drawerTypeOptions"
                emit-value
                map-options
                outlined
                dense
                class="bg-white"
                @update:model-value="saveShipmentType"
              >
                <template #prepend>
                  <q-icon name="ph ph-globe" size="18px" color="grey-6" />
                </template>
              </q-select>
            </div>

            <!-- Cargo Company -->
            <div>
              <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">Cargo Company</div>
              <q-select
                v-model="drawerCargoId"
                :options="cargoOptions"
                emit-value
                map-options
                outlined
                dense
                clearable
                placeholder="Select Cargo Company"
                class="bg-white"
                @update:model-value="saveShipmentCargo"
              >
                <template #prepend>
                  <q-icon name="ph ph-airplane-tilt" size="18px" color="grey-6" />
                </template>
              </q-select>
            </div>

            <!-- Primary Vendor -->
            <div>
              <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">Primary Vendor</div>
              <q-select
                v-model="drawerVendorId"
                :options="vendorOptions"
                emit-value
                map-options
                outlined
                dense
                clearable
                placeholder="Select Primary Vendor"
                class="bg-white"
                @update:model-value="saveShipmentVendor"
              >
                <template #prepend>
                  <q-icon name="ph ph-storefront" size="18px" color="grey-6" />
                </template>
              </q-select>
            </div>

            <q-separator class="q-my-sm" />

            <!-- Danger Zone / Shipment Actions -->
            <div class="column q-gutter-y-xs">
              <div class="text-subtitle2 text-weight-bold text-grey-9 row items-center q-gutter-x-xs">
                <q-icon name="ph ph-sliders" size="18px" color="primary" />
                <span>Shipment Actions</span>
              </div>
              <div class="text-caption text-grey-6 text-xxs">
                Archive hides from the active list. Delete permanently only after archiving (removes stock; invoices unlink stock).
              </div>
              <div class="row q-gutter-sm q-pt-xs">
                <q-btn
                  v-if="!isCurrentShipmentArchived"
                  outline
                  dense
                  no-caps
                  color="grey-8"
                  icon="ph ph-archive-box"
                  label="Archive"
                  class="col"
                  :loading="archivingLoading"
                  @click="confirmArchiveFromDrawer"
                />
                <q-btn
                  v-else
                  outline
                  dense
                  no-caps
                  color="negative"
                  icon="ph ph-trash"
                  label="Delete permanently"
                  class="col"
                  :loading="deletingLoading"
                  @click="confirmDeleteFromDrawer"
                />
              </div>
            </div>
          </div>
        </q-tab-panel>

        <!-- 2. Dates Tab Panel -->
        <q-tab-panel name="dates" class="bg-white">
          <div class="column q-gutter-y-md">
            <div class="row items-center justify-between">
              <div class="text-subtitle2 text-weight-bold text-grey-9 row items-center q-gutter-x-xs">
                <q-icon name="ph ph-calendar" size="18px" color="primary" />
                <span>Shipment Dates</span>
              </div>
              <div class="row items-center q-gutter-x-xs">
                <q-chip
                  v-if="transitDays !== null"
                  dense
                  square
                  size="sm"
                  color="blue-1"
                  text-color="blue-9"
                  class="soft-chip font-mono"
                >
                  Transit {{ transitDays }}d
                </q-chip>
                <q-chip
                  v-if="daysOnFloor !== null"
                  dense
                  square
                  size="sm"
                  color="grey-2"
                  text-color="grey-8"
                  class="soft-chip font-mono"
                >
                  On floor {{ daysOnFloor }}d
                </q-chip>
              </div>
            </div>

            <!-- Milestone Dates -->
            <div class="column q-gutter-y-sm">
              <div v-for="field in milestoneDateFields" :key="field.key">
                <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">
                  {{ field.label }}
                </div>
                <q-input
                  v-model="dateForm[field.key]"
                  outlined
                  dense
                  readonly
                  clearable
                  hide-bottom-space
                  placeholder="YYYY-MM-DD"
                  :disable="!canUpdateShipmentDates || savingDates"
                  :data-test="field.dataTest"
                  class="bg-white"
                >
                  <template #prepend>
                    <q-icon :name="field.icon" size="18px" color="grey-6" />
                  </template>
                  <template #append>
                    <q-icon
                      v-if="canUpdateShipmentDates && !savingDates"
                      name="ph ph-calendar"
                      size="18px"
                      class="cursor-pointer text-grey-7"
                    >
                      <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                        <q-date v-model="dateForm[field.key]" mask="YYYY-MM-DD">
                          <div class="row items-center justify-end">
                            <q-btn v-close-popup label="Close" color="primary" flat />
                          </div>
                        </q-date>
                      </q-popup-proxy>
                    </q-icon>
                  </template>
                </q-input>
              </div>
            </div>

            <q-banner v-if="dateError" dense rounded class="bg-red-1 text-negative text-caption">
              {{ dateError }}
            </q-banner>

            <q-separator class="q-my-xs" />

            <!-- Linked AP Bill Dates -->
            <div class="column q-gutter-y-xs">
              <div class="text-xxs text-weight-bold text-grey-6 uppercase" style="letter-spacing: 0.5px">
                Linked AP Bill Dates
              </div>

              <div v-if="apBillsLoading && dateForm.bill_dates.length === 0" class="column q-gutter-y-xs">
                <q-skeleton type="rect" height="36px" />
                <q-skeleton type="rect" height="36px" />
              </div>

              <div
                v-else-if="dateForm.bill_dates.length > 0"
                class="bg-white rounded-borders border-grey overflow-hidden"
              >
                <div
                  v-for="(bill, idx) in dateForm.bill_dates"
                  :key="bill.bill_id"
                  class="dates-bill-row q-px-sm q-py-xs"
                  :class="{ 'border-bottom': idx < dateForm.bill_dates.length - 1 }"
                >
                  <div class="min-width-0">
                    <div class="text-caption text-weight-bold font-mono text-grey-9 ellipsis">
                      {{ bill.invoice_no }}
                    </div>
                    <div class="text-xxs text-grey-6 text-capitalize">
                      {{ bill.kind }} · {{ bill.status }}
                    </div>
                  </div>
                  <q-input
                    v-model="bill.invoice_date"
                    outlined
                    dense
                    readonly
                    hide-bottom-space
                    placeholder="YYYY-MM-DD"
                    :disable="!canUpdateShipmentDates || savingDates"
                    :data-test="`date-bill-${bill.bill_id}`"
                    class="dates-bill-input bg-white"
                  >
                    <template #append>
                      <q-icon
                        v-if="canUpdateShipmentDates && !savingDates"
                        name="ph ph-calendar"
                        size="16px"
                        class="cursor-pointer text-grey-7"
                      >
                        <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                          <q-date v-model="bill.invoice_date" mask="YYYY-MM-DD">
                            <div class="row items-center justify-end">
                              <q-btn v-close-popup label="Close" color="primary" flat />
                            </div>
                          </q-date>
                        </q-popup-proxy>
                      </q-icon>
                    </template>
                  </q-input>
                </div>
              </div>

              <div v-else class="text-caption text-grey-6 text-xxs">
                No linked AP bills for this shipment yet.
              </div>
            </div>

            <q-separator class="q-my-xs" />

            <!-- System & Lifecycle Dates (Read-only) -->
            <div class="column q-gutter-y-xs">
              <div class="text-xxs text-weight-bold text-grey-6 uppercase" style="letter-spacing: 0.5px">
                System & Lifecycle Dates
              </div>
              <div class="bg-white rounded-borders border-grey q-pa-sm column q-gutter-y-xs">
                <div class="row items-center justify-between text-caption">
                  <span class="text-grey-7">Created</span>
                  <span class="font-mono text-grey-9">
                    {{ formatDateTime(shipmentStore.currentShipment?.created_at) }}
                  </span>
                </div>
                <div class="row items-center justify-between text-caption">
                  <span class="text-grey-7">Last Updated</span>
                  <span class="font-mono text-grey-9">
                    {{ formatDateTime(shipmentStore.currentShipment?.updated_at) }}
                  </span>
                </div>
                <div
                  v-if="shipmentStore.currentShipment?.costs_locked_at"
                  class="row items-center justify-between text-caption"
                >
                  <span class="text-grey-7">Costs Locked</span>
                  <span class="font-mono text-grey-9">
                    {{ formatDateTime(shipmentStore.currentShipment.costs_locked_at) }}
                  </span>
                </div>
                <div
                  v-if="shipmentStore.currentShipment?.archived_at"
                  class="row items-center justify-between text-caption"
                >
                  <span class="text-grey-7">Archived</span>
                  <span class="font-mono text-grey-9">
                    {{ formatDateTime(shipmentStore.currentShipment.archived_at) }}
                  </span>
                </div>
              </div>
            </div>

            <div v-if="canUpdateShipmentDates" class="row justify-end q-pt-xs">
              <TfBtn
                variant="primary"
                size="sm"
                icon="ph ph-floppy-disk"
                label="Save Dates"
                :loading="savingDates"
                @click="onSaveDates"
              />
            </div>
          </div>
        </q-tab-panel>

        <!-- 3. Summary Tab Panel -->
        <q-tab-panel name="summary" class="bg-white">
          <div class="column q-gutter-y-md">
            <q-banner v-if="isCostsLockedFlag" dense rounded class="bg-grey-2 text-grey-9">
              Shipment costs are locked. These figures are a snapshot.
            </q-banner>
            <q-banner v-else-if="isStockPostedFlag && canEditCostLines" dense rounded class="bg-orange-1 text-orange-10">
              Stock is in. Changing costs on the Costs tab updates landed cost. Issued invoices keep their snapshot.
            </q-banner>
            <q-banner v-else-if="!hasSummaryCosts" dense rounded class="bg-grey-2 text-grey-8">
              No costs yet. Set freight and product costs on the Costs tab.
            </q-banner>

            <div class="summary-hero q-pa-md rounded-borders">
              <div class="text-xxs text-weight-bold text-grey-6 uppercase" style="letter-spacing: 0.5px">
                Total landed cost
              </div>
              <div class="text-h5 text-weight-bolder font-mono text-primary q-mt-xs">
                {{ formatMoney(currentCostCurrencySymbol, totals.totalCost) }}
              </div>
              <div
                v-if="showPaymentFxSection && summaryBillsGrandBdt > 0"
                class="text-caption text-grey-7 q-mt-xs"
              >
                AP bills {{ formatMoney(currentCostCurrencySymbol, summaryBillsGrandBdt) }}
                (preview uses paid pools where available)
              </div>
            </div>

            <div
              v-if="sectionSummaryRows.length > 0"
              class="bg-white rounded-borders border-grey overflow-hidden"
            >
              <div class="text-xxs text-weight-bold text-grey-6 uppercase q-px-sm q-pt-sm" style="letter-spacing: 0.5px">
                Item list summary
              </div>
              <div
                class="summary-section-row summary-section-row--head text-xxs text-weight-bold text-grey-6 uppercase"
              >
                <span>Section</span>
                <span class="text-right">No</span>
                <span class="text-right">Total units</span>
                <span class="text-right">Total weight</span>
                <span class="text-right">Product purchase</span>
                <span class="text-right">Total price</span>
              </div>
              <div
                v-for="row in sectionSummaryRows"
                :key="row.key"
                class="summary-section-row"
              >
                <span class="text-grey-9 text-weight-medium ellipsis">{{ row.title }}</span>
                <span class="text-right font-mono text-caption text-grey-9">
                  {{ row.itemCount }}
                </span>
                <span class="text-right font-mono text-caption text-grey-9">
                  {{ row.quantity.toLocaleString() }}
                </span>
                <span class="text-right font-mono text-caption text-grey-9">
                  {{ row.weightKg.toFixed(2) }} kg
                </span>
                <span class="text-right font-mono text-caption text-grey-9">
                  {{ formatMoney(currentPurchaseCurrencySymbol, row.goodsPurchase) }}
                </span>
                <span class="text-right font-mono text-caption text-primary">
                  {{ formatMoney(currentCostCurrencySymbol, row.goodsLanded) }}
                </span>
              </div>
              <div class="summary-section-row summary-section-row--total">
                <span>Shipment total</span>
                <span class="text-right font-mono">
                  {{ sectionSummaryGrand.itemCount }}
                </span>
                <span class="text-right font-mono">
                  {{ sectionSummaryGrand.quantity.toLocaleString() }}
                </span>
                <span class="text-right font-mono">
                  {{ sectionSummaryGrand.weightKg.toFixed(2) }} kg
                </span>
                <span class="text-right font-mono">
                  {{ formatMoney(currentPurchaseCurrencySymbol, sectionSummaryGrand.goodsPurchase) }}
                </span>
                <span class="text-right font-mono text-primary">
                  {{ formatMoney(currentCostCurrencySymbol, sectionSummaryGrand.goodsLanded) }}
                </span>
              </div>
            </div>

            <div class="bg-white rounded-borders border-grey overflow-hidden column">
              <div class="row items-center justify-between q-px-sm q-pt-sm">
                <div class="text-xxs text-weight-bold text-grey-6 uppercase" style="letter-spacing: 0.5px">
                  Bills by bucket
                </div>
                <q-spinner-dots v-if="summaryFinanceLoading" color="primary" size="20px" />
              </div>
              <div class="text-xxs text-grey-7 q-px-sm q-pb-xs">
                Invoice · amount in bill currency · converted to {{ currentCostCurrencySymbol }} (books).
              </div>
              <div class="summary-bill-table-head text-xxs text-weight-bold text-grey-6 uppercase">
                <span>Invoice</span>
                <span class="text-right">Origin</span>
                <span class="text-right">{{ currentCostCurrencySymbol }}</span>
              </div>
              <template v-if="summaryFinanceLoading && summaryBillsByBucket.length === 0">
                <div class="q-pa-md text-center text-caption text-grey-6">Loading bills…</div>
              </template>
              <template v-else-if="summaryBillsByBucket.length === 0">
                <div class="q-pa-sm text-caption text-grey-6">No AP bills yet. Save costs to sync bills.</div>
              </template>
              <template v-else>
                <div
                  v-for="group in summaryBillsByBucket"
                  :key="group.bucket"
                  class="summary-bucket-group"
                >
                  <div class="summary-bucket-group__title text-caption text-weight-bold text-grey-8 q-px-sm q-pt-sm">
                    {{ group.label }}
                  </div>
                  <div
                    v-for="row in group.rows"
                    :key="row.id"
                    class="summary-bill-table-row cursor-pointer"
                    role="button"
                    tabindex="0"
                    @click="openApBill(row.id)"
                    @keyup.enter="openApBill(row.id)"
                  >
                    <span class="column min-width-0">
                      <span class="text-caption text-grey-9 ellipsis">{{ row.invoiceLabel }}</span>
                      <q-chip
                        v-if="row.statusChip"
                        dense
                        square
                        size="sm"
                        :color="row.statusChip.color"
                        :text-color="row.statusChip.textColor"
                        class="q-mt-2xs q-ma-none self-start"
                      >
                        {{ row.statusChip.label }}
                      </q-chip>
                    </span>
                    <span class="text-right font-mono text-caption text-grey-9">
                      {{ row.originCode }}
                      {{ formatForeignLegAmount(row.originAmount) }}
                    </span>
                    <span class="text-right font-mono text-caption text-grey-9">
                      {{ formatMoney(currentCostCurrencySymbol, row.bdtAmount) }}
                    </span>
                  </div>
                  <div class="summary-bill-table-row summary-bill-table-row--subtotal">
                    <span class="text-weight-medium text-grey-8">Subtotal</span>
                    <span class="column text-right text-caption font-mono text-grey-7">
                      <span
                        v-for="leg in group.originLegs"
                        :key="`${group.bucket}-${leg.currency_code}`"
                      >
                        {{ leg.currency_code }} {{ formatForeignLegAmount(leg.amount) }}
                      </span>
                    </span>
                    <span class="text-right font-mono text-caption text-weight-bold">
                      {{ formatMoney(currentCostCurrencySymbol, group.bdtSubtotal) }}
                    </span>
                  </div>
                </div>
                <div class="summary-bill-table-row summary-bill-table-row--total">
                  <span class="text-weight-bold">All bills</span>
                  <span />
                  <span class="text-right font-mono text-weight-bold text-primary">
                    {{ formatMoney(currentCostCurrencySymbol, summaryBillsGrandBdt) }}
                  </span>
                </div>
              </template>
              <div
                class="row items-center justify-between q-px-sm q-py-sm"
                style="border-top: 1px solid #e2e8f0"
              >
                <span class="text-caption text-grey-7">Cargo weight (input)</span>
                <span class="text-caption text-weight-bold font-mono text-grey-9">
                  <template v-if="summaryInputCargoWeightKg != null">
                    {{ summaryInputCargoWeightKg.toFixed(2) }} kg
                  </template>
                  <template v-else>—</template>
                </span>
              </div>
            </div>

            <div class="bg-white q-pa-sm rounded-borders border-grey">
              <div class="row items-center justify-between q-mb-sm">
                <div class="text-xxs text-weight-bold text-grey-6 uppercase" style="letter-spacing: 0.5px">
                  Weight
                </div>
                <div v-if="currentShipmentBoxesCount > 0" class="text-xxs text-grey-6 font-mono">
                  {{ currentShipmentBoxesCount }}
                  {{ currentShipmentBoxesCount === 1 ? 'box' : 'boxes' }}
                </div>
              </div>
              <div class="row q-col-gutter-sm">
                <div class="col-6 col-sm-3">
                  <div class="text-xxs text-grey-6">Total weight</div>
                  <div class="text-caption text-weight-bold font-mono text-grey-9">
                    {{ summaryTotalWeightKg.toFixed(2) }} kg
                  </div>
                </div>
                <div class="col-6 col-sm-3">
                  <div class="text-xxs text-grey-6">Box received</div>
                  <div class="text-caption text-weight-bold font-mono text-grey-9">
                    {{ currentShipmentBoxesReceivedTotal.toFixed(2) }} kg
                  </div>
                </div>
                <div class="col-6 col-sm-3">
                  <div class="text-xxs text-grey-6">Box shipping</div>
                  <div class="text-caption text-weight-bold font-mono text-grey-9">
                    {{ currentShipmentBoxesShippingTotal.toFixed(2) }} kg
                  </div>
                </div>
                <div class="col-6 col-sm-3">
                  <div class="text-xxs text-grey-6">Units</div>
                  <div class="text-caption text-weight-bold font-mono text-grey-9">
                    {{ totals.quantity.toLocaleString() }} pcs
                  </div>
                </div>
              </div>
              <div
                v-if="currentShipmentBoxesCount > 0"
                class="q-mt-sm q-pt-xs text-caption text-grey-8 column q-gutter-y-2xs"
                style="border-top: 1px solid #e2e8f0"
              >
                <div>
                  <span class="text-weight-bold font-mono text-grey-9">
                    {{ boxTotalsNetDiff.formulaLabel }} = {{ boxTotalsNetDiff.signedKgLabel }}
                  </span>
                  <span class="q-ml-xs">{{ boxTotalsNetDiff.explanation }}</span>
                </div>
                <template v-if="invoiceCargoKg > 0">
                  <div>
                    <span class="text-weight-bold font-mono text-grey-9">
                      {{ boxShippingVsInvoice.formulaLabel }} = {{ boxShippingVsInvoice.signedKgLabel }}
                    </span>
                    <span class="q-ml-xs">{{ boxShippingVsInvoice.explanation }}</span>
                  </div>
                  <div>
                    <span class="text-weight-bold font-mono text-grey-9">
                      {{ boxReceivedVsInvoice.formulaLabel }} = {{ boxReceivedVsInvoice.signedKgLabel }}
                    </span>
                    <span class="q-ml-xs">{{ boxReceivedVsInvoice.explanation }}</span>
                  </div>
                </template>
              </div>
              <div
                v-if="weightNeedsAttention"
                class="q-mt-sm text-caption text-orange-9"
              >
                Packaging and invoice cargo weight do not match. Check the Costs tab.
              </div>
            </div>

            <div
              v-if="showPaymentFxSection"
              class="bg-white q-pa-sm rounded-borders border-grey"
            >
              <div class="text-xxs text-weight-bold text-grey-6 uppercase q-mb-sm" style="letter-spacing: 0.5px">
                Rates
              </div>
              <div class="summary-rates-table">
                <div class="summary-rates-row">
                  <span class="text-grey-7">Material conversion rate</span>
                  <span class="font-mono text-grey-9 text-right">
                    <template v-if="summaryMaterialRate != null && summaryMaterialRate > 0">
                      1 {{ currentPurchaseCurrencySymbol }} =
                      {{ currentCostCurrencySymbol }}{{ summaryMaterialRate.toFixed(4) }}
                    </template>
                    <template v-else>—</template>
                  </span>
                </div>
                <div class="summary-rates-row">
                  <span class="text-grey-7">Freight per kg</span>
                  <span class="font-mono text-grey-9 text-right">
                    <template v-if="summaryFreightBdtPerKg != null && summaryFreightBdtPerKg > 0">
                      {{ currentCostCurrencySymbol }}{{ summaryFreightBdtPerKg.toFixed(2) }} / kg
                    </template>
                    <template v-else>—</template>
                  </span>
                </div>
                <div v-if="summaryRates.handlingPerUnit > 0" class="summary-rates-row">
                  <span class="text-grey-7">Handling per unit</span>
                  <span class="font-mono text-grey-9 text-right">
                    {{ currentCostCurrencySymbol }}{{ summaryRates.handlingPerUnit.toFixed(2) }}
                  </span>
                </div>
                <div v-if="summaryRates.otherPerUnit > 0" class="summary-rates-row">
                  <span class="text-grey-7">Other per unit</span>
                  <span class="font-mono text-grey-9 text-right">
                    {{ currentCostCurrencySymbol }}{{ summaryRates.otherPerUnit.toFixed(2) }}
                  </span>
                </div>
                <div v-if="summaryRates.financePerUnit > 0" class="summary-rates-row">
                  <span class="text-grey-7">Finance per unit</span>
                  <span class="font-mono text-grey-9 text-right">
                    {{ currentCostCurrencySymbol }}{{ summaryRates.financePerUnit.toFixed(2) }}
                  </span>
                </div>
                <div v-if="summaryRates.customsPool > 0" class="summary-rates-row">
                  <span class="text-grey-7">Customs pool</span>
                  <span class="font-mono text-grey-9 text-right">
                    {{ currentCostCurrencySymbol }}{{ formatForeignLegAmount(summaryRates.customsPool) }}
                  </span>
                </div>
              </div>
              <div
                v-if="paymentTransactionRate != null"
                class="text-xxs text-grey-6 q-mt-sm"
              >
                All-foreign average (reports only, not on SKUs):
                1 {{ currentPurchaseCurrencySymbol }} =
                {{ currentCostCurrencySymbol }}{{ paymentTransactionRate.toFixed(4) }}
              </div>
            </div>
          </div>
        </q-tab-panel>

        <!-- 3. Costs Tab Panel -->
        <q-tab-panel name="costs" class="bg-white">
          <div class="column q-gutter-y-lg">
            <q-banner v-if="isStockPostedFlag && canEditCostLines" dense rounded class="bg-orange-1 text-orange-10">
              Stock is in. Saving updates landed costs. Invoices already issued keep their cost snapshot.
            </q-banner>
            <q-banner v-if="isCostsLockedFlag" dense rounded class="bg-grey-2 text-grey-9">
              Shipment costs are locked. Costs and weights cannot be changed.
            </q-banner>
            <div class="row items-center justify-between">
              <div class="text-subtitle2 text-weight-bold text-grey-9 row items-center q-gutter-x-xs">
                <q-icon name="ph ph-currency-circle-dollar" size="18px" color="primary" />
                <span>Shipment costs</span>
              </div>
            </div>
            <!-- Total Weight -->
            <div>
              <div class="row items-center justify-between q-mb-xs">
                <div class="text-caption text-weight-bold text-grey-7 text-uppercase" style="letter-spacing: 0.5px">
                  Total Weight
                </div>
                <div class="text-caption text-grey-7 font-mono column items-end" style="font-size: 11px">
                  <div v-if="productTotalWeightKg > 0">
                    Lines:
                    <span class="text-weight-bold text-grey-9">{{ productTotalWeightKg.toFixed(2) }} kg</span>
                  </div>
                  <div v-if="currentShipmentBoxesCount > 0">
                    Boxes:
                    <span class="text-weight-bold text-grey-9">
                      {{ currentShipmentBoxesReceivedTotal.toFixed(2) }} recv /
                      {{ currentShipmentBoxesShippingTotal.toFixed(2) }} ship kg
                    </span>
                  </div>
                </div>
              </div>
              <q-input
                v-model.number="totalWeightInput"
                label="Total Weight"
                type="number"
                outlined
                dense
                placeholder="0.00"
                suffix="kg"
                class="bg-white font-mono"
                :loading="savingWeight"
                :disable="!canEditCostLines"
                @blur="onTotalWeightBlur"
                @keyup.enter="(e: any) => (e.target as HTMLElement)?.blur()"
              >
                <template #prepend>
                  <q-icon name="ph ph-scales" size="18px" color="grey-6" />
                </template>
              </q-input>

              <!-- Weight Difference Banner / Warning Message with Adjust Button -->
              <div v-if="hasWeightDifference" class="q-mt-xs">
                <div
                  class="row items-center justify-between q-pa-xs q-px-sm rounded-borders text-caption"
                  :class="weightDifferenceKg > 0 ? 'bg-orange-1 text-orange-9 border-orange' : 'bg-blue-1 text-blue-9 border-blue'"
                  style="font-size: 11px; border: 1px solid currentColor"
                >
                  <div class="row items-center q-gutter-x-xs ellipsis col">
                    <q-icon :name="weightDifferenceKg > 0 ? 'ph ph-warning' : 'ph ph-info'" size="14px" />
                    <span class="ellipsis">
                      Difference: <b>{{ weightDifferenceKg > 0 ? `+${weightDifferenceKg.toFixed(2)}` : weightDifferenceKg.toFixed(2) }} kg</b>
                      ({{ (totalWeightInput || 0).toFixed(2) }} vs {{ productTotalWeightKg.toFixed(2) }} kg)
                    </span>
                  </div>

                  <q-btn
                    unelevated
                    dense
                    no-caps
                    size="xs"
                    color="primary"
                    icon="ph ph-scales"
                    label="Adjust"
                    class="q-px-xs rounded-borders text-weight-bold shrink-0 q-ml-xs"
                    :loading="adjustingWeight"
                    @click="adjustWeightDifference"
                  >
                    <q-tooltip>Balance packaging weights across line items to match {{ totalWeightInput }} kg</q-tooltip>
                  </q-btn>
                </div>
              </div>
              <div v-else-if="totalWeightInput != null && totalWeightInput > 0 && productTotalWeightKg > 0" class="q-mt-xs">
                <div class="row items-center q-gutter-x-xs text-caption text-positive q-px-xs" style="font-size: 11px">
                  <q-icon name="ph ph-check-circle" size="14px" />
                  <span>Total weight matches sum of product packaging weights.</span>
                </div>
              </div>
            </div>

            <q-separator />

            <ShipmentApBillsPanel
              :shipment-id="shipmentId"
              :tenant-id="shipmentApWorkspaceTenantId"
              :sections="shipmentStore.currentShipmentSections ?? []"
              :bills="shipmentApBills"
              :can-edit="canEditApBillsWorksheet"
              :loading="shipmentStore.settingsFinanceLoading || shipmentStore.costEntriesSaving"
              :default-currency="currentPurchaseCurrencyCode"
              @create="onShipmentApBillCreate"
              @update="onShipmentApBillUpdate"
              @issue="onShipmentApBillIssue"
              @void="onShipmentApBillVoid"
              @open="openApBill"
            />

            <div
              v-if="canStartMaterialCommercialCredit"
              class="row items-center justify-end q-px-xs"
            >
              <q-btn
                outline
                no-caps
                color="primary"
                icon="ph ph-file-minus"
                size="sm"
                class="rounded-sq-btn text-weight-bold shrink-0"
                label="Commercial credit note"
                :loading="apBillActionBucket === 'material' && apBillActionKind === 'credit_note'"
                :disable="apBillsLoading"
                @click="goToMaterialCommercialCreditNote"
              >
                <q-tooltip>
                  Issue an AP credit note on the issued material invoice (shortage / commercial
                  adjustment)
                </q-tooltip>
              </q-btn>
            </div>
          </div>
        </q-tab-panel>

        <!-- 4. Progress Tab Panel -->
        <q-tab-panel name="progress" class="bg-white">
          <div class="column q-gutter-y-lg">
            <div class="column q-gutter-y-sm">
              <div class="row items-center justify-between">
                <div class="text-caption text-weight-bold text-grey-7 text-uppercase" style="letter-spacing: 0.5px">
                  Lifecycle Status
                </div>
                <q-chip
                  dense
                  square
                  :color="lifecycleChipStyle.color"
                  :text-color="lifecycleChipStyle.textColor"
                  class="text-weight-bold text-xxs q-ma-none soft-chip"
                >
                  {{ formatGlobalShipmentStatus(drawerShipmentStatus) }}
                </q-chip>
              </div>
              <div class="text-caption text-grey-6 text-xxs">
                Change Draft → In transit → Received using the workflow bar on the main page.
              </div>
            </div>

            <q-separator />

            <div class="column q-gutter-y-sm">
              <div class="text-caption text-weight-bold text-grey-7 text-uppercase" style="letter-spacing: 0.5px">
                Progress Tracking
              </div>
              <div class="q-pa-sm bg-grey-1 rounded-borders border-grey column q-gutter-y-sm">
                <q-select
                  :model-value="progressFlowId"
                  :options="flowSelectOptions"
                  label="Progress flow"
                  emit-value
                  map-options
                  outlined
                  dense
                  class="bg-white"
                  :disable="!!progressUpdating"
                  @update:model-value="onFlowSelect"
                />
                <q-select
                  :model-value="progressTagId"
                  :options="progressSelectOptions"
                  label="Current progress stage"
                  emit-value
                  map-options
                  clearable
                  outlined
                  dense
                  class="bg-white"
                  :loading="!!progressUpdating"
                  :disable="!!progressUpdating || progressSelectOptions.length === 0"
                  @update:model-value="onProgressSelect"
                />
                <div class="text-caption text-grey-6 text-xxs">
                  Mid-journey milestones (customs, airport, hub) are progress tags — not lifecycle status.
                </div>
              </div>
            </div>

            <q-separator />

            <!-- Archive -->
            <div class="column q-gutter-y-sm">
              <div class="text-caption text-weight-bold text-grey-7 text-uppercase" style="letter-spacing: 0.5px">
                Shipment Lifecycle
              </div>

              <div class="q-pa-sm bg-grey-1 rounded-borders border-grey row items-center justify-between">
                <div>
                  <div class="text-weight-bold text-xs text-grey-9">Archive Shipment</div>
                  <div class="text-caption text-grey-6 text-xxs">
                    Remove this shipment from the active list. Can be restored anytime.
                  </div>
                </div>

                <q-btn
                  unelevated
                  dense
                  no-caps
                  size="sm"
                  color="grey-8"
                  icon="ph ph-archive-box"
                  label="Archive"
                  class="q-px-sm rounded-sq-btn text-weight-bold"
                  style="border-radius: 6px"
                  :loading="archivingLoading"
                  @click="confirmArchiveFromDrawer"
                />
              </div>
            </div>
          </div>
        </q-tab-panel>

        <!-- 6. More Tab Panel -->
        <q-tab-panel name="more" class="bg-white">
          <div class="column q-gutter-y-md">
            <div class="text-subtitle2 text-weight-bold text-grey-9 row items-center q-gutter-x-xs">
              <q-icon name="ph ph-dots-three-circle" size="18px" color="primary" />
              <span>More tools</span>
            </div>
            <div class="text-caption text-grey-6 text-xxs">
              Open shipment tools on dedicated pages.
            </div>
            <div class="column q-gutter-y-sm">
              <q-btn
                outline
                no-caps
                color="grey-8"
                icon="ph ph-package"
                label="Box Weight"
                class="full-width rounded-sq-btn text-weight-bold"
                @click="goToBoxWeight"
              />
              <q-btn
                outline
                no-caps
                color="grey-8"
                icon="ph ph-barcode"
                label="Batch Code"
                class="full-width rounded-sq-btn text-weight-bold"
                @click="goToBatchCode"
              />
              <q-btn
                v-if="canViewInvestorShipmentShare"
                outline
                no-caps
                color="grey-8"
                icon="ph ph-hand-coins"
                label="Investor investment"
                class="full-width rounded-sq-btn text-weight-bold"
                @click="goToInvestorInvestment"
              />
            </div>
          </div>
        </q-tab-panel>
      </q-tab-panels>
    </div>

    <q-dialog v-model="showAddCostDialog" persistent>
      <q-card style="width: 540px; max-width: 95vw; border-radius: 8px">
        <q-card-section class="row items-center q-pb-none">
          <div class="text-h6 text-primary text-weight-bold">{{ addCostDialogTitle }}</div>
          <q-space />
          <q-btn v-close-popup icon="ph ph-x" flat round dense @click="closeAddCostDialog" />
        </q-card-section>

        <q-card-section class="q-pt-sm q-gutter-y-sm">
          <div class="row q-col-gutter-sm">
            <div class="col-6 col-sm-6">
              <q-select
                v-model="addCostForm.cost_component"
                :options="costComponentOptions"
                emit-value
                map-options
                label="Component"
                dense
                outlined
              />
            </div>
            <div class="col-6 col-sm-6">
              <q-select
                v-model="addCostForm.currency_id"
                :options="addCostCurrencyOptions"
                emit-value
                map-options
                label="Currency *"
                dense
                outlined
                use-input
                input-debounce="150"
                fill-input
                hide-selected
                :error="addCostFormCurrencyError"
                error-message="Currency is required"
                @filter="filterAddCostCurrencies"
              />
            </div>
            <div class="col-6 col-sm-6">
              <q-input
                v-model.number="addCostForm.amount"
                label="Amount *"
                type="number"
                min="0"
                step="0.01"
                dense
                outlined
                autofocus
                placeholder="0.00"
                class="font-mono"
                :prefix="addCostDialogCurrencySymbol"
                :error="addCostFormAmountError"
                error-message="Enter a valid amount"
                @keyup.enter="confirmCostDialog"
              />
            </div>
          </div>

          <q-input
            v-model="addCostForm.description"
            label="Description (optional)"
            dense
            outlined
            placeholder="e.g. Ocean freight, CD/VAT, gate labor"
            @keyup.enter="confirmCostDialog"
          />
        </q-card-section>

        <q-card-actions align="right" class="q-px-md q-pb-md">
          <q-btn flat no-caps label="Cancel" color="grey-8" @click="closeAddCostDialog" />
          <q-btn
            unelevated
            no-caps
            color="primary"
            :label="editingCostLocalKey ? 'Save' : 'Add line'"
            class="rounded-sq-btn text-weight-bold"
            :loading="costDialogSaving"
            @click="confirmCostDialog"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <ShipmentLinePreviewRateDialog
      v-model="linePreviewRateDialogOpen"
      :breakdown="linePreviewRateBreakdown"
    />
  </AppResizableOverlayPanel>
</template>

<script setup lang="ts">
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfDrawerSectionTabsHeader from 'src/components/ui/TfDrawerSectionTabsHeader.vue';
import ShipmentLinePreviewRateDialog from './ShipmentLinePreviewRateDialog.vue';
import { buildLinePreviewRateBreakdown } from '../utils/linePreviewRateBreakdown';
import { ref, reactive, computed, watch, unref, onBeforeUnmount } from 'vue';
import { date as quasarDate, useQuasar } from 'quasar';
import { useQueryClient } from '@tanstack/vue-query';
import { useRouter } from 'vue-router';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useModulePermissions } from 'src/modules/workspace/submodules/navigation/modulePermissions';
import { useGlobalShipmentStore } from '../stores/globalShipmentStore';
import { describeBoxTotalsNetDiff, describeBoxVsInvoiceCargo } from '../utils/boxWeightVariance';
import type {
  GlobalShipmentItem,
  ShipmentProgressFlow,
  ShipmentProgressTag,
} from '../repositories/globalShipmentRepository';
import {
  calculateLineLandedCostBdt,
  costingShipmentForPreview,
  sumProductEntryAmount,
} from 'src/shared/shipment-engine';
import { isShipmentCostsLocked } from '../utils/costEntriesCosting';
import {
  aggregateCostEntriesByBucket,
  aggregateSectionLines,
  applyMaterialLineListFallback,
  sumBucketBdtPreview,
  sumBucketBuyInPurchase,
  freightPerKgFromBucketSummary,
} from '../utils/shipmentCostBucketSummary';
import type {
  GlobalShipmentCostBucket,
  GlobalShipmentCostComponent,
  GlobalShipmentCostEntry,
  UpsertShipmentCostEntryPayload,
} from '../types/shipmentCostEntry';
import { DEFAULT_COST_COMPONENT } from '../types/shipmentCostEntry';
import {
  formatGlobalShipmentStatus,
  globalShipmentStatusChipStyle,
} from '../constants/shipmentStatus';
import {
  SHIPMENT_COST_BUCKET_SELECT_OPTIONS,
  SHIPMENT_COST_COMPONENT_SELECT_OPTIONS,
} from '../constants/shipmentCostAxisOptions';
import { useGlobalCurrenciesQuery } from 'src/modules/tenant/submodules/global_reference/composables/useGlobalReferenceQuery';
import { useMoneyKernelCurrenciesQuery } from 'src/modules/finance/submodules/bills_pays/composables/useMoneyKernelCurrenciesQuery';
import { SHIPMENT_AP_COST_BUCKETS } from '../constants/shipmentApBuckets';
import {
  apBillInvoiceLabel,
  apBillKindLabel,
  apBillStatusChip,
  billDetailRoute,
  displayBillTotal,
  displayDueAmount,
  sumApBillsDue,
  sumApBillsTotal,
} from '../utils/shipmentApBillDisplay';
import {
  buildSummaryApBillsByBucket,
  summaryApBillsGrandBdt,
} from '../utils/shipmentSummaryApBills';
import { billDetailCommercialCreditRoute, billDetailRoute as apBillDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import {
  costEntryApBillId,
  costEntryHasIssuedInvoice,
} from '../utils/shipmentCostEntryInvoice';
import { isCostBucketApIssueReady } from '../types/shipmentApIssueParties';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { computePackageWeightAdjustments } from '../utils/weightBalance';
import {
  isWeightBalanceBlockedError,
  showWeightBalanceBlockedDialog,
} from '../utils/weightBalanceBlocked';
import ShipmentApBillsPanel from './ShipmentApBillsPanel.vue';
import type { CreateShipmentApBillPayload } from '../repositories/shipmentApBillV2Repository';
import { shipmentShortageCreditHintBdt } from '../utils/shipmentShortageCreditHint';
import {
  findShipmentApBill,
  shipmentApBillBucket,
  type ShipmentApBillRow,
  type ShipmentApFxSnapshot,
  type ShipmentApKind,
} from '../repositories/shipmentApBillsRepository';

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    shipmentId: number;
    calculations: any;
    cargoOptions: Array<{ label: string; value: number }>;
    vendorOptions: Array<{ label: string; value: number }>;
    initialTab?: string;
    progressFlowOptions?: ShipmentProgressFlow[];
    progressTagOptions?: ShipmentProgressTag[];
    progressFlowId?: number | null;
    progressTagId?: number | null;
    progressUpdating?: boolean;
    progressTargetId?: number | null;
  }>(),
  {
    initialTab: 'details',
    progressFlowOptions: () => [],
    progressTagOptions: () => [],
    progressFlowId: null,
    progressTagId: null,
    progressUpdating: false,
    progressTargetId: null,
  },
);

const emit = defineEmits<{
  (e: 'update:modelValue', val: boolean): void;
  (e: 'update:active-tab', tab: string): void;
  (e: 'update-flow', flowId: number): void;
  (e: 'update-progress', tagId: number | null): void;
}>();

const authStore = useAuthStore();
/** Workspace tenant from header (`x-selected-tenant-id`); kernel bills use same id. */
const shipmentApWorkspaceTenantId = computed(
  () => authStore.tenantId ?? shipmentStore.currentShipment?.tenant_id ?? null,
);
const { hasModuleAccess } = useModulePermissions();
const canViewInvestorShipmentShare = computed(() =>
  hasModuleAccess('investor_shipment_share', 'view'),
);
const canUpdateShipmentDates = computed(() =>
  hasModuleAccess('global_shipment', 'edit'),
);
const queryClient = useQueryClient();
const router = useRouter();
const $q = useQuasar();
const shipmentStore = useGlobalShipmentStore();

const isCurrentShipmentArchived = computed(
  () => Boolean(shipmentStore.currentShipment?.is_archived),
);
const activeTab = ref(props.initialTab || 'details');
const settingsTabs = [
  { name: 'details', label: 'Details', icon: 'ph ph-identification-badge', activeColor: 'primary' },
  { name: 'dates', label: 'Dates', icon: 'ph ph-calendar', activeColor: 'info' },
  { name: 'summary', label: 'Summary', icon: 'ph ph-chart-pie-slice', activeColor: 'accent' },
  { name: 'costs', label: 'Costs', icon: 'ph ph-coins', activeColor: 'warning' },
  { name: 'progress', label: 'Progress', icon: 'ph ph-traffic-signal', activeColor: 'positive' },
  { name: 'more', label: 'More', icon: 'ph ph-dots-three-outline', activeColor: '#64748b' },
] as const;
const archivingLoading = ref(false);
const { data: currenciesData } = useGlobalCurrenciesQuery();
const { data: moneyKernelCurrenciesData } = useMoneyKernelCurrenciesQuery();

const costBucketOptions = SHIPMENT_COST_BUCKET_SELECT_OPTIONS;
const costComponentOptions = SHIPMENT_COST_COMPONENT_SELECT_OPTIONS;

type CostCurrencySelectOption = {
  label: string;
  value: number;
  code: string;
  name: string;
};

const globalCurrencyMetaByCode = computed(() => {
  const byCode = new Map<string, { id: number; symbol: string }>();
  for (const c of currenciesData.value ?? []) {
    if (!c.is_active) continue;
    byCode.set(c.code.toUpperCase(), { id: c.id, symbol: c.symbol || c.code });
  }
  return byCode;
});

/** Add/Edit cost dialog — active money currencies from list_global_currencies. */
const allCurrencyOptions = computed((): CostCurrencySelectOption[] =>
  (moneyKernelCurrenciesData.value ?? [])
    .map((c) => ({
      label: `${c.code} (${c.symbol || c.code}) — ${c.name}`,
      value: c.id,
      code: c.code,
      name: c.name,
    }))
    .sort((a, b) => a.code.localeCompare(b.code)),
);

const addCostCurrencyFilter = ref('');

const addCostCurrencyOptions = computed(() => {
  const needle = addCostCurrencyFilter.value.trim().toLowerCase();
  if (!needle) return allCurrencyOptions.value;
  return allCurrencyOptions.value.filter(
    (o) =>
      o.code.toLowerCase().includes(needle) ||
      o.name.toLowerCase().includes(needle) ||
      o.label.toLowerCase().includes(needle),
  );
});

const filterAddCostCurrencies = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    addCostCurrencyFilter.value = val;
  });
};

const currencySymbolById = computed(() => {
  const map = new Map<number, string>();
  for (const c of currenciesData.value ?? []) {
    map.set(c.id, c.symbol || c.code);
  }
  return map;
});

const currencyCodeById = computed(() => {
  const map = new Map<number, string>();
  for (const c of currenciesData.value ?? []) {
    map.set(c.id, c.code);
  }
  return map;
});

watch(
  () => [props.modelValue, props.initialTab, props.shipmentId] as const,
  ([isOpen, tab]) => {
    if (isOpen && tab) {
      activeTab.value = tab === 'rates' ? 'costs' : (tab as string);
    }
  },
);

watch(activeTab, (tab) => {
  if (props.modelValue) {
    emit('update:active-tab', tab);
  }
});

const navigateToShipmentPage = (routeName: string) => {
  const current = router.currentRoute.value;
  const tenantSlug =
    authStore.tenantSlug ??
    (typeof current.params.tenantSlug === 'string' ? current.params.tenantSlug : undefined);

  const params: { id: number; tenantSlug?: string } = { id: props.shipmentId };
  if (tenantSlug) {
    params.tenantSlug = tenantSlug;
  }

  // Navigate before closing the drawer. Closing first races with
  // ShipmentLineItemsV2Page clearing ?settingsTab via router.replace and can abort this push.
  void router.push({
    name: routeName,
    params,
    query: {},
  });
};

const goToBoxWeight = () => {
  navigateToShipmentPage('app-procurement-shipment-box');
};

const goToBatchCode = () => {
  navigateToShipmentPage('app-procurement-shipment-batch-code');
};

const goToInvestorInvestment = () => {
  navigateToShipmentPage('app-procurement-shipment-investor-investment');
};

const confirmArchiveFromDrawer = () => {
  const shipment = shipmentStore.currentShipment;
  if (!shipment) return;
  $q.dialog({
    title: 'Archive Shipment',
    message: `Are you sure you want to archive "${shipment.name}" (#${(shipment as any).tenant_shipment_id || shipment.id})? It will be moved out of the active shipments list.`,
    cancel: {
      flat: true,
      label: 'Cancel',
      noCaps: true,
    },
    ok: {
      unelevated: true,
      color: 'primary',
      label: 'Archive',
      noCaps: true,
    },
  }).onOk(() => {
    void (async () => {
      archivingLoading.value = true;
      try {
        await shipmentStore.archiveShipment(shipment.id);
        $q.notify({
          type: 'positive',
          message: `Shipment "${shipment.name}" archived successfully.`,
          timeout: 2000,
        });
        emit('update:modelValue', false);
        void router.push({
          name: 'app-procurement-shipment-list',
          params: { tenantSlug: authStore.tenantSlug },
        });
      } catch (err: unknown) {
        $q.notify({
          type: 'negative',
          message: (err as Error).message || 'Failed to archive shipment',
        });
      } finally {
        archivingLoading.value = false;
      }
    })();
  });
};

const deletingLoading = ref(false);

const confirmDeleteFromDrawer = () => {
  const shipment = shipmentStore.currentShipment;
  if (!shipment) return;
  $q.dialog({
    title: 'Delete Shipment Permanently',
    message: `Delete archived shipment "${shipment.name}" (#${(shipment as any).tenant_shipment_id || shipment.id}) and all warehouse stock? Invoices stay; bill lines will no longer reference that stock.`,
    cancel: {
      flat: true,
      label: 'Cancel',
      noCaps: true,
    },
    ok: {
      unelevated: true,
      color: 'negative',
      label: 'Delete Permanently',
      noCaps: true,
    },
  }).onOk(() => {
    void (async () => {
      deletingLoading.value = true;
      try {
        await shipmentStore.purgeArchivedShipment(shipment.id);
        $q.notify({
          type: 'positive',
          message: `Shipment "${shipment.name}" deleted successfully.`,
          timeout: 2000,
        });
        emit('update:modelValue', false);
        void router.push({
          name: 'app-procurement-shipment-list',
          params: { tenantSlug: authStore.tenantSlug },
        });
      } catch (err: unknown) {
        $q.notify({
          type: 'negative',
          message: (err as Error).message || 'Failed to delete shipment',
        });
      } finally {
        deletingLoading.value = false;
      }
    })();
  });
};

const {
  totals,
  transactionRateWeightLabel,
  currentShipmentBoxesReceivedTotal,
  currentShipmentBoxesShippingTotal,
  currentShipmentBoxesCount,
  currentPurchaseCurrencySymbol,
  currentCostCurrencySymbol,
  isStockPosted,
  isCostsLocked,
  canEditCosts,
  canEditShipmentCostMatrix,
  weightNeedsAttention,
} = props.calculations;

/** Kernel AP bills on Costs tab — editable until costs lock (not blocked by stock posted or is_closed). */
const canEditApBillsWorksheet = computed(() => {
  if (isCurrentShipmentArchived.value) return false;
  if (!shipmentStore.currentShipment) return false;
  return Boolean(unref(canEditCosts));
});

const currentPurchaseCurrencyCode = computed(() => {
  const sym = String(unref(currentPurchaseCurrencySymbol) ?? '').trim();
  const bySymbol: Record<string, string> = {
    '£': 'GBP',
    $: 'USD',
    '৳': 'BDT',
    '€': 'EUR',
  };
  if (bySymbol[sym]) return bySymbol[sym];
  if (/^[A-Za-z]{3}$/.test(sym)) return sym.toUpperCase();
  return 'GBP';
});

const isCostsLockedFlag = computed(() => Boolean(unref(isCostsLocked)));
const isStockPostedFlag = computed(() => Boolean(unref(isStockPosted)));
const canEditCostsFlag = computed(() => Boolean(unref(canEditCosts)));
const canEditShipmentCostMatrixFlag = computed(() => Boolean(unref(canEditShipmentCostMatrix)));

const boxTotalsNetDiff = computed(() =>
  describeBoxTotalsNetDiff(
    currentShipmentBoxesReceivedTotal.value,
    currentShipmentBoxesShippingTotal.value,
  ),
);

const invoiceCargoKg = computed(() => {
  const t = totals?.value ?? totals;
  return Number(t?.cargoWeightKg) || 0;
});

const boxShippingVsInvoice = computed(() =>
  describeBoxVsInvoiceCargo(
    'Box shipping',
    currentShipmentBoxesShippingTotal.value,
    invoiceCargoKg.value,
  ),
);

const boxReceivedVsInvoice = computed(() =>
  describeBoxVsInvoiceCargo(
    'Box received',
    currentShipmentBoxesReceivedTotal.value,
    invoiceCargoKg.value,
  ),
);

const formatMoney = (symbol: string, value: number | null | undefined) => {
  const n = Number(value) || 0;
  return `${symbol}${n.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
};

const formatForeignLegAmount = (value: number) =>
  Number(value).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });

const bucketSummaryLabel = (bucket: GlobalShipmentCostBucket) =>
  costBucketOptions.find((o) => o.value === bucket)?.label ?? bucket;

const formatSignedMoney = (symbol: string, value: number) => {
  const n = Number(value) || 0;
  const sign = n > 0 ? '+' : n < 0 ? '−' : '';
  return `${sign}${formatMoney(symbol, Math.abs(n))}`;
};

const PURCHASE_TOTAL_TOLERANCE = 0.05;

const lineListPurchaseTotal = computed(() => {
  const t = totals?.value ?? totals;
  return Math.round((Number(t?.goodsPurchase) || 0) * 100) / 100;
});

const materialCostFileTotal = computed(() => {
  let materialBucket = 0;
  for (const entry of shipmentStore.currentCostEntries) {
    if (entry.cost_bucket === 'material') {
      materialBucket += Number(entry.amount) || 0;
    }
  }
  if (materialBucket > 0) {
    return Math.round(materialBucket * 100) / 100;
  }
  return Math.round(sumProductEntryAmount(shipmentStore.currentCostEntries) * 100) / 100;
});

const materialLineListDiff = computed(
  () => Math.round((materialCostFileTotal.value - lineListPurchaseTotal.value) * 100) / 100,
);

const materialLineListMismatch = computed(() => {
  const material = materialCostFileTotal.value;
  const lines = lineListPurchaseTotal.value;
  if (material <= 0) return false;
  return Math.abs(material - lines) > PURCHASE_TOTAL_TOLERANCE;
});

const hasSummaryCosts = computed(() => {
  const t = totals?.value ?? totals;
  return (Number(t?.totalPurchase) || 0) > 0 || (Number(t?.totalCost) || 0) > 0;
});

const summaryPreviewTransactionRate = computed(() => {
  const t = totals?.value ?? totals;
  const rate = t?.transactionRate;
  return rate != null && rate > 0 ? rate : null;
});

const linePreviewRateDialogOpen = ref(false);

const apFxSnapshot = ref<ShipmentApFxSnapshot | null>(null);
const summaryFinanceLoading = ref(false);

const effectiveApFx = computed(
  () => apFxSnapshot.value ?? shipmentStore.settingsFinanceCachedApFx,
);

const isInternationalShipment = computed(
  () => shipmentStore.currentShipment?.type === 'international',
);

const showPaymentFxSection = computed(() => isInternationalShipment.value);

const materialPaymentFx = computed(() => {
  const m = effectiveApFx.value?.material;
  const hasPayments = (m?.payment_count ?? 0) > 0;
  return {
    hasPayments,
    rate: m?.conversion_rate ?? shipmentStore.currentShipment?.product_conversion_rate ?? 1,
    bdtPaid: m?.bdt_paid ?? 0,
    foreignPaid: m?.foreign_paid ?? 0,
  };
});

const freightPaymentFx = computed(() => {
  const f = effectiveApFx.value?.freight;
  const hasPayments = (f?.payment_count ?? 0) > 0;
  return {
    hasPayments,
    rate: f?.conversion_rate ?? shipmentStore.currentShipment?.cargo_conversion_rate ?? 1,
    bdtPaid: f?.bdt_paid ?? 0,
    foreignPaid: f?.foreign_paid ?? 0,
  };
});

const paymentBlendBdt = computed(
  () => (effectiveApFx.value?.goods_bdt ?? 0) + (effectiveApFx.value?.freight_bdt ?? 0),
);

const paymentBlendForeign = computed(
  () => (effectiveApFx.value?.product_foreign ?? 0) + (effectiveApFx.value?.cargo_foreign ?? 0),
);

const paymentTransactionRate = computed(() => {
  const fromSnapshot = effectiveApFx.value?.transaction_rate;
  if (fromSnapshot != null && fromSnapshot > 0) return fromSnapshot;
  const fromShipment = shipmentStore.currentShipment?.transaction_rate;
  if (fromShipment != null && fromShipment > 0) return Number(fromShipment);
  if (paymentBlendForeign.value > 0) {
    return paymentBlendBdt.value / paymentBlendForeign.value;
  }
  return null;
});

const summaryMaterialRate = computed((): number | null => {
  const fx = effectiveApFx.value;
  const top = fx?.product_conversion_rate;
  if (top != null && top > 0 && top !== 1) return top;
  const m = fx?.material;
  if (m && m.conversion_rate > 0 && (m.payment_count > 0 || m.bdt_paid > 0)) {
    return m.conversion_rate;
  }
  const preview = summaryCostingPreview.value;
  const fromPreview = preview?.product_conversion_rate;
  if (fromPreview != null && fromPreview > 0) return fromPreview;
  const header = shipmentStore.currentShipment?.product_conversion_rate;
  if (header != null && header > 0) return Number(header);
  return null;
});

const summaryFreightBdtPerKg = computed((): number | null => {
  const fx = effectiveApFx.value;
  const direct = fx?.freight_bdt_per_kg;
  if (direct != null && direct > 0) return direct;
  const freightBdt = fx?.freight_bdt ?? fx?.freight?.bdt_paid ?? 0;
  const kg = fx?.kg_basis ?? summaryTotalWeightKg.value;
  if (freightBdt > 0 && kg > 0) return freightBdt / kg;
  const preview = summaryCostingPreview.value;
  const fromPreview = preview?.freight_bdt_per_kg;
  if (fromPreview != null && fromPreview > 0) return fromPreview;
  return null;
});

const summaryBillsByBucket = computed(() =>
  buildSummaryApBillsByBucket(shipmentApBills.value, effectiveApFx.value),
);

const summaryBillsGrandBdt = computed(() => summaryApBillsGrandBdt(summaryBillsByBucket.value));

const summaryTotalWeightKg = computed(() => {
  const t = totals?.value ?? totals;
  const pack = Number(t?.packagingWeightKg) || 0;
  const cargo = Number(t?.cargoWeightKg) || 0;
  return pack > 0 ? pack : cargo;
});

const summaryRates = computed(() => {
  const t = totals?.value ?? totals;
  const qty = Number(t?.quantity) || 0;
  const fx = effectiveApFx.value;
  const div = (pool: number) => (qty > 0 ? Math.round((pool / qty) * 100) / 100 : 0);
  return {
    handlingPerUnit: fx ? div(fx.handling.bdt_paid) : 0,
    otherPerUnit: fx ? div(fx.other.bdt_paid) : 0,
    financePerUnit: fx ? div(fx.finance.bdt_paid) : 0,
    customsPool: fx?.customs.bdt_paid ?? 0,
  };
});

const summaryCostingPreview = computed(() => {
  const shipment = shipmentStore.currentShipment;
  if (!shipment) return null;
  return costingShipmentForPreview(
    shipment,
    shipmentStore.currentCostEntries,
    shipmentStore.settingsFinanceCachedApFx,
    shipmentStore.currentShipmentItems,
  );
});

const linePreviewRateBreakdown = computed(() => {
  const rate = summaryPreviewTransactionRate.value;
  const t = totals?.value ?? totals;
  const forCosting = summaryCostingPreview.value;
  if (rate == null || !t || !forCosting) return null;
  const weightNote = String(unref(transactionRateWeightLabel) ?? '');
  return buildLinePreviewRateBreakdown({
    rate,
    totals: t,
    forCosting,
    items: shipmentStore.currentShipmentItems ?? [],
    apFx: apFxSnapshot.value ?? shipmentStore.settingsFinanceCachedApFx,
    weightNote,
    purchaseSymbol: currentPurchaseCurrencySymbol.value,
    costSymbol: currentCostCurrencySymbol.value,
  });
});

const bucketSummaryCurrencyResolver = computed(() => {
  const purchaseId = shipmentStore.currentShipment?.shipment_purchase_currency_id ?? null;
  const costId = shipmentStore.currentShipment?.shipment_cost_currency_id ?? null;
  const fallbackCode = currentPurchaseCurrencyCode.value;
  return {
    purchaseCurrencyId: purchaseId,
    costCurrencyId: costId,
    codeById: (currencyId: number | null | undefined) => {
      if (currencyId == null) return fallbackCode;
      const c = currenciesData.value?.find((row) => row.id === currencyId);
      return (c?.code ?? fallbackCode).toUpperCase();
    },
  };
});

const bucketSummaryRows = computed(() => {
  const preview = summaryCostingPreview.value;
  if (!preview) return [];
  const entries = shipmentStore.currentCostEntries.map((e) => ({
    cost_bucket: e.cost_bucket,
    amount: Number(e.amount) || 0,
    currency_id: e.currency_id ?? null,
    is_capitalizable: e.is_capitalizable,
  }));
  let rows = aggregateCostEntriesByBucket(
    entries,
    preview,
    bucketSummaryCurrencyResolver.value,
  );
  rows = applyMaterialLineListFallback(
    rows,
    lineListPurchaseTotal.value,
    preview,
    currentPurchaseCurrencyCode.value,
  );
  return rows;
});

const hasBucketSummaryActivity = (row: (typeof bucketSummaryRows.value)[number]) =>
  row.buyInPurchaseCurrency > 0 || row.bdtPreview > 0 || row.foreignLegs.length > 0;

const costFileBucketRows = computed(() =>
  bucketSummaryRows.value.filter(hasBucketSummaryActivity),
);

const costFileTotal = computed(() => sumBucketBuyInPurchase(bucketSummaryRows.value));

const landedCostBucketRows = computed(() =>
  bucketSummaryRows.value.filter(hasBucketSummaryActivity),
);

const bucketBuyGrandTotal = computed(() => sumBucketBuyInPurchase(landedCostBucketRows.value));

const bucketLandedGrandTotal = computed(() => sumBucketBdtPreview(landedCostBucketRows.value));

const freightPerKgPreview = computed(() => {
  const t = totals?.value ?? totals;
  const weightKg = Number(t?.cargoWeightKg) || 0;
  return freightPerKgFromBucketSummary(bucketSummaryRows.value, weightKg);
});

const summaryApBillRows = computed(() => {
  const order = new Map<string, number>();
  SHIPMENT_AP_COST_BUCKETS.forEach((k, i) => order.set(k, i));
  const sorted = [...shipmentApBills.value].sort((a, b) => {
    const ak = shipmentApBillBucket(a) ?? '';
    const bk = shipmentApBillBucket(b) ?? '';
    const ai = order.get(ak) ?? 99;
    const bi = order.get(bk) ?? 99;
    return ai - bi;
  });
  return sorted.map((bill) => {
    const statusChip = apBillStatusChip(bill);
    const invoiceLabel = apBillInvoiceLabel(bill);
    return {
      ...bill,
      kindLabel: apBillKindLabel(bill),
      invoiceLabel,
      statusChip,
    };
  });
});

const apBillsGrandTotal = computed(() => sumApBillsTotal(shipmentApBills.value));

const apBillsDueTotal = computed(() => sumApBillsDue(shipmentApBills.value));

type SectionSummaryRow = {
  key: string;
  title: string;
  itemCount: number;
  quantity: number;
  weightKg: number;
  goodsPurchase: number;
  freightPurchase: number;
  freightLanded: number;
  goodsLanded: number;
};

const effectiveLineSectionId = (
  item: GlobalShipmentItem,
  sections: { id: number }[],
): number | null => {
  const sid = item.section_id ?? null;
  if (sid != null) return sid;
  if (sections.length > 0) return sections[0].id;
  return null;
};

const resolveSummaryLineUnitLandedBdt = (
  item: GlobalShipmentItem,
  allItems: GlobalShipmentItem[],
): number => {
  const shipment = shipmentStore.currentShipment;
  if (!shipment) return Number(item.purchase_price) || 0;

  const forCosting = costingShipmentForPreview(
    shipment,
    shipmentStore.currentCostEntries,
    shipmentStore.settingsFinanceCachedApFx,
    allItems,
  );

  if (isShipmentCostsLocked(shipment)) {
    const stamped = item.landed_cost_bdt;
    if (stamped != null && Number.isFinite(Number(stamped))) {
      return Number(stamped);
    }
  }

  return calculateLineLandedCostBdt(item, forCosting, allItems);
};

const aggregateSectionSummary = (
  sectionId: number | null,
  title: string,
  items: GlobalShipmentItem[],
  allItems: GlobalShipmentItem[],
): SectionSummaryRow => {
  const matched = items.filter(
    (it) => effectiveLineSectionId(it, shipmentStore.currentShipmentSections ?? []) === sectionId,
  );
  const shipment = shipmentStore.currentShipment;
  const forCosting =
    shipment != null
      ? costingShipmentForPreview(
          shipment,
          shipmentStore.currentCostEntries,
          shipmentStore.settingsFinanceCachedApFx,
          allItems,
        )
      : ({
          type: 'international' as const,
          product_conversion_rate: 1,
          cargo_conversion_rate: 1,
          cargo_rate: 0,
          received_weight: null,
        });
  const metrics = aggregateSectionLines(
    matched,
    forCosting,
    allItems,
    resolveSummaryLineUnitLandedBdt,
  );
  return {
    key: sectionId == null ? 'main' : String(sectionId),
    title,
    ...metrics,
  };
};

const sectionSummaryRows = computed((): SectionSummaryRow[] => {
  const sections = shipmentStore.currentShipmentSections ?? [];
  const items = shipmentStore.currentShipmentItems ?? [];
  if (items.length === 0) return [];

  const rows: SectionSummaryRow[] = [];
  const seen = new Set<number | null>();

  for (const sec of sections) {
    if (seen.has(sec.id)) continue;
    seen.add(sec.id);
    rows.push(
      aggregateSectionSummary(sec.id, sec.title || `Section #${sec.id}`, items, items),
    );
  }

  const hasUnassignedOnly =
    sections.length === 0 && items.every((it) => it.section_id == null);
  if (hasUnassignedOnly) {
    rows.push(aggregateSectionSummary(null, 'Main Order', items, items));
    return rows.filter((r) => r.itemCount > 0);
  }

  const orphanSectionIds = new Set<number>();
  for (const it of items) {
    const sid = it.section_id ?? null;
    if (sid != null && !sections.some((s) => s.id === sid)) {
      orphanSectionIds.add(sid);
    }
  }
  for (const sid of orphanSectionIds) {
    if (seen.has(sid)) continue;
    seen.add(sid);
    rows.push(aggregateSectionSummary(sid, `Section #${sid}`, items, items));
  }

  return rows.filter((r) => r.itemCount > 0);
});

const sectionSummaryGrand = computed(() => {
  const rows = sectionSummaryRows.value;
  const round2 = (n: number) => Math.round(n * 100) / 100;
  return {
    itemCount: rows.reduce((s, r) => s + r.itemCount, 0),
    quantity: rows.reduce((s, r) => s + r.quantity, 0),
    weightKg: round2(rows.reduce((s, r) => s + r.weightKg, 0)),
    goodsPurchase: round2(rows.reduce((s, r) => s + r.goodsPurchase, 0)),
    freightPurchase: round2(rows.reduce((s, r) => s + r.freightPurchase, 0)),
    freightLanded: round2(rows.reduce((s, r) => s + r.freightLanded, 0)),
    goodsLanded: round2(rows.reduce((s, r) => s + r.goodsLanded, 0)),
  };
});

/** Cargo bill weight from shipment header — not the line packaging estimate fallback. */
const summaryInputCargoWeightKg = computed((): number | null => {
  const shipment = shipmentStore.currentShipment;
  if (!shipment) return null;
  const raw = shipment.total_weight_kg ?? shipment.received_weight ?? null;
  if (raw == null) return null;
  const kg = Number(raw);
  if (!Number.isFinite(kg) || kg <= 0) return null;
  return Math.round(kg * 100) / 100;
});

const drawerTypeOptions = [
  { label: 'International Inbound', value: 'international' },
  { label: 'Local Procurement', value: 'local' },
  { label: 'Warehouse Transfer', value: 'transfer' },
];

const drawerShipmentName = ref('');
const drawerShipmentType = ref<'international' | 'local' | 'transfer'>('international');
const drawerCargoId = ref<number | null>(null);
const drawerVendorId = ref<number | null>(null);
const drawerShipmentStatus = ref('draft');
const updatingName = ref(false);

const totalWeightInput = ref<number | null>(null);

type ShipmentCostRowDraft = {
  localKey: string;
  dbId: number | null;
  cost_bucket: GlobalShipmentCostBucket;
  cost_component: GlobalShipmentCostComponent;
  currency_id: number | null;
  amount: number | null;
  description: string;
  metadata?: Record<string, unknown> | null;
};

const newCostRowKey = () => `cost-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;

/** Shipment “buy” currency (purchase), then cost currency fallback — matches AP paper default. */
const defaultCostLineCurrencyId = computed((): number | null => {
  const s = shipmentStore.currentShipment;
  return s?.shipment_purchase_currency_id ?? s?.shipment_cost_currency_id ?? null;
});

const costRowsList = ref<ShipmentCostRowDraft[]>([]);
const costBucketFilter = ref<GlobalShipmentCostBucket>('material');
const savingCosts = ref(false);
const savingWeight = ref(false);

/** Hide header backfill rows with amount 0. */
const isVisibleCostRow = (row: ShipmentCostRowDraft): boolean => {
  if (row.dbId == null) return false;
  const amt = row.amount != null ? Number(row.amount) : NaN;
  return !Number.isNaN(amt) && amt > 0;
};

type AddCostFormDraft = Omit<ShipmentCostRowDraft, 'localKey' | 'dbId' | 'cost_bucket'>;

const showAddCostDialog = ref(false);
const editingCostLocalKey = ref<string | null>(null);
const costDialogSaving = ref(false);
const addCostFormAmountError = ref(false);
const addCostFormCurrencyError = ref(false);
const addCostForm = ref<AddCostFormDraft>({
  cost_component: DEFAULT_COST_COMPONENT,
  currency_id: null,
  amount: null,
  description: '',
});

const costComponentLabel = (component: GlobalShipmentCostComponent): string =>
  costComponentOptions.find((o) => o.value === component)?.label ?? component;

const addCostDialogTitle = computed(() => {
  const bucket =
    (editingCostLocalKey.value
      ? costRowsList.value.find((r) => r.localKey === editingCostLocalKey.value)?.cost_bucket
      : null) ?? costBucketFilter.value;
  const label = costBucketOptions.find((o) => o.value === bucket)?.label ?? bucket;
  return editingCostLocalKey.value ? `Edit cost — ${label}` : `Add cost — ${label}`;
});

const resetAddCostForm = () => {
  addCostForm.value = {
    cost_component: DEFAULT_COST_COMPONENT,
    currency_id: defaultCostLineCurrencyId.value,
    amount: null,
    description: '',
  };
  addCostFormAmountError.value = false;
  addCostFormCurrencyError.value = false;
  addCostCurrencyFilter.value = '';
};

const addCostDialogCurrencySymbol = computed(() =>
  costRowCurrencySymbol({
    localKey: '',
    dbId: null,
    cost_bucket: costBucketFilter.value,
    ...addCostForm.value,
  }),
);

const hasVisibleCostRows = computed(() => costRowsList.value.some(isVisibleCostRow));

const visibleCostRowsInActiveBucket = computed(() =>
  costRowsList.value.filter(
    (row) => row.cost_bucket === costBucketFilter.value && isVisibleCostRow(row),
  ),
);

const costBucketFilterTabs = computed(() =>
  costBucketOptions.map((opt) => ({
    value: opt.value,
    label: opt.label,
    count: costRowsList.value.filter(
      (row) => row.cost_bucket === opt.value && isVisibleCostRow(row),
    ).length,
  })),
);

const costBucketSectionTabs = computed(() =>
  costBucketFilterTabs.value.map((tab) => ({
    name: tab.value,
    label: tab.label,
    count: tab.count,
  })),
);

const costRowDisplayGroups = computed(() => {
  const filter = costBucketFilter.value;

  return [filter]
    .map((bucket) => {
      const bucketLabel =
        costBucketOptions.find((o) => o.value === bucket)?.label ?? bucket;
      const rows = costRowsList.value
        .map((row, index) => ({ row, index }))
        .filter(({ row }) => row.cost_bucket === bucket && isVisibleCostRow(row))
        .map((item, i) => ({ ...item, lineNumber: i + 1 }));
      return { bucket, bucketLabel, rows };
    })
    .filter((g) => g.rows.length > 0);
});

const apBills = ref<ShipmentApBillRow[]>([]);
const apBillsLoading = ref(false);

const shipmentApBills = computed((): ShipmentApBillRow[] => {
  if (shipmentStore.settingsFinanceCachedShipmentId === props.shipmentId) {
    return shipmentStore.settingsFinanceCachedApBills;
  }
  return apBills.value;
});

const shipmentApBillsReady = computed(
  () => shipmentStore.settingsFinanceCachedShipmentId === props.shipmentId,
);

/** Plain booleans for Quasar props (nested calculation refs do not always unwrap). */
const canEditCostLines = computed(() => {
  if (isCurrentShipmentArchived.value) return false;
  if (!shipmentStore.currentShipment) return false;
  return canEditShipmentCostMatrixFlag.value;
});

const apBillLocksCostEdits = (bill: ShipmentApBillRow): boolean =>
  bill.invoice_status === 'issued';

const apBillActionBucket = ref<ShipmentApKind | null>(null);
const apBillActionKind = ref<'credit_note' | null>(null);

const apBillForBucket = (kind: ShipmentApKind) => findShipmentApBill(shipmentApBills.value, kind);

const apBillMatchesCostBucket = (
  bill: ShipmentApBillRow,
  bucket: GlobalShipmentCostBucket,
): boolean => {
  if (shipmentApBillBucket(bill) === bucket) return true;
  if (bill.ap_kind === bucket) return true;
  const keyPrefix = (bill.source_key ?? '').split(':')[0];
  return keyPrefix === bucket;
};

const bucketHasLockedApBill = (bucket: GlobalShipmentCostBucket): boolean => {
  if (
    shipmentApBills.value.some(
      (b) => apBillLocksCostEdits(b) && apBillMatchesCostBucket(b, bucket),
    )
  ) {
    return true;
  }
  const unbucketedIssued = shipmentApBills.value.filter(
    (b) => apBillLocksCostEdits(b) && !shipmentApBillBucket(b),
  );
  return unbucketedIssued.length === 1 && bucket === 'material';
};

const canEditCostRow = (row: ShipmentCostRowDraft): boolean => {
  if (!canEditCostLines.value) return false;
  if (row.dbId == null) return false;
  return !costEntryHasIssuedInvoice(row.metadata);
};

const shipmentApIssueParties = computed(
  () => shipmentStore.settingsFinanceCachedApIssueParties,
);

const canIssueCostEntryInvoice = (row: ShipmentCostRowDraft): boolean => {
  if (!canEditCostLines.value || row.dbId == null) return false;
  if (costEntryHasIssuedInvoice(row.metadata)) return false;
  const amt = Number(row.amount ?? 0);
  if (!Number.isFinite(amt) || amt <= 0) return false;
  return isCostBucketApIssueReady(shipmentApIssueParties.value, row.cost_bucket);
};

/** New cost lines in buckets without an issued AP bill. */
const canAddCostInBucket = (bucket: GlobalShipmentCostBucket): boolean => canEditCostLines.value;

const canAddCostInActiveBucket = computed(() =>
  canAddCostInBucket(costBucketFilter.value),
);

const settingsFinanceLoadedForShipmentId = ref<number | null>(null);
const settingsFinanceLoadInFlight = ref(false);
const settingsFinanceRefreshQueued = ref(false);

let settingsFinanceDebounceTimer: ReturnType<typeof setTimeout> | null = null;
let settingsFinanceCooldownUntil = 0;

const refreshSettingsFinanceBundle = async (options?: { force?: boolean }) => {
  const shipmentId = props.shipmentId;
  if (!props.modelValue || !shipmentId || Number.isNaN(shipmentId)) return;
  if (settingsFinanceLoadInFlight.value) {
    if (options?.force) settingsFinanceRefreshQueued.value = true;
    return;
  }
  if (!options?.force && settingsFinanceLoadedForShipmentId.value === shipmentId) return;

  apBillsLoading.value = true;
  summaryFinanceLoading.value = true;
  settingsFinanceLoadInFlight.value = true;
  try {
    const contextTenantId =
      (shipmentStore.currentShipment?.id === shipmentId
        ? shipmentStore.currentShipment.tenant_id
        : null) ?? authStore.tenantId ?? null;
    const { apBills: bills, apFx } = await shipmentStore.loadSettingsFinanceBundle(
      shipmentId,
      { force: options?.force, contextTenantId },
    );
    apBills.value = bills;
    apFxSnapshot.value = apFx;
    settingsFinanceLoadedForShipmentId.value = shipmentId;
    settingsFinanceCooldownUntil = Date.now() + 800;
  } catch (err) {
    console.warn('loadSettingsFinanceBundle failed', err);
    if (shipmentStore.settingsFinanceCachedShipmentId === shipmentId) {
      apBills.value = [...shipmentStore.settingsFinanceCachedApBills];
      apFxSnapshot.value = shipmentStore.settingsFinanceCachedApFx;
    } else {
      apBills.value = [];
      apFxSnapshot.value = null;
    }
  } finally {
    apBillsLoading.value = false;
    summaryFinanceLoading.value = false;
    settingsFinanceLoadInFlight.value = false;
    if (settingsFinanceRefreshQueued.value) {
      settingsFinanceRefreshQueued.value = false;
      void refreshSettingsFinanceBundle({ force: true });
    }
  }
};

const scheduleSettingsFinanceRefresh = () => {
  if (!props.modelValue || !props.shipmentId || savingCosts.value) return;
  if (settingsFinanceLoadInFlight.value) return;
  if (Date.now() < settingsFinanceCooldownUntil) return;
  if (settingsFinanceDebounceTimer) clearTimeout(settingsFinanceDebounceTimer);
  settingsFinanceDebounceTimer = setTimeout(() => {
    settingsFinanceDebounceTimer = null;
    if (Date.now() < settingsFinanceCooldownUntil) return;
    void refreshSettingsFinanceBundle({ force: true });
  }, 400);
};

watch(
  () => [props.modelValue, props.shipmentId] as const,
  ([open, shipmentId]) => {
    if (!open) {
      settingsFinanceLoadedForShipmentId.value = null;
      return;
    }
    if (!shipmentId) return;
    if (shipmentStore.settingsFinanceCachedShipmentId === shipmentId) {
      apBills.value = [...shipmentStore.settingsFinanceCachedApBills];
      apFxSnapshot.value = shipmentStore.settingsFinanceCachedApFx;
      settingsFinanceLoadedForShipmentId.value = shipmentId;
    }
    void refreshSettingsFinanceBundle({ force: true });
  },
  { immediate: true },
);

watch(
  () => shipmentStore.shipmentApBillsSyncGeneration,
  () => {
    if (!props.modelValue) return;
    scheduleSettingsFinanceRefresh();
  },
);

watch(
  () => [
    shipmentStore.currentShipment?.purchase_invoice_total,
    shipmentStore.currentShipment?.cargo_invoice_total,
  ],
  () => scheduleSettingsFinanceRefresh(),
);

const openApBill = (billId: number) => {
  const route = billDetailRoute(billId, authStore.tenantSlug);
  if (!route) return;
  // Navigate before closing the drawer. Closing first runs parent watch that
  // router.replace()s shipment query and can abort this push.
  void router.push(route);
};

const canStartMaterialCommercialCredit = computed(() => {
  if (costBucketFilter.value !== 'material') return false;
  if (!isShipmentCostsLocked(shipmentStore.currentShipment)) return false;
  const bill = apBillForBucket('material');
  return bill?.invoice_status === 'issued';
});

const goToMaterialCommercialCreditNote = async () => {
  apBillActionBucket.value = 'material';
  apBillActionKind.value = 'credit_note';
  try {
    const linked = await ensureBucketApBill('material');
    if (!linked || linked.invoice_status !== 'issued') {
      $q.notify({
        type: 'warning',
        message: 'Issue the material AP invoice after locking costs first.',
        timeout: 2800,
      });
      return;
    }
    const items = shipmentStore.currentShipmentItems ?? [];
    const outcomes = shipmentStore.currentShipmentItemOutcomes ?? [];
    const hint = shipmentShortageCreditHintBdt(items, outcomes);
    const route = billDetailCommercialCreditRoute(linked.id, authStore.tenantSlug ?? undefined, {
      startAdjustment: '1',
      reason: 'Shipment shortage / commercial adjustment',
      ...(hint > 0 ? { suggestedAmount: String(hint) } : {}),
    });
    void router.push(route);
  } catch (err: unknown) {
    $q.notify({
      type: 'negative',
      message: (err as Error).message || 'Could not open bill for credit note',
      timeout: 2800,
    });
  } finally {
    apBillActionBucket.value = null;
    apBillActionKind.value = null;
  }
};

const ensureBucketApBill = async (kind: ShipmentApKind): Promise<ShipmentApBillRow | null> => {
  const linked = findShipmentApBill(shipmentApBills.value, kind);
  if (linked) return linked;
  await refreshSettingsFinanceBundle({ force: true });
  return findShipmentApBill(shipmentApBills.value, kind);
};

const costRowCurrencySymbol = (row: ShipmentCostRowDraft): string => {
  if (row.currency_id != null) {
    return currencySymbolById.value.get(row.currency_id) ?? currentCostCurrencySymbol.value;
  }
  return currentCostCurrencySymbol.value;
};

const productTotalWeightKg = computed(() => {
  const calcTotals = props.calculations?.totals?.value ?? props.calculations?.totals;
  if (calcTotals?.packagingWeightKg != null && calcTotals.packagingWeightKg > 0) {
    return calcTotals.packagingWeightKg;
  }
  const items = shipmentStore.currentShipmentItems || [];
  let totalGm = 0;
  for (const item of items) {
    const qty = item.ordered_quantity || 0;
    const pkg = Number(item.package_weight) || 0.35;
    const prod = Number(item.product_weight) || 0;
    totalGm += (prod + pkg) * qty;
  }
  return Math.round((totalGm / 1000) * 100) / 100;
});

const weightDifferenceKg = computed(() => {
  if (totalWeightInput.value == null) return 0;
  return Math.round((Number(totalWeightInput.value) - productTotalWeightKg.value) * 100) / 100;
});

const hasWeightDifference = computed(() => {
  return (
    totalWeightInput.value != null &&
    totalWeightInput.value > 0 &&
    productTotalWeightKg.value > 0 &&
    Math.abs(weightDifferenceKg.value) >= 0.01
  );
});

const adjustingWeight = ref(false);

const mapItemsForWeightBalance = (
  lines: NonNullable<typeof shipmentStore.currentShipmentItems>,
) =>
  lines.map((item) => ({
    id: item.id,
    name: item.name,
    product_weight: item.product_weight || 0,
    package_weight: item.package_weight || 0,
    ordered_quantity: item.ordered_quantity || 0,
  }));

const handleWeightBalanceBlocked = (err: unknown): boolean => {
  if (isWeightBalanceBlockedError(err)) {
    showWeightBalanceBlockedDialog(err);
    return true;
  }
  return false;
};

const adjustWeightDifference = async () => {
  if (!props.shipmentId || totalWeightInput.value == null || totalWeightInput.value <= 0) return;
  const items = shipmentStore.currentShipmentItems || [];
  if (items.length === 0) {
    $q.notify({
      type: 'warning',
      message: 'No line items available to distribute weight across.',
    });
    return;
  }

  const targetWeight = Number(totalWeightInput.value);
  try {
    computePackageWeightAdjustments(mapItemsForWeightBalance(items), targetWeight);
  } catch (err: unknown) {
    if (handleWeightBalanceBlocked(err)) return;
    showErrorNotification((err as Error).message || 'Cannot balance weight with current line data.');
    return;
  }

  adjustingWeight.value = true;
  try {
    // 1. Update shipment received_weight and total_weight_kg
    await shipmentStore.updateShipment(props.shipmentId, {
      total_weight_kg: targetWeight,
      received_weight: targetWeight,
    });

    // 2. Apply weight balance RPC across all items
    await shipmentStore.applyWeightBalance(props.shipmentId);

    // 3. Refresh details
    await shipmentStore.fetchShipmentDetails(props.shipmentId);
    void refreshSettingsFinanceBundle({ force: true });

    $q.notify({
      type: 'positive',
      icon: 'ph ph-check-circle',
      message: `Packaging weights adjusted across ${items.length} line items to match ${targetWeight} kg.`,
    });
  } catch (err: unknown) {
    console.error('Failed to balance weight:', err);
    if (!handleWeightBalanceBlocked(err)) {
      showErrorNotification((err as Error).message || 'Failed to adjust packaging weights.');
    }
  } finally {
    adjustingWeight.value = false;
  }
};

const savingDates = ref(false);
const dateError = ref('');
const milestoneDateFields = [
  {
    key: 'flight_boarded_date',
    label: 'Cargo Boarded to Flight',
    icon: 'ph ph-airplane-takeoff',
    dataTest: 'date-flight-boarded',
  },
  {
    key: 'received_date',
    label: 'Received Date',
    icon: 'ph ph-package',
    dataTest: 'date-received',
  },
  {
    key: 'closed_at',
    label: 'Close Date',
    icon: 'ph ph-check-circle',
    dataTest: 'date-closed',
  },
] as const;

const dateForm = reactive<{
  flight_boarded_date: string;
  received_date: string;
  closed_at: string;
  bill_dates: Array<{
    bill_id: number;
    invoice_no: string;
    kind: string;
    status: string;
    invoice_date: string;
  }>;
}>({
  flight_boarded_date: '',
  received_date: '',
  closed_at: '',
  bill_dates: [],
});

const syncShipmentDateFields = () => {
  const shipment = shipmentStore.currentShipment;
  dateForm.flight_boarded_date = shipment?.flight_boarded_date ?? '';
  dateForm.received_date = shipment?.received_date ?? '';
  dateForm.closed_at = shipment?.closed_at ? shipment.closed_at.slice(0, 10) : '';
  dateError.value = '';
};

const syncBillDateFields = () => {
  dateForm.bill_dates = apBills.value
    .filter((b) => b.invoice_status !== 'voided')
    .map((b) => ({
      bill_id: b.id,
      invoice_no: apBillInvoiceLabel(b),
      kind: apBillKindLabel(b),
      status: apBillStatusChip(b)?.label ?? b.invoice_status,
      invoice_date: (b.invoice_date ?? '').slice(0, 10),
    }));
};

const diffDateDays = (startStr: string, endStr: string): number | null => {
  if (!startStr || !endStr) return null;
  const start = new Date(`${startStr.slice(0, 10)}T00:00:00Z`);
  const end = new Date(`${endStr.slice(0, 10)}T00:00:00Z`);
  if (Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) return null;
  return Math.round((end.getTime() - start.getTime()) / (1000 * 60 * 60 * 24));
};

const transitDays = computed(() =>
  diffDateDays(dateForm.flight_boarded_date, dateForm.received_date),
);

const daysOnFloor = computed(() => {
  if (!dateForm.received_date) return null;
  const endDate = dateForm.closed_at || new Date().toISOString().slice(0, 10);
  return diffDateDays(dateForm.received_date, endDate);
});

const formatDateTime = (iso: string | null | undefined): string => {
  if (!iso) return '—';
  const parsed = new Date(iso);
  if (Number.isNaN(parsed.getTime())) return iso.slice(0, 10);
  return quasarDate.formatDate(parsed, 'YYYY-MM-DD HH:mm');
};

watch(
  () => apBills.value,
  () => {
    if (!savingDates.value) {
      syncBillDateFields();
    }
  },
  { immediate: true, deep: true },
);

const onSaveDates = async () => {
  if (!props.shipmentId || Number.isNaN(props.shipmentId)) return;
  const tenantId = shipmentApWorkspaceTenantId.value;
  if (!tenantId) {
    showErrorNotification('Tenant context is missing.');
    return;
  }

  dateError.value = '';
  const flightDate = dateForm.flight_boarded_date?.trim() || null;
  const receivedDate = dateForm.received_date?.trim() || null;
  const closedDate = dateForm.closed_at?.trim() || null;

  if (flightDate && receivedDate && receivedDate < flightDate) {
    dateError.value = 'Received date cannot be earlier than flight boarded date.';
    return;
  }

  savingDates.value = true;
  try {
    await shipmentStore.updateShipmentDates(tenantId, props.shipmentId, {
      flight_boarded_date: flightDate,
      received_date: receivedDate,
      closed_at: closedDate ? `${closedDate}T00:00:00Z` : null,
      bill_dates: dateForm.bill_dates
        .filter((b) => Boolean(b.invoice_date?.trim()))
        .map((b) => ({
          bill_id: b.bill_id,
          invoice_date: b.invoice_date.trim().slice(0, 10),
        })),
    });
    await refreshSettingsFinanceBundle({ force: true });
    await queryClient.invalidateQueries({ queryKey: ['shipmentReport'], refetchType: 'none' });
    showSuccessNotification('Shipment dates updated.');
  } catch (err: unknown) {
    const message = (err as Error)?.message || 'Failed to update shipment dates.';
    dateError.value = message;
    showErrorNotification(message);
  } finally {
    savingDates.value = false;
  }
};

// Sync from store
watch(
  () => shipmentStore.currentShipment,
  (shipment) => {
    if (shipment) {
      if (shipment.name) drawerShipmentName.value = shipment.name;
      if (shipment.type) drawerShipmentType.value = shipment.type;
      if (shipment.status) drawerShipmentStatus.value = shipment.status;
      if (shipment.cargo_company_id) drawerCargoId.value = shipment.cargo_company_id;
      if (shipment.vendor_id) drawerVendorId.value = shipment.vendor_id;
      totalWeightInput.value = shipment.total_weight_kg ?? shipment.received_weight ?? null;
    }
    if (!savingDates.value) {
      syncShipmentDateFields();
    }
  },
  { immediate: true },
);

type CostEntryRowSource = {
  id: number;
  cost_bucket: GlobalShipmentCostBucket;
  cost_component: GlobalShipmentCostComponent;
  currency_id: number | null;
  amount: number | null;
  description: string | null;
  metadata: Record<string, unknown> | null;
};

const mapEntryToCostRow = (entry: CostEntryRowSource): ShipmentCostRowDraft => {
  const meta = entry.metadata ?? {};
  const legacyNote = typeof meta.note === 'string' ? meta.note : '';
  return {
    localKey: `db_${entry.id}`,
    dbId: entry.id,
    cost_bucket: entry.cost_bucket,
    cost_component: entry.cost_component,
    currency_id: entry.currency_id ?? defaultCostLineCurrencyId.value,
    amount: entry.amount != null ? Number(entry.amount) : null,
    description: entry.description?.trim() || legacyNote,
    metadata: { ...meta },
  };
};

const syncCostsFromStore = () => {
  const entries = shipmentStore.$state.currentCostEntries as unknown as CostEntryRowSource[];
  costRowsList.value = [...entries]
    .map(mapEntryToCostRow)
    .filter(isVisibleCostRow)
    .sort((a, b) => (b.dbId ?? 0) - (a.dbId ?? 0));
};

watch(
  () => shipmentStore.$state.currentShipment?.id,
  () => {
    if (!savingCosts.value) {
      syncCostsFromStore();
    }
  },
  { immediate: true },
);

watch(
  () => shipmentStore.$state.currentCostEntries as unknown as CostEntryRowSource[],
  () => {
    if (!savingCosts.value) {
      syncCostsFromStore();
    }
  },
  { immediate: true, deep: true },
);

const saveShipmentName = async () => {
  if (!props.shipmentId || isNaN(props.shipmentId)) return;
  const trimmed = drawerShipmentName.value.trim();
  if (!trimmed || trimmed === shipmentStore.currentShipment?.name) return;

  updatingName.value = true;
  try {
    await shipmentStore.updateShipment(props.shipmentId, { name: trimmed });
  } finally {
    updatingName.value = false;
  }
};

const saveShipmentType = async (val: any) => {
  if (!props.shipmentId || isNaN(props.shipmentId)) return;
  await shipmentStore.updateShipment(props.shipmentId, { type: val });
};

const saveShipmentCargo = async (val: any) => {
  if (!props.shipmentId || isNaN(props.shipmentId)) return;
  await shipmentStore.updateShipment(props.shipmentId, { cargo_company_id: val });
};

const saveShipmentVendor = async (val: any) => {
  if (!props.shipmentId || isNaN(props.shipmentId)) return;
  await shipmentStore.updateShipment(props.shipmentId, { vendor_id: val });
};

const lifecycleChipStyle = computed(() => globalShipmentStatusChipStyle(drawerShipmentStatus.value));

const flowSelectOptions = computed(() =>
  props.progressFlowOptions
    .filter((flow) => flow.is_active !== false)
    .map((flow) => ({ label: flow.name, value: flow.id })),
);

const progressSelectOptions = computed(() =>
  props.progressTagOptions.map((tag) => ({ label: tag.name, value: tag.id })),
);

const onFlowSelect = (value: number | null | undefined) => {
  if (value != null) emit('update-flow', value);
};

const onProgressSelect = (value: number | null | undefined) => {
  emit('update-progress', value ?? null);
};

const COST_LINE_HOLD_MS = 2500;
const issueHoldSecondsTotal = Math.ceil(COST_LINE_HOLD_MS / 1000);
const deleteHoldSecondsTotal = issueHoldSecondsTotal;
const issueHoldKey = ref<string | null>(null);
const issueHoldProgress = ref(0);
const issueHoldTargetIndex = ref<number | null>(null);
let issueHoldTimer: ReturnType<typeof setInterval> | null = null;
let issueHoldStartedAt = 0;

const issueHoldSecondsLeft = computed(() => {
  if (!issueHoldKey.value) return issueHoldSecondsTotal;
  const remainingMs = COST_LINE_HOLD_MS * (1 - issueHoldProgress.value / 100);
  return Math.max(1, Math.ceil(remainingMs / 1000));
});

const clearIssueHold = () => {
  if (issueHoldTimer) {
    clearInterval(issueHoldTimer);
    issueHoldTimer = null;
  }
  issueHoldKey.value = null;
  issueHoldProgress.value = 0;
  issueHoldTargetIndex.value = null;
};

const startIssueHold = (localKey: string, rowIndex: number) => {
  const row = costRowsList.value[rowIndex];
  if (!row || !canIssueCostEntryInvoice(row)) return;
  clearDeleteHold();
  clearIssueHold();
  issueHoldKey.value = localKey;
  issueHoldTargetIndex.value = rowIndex;
  issueHoldStartedAt = Date.now();
  issueHoldTimer = setInterval(() => {
    const elapsed = Date.now() - issueHoldStartedAt;
    issueHoldProgress.value = Math.min(100, (elapsed / COST_LINE_HOLD_MS) * 100);
    if (elapsed >= COST_LINE_HOLD_MS) {
      const idx = issueHoldTargetIndex.value;
      clearIssueHold();
      if (idx != null) {
        void issueCostRowByIndex(idx);
      }
    }
  }, 40);
};

const cancelIssueHold = () => {
  clearIssueHold();
};

const refreshShipmentApBills = async () => {
  if (!props.shipmentId) return;
  await shipmentStore.loadSettingsFinanceBundle(props.shipmentId, { force: true });
  apBills.value = [...shipmentStore.settingsFinanceCachedApBills];
  apFxSnapshot.value = shipmentStore.settingsFinanceCachedApFx;
};

const onShipmentApBillCreate = async (
  bucket: ShipmentApKind,
  payload: CreateShipmentApBillPayload,
) => {
  if (!props.shipmentId) return;
  try {
    await shipmentStore.createShipmentApBillV2(props.shipmentId, bucket, payload);
    showSuccessNotification('Draft bill created.');
    await refreshShipmentApBills();
  } catch (e: unknown) {
    showErrorNotification((e as Error).message || 'Could not create bill');
  }
};

const onShipmentApBillUpdate = async (
  billId: number,
  payload: Pick<CreateShipmentApBillPayload, 'lines' | 'note' | 'meta' | 'invoice_date'>,
) => {
  if (!props.shipmentId) return;
  try {
    await shipmentStore.updateShipmentApBillV2(props.shipmentId, billId, payload);
    showSuccessNotification('Bill updated.');
    await refreshShipmentApBills();
  } catch (e: unknown) {
    showErrorNotification((e as Error).message || 'Could not update bill');
  }
};

const onShipmentApBillIssue = async (billId: number) => {
  if (!props.shipmentId) return;
  try {
    await shipmentStore.issueShipmentApBillDraft(props.shipmentId, billId);
    showSuccessNotification('Bill issued.');
    apBills.value = [...shipmentStore.settingsFinanceCachedApBills];
    apFxSnapshot.value = shipmentStore.settingsFinanceCachedApFx;
  } catch (e: unknown) {
    showErrorNotification((e as Error).message || 'Could not issue bill');
  }
};

const onShipmentApBillVoid = async (billId: number) => {
  if (!props.shipmentId) return;
  try {
    await shipmentStore.voidShipmentApBillV2(props.shipmentId, billId);
    showSuccessNotification('Draft bill removed.');
    await refreshShipmentApBills();
  } catch (e: unknown) {
    showErrorNotification((e as Error).message || 'Could not delete bill');
  }
};

const issueCostRowByIndex = async (_index: number) => {
  showErrorNotification('Issue cost AP from the bills list on the Costs tab.');
};

const DELETE_HOLD_MS = COST_LINE_HOLD_MS;
const deleteHoldKey = ref<string | null>(null);
const deleteHoldProgress = ref(0);
const deleteHoldTargetIndex = ref<number | null>(null);
let deleteHoldTimer: ReturnType<typeof setInterval> | null = null;
let deleteHoldStartedAt = 0;

const deleteHoldSecondsLeft = computed(() => {
  if (!deleteHoldKey.value) return deleteHoldSecondsTotal;
  const remainingMs = DELETE_HOLD_MS * (1 - deleteHoldProgress.value / 100);
  return Math.max(1, Math.ceil(remainingMs / 1000));
});

const clearDeleteHold = () => {
  if (deleteHoldTimer) {
    clearInterval(deleteHoldTimer);
    deleteHoldTimer = null;
  }
  deleteHoldKey.value = null;
  deleteHoldProgress.value = 0;
  deleteHoldTargetIndex.value = null;
};

const startDeleteHold = (localKey: string, rowIndex: number) => {
  const row = costRowsList.value[rowIndex];
  if (!row || !canEditCostRow(row)) return;
  clearIssueHold();
  clearDeleteHold();
  deleteHoldKey.value = localKey;
  deleteHoldTargetIndex.value = rowIndex;
  deleteHoldStartedAt = Date.now();
  deleteHoldTimer = setInterval(() => {
    const elapsed = Date.now() - deleteHoldStartedAt;
    deleteHoldProgress.value = Math.min(100, (elapsed / DELETE_HOLD_MS) * 100);
    if (elapsed >= DELETE_HOLD_MS) {
      const idx = deleteHoldTargetIndex.value;
      clearDeleteHold();
      if (idx != null) {
        void removeCostRow(idx);
      }
    }
  }, 40);
};

const cancelDeleteHold = () => {
  clearDeleteHold();
};

onBeforeUnmount(() => {
  clearIssueHold();
  clearDeleteHold();
  if (settingsFinanceDebounceTimer) clearTimeout(settingsFinanceDebounceTimer);
});

const openCostEntryBill = (row: ShipmentCostRowDraft) => {
  const billId = costEntryApBillId(row.metadata);
  if (!billId) return;
  const route = apBillDetailRoute(billId, authStore.tenantSlug);
  if (!route) return;
  void router.push(route);
};

const openAddCostDialog = () => {
  if (!canAddCostInActiveBucket.value) return;
  editingCostLocalKey.value = null;
  resetAddCostForm();
  showAddCostDialog.value = true;
};

const openEditCostDialog = (row: ShipmentCostRowDraft) => {
  if (!canEditCostRow(row)) return;
  editingCostLocalKey.value = row.localKey;
  addCostForm.value = {
    cost_component: row.cost_component,
    currency_id: row.currency_id,
    amount: row.amount,
    description: row.description,
  };
  addCostFormAmountError.value = false;
  addCostFormCurrencyError.value = false;
  showAddCostDialog.value = true;
};

const closeAddCostDialog = () => {
  showAddCostDialog.value = false;
  editingCostLocalKey.value = null;
};

const confirmCostDialog = async () => {
  $q.notify({
    message: 'Cost lines are saved as AP bills on this tab. Use Add bill instead.',
    color: 'warning',
    icon: 'ph ph-info',
    timeout: 2500,
  });
  closeAddCostDialog();
};

const removeCostRow = async (index: number) => {
  const removed = costRowsList.value.splice(index, 1)[0];
  if (!removed) return;
  if (removed.dbId) {
    try {
      await shipmentStore.deleteShipmentCostEntry(removed.dbId);
    } catch (err) {
      console.error('Failed to delete cost entry:', err);
      costRowsList.value.splice(index, 0, removed);
      return;
    }
  }
};

const onTotalWeightBlur = () => {
  void saveShipmentWeightIfChanged();
};

const saveShipmentWeightIfChanged = async () => {
  if (!props.shipmentId || isNaN(props.shipmentId) || savingWeight.value) return;
  if (!canEditCostLines.value) return;

  const shipment = shipmentStore.currentShipment;
  const currentWeight = shipment?.total_weight_kg ?? shipment?.received_weight;
  if (totalWeightInput.value === currentWeight) return;

  const nextWeight =
    totalWeightInput.value != null ? Number(totalWeightInput.value) : null;

  savingWeight.value = true;
  try {
    await shipmentStore.updateShipment(props.shipmentId, {
      received_weight: nextWeight,
      total_weight_kg: nextWeight,
    });
    $q.notify({
      message: 'Weight saved',
      color: 'positive',
      icon: 'ph ph-check-circle',
      timeout: 1000,
    });
  } catch (err: unknown) {
    console.error('Failed to save weight:', err);
    $q.notify({
      message: 'Failed to save weight',
      color: 'negative',
      icon: 'ph ph-warning-circle',
      timeout: 1500,
    });
  } finally {
    savingWeight.value = false;
  }
};

</script>

<style scoped>
.shipment-settings-drawer {
  background: #fff;
  height: 100%;
  min-height: 0;
}

.shipment-settings-drawer__close {
  margin-left: 2px;
}

.cost-line-sl {
  min-width: 1.25rem;
  text-align: center;
  padding-top: 2px;
}

.cost-line-hold-btn {
  width: 28px;
  height: 28px;
  min-height: 28px;
  touch-action: none;
  user-select: none;
}

.cost-line-hold-btn__ring {
  position: absolute;
  inset: 0;
  margin: auto;
}

.cost-line-hold-btn__count {
  position: relative;
  z-index: 1;
  font-size: 11px;
  line-height: 1;
}

.cost-line-delete-btn.cost-line-hold-btn--holding {
  background: color-mix(in srgb, var(--q-negative) 10%, transparent);
}

.cost-line-issue-btn.cost-line-hold-btn--holding {
  background: color-mix(in srgb, var(--tf-theme-primary, var(--q-primary)) 12%, transparent);
}

.shipment-settings-drawer-panels {
  min-height: 0;
  overflow: hidden;
}

.shipment-settings-drawer-panels :deep(.q-panel-parent) {
  height: 100%;
  min-height: 0;
}

.shipment-settings-drawer-panels :deep(.q-panel.scroll) {
  height: 100%;
  min-height: 0;
}

.shipment-settings-drawer-panels :deep(.q-tab-panel) {
  padding: 12px 14px;
}

.border-bottom {
  border-bottom: 1px solid #e2e8f0;
}
.border-grey {
  border: 1px solid #e2e8f0;
  border-radius: 8px;
}
.text-xxs {
  font-size: 11px;
}
.soft-chip {
  border-radius: 6px;
  font-size: 11px;
}
.font-mono {
  font-family: monospace;
}
.summary-hero {
  background: color-mix(in srgb, var(--q-primary) 8%, #fff);
  border: 1px solid #e2e8f0;
}
.dates-bill-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
}
.dates-bill-input {
  width: 155px;
  flex-shrink: 0;
}
.summary-cost-row {
  display: grid;
  grid-template-columns: minmax(0, 1.1fr) minmax(0, 1fr) minmax(0, 1fr);
  gap: 8px;
  align-items: center;
  padding: 10px 12px;
  border-top: 1px solid #e2e8f0;
  font-size: 13px;
}
.summary-cost-row--head {
  border-top: none;
  background: #f8fafc;
  padding: 8px 12px;
}
.summary-cost-row--total {
  background: #f8fafc;
  font-weight: 700;
  color: #1e293b;
}
.summary-section-row {
  display: grid;
  grid-template-columns: minmax(0, 1.3fr) repeat(5, minmax(0, 0.65fr));
  gap: 6px;
  align-items: center;
  padding: 10px 10px;
  border-top: 1px solid #e2e8f0;
  font-size: 12px;
}
.summary-section-row--head {
  border-top: none;
  background: #f8fafc;
  padding: 8px 10px;
}
.summary-section-row--total {
  background: #f8fafc;
  font-weight: 700;
  color: #1e293b;
}
.summary-section-row--compact {
  grid-template-columns: minmax(0, 1.4fr) repeat(3, minmax(0, 0.75fr));
}
.summary-bill-table-head,
.summary-bill-table-row {
  display: grid;
  grid-template-columns: minmax(0, 1.2fr) minmax(0, 1fr) minmax(0, 1fr);
  gap: 8px;
  align-items: center;
  padding: 8px 12px;
  border-top: 1px solid #e2e8f0;
}
.summary-bill-table-head {
  border-top: none;
  background: #f8fafc;
}
.summary-bill-table-row--subtotal {
  background: #fafafa;
  font-size: 12px;
}
.summary-bill-table-row--total {
  background: #f8fafc;
  font-weight: 700;
}
.summary-bill-table-row:hover:not(.summary-bill-table-row--subtotal):not(.summary-bill-table-row--total) {
  background: var(--tf-hover-bg);
}
.summary-bucket-group__title {
  background: #f1f5f9;
  border-top: 1px solid #e2e8f0;
}
.summary-rates-table {
  display: flex;
  flex-direction: column;
  gap: 8px;
}
.summary-rates-row {
  display: flex;
  justify-content: space-between;
  align-items: baseline;
  gap: 12px;
  font-size: 13px;
}
.summary-courier-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 10px 12px;
  background: #e6f4f1;
  border-top: 1px solid #b8ddd6;
  color: #0f766e;
}
.summary-fx-hint {
  line-height: 1.3;
  margin-bottom: -2px;
}
.summary-fx-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 6px;
  align-items: start;
}
.summary-fx-card {
  padding: 6px 8px;
  border-radius: 6px;
  border: 1px solid #e2e8f0;
  background: #f8fafc;
  min-width: 0;
}
.summary-fx-card__label {
  font-size: 10px;
  font-weight: 600;
  text-transform: uppercase;
  letter-spacing: 0.03em;
  color: #64748b;
  line-height: 1.2;
}
.summary-fx-card__rate {
  font-family: monospace;
  font-size: 12px;
  font-weight: 700;
  line-height: 1.25;
  margin-top: 2px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.summary-fx-card__sub {
  font-size: 10px;
  line-height: 1.2;
  color: #64748b;
  margin-top: 2px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.summary-fx-card--blend {
  background: color-mix(in srgb, var(--q-primary) 6%, #fff);
  border-color: color-mix(in srgb, var(--q-primary) 22%, #e2e8f0);
}
.summary-ap-bill-row {
  display: grid;
  grid-template-columns: minmax(0, 1.4fr) minmax(0, 1fr) minmax(0, 1fr);
  gap: 8px;
  align-items: center;
  padding: 10px 12px;
  border-top: 1px solid #e2e8f0;
}
.summary-ap-bill-row--total {
  background: #f8fafc;
  font-size: 13px;
}
.summary-ap-bill-row:hover {
  background: var(--tf-hover-bg);
}
</style>
