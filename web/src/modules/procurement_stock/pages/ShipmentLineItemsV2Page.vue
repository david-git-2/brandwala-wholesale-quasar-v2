<template>
  <q-page
    class="shipment-items-v2-page column no-wrap"
    style="height: calc(100vh - var(--workspace-header-offset, 44px)); overflow: hidden"
  >
    <!-- Full Page Initial Skeleton Loader -->
    <div
      v-if="pageInitialLoading"
      class="column no-wrap full-height full-width overflow-hidden bg-white"
    >
      <!-- Top Sticky Header Skeleton -->
      <div class="shipment-items-top-section border-bottom q-px-lg q-py-md shrink-0 bg-white shadow-xs">
        <div class="row items-center justify-between q-gutter-y-sm">
          <!-- Left: Name Skeleton + Status Stepper Skeleton -->
          <div class="row items-center q-gutter-md">
            <q-skeleton type="text" width="180px" height="26px" class="rounded-borders" />
            <div class="row items-center q-gutter-x-xs">
              <q-skeleton type="rect" width="76px" height="26px" class="rounded-borders" />
              <q-skeleton type="rect" width="76px" height="26px" class="rounded-borders" />
              <q-skeleton type="rect" width="76px" height="26px" class="rounded-borders" />
            </div>
          </div>
          <!-- Right: Buttons Skeleton -->
          <div class="row items-center q-gutter-x-sm">
            <q-skeleton type="rect" width="88px" height="26px" class="rounded-borders" />
            <q-skeleton type="rect" width="76px" height="26px" class="rounded-borders" />
            <q-skeleton type="circle" size="26px" />
          </div>
        </div>
      </div>

      <!-- Table Skeleton Section -->
      <div class="col overflow-hidden bg-white">
        <div class="full-width q-px-md q-pt-md">
          <!-- Table Header Skeleton -->
          <div class="row items-center q-pb-sm border-bottom q-gutter-x-md text-grey-4">
            <q-skeleton type="QCheckbox" size="xs" />
            <q-skeleton type="text" width="20px" height="12px" />
            <q-skeleton type="text" width="60px" height="12px" />
            <q-skeleton type="text" width="140px" height="12px" />
            <q-skeleton type="text" width="80px" height="12px" />
            <q-skeleton type="text" width="60px" height="12px" />
            <q-skeleton type="text" width="60px" height="12px" />
            <q-skeleton type="text" width="50px" height="12px" />
            <q-skeleton type="text" width="60px" height="12px" />
            <q-skeleton type="text" width="60px" height="12px" />
          </div>

          <!-- Table Rows Skeleton -->
          <div
            v-for="n in 9"
            :key="`init-skel-${n}`"
            class="row items-center q-py-sm border-bottom q-gutter-x-md"
          >
            <q-skeleton type="QCheckbox" size="xs" />
            <q-skeleton type="text" width="16px" height="12px" />
            <q-skeleton type="rect" width="1in" height="1in" class="rounded-borders" />
            <div class="col" style="max-width: 180px">
              <q-skeleton type="text" width="85%" height="15px" class="q-mb-2xs" />
              <q-skeleton type="text" width="50%" height="11px" />
            </div>
            <div style="width: 80px">
              <q-skeleton type="text" width="65px" height="12px" class="q-mb-2xs" />
              <q-skeleton type="text" width="45px" height="10px" />
            </div>
            <q-skeleton type="text" width="50px" height="14px" class="q-mx-auto" />
            <q-skeleton type="text" width="50px" height="14px" class="q-mx-auto" />
            <q-skeleton type="text" width="40px" height="14px" class="q-mx-auto" />
            <q-skeleton type="text" width="50px" height="14px" class="q-mx-auto" />
            <q-skeleton type="text" width="50px" height="14px" class="q-mx-auto" />
          </div>
        </div>
      </div>

      <!-- Bottom Sheet Bar Skeleton -->
      <div class="row items-center justify-between q-px-md q-py-xs bg-grey-2 border-top shrink-0" style="height: 38px">
        <div class="row items-center q-gutter-x-xs">
          <q-skeleton type="rect" width="80px" height="24px" class="rounded-borders" />
          <q-skeleton type="rect" width="110px" height="24px" class="rounded-borders" />
          <q-skeleton type="rect" width="100px" height="24px" class="rounded-borders" />
          <q-skeleton type="circle" size="20px" />
        </div>
        <q-skeleton type="rect" width="160px" height="10px" class="rounded-borders" />
      </div>
    </div>

    <!-- Live Content (When Loaded) -->
    <template v-else>
      <!-- Top Sticky Section: Shipment Name, Status Workflow & Actions -->
      <div class="shipment-items-top-section border-bottom q-px-lg q-py-md shrink-0 bg-white">
      <div class="row items-center justify-between q-gutter-y-sm wrap">
        <!-- Left: Name + Status Workflow -->
        <div class="col-grow row items-center q-gutter-md wrap" style="min-width: 0">
          <div class="shipment-name-container">
            <template v-if="isEditingName">
              <input
                ref="nameInputRef"
                v-model="nameEditValue"
                type="text"
                class="shipment-name-input"
                maxlength="120"
                placeholder="Shipment Name..."
                :disabled="savingName"
                @keydown.enter.prevent="saveNameInPlace"
                @keydown.esc.prevent="cancelNameEdit"
                @blur="saveNameInPlace"
              />
            </template>
            <template v-else>
              <button
                type="button"
                class="shipment-name-display-btn"
                @click="startNameEdit"
              >
                <span class="shipment-name-text ellipsis">
                  {{ shipmentStore.currentShipment?.name || 'Untitled Shipment' }}
                </span>
                <q-icon name="ph ph-pencil-simple" size="13px" class="shipment-name-icon" />
                <q-tooltip>Click to edit name</q-tooltip>
              </button>
            </template>
          </div>
          <ShipmentStatusWorkflowBar
            class="shipment-header-workflow"
            :status="shipmentStore.currentShipment?.status ?? 'draft'"
            :updating="updatingStatus"
            :target-status="targetUpdatingStatus"
            @update-status="changeStatus"
          />
          <q-badge
            v-if="isCostsLocked"
            color="grey-3"
            text-color="grey-9"
            outline
            label="Costs locked"
          />
        </div>

        <!-- Right: Header Buttons & Settings -->
        <div class="row items-center q-gutter-x-sm no-wrap">
          <q-btn
            outline
            dense
            no-caps
            color="primary"
            class="rounded-sq-btn text-weight-bold q-px-sm"
            icon="ph ph-clipboard-text"
            label="Bulk Paste"
            size="sm"
            :disable="!canEditShipmentOrderLineFields && !canEditLineStructure"
            @click="openBulkPasteDialog('all')"
          >
            <q-tooltip>Paste barcode, product code, and one column from Excel</q-tooltip>
          </q-btn>

          <!-- Add Items Button (Disabled on 'All Items' tab) -->
          <q-btn
            outline
            dense
            no-caps
            color="primary"
            class="rounded-sq-btn text-weight-bold q-px-sm"
            icon="ph ph-plus"
            label="Add Items"
            size="sm"
            :disable="activeSheetId === 'sheet_all' || !canEditLineStructure"
            @click="triggerAddItems"
          >
            <q-tooltip>
              {{ activeSheetId === 'sheet_all' ? 'Select a specific section tab below to add items' : 'Add Items to current Section' }}
            </q-tooltip>
          </q-btn>

          <q-btn-dropdown
            v-if="hasMultipleShipmentSections"
            flat
            round
            dense
            color="grey-8"
            icon="ph ph-file-xls"
            size="sm"
            auto-close
            :disable="!hasShipmentLineItems"
          >
            <q-tooltip>Download Excel</q-tooltip>
            <q-list dense class="q-py-xs" style="min-width: 220px">
              <q-item clickable v-ripple @click="downloadWholeShipmentExcel">
                <q-item-section avatar style="min-width: 28px">
                  <q-icon name="ph ph-files" size="16px" color="positive" />
                </q-item-section>
                <q-item-section>
                  <q-item-label class="text-caption text-weight-medium">Whole shipment</q-item-label>
                  <q-item-label caption>All Items + one sheet per section</q-item-label>
                </q-item-section>
              </q-item>
              <q-item clickable v-ripple @click="downloadWholeShipmentQtyBySectionExcel">
                <q-item-section avatar style="min-width: 28px">
                  <q-icon name="ph ph-table" size="16px" color="positive" />
                </q-item-section>
                <q-item-section>
                  <q-item-label class="text-caption text-weight-medium">Whole shipment (full rows)</q-item-label>
                  <q-item-label caption>Every sheet lists all lines; qty only on that section</q-item-label>
                </q-item-section>
              </q-item>
              <q-separator class="q-my-xs" />
              <q-item
                v-for="sec in shipmentSectionDownloadOptions"
                :key="sec.sheetId"
                clickable
                v-ripple
                @click="downloadShipmentSectionExcel(sec)"
              >
                <q-item-section avatar style="min-width: 28px">
                  <q-icon name="ph ph-file-xls" size="16px" color="grey-8" />
                </q-item-section>
                <q-item-section class="text-caption text-weight-medium">{{ sec.name }}</q-item-section>
              </q-item>
            </q-list>
          </q-btn-dropdown>

          <q-btn
            v-else
            flat
            round
            dense
            color="grey-8"
            icon="ph ph-file-xls"
            size="sm"
            :disable="!hasShipmentLineItems"
            @click="downloadDefaultShipmentExcel"
          >
            <q-tooltip>Download Excel</q-tooltip>
          </q-btn>

          <q-btn
            flat
            round
            dense
            color="grey-8"
            icon="ph ph-clipboard-text"
            size="sm"
            :disable="!hasShipmentLineItems"
            @click="copyShipmentItemsMarkdown"
          >
            <q-tooltip>Copy as Markdown</q-tooltip>
          </q-btn>

          <!-- Lock costs (after receive, before books freeze) -->
          <q-btn
            v-if="canLockShipmentCosts"
            outline
            dense
            no-caps
            color="primary"
            class="rounded-sq-btn text-weight-bold q-px-sm"
            icon="ph ph-lock-key"
            label="Lock costs"
            size="sm"
            @click="confirmLockShipmentCosts"
          >
            <q-tooltip>Freeze cost entries and landed costs for books</q-tooltip>
          </q-btn>

          <q-btn
            unelevated
            dense
            no-caps
            color="grey-2"
            text-color="grey-9"
            class="rounded-sq-btn border-grey text-weight-bold q-px-sm shipment-settings-trigger"
            icon="ph ph-gear-six"
            label="Details"
            size="sm"
            aria-label="Details"
            @click="openSettingsDrawer('details')"
          >
            <q-tooltip>Details</q-tooltip>
          </q-btn>
        </div>
      </div>
    </div>

    <!-- Middle Scrollable Section: product cards -->
    <div
      ref="tableScrollContainerRef"
      class="shipment-items-middle-section col overflow-auto hide-native-scrollbar"
      style="overflow-x: auto; overflow-y: auto"
      @scroll="onTableScroll"
    >
      <div v-if="shipmentStore.loading" class="column">
        <q-skeleton v-for="n in 8" :key="`skel-${n}`" type="rect" height="56px" />
      </div>
      <template v-else-if="displayedItems.length > 0">
        <div class="line-sheet">
          <q-banner
            v-if="landSplitReceiveBlockCount > 0"
            dense
            rounded
            inline-actions
            class="land-split-guard-banner q-mb-xs"
          >
            <template #avatar>
              <q-icon name="ph ph-warning" color="warning" />
            </template>
            <span>
              {{ landSplitReceiveBlockCount }} product<span v-if="landSplitReceiveBlockCount !== 1">s</span>
              need land splits before receive. Check the highlighted rows (name + code).
            </span>
            <template #action>
              <q-btn
                unelevated
                dense
                no-caps
                color="orange-8"
                text-color="white"
                class="land-split-guard-banner__action"
                label="Fill sellable qty"
                :loading="bulkApplyingLandSplits"
                :disable="!canEditSplits"
                @click="bulkApplySellableLandSplits"
              >
                <q-tooltip max-width="260px">
                  Add a sellable split for the remaining ordered qty on each highlighted line. Adjust
                  missing or damaged after.
                </q-tooltip>
              </q-btn>
            </template>
          </q-banner>
          <div class="line-sheet-sticky-top">
          <div
            v-if="selectedItemIds.length > 0 && canEditLineStructure"
            class="line-sheet-selection-bar row items-center no-wrap q-gutter-x-sm q-px-sm q-py-xs"
          >
            <q-checkbox
              :model-value="allSelected"
              dense
              size="xs"
              @update:model-value="(v) => (allSelected = !!v)"
            />
            <span class="text-caption text-weight-bold text-grey-9">
              {{ selectedItemIds.length }} selected
            </span>
            <q-space />
            <q-btn
              v-if="selectedItemIds.length === 1"
              flat
              dense
              no-caps
              size="sm"
              color="primary"
              icon="ph ph-pencil-simple"
              label="Edit"
              @click="editSingleSelectedItem"
            />
            <q-btn
              flat
              dense
              no-caps
              size="sm"
              color="grey-8"
              label="Clear"
              @click="selectedItemIds = []"
            />
            <q-btn
              unelevated
              dense
              no-caps
              size="sm"
              color="negative"
              icon="ph ph-trash"
              :label="
                selectedItemIds.length === 1
                  ? 'Delete'
                  : `Delete (${selectedItemIds.length})`
              "
              @click="bulkDeleteSelectedItems"
            />
          </div>
          <div
            class="line-sheet-head"
            :class="{
              'line-sheet-head--outcomes': showOutcomeColumns,
              'line-sheet-head--actions': showLineActionsColumn,
            }"
          >
            <q-checkbox
              :model-value="allSelected"
              dense
              size="xs"
              class="line-sheet-head__select"
              :disable="displayedItems.length === 0 || !canEditLineStructure"
              @update:model-value="(v) => (allSelected = !!v)"
            />
            <span>#</span>
            <span />
            <span class="text-left">Product</span>
            <span>Wt g</span>
            <span>Pkg g</span>
            <span>Price {{ currentPurchaseCurrencySymbol }}</span>
            <span>Cost</span>
            <span>Qty</span>
            <template v-if="showOutcomeColumns">
              <span class="line-sheet-head__hint">
                Stock impact
                <q-tooltip>At receive: warehouse stock vs loss (not shelf condition)</q-tooltip>
              </span>
              <span class="line-sheet-head__hint">
                Land reason
                <q-tooltip>What arrived on the truck (fixed after receive)</q-tooltip>
              </span>
              <span />
            </template>
            <span v-if="showLineActionsColumn" />
          </div>
          </div>
          <template v-for="(item, index) in displayedItems" :key="item.id">
            <div
              v-if="isFirstItemOfSection(item, index)"
              class="section-break-card row items-center justify-between q-px-sm q-py-xs"
            >
              <div class="row items-center q-gutter-x-sm">
                <q-icon name="ph ph-folder-open" size="16px" color="primary" />
                <span class="text-subtitle2 text-weight-bolder">{{ getSectionTitle(item.sectionId) }}</span>
                <span class="text-caption text-grey-6 font-mono">• {{ getSectionVendor(item.sectionId) }}</span>
                <q-badge color="grey-3" text-color="grey-8" class="text-weight-bold text-xxs">
                  {{ getSectionItemCount(item.sectionId) }} item<span v-if="getSectionItemCount(item.sectionId) > 1">s</span>
                </q-badge>
              </div>
              <div class="row items-center q-gutter-x-md text-caption text-grey-7 font-mono">
                <span>Units: <b>{{ getSectionTotalQty(item.sectionId) }}</b></span>
                <span>Total: <b>{{ currentPurchaseCurrencySymbol }}{{ getSectionTotalPurchase(item.sectionId).toFixed(2) }}</b></span>
              </div>
            </div>
            <ShipmentLineItemCard
              :item="item"
              :extra-outcomes="extraOutcomesForItem(item.id)"
              :vendor-credits="vendorCreditsForItem(item.id)"
              :currency-symbol="currentPurchaseCurrencySymbol"
              :can-edit-costs="canEditShipmentOrderLineFields"
              :can-edit-line-cost-fields="canEditLineCostFields"
              :can-edit-structure="canEditLineStructure"
              :is-received="isShipmentReceived"
              :can-add-split="canAddSplit"
              :can-edit-splits="canEditSplits"
              :can-show-vendor-discount="canShowVendorDiscountForItem(item.id)"
              :can-delete-vendor-credit="canDeleteVendorCredit"
              :show-batch="true"
              :show-outcome-columns="showOutcomeColumns"
              :show-actions-column="showLineActionsColumn"
              :land-split-attention="landSplitAttentionForItem(item.id)"
              :unit-cost-tooltip="item.unitCostTooltip"
              :prefer-live-unit-cost="preferLiveUnitCost"
              :batch-summary="batchSummaryForItem(item)"
              :adding-extra="addingExtraItemId === item.id"
              :get-draft="(field) => getCellDraftValue(item, field)"
              @toggle-select="toggleRowSelection"
              @sl-change="onSlInputChange"
              @cell-input="onCellDirectInput"
              @cell-blur="onCellDirectBlur"
              @open-batch="openBatchCodeDialog"
              @add-extra="addExtraOutcome"
              @open-vendor-discount="openVendorDiscount"
              @update-extra="updateExtraOutcome"
              @delete-extra="deleteExtraOutcome"
              @delete-vendor-credit="deleteVendorCredit"
            />
          </template>
        </div>
      </template>
      <div v-else class="empty-placeholder-wrapper column items-center justify-center q-py-xl">
        <div class="text-subtitle1 text-weight-bolder text-slate-800 q-mb-2xs">
          No line items in this {{ activeSheetId === 'sheet_all' ? 'shipment' : 'section' }}
        </div>
        <div class="text-caption text-slate-500 q-mb-md" style="max-width: 440px; line-height: 1.4">
          {{ activeSheetId === 'sheet_all' ? 'Select a section tab from the bottom sheet bar or add items to begin.' : 'Add line items to track products, quantities, purchase costs, and weights for this section.' }}
        </div>
        <q-btn
          color="primary"
          icon="ph ph-plus"
          label="Add First Item"
          unelevated
          no-caps
          class="rounded-sq-btn text-weight-bold q-px-md"
          style="border-radius: 8px"
          :disable="activeSheetId === 'sheet_all' || !canEditLineStructure"
          @click="triggerAddItems"
        />
      </div>
    </div>

    <!-- Bottom Sticky Section: Excel-style Bar with Sheet Tabs & Right Horizontal Scrollbar -->
    <ShipmentExcelBottomBar
      ref="excelBottomBarRef"
      :sheets="sheets"
      :active-sheet-id="activeSheetId"
      :scroll-thumb-width="scrollThumbWidth"
      :scroll-thumb-left="scrollThumbLeft"
      @update:active-sheet-id="onSheetTabChange"
      @add-section="openAddSectionDialog"
      @view-section="openViewSectionDialog"
      @edit-section="openEditSectionDialog"
      @remove-sheet="removeSheet"
      @download-sheet="downloadSheetExcel"
      @scroll-step="scrollTableByStep"
      @track-click="onTrackClick"
      @thumb-drag-start="startThumbDrag"
    />

    <AddShipmentItemsDrawer
      v-model="addItemsDrawerOpen"
      :shipment-id="shipmentId"
      :initial-section-id="addItemsInitialSectionId"
    />

    <ShipmentSettingsDrawer
      v-if="settingsDrawerOpen"
      v-model="settingsDrawerOpen"
      :shipment-id="shipmentId"
      :calculations="calculations"
      :cargo-options="cargoOptions"
      :vendor-options="vendorOptions"
      :initial-tab="settingsDrawerTab"
      :progress-flow-options="progressFlowOptions"
      :progress-tag-options="progressTagOptions"
      :progress-flow-id="shipmentStore.currentShipment?.progress_flow_id ?? null"
      :progress-tag-id="shipmentStore.currentShipment?.progress_tag_id ?? null"
      :progress-updating="progressUpdating"
      :progress-target-id="progressTargetId"
      @update-flow="changeProgressFlow"
      @update-progress="changeProgress"
      @update:active-tab="onSettingsDrawerTabChange"
    />

    <!-- Add / Edit Section Sheet Dialog -->
    <ShipmentSectionSheetDialog
      v-model="showAddSectionDialog"
      :is-editing="isEditingSection"
      :initial-data="editingSectionData"
      @save="onSaveSectionSheet"
    />

    <!-- View Section Details Modal -->
    <ShipmentSectionViewDialog
      v-model="showViewSectionDialog"
      :section-data="viewingSectionData"
      @edit="switchToEditFromView"
    />

    <AppResizableOverlayPanel
      v-model="showBulkPasteDialog"
      storage-key="procurement.shipment-bulk-paste-width"
      :default-width="640"
      :min-width="400"
      :max-width="960"
      aria-label="Bulk paste shipment values"
    >
      <div class="bulk-paste-overlay column no-wrap full-height">
        <div class="bulk-paste-overlay__header row items-center justify-between q-px-md q-pt-md q-pb-sm shrink-0">
          <div class="row items-center q-gutter-x-sm min-width-0">
            <q-avatar color="primary" text-color="white" icon="ph ph-clipboard-text" size="32px" />
            <div class="min-width-0">
              <div class="text-subtitle1 text-weight-bold text-grey-9">
                Bulk Paste {{ bulkPasteField === 'all' ? 'Values' : bulkPasteFieldLabel }}
              </div>
              <div class="text-caption text-grey-6">
                Click a cell, then paste. Data fills from that cell, like Excel.
              </div>
            </div>
          </div>
          <q-btn icon="ph ph-x" flat round dense color="grey-6" aria-label="Close" @click="showBulkPasteDialog = false" />
        </div>

        <div class="q-px-md q-pb-sm shrink-0 column q-gutter-y-sm">
          <div class="row items-center q-col-gutter-sm">
            <div v-if="activeSheetId === 'sheet_all'" class="col">
              <q-select
                v-model="bulkPasteSectionDbId"
                :options="bulkPasteSectionOptions"
                outlined
                dense
                emit-value
                map-options
                label="Section"
                class="full-width"
              />
            </div>
            <div v-else class="col text-caption text-grey-7">
              Section: <span class="text-weight-bold text-grey-9">{{ bulkPasteSectionLabel }}</span>
              · {{ bulkPasteTargetItems.length }} line{{ bulkPasteTargetItems.length === 1 ? '' : 's' }}
            </div>
            <div class="col-auto">
              <q-btn
                flat
                dense
                no-caps
                color="primary"
                icon="ph ph-copy"
                label="Copy names"
                :disable="bulkPasteTargetItems.length === 0"
                @click="copyBulkPasteSectionNames"
              />
            </div>
          </div>
          <q-select
            v-model="bulkPasteField"
            :options="bulkPasteFieldOptions"
            outlined
            dense
            emit-value
            map-options
            label="Column to update"
            class="full-width"
          />
        </div>

        <div class="bulk-paste-overlay__body col q-px-md q-py-sm overflow-auto">
          <div class="bulk-paste-grid-wrap" @paste.capture="onBulkPasteGridPaste">
            <table class="bulk-paste-grid" :class="{ 'bulk-paste-grid--wide': bulkPasteField === 'all' }">
              <thead>
                <tr>
                  <th v-for="(col, colIdx) in bulkPasteGridColumns" :key="col">
                    {{ bulkPasteColumnLabel(col) }}
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="(row, rowIdx) in bulkPasteRows" :key="row.rowKey">
                  <td v-for="(col, colIdx) in bulkPasteGridColumns" :key="col">
                    <input
                      :value="bulkPasteCellValue(row, col)"
                      class="bulk-paste-cell"
                      :class="{ 'bulk-paste-cell--value': col !== 'barcode' && col !== 'product_code' }"
                      :data-row="rowIdx"
                      :data-col="colIdx"
                      @input="onBulkPasteCellInput(row, col, $event)"
                      @focus="onBulkPasteCellFocus(rowIdx, colIdx)"
                    />
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        <div class="bulk-paste-overlay__footer row items-center justify-end q-gutter-sm q-pa-md shrink-0">
          <q-btn flat label="Cancel" color="grey-7" no-caps :disable="bulkPasteSaving" @click="showBulkPasteDialog = false" />
          <q-btn
            unelevated
            color="primary"
            icon="ph ph-check"
            label="Apply Paste"
            no-caps
            class="rounded-borders q-px-md text-weight-bold"
            :loading="bulkPasteSaving"
            :disable="bulkPasteSaving || bulkPasteTargetItems.length === 0"
            @click="applyBulkPaste"
          />
        </div>
      </div>
    </AppResizableOverlayPanel>

    <ShipmentVendorDiscountDialog
      ref="vendorDiscountDialogRef"
      v-model="vendorDiscountDialogOpen"
      :shipment-id="shipmentId"
      :line-label="vendorDiscountLineLabel"
      :currency-symbol="currentPurchaseCurrencySymbol"
      :extras="vendorDiscountExtras"
      :submitting="vendorDiscountSubmitting"
      :can-delete="canDeleteVendorCredit"
      @submit="onVendorDiscountSubmit"
      @delete-credit="deleteVendorCredit"
    />

    <ShipmentLineBatchCodeDialog
      v-model="batchCodeDialogOpen"
      :product-name="batchCodeDialogProductName"
      :rows="batchCodeDialogRows"
      :can-add="batchCodeDialogCanAdd"
      :adding="batchCodeDialogAdding"
      :toggling-item-id="batchCodeDialogTogglingId"
      @add="onAddBatchFromDialog"
      @toggle-arrived="onToggleBatchArrivedFromDialog"
    />
    </template>
  </q-page>
</template>

<script setup lang="ts">
import { ref, reactive, computed, watch, onMounted, onUnmounted, nextTick } from 'vue';
import { useQueryClient } from '@tanstack/vue-query';
import { useRoute, useRouter } from 'vue-router';
import { useQuasar, copyToClipboard } from 'quasar';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useTenantStore } from 'src/modules/tenant/stores/tenantStore';
import {
  requestConfirmation,
  showErrorNotification,
  showSuccessNotification,
  showWarningNotification,
} from 'src/utils/appFeedback';
import { useVendorStore } from 'src/modules/people/submodules/vendor/stores/vendorStore';
import { useGlobalShipmentStore } from '../stores/globalShipmentStore';
import { useCargoCompanyStore } from '../stores/cargoCompanyStore';
import AddShipmentItemsDrawer from '../components/AddShipmentItemsDrawer.vue';
import ShipmentLineItemCard from '../components/ShipmentLineItemCard.vue';
import ShipmentExcelBottomBar, { type SheetTabItem } from '../components/ShipmentExcelBottomBar.vue';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import ShipmentSettingsDrawer from '../components/ShipmentSettingsDrawer.vue';
import ShipmentSectionSheetDialog from '../components/ShipmentSectionSheetDialog.vue';
import ShipmentSectionViewDialog from '../components/ShipmentSectionViewDialog.vue';
import type { SectionFormData, SectionViewData } from '../types/shipmentSection';
import ShipmentStatusWorkflowBar from '../components/ShipmentStatusWorkflowBar.vue';
import { useInboundShipmentCalculations } from '../composables/useInboundShipmentCalculations';
import { useInboundShipmentActions } from '../composables/useInboundShipmentActions';
import { useInboundShipmentPageBreadcrumbs } from '../composables/useInboundShipmentPageBreadcrumbs';
import {
  calculateLineGrossWeightKg,
  calculateLineLandedCostBdt,
  calculateLineLandedCostBreakdown,
  costingShipmentForPreview,
} from 'src/shared/shipment-engine';
import { formatLineLandedCostTooltip } from '../utils/lineLandedCostTooltip';
import {
  globalShipmentRepository,
  type GlobalShipmentItem,
  type ShipmentItemOutcome,
  type ShipmentOutcomeVendorCredit,
} from '../repositories/globalShipmentRepository';
import { isShipmentCostsLocked } from '../utils/costEntriesCosting';
import { useBatchCodeItemsByShipmentQuery } from '../composables/useBatchCodeQueries';
import { useCreateBatchCodeListMutation } from '../composables/useBatchCodeMutations';
import { batchCodeRepository, type BatchCodeItem } from '../repositories/batchCodeRepository';
import { procurementStockQueryKeys } from '../shared/queryKeys/procurementStockQueryKeys';
import { toIsoDate } from '../utils/batchCodeExpiry';
import ShipmentLineBatchCodeDialog from '../components/ShipmentLineBatchCodeDialog.vue';
import ShipmentVendorDiscountDialog from '../components/ShipmentVendorDiscountDialog.vue';
import {
  batchMatchTableRows,
  buildBatchSummaryMapForLines,
  matchBatchItemsForShipmentLine,
  type BatchCodeLineSummary,
  type BatchCodeMatchTableRow,
} from '../utils/batchCodeShipmentMatch';
import {
  describeLandSplitIssueShort,
  findLandSplitQtyMismatches,
} from '../utils/landSplitQtyGuard';
import { buildShipmentItemsMarkdownTable } from '../utils/buildShipmentItemsMarkdown';

const $q = useQuasar();
const route = useRoute();
const router = useRouter();

const SHIPMENT_SETTINGS_DRAWER_TABS = new Set([
  'details',
  'dates',
  'summary',
  'costs',
  'progress',
  'more',
]);

type ShipmentSettingsDrawerTab =
  | 'details'
  | 'dates'
  | 'summary'
  | 'costs'
  | 'progress'
  | 'more';

const normalizeSettingsDrawerTab = (raw: unknown): ShipmentSettingsDrawerTab => {
  if (typeof raw !== 'string' || !raw.trim()) return 'details';
  const tab = raw.trim() === 'rates' ? 'costs' : raw.trim();
  return SHIPMENT_SETTINGS_DRAWER_TABS.has(tab) ? (tab as ShipmentSettingsDrawerTab) : 'details';
};

const settingsTabFromRoute = (): string | undefined => {
  const q = route.query.settingsTab;
  return typeof q === 'string' && q.trim() ? q.trim() : undefined;
};

const setSettingsTabRouteQuery = async (tab: ShipmentSettingsDrawerTab | null) => {
  const nextQuery = { ...route.query };
  if (tab) {
    nextQuery.settingsTab = tab;
  } else {
    delete nextQuery.settingsTab;
  }
  await router.replace({ query: nextQuery });
};

const SECTION_ROUTE_ALL = 'all';

const sectionFromRoute = (): string | undefined => {
  const q = route.query.section;
  return typeof q === 'string' && q.trim() ? q.trim() : undefined;
};

const sheetIdFromRouteSection = (
  raw: string | undefined,
  sections: Array<{ id: number }> | null | undefined,
): string | null => {
  if (!raw?.trim()) return null;
  const v = raw.trim();
  if (v.toLowerCase() === SECTION_ROUTE_ALL) return 'sheet_all';
  const id = Number(v);
  if (!Number.isFinite(id) || id <= 0) return null;
  if (sections?.some((s) => s.id === id)) return `section_${id}`;
  return null;
};

const routeSectionFromSheetId = (sheetId: string): string | null => {
  if (sheetId === 'sheet_all') return SECTION_ROUTE_ALL;
  const match = /^section_(\d+)$/.exec(sheetId);
  return match?.[1] ?? null;
};

const setSectionRouteQuery = async (sheetId: string) => {
  const nextQuery = { ...route.query };
  const mapped = routeSectionFromSheetId(sheetId);
  if (mapped) {
    nextQuery.section = mapped;
  } else {
    delete nextQuery.section;
  }
  await router.replace({ query: nextQuery });
};

const syncSettingsDrawerFromRoute = () => {
  const fromQuery = settingsTabFromRoute();
  if (fromQuery) {
    settingsDrawerTab.value = normalizeSettingsDrawerTab(fromQuery);
    settingsDrawerOpen.value = true;
  } else {
    settingsDrawerOpen.value = false;
  }
};
const shipmentStore = useGlobalShipmentStore();
const shipmentId = Number(route.params.id);
useInboundShipmentPageBreadcrumbs(shipmentId);

const activeTab = ref<'lines' | 'balance' | 'cost' | 'receive'>('lines');
const pageInitialLoading = computed(
  () => shipmentStore.loading && (!shipmentStore.currentShipment || shipmentStore.currentShipment.id !== shipmentId),
);
const calculations = useInboundShipmentCalculations();
const addItemsDrawerOpen = ref(false);
const addItemsInitialSectionId = ref<number | null>(null);

const actions = useInboundShipmentActions({
  shipmentId,
  activeTab,
  calculations,
  openAddItemsDrawer: (initialSectionId) => {
    addItemsInitialSectionId.value = initialSectionId ?? null;
    addItemsDrawerOpen.value = true;
  },
});

const {
  currentPurchaseCurrencySymbol,
  currentCostCurrencySymbol,
  isStockPosted,
  isCostsLocked,
  canEditLineStructure,
  canEditLineCostFields,
  canEditShipmentOrderLineFields,
  canEditLandSplits,
} = calculations;

const isShipmentReceived = computed(
  () => shipmentStore.currentShipment?.status === 'received' || isStockPosted.value,
);

const canAddSplit = computed(() => shipmentStore.currentShipment?.status === 'in_transit');

const canLockShipmentCosts = computed(() => {
  const status = shipmentStore.currentShipment?.status;
  const okStatus = status === 'in_transit' || status === 'received';
  return okStatus && isStockPosted.value && !isCostsLocked.value;
});

const preferLiveUnitCost = computed(() => !isCostsLocked.value);

const canEditSplits = canEditLandSplits;

const {
  openEditItem,
  changeStatus,
  changeProgress,
  changeProgressFlow,
  updatingStatus,
  targetUpdatingStatus,
  progressTargetId,
  progressFlowOptions,
  progressTagOptions,
  progressUpdating,
  ensureProgressTagsLazy,
  confirmLockShipmentCosts,
  downloadExcel,
} = actions;

// In-Place Shipment Name Edit State
const isEditingName = ref(false);
const nameEditValue = ref('');
const savingName = ref(false);
const nameInputRef = ref<HTMLInputElement | null>(null);

const startNameEdit = () => {
  nameEditValue.value = shipmentStore.currentShipment?.name || '';
  isEditingName.value = true;
  void nextTick(() => {
    nameInputRef.value?.focus();
    nameInputRef.value?.select();
  });
};

const cancelNameEdit = () => {
  isEditingName.value = false;
  nameEditValue.value = '';
};

const saveNameInPlace = async () => {
  if (!isEditingName.value || savingName.value) return;
  const current = shipmentStore.currentShipment;
  if (!current?.id) {
    isEditingName.value = false;
    return;
  }

  const trimmed = nameEditValue.value.trim();
  if (!trimmed) {
    isEditingName.value = false;
    return;
  }

  if (trimmed === current.name) {
    isEditingName.value = false;
    return;
  }

  savingName.value = true;
  try {
    await shipmentStore.updateShipment(current.id, { name: trimmed });
    $q.notify({
      type: 'positive',
      message: 'Shipment name updated',
      position: 'bottom',
      timeout: 1000,
    });
  } catch (err: unknown) {
    $q.notify({
      type: 'negative',
      message: (err as Error)?.message || 'Failed to update shipment name',
      position: 'bottom',
    });
  } finally {
    savingName.value = false;
    isEditingName.value = false;
  }
};

const settingsDrawerOpen = ref(false);
const settingsDrawerTab = ref<ShipmentSettingsDrawerTab>('details');

watch(() => route.query.settingsTab, syncSettingsDrawerFromRoute, { immediate: true });

watch(settingsDrawerOpen, (open) => {
  if (open) {
    const q = settingsTabFromRoute();
    if (q !== settingsDrawerTab.value) {
      void setSettingsTabRouteQuery(settingsDrawerTab.value);
    }
    if (settingsDrawerTab.value === 'progress') {
      void ensureProgressTagsLazy();
    }
  } else if (settingsTabFromRoute() && route.name === 'app-procurement-shipment-details') {
    void setSettingsTabRouteQuery(null);
  }
});

const openSettingsDrawer = (tab: ShipmentSettingsDrawerTab | string = 'details') => {
  const normalized = normalizeSettingsDrawerTab(tab);
  if (settingsDrawerOpen.value && settingsDrawerTab.value === normalized) {
    settingsDrawerOpen.value = false;
    return;
  }
  settingsDrawerTab.value = normalized;
  settingsDrawerOpen.value = true;
  if (normalized === 'progress') {
    void ensureProgressTagsLazy();
  }
};

const onSettingsDrawerTabChange = (tab: string) => {
  const normalized = normalizeSettingsDrawerTab(tab);
  if (settingsDrawerTab.value === normalized) return;
  settingsDrawerTab.value = normalized;
  if (normalized === 'progress') {
    void ensureProgressTagsLazy();
  }
  if (settingsDrawerOpen.value) {
    void setSettingsTabRouteQuery(normalized);
  }
};

const showAddSectionDialog = ref(false);
const showViewSectionDialog = ref(false);
const isEditingSection = ref(false);
const editingSectionData = ref<SectionFormData | null>(null);
const viewingSectionData = ref<SectionViewData | null>(null);
const excelBottomBarRef = ref<InstanceType<typeof ShipmentExcelBottomBar> | null>(null);

// Bulk Paste Dialog State
const showBulkPasteDialog = ref(false);
type BulkPasteValueField =
  | 'purchase_price'
  | 'ordered_quantity'
  | 'product_weight'
  | 'package_weight';
type BulkPasteColumnMode = BulkPasteValueField | 'all';

const BULK_PASTE_VALUE_FIELDS: BulkPasteValueField[] = [
  'purchase_price',
  'ordered_quantity',
  'product_weight',
  'package_weight',
];

const bulkPasteField = ref<BulkPasteColumnMode>('all');
const bulkPasteStartItem = ref<any>(null);
const bulkPasteSaving = ref(false);
type BulkPasteGridRow = {
  rowKey: string;
  barcode: string;
  product_code: string;
  purchase_price: string;
  ordered_quantity: string;
  product_weight: string;
  package_weight: string;
};
const bulkPasteRows = ref<BulkPasteGridRow[]>([]);
const bulkPasteFocus = ref({ row: 0, col: 0 });
const bulkPasteSectionDbId = ref<number | null>(null);

const bulkPasteGridColumns = computed((): Array<'barcode' | 'product_code' | BulkPasteValueField> => {
  if (bulkPasteField.value === 'all') {
    return ['barcode', 'product_code', ...BULK_PASTE_VALUE_FIELDS];
  }
  return ['barcode', 'product_code', bulkPasteField.value];
});

const bulkPasteColumnLabel = (col: string): string => {
  switch (col) {
    case 'barcode':
      return 'Barcode';
    case 'product_code':
      return 'Product code';
    case 'purchase_price':
      return 'Price';
    case 'ordered_quantity':
      return 'Quantity';
    case 'product_weight':
      return 'Product weight';
    case 'package_weight':
      return 'Package weight';
    default:
      return col;
  }
};

const bulkPasteCellValue = (row: BulkPasteGridRow, col: string): string => {
  if (col === 'barcode' || col === 'product_code') {
    return row[col];
  }
  return row[col as BulkPasteValueField] ?? '';
};

const onBulkPasteCellInput = (row: BulkPasteGridRow, col: string, event: Event) => {
  const value = (event.target as HTMLInputElement).value;
  if (col === 'barcode') row.barcode = value;
  else if (col === 'product_code') row.product_code = value;
  else row[col as BulkPasteValueField] = value;
};

const activeSectionDbIdForSheet = computed(() => {
  const activeSection = sheets.value.find((s) => s.id === activeSheetId.value);
  return activeSection?.dbId ?? null;
});

const bulkPasteSectionOptions = computed(() =>
  (shipmentStore.currentShipmentSections ?? []).map((s) => ({
    label: s.vendor?.name ? `${s.title} (${s.vendor.name})` : s.title,
    value: s.id,
  })),
);

const bulkPasteEffectiveSectionDbId = computed(() => {
  if (activeSectionDbIdForSheet.value != null) {
    return activeSectionDbIdForSheet.value;
  }
  return bulkPasteSectionDbId.value;
});

const bulkPasteSectionLabel = computed(() => {
  const id = bulkPasteEffectiveSectionDbId.value;
  if (id == null) return 'Select a section';
  return getSectionTitle(id);
});

const bulkPasteTargetItems = computed(() => {
  const sectionDbId = bulkPasteEffectiveSectionDbId.value;
  if (sectionDbId == null) return [];
  const firstSectionDbId = shipmentStore.currentShipmentSections?.[0]?.id ?? null;
  return displayedItems.value.filter((it) => {
    const sid = (it.sectionId ?? it.rawItem?.section_id ?? null) as number | null;
    return sid === sectionDbId || (sid == null && sectionDbId === firstSectionDbId);
  });
});

const bulkPasteFieldLabel = computed(() => {
  switch (bulkPasteField.value) {
    case 'purchase_price':
      return 'Price';
    case 'ordered_quantity':
      return 'Quantity';
    case 'product_weight':
      return 'Product Weight';
    case 'package_weight':
      return 'Package Weight';
    default:
      return 'Values';
  }
});

const bulkPasteFieldOptions = computed(() => {
  const options: { label: string; value: BulkPasteColumnMode }[] = [];
  if (canEditShipmentOrderLineFields.value) {
    options.push({ label: 'All columns', value: 'all' });
    options.push(
      { label: 'Price', value: 'purchase_price' },
      { label: 'Product Weight', value: 'product_weight' },
      { label: 'Package Weight', value: 'package_weight' },
      { label: 'Quantity', value: 'ordered_quantity' },
    );
  }
  return options;
});

const emptyBulkPasteRow = (index: number): BulkPasteGridRow => ({
  rowKey: `empty-${index}`,
  barcode: '',
  product_code: '',
  purchase_price: '',
  ordered_quantity: '',
  product_weight: '',
  package_weight: '',
});

const looksLikePasteHeader = (cols: string[]): boolean => {
  const joined = cols.join(' ').toLowerCase();
  return (
    joined.includes('barcode') ||
    joined.includes('product code') ||
    joined.includes('product_code') ||
    joined.includes('actualweight') ||
    joined.includes('actual weight') ||
    joined.includes('quantity') ||
    joined.includes('price') ||
    joined.includes('package weight') ||
    joined.includes('product weight')
  );
};

const openBulkPasteDialog = (
  field: BulkPasteColumnMode = 'all',
  startItem?: any,
) => {
  const allowed = bulkPasteFieldOptions.value.map((opt) => opt.value);
  if (allowed.length === 0) return;
  const defaultField = allowed.includes('all') ? 'all' : allowed[0];
  const nextField = allowed.includes(field) ? field : defaultField;
  bulkPasteField.value = nextField;
  bulkPasteStartItem.value = startItem || null;
  bulkPasteSectionDbId.value =
    activeSectionDbIdForSheet.value ??
    shipmentStore.currentShipmentSections?.[0]?.id ??
    null;
  bulkPasteSaving.value = false;
  bulkPasteRows.value = Array.from({ length: 16 }, (_, i) => emptyBulkPasteRow(i));
  bulkPasteFocus.value = { row: 0, col: 0 };
  showBulkPasteDialog.value = true;
  void nextTick(() => {
    const el = document.querySelector(
      `.bulk-paste-cell[data-row="0"][data-col="0"]`,
    ) as HTMLInputElement | null;
    el?.focus();
  });
};

const onBulkPasteCellFocus = (row: number, col: number) => {
  bulkPasteFocus.value = { row, col };
};

const onBulkPasteGridPaste = (event: ClipboardEvent) => {
  const text = event.clipboardData?.getData('text/plain');
  if (!text) return;
  event.preventDefault();

  let pasted = text
    .split(/\r?\n/)
    .map((line) => line.split('\t').map((cell) => cell.trim()))
    .filter((cols) => cols.some((cell) => cell !== ''));
  if (pasted.length === 0) return;
  if (pasted[0] && looksLikePasteHeader(pasted[0])) {
    pasted = pasted.slice(1);
  }
  if (pasted.length === 0) return;

  const startRow = bulkPasteFocus.value.row;
  const startCol = bulkPasteFocus.value.col;
  const rows = [...bulkPasteRows.value];

  pasted.forEach((cols, rOffset) => {
    const rowIdx = startRow + rOffset;
    while (rowIdx >= rows.length) {
      rows.push(emptyBulkPasteRow(rows.length));
    }
    const row = rows[rowIdx];
    if (!row) return;
    const colsKeys = bulkPasteGridColumns.value;
    cols.forEach((cell, cOffset) => {
      if (!cell.trim()) return;
      const colIdx = startCol + cOffset;
      const key = colsKeys[colIdx];
      if (!key) return;
      if (key === 'barcode') row.barcode = cell;
      else if (key === 'product_code') row.product_code = cell;
      else row[key] = cell;
    });
  });

  bulkPasteRows.value = rows;
};

const copyBulkPasteSectionNames = () => {
  const names = bulkPasteTargetItems.value
    .map((it) => (it.name || '').trim())
    .filter((name) => name.length > 0);
  if (names.length === 0) {
    $q.notify({
      type: 'warning',
      message: 'No product names in this section.',
      position: 'bottom',
    });
    return;
  }
  void copyToClipboard(names.join('\n')).then(() => {
    $q.notify({
      type: 'positive',
      message: `Copied ${names.length} product name${names.length === 1 ? '' : 's'}.`,
      position: 'bottom',
      timeout: 1500,
    });
  });
};

const applyBulkPaste = async () => {
  if (bulkPasteEffectiveSectionDbId.value == null) {
    $q.notify({
      type: 'warning',
      message: 'Choose a section before applying paste.',
      position: 'bottom',
    });
    return;
  }
  const items = bulkPasteTargetItems.value;
  const field = bulkPasteField.value;
  const updates: Array<{ id: number; payload: Record<string, any> }> = [];
  let count = 0;
  let skipped = 0;
  const usedIds = new Set<number>();

  const normalizeKey = (value: string | null | undefined) =>
    (value || '').trim().replace(/^['`]+/, '').replace(/\s+/g, '').toLowerCase();

  const normalizePasteNumber = (valueField: BulkPasteValueField, raw: string): number | null => {
    if (!raw.trim()) return null;
    const val = Number(raw.replace(/[^0-9.-]/g, ''));
    if (Number.isNaN(val)) return null;
    if (valueField === 'purchase_price') return Number(val.toFixed(2));
    if (valueField === 'ordered_quantity') return Math.max(1, Math.round(val));
    if (valueField === 'product_weight' || valueField === 'package_weight') {
      return Number(val.toFixed(3));
    }
    return val;
  };

  const itemCodes = (it: (typeof items)[number]) => {
    const raw = it.rawItem as { barcode?: string | null; product_code?: string | null } | undefined;
    return {
      barcode: normalizeKey(String(raw?.barcode ?? it.barcode ?? '')),
      product_code: normalizeKey(String(raw?.product_code ?? '')),
    };
  };

  const findMatches = (rowBarcode: string, rowCode: string) => {
    return items.filter((it) => {
      const codes = itemCodes(it);
      if (rowBarcode && rowCode) {
        return codes.barcode === rowBarcode && codes.product_code === rowCode;
      }
      if (rowBarcode) return codes.barcode === rowBarcode;
      if (rowCode) return codes.product_code === rowCode;
      return false;
    });
  };

  const rowHasPasteValues = (row: BulkPasteGridRow): boolean => {
    const fields =
      field === 'all' ? BULK_PASTE_VALUE_FIELDS : [field as BulkPasteValueField];
    return fields.some((f) => normalizePasteNumber(f, row[f]) !== null);
  };

  const buildPayloadFromRow = (row: BulkPasteGridRow): Partial<Record<BulkPasteValueField, number>> => {
    const payload: Partial<Record<BulkPasteValueField, number>> = {};
    const fields =
      field === 'all' ? BULK_PASTE_VALUE_FIELDS : [field as BulkPasteValueField];
    for (const f of fields) {
      const normalized = normalizePasteNumber(f, row[f]);
      if (normalized !== null) payload[f] = normalized;
    }
    return payload;
  };

  const pushUpdate = (
    targetItem: (typeof items)[number],
    payload: Partial<Record<BulkPasteValueField, number>>,
  ) => {
    if (usedIds.has(targetItem.id)) return false;
    const keys = Object.keys(payload) as BulkPasteValueField[];
    if (keys.length === 0) return false;
    usedIds.add(targetItem.id);
    for (const key of keys) {
      const normalized = payload[key]!;
      if (key === 'purchase_price') targetItem.price = normalized;
      if (key === 'ordered_quantity') targetItem.quantity = normalized;
      onCellDirectInput(targetItem, key, normalized);
      if (targetItem.rawItem) {
        targetItem.rawItem[key] = normalized;
      }
    }
    const itemId = targetItem.rawItem?.id || targetItem.id;
    if (itemId) {
      updates.push({ id: itemId, payload: { ...payload } });
    }
    count++;
    return true;
  };

  const dataRows = bulkPasteRows.value.filter((row) => rowHasPasteValues(row));
  const pasteHasKeys = dataRows.some(
    (row) => normalizeKey(row.barcode) || normalizeKey(row.product_code),
  );

  if (pasteHasKeys) {
    for (const row of dataRows) {
      const payload = buildPayloadFromRow(row);
      if (Object.keys(payload).length === 0) continue;
      const barcode = normalizeKey(row.barcode);
      const productCode = normalizeKey(row.product_code);
      if (!barcode && !productCode) {
        skipped++;
        continue;
      }
      const hits = findMatches(barcode, productCode).filter((it) => !usedIds.has(it.id));
      if (hits.length !== 1) {
        skipped++;
        continue;
      }
      if (!pushUpdate(hits[0]!, payload)) skipped++;
    }
  } else {
    let startIndex = 0;
    if (bulkPasteStartItem.value) {
      const foundIdx = items.findIndex((it) => it.id === bulkPasteStartItem.value.id);
      if (foundIdx !== -1) startIndex = foundIdx;
    }
    dataRows.forEach((row, i) => {
      const payload = buildPayloadFromRow(row);
      const targetItem = items[startIndex + i];
      if (!targetItem || Object.keys(payload).length === 0) {
        skipped++;
        return;
      }
      if (!pushUpdate(targetItem, payload)) skipped++;
    });
  }

  try {
    if (updates.length > 0 && shipmentId && !isNaN(shipmentId)) {
      bulkPasteSaving.value = true;
      try {
        await shipmentStore.updateShipmentItemsBulk(shipmentId, updates);
        $q.notify({
          message: `Successfully pasted and saved ${count} line update(s)${
            skipped ? ` (${skipped} unmatched)` : ''
          }`,
          color: 'positive',
          icon: 'ph ph-check-circle',
          position: 'bottom',
          timeout: 1500,
        });
      } catch (err: unknown) {
        console.error('Failed to bulk save pasted values to server:', err);
        $q.notify({
          message: `Pasted ${count} value(s) locally. Failed to save to server: ${(err as Error)?.message || 'error'}`,
          color: 'warning',
          icon: 'ph ph-warning-circle',
          position: 'bottom',
          timeout: 2500,
        });
      } finally {
        bulkPasteSaving.value = false;
      }
    } else if (skipped > 0) {
      $q.notify({
        message: `No rows updated (${skipped} unmatched)`,
        color: 'warning',
        icon: 'ph ph-warning-circle',
        position: 'bottom',
        timeout: 2000,
      });
    } else {
      $q.notify({
        message: `Pasted ${count} line update(s)`,
        color: 'positive',
        icon: 'ph ph-clipboard-text',
        position: 'bottom',
        timeout: 1500,
      });
    }
  } finally {
    bulkPasteSaving.value = false;
    showBulkPasteDialog.value = false;
  }
};

const triggerAddItems = () => {
  const activeSection = sheets.value.find((s) => s.id === activeSheetId.value);
  const activeSectionDbId = activeSection?.dbId ?? null;
  if (shipmentId && !isNaN(shipmentId)) {
    actions.openAddItems(activeSectionDbId);
  }
};

const authStore = useAuthStore();
const vendorStore = useVendorStore();
const cargoCompanyStore = useCargoCompanyStore();
const currentTenantId = computed(() => authStore.tenantId ?? null);

const cargoOptions = computed(() => cargoCompanyStore.selectOptions);

const vendorOptions = computed(() =>
  vendorStore.items.map((v) => ({
    label: v.is_default ? `${v.name} (default)` : v.name,
    value: v.id,
  })),
);

const selectedItemIds = ref<number[]>([]);

const toggleRowSelection = (id: number, selected: boolean) => {
  if (selected) {
    if (!selectedItemIds.value.includes(id)) selectedItemIds.value.push(id);
  } else {
    selectedItemIds.value = selectedItemIds.value.filter((i) => i !== id);
  }
};

// Section / Vendor lookup helpers
const getSectionTitle = (sectionId?: number | null) => {
  if (!sectionId) return 'Main Order';
  const found = shipmentStore.currentShipmentSections.find((s) => s.id === sectionId);
  return found?.title || `Section #${sectionId}`;
};

const getSectionVendor = (sectionId?: number | null) => {
  if (!sectionId) {
    const primaryVendorId = shipmentStore.currentShipment?.vendor_id;
    if (primaryVendorId) {
      const v = vendorStore.items.find((v) => v.id === primaryVendorId);
      if (v) return v.name;
    }
    return 'Primary Vendor';
  }
  const found = shipmentStore.currentShipmentSections.find((s) => s.id === sectionId);
  return found?.vendor?.name || 'Primary Vendor';
};

const isFirstItemOfSection = (item: any, index: number) => {
  if (activeSheetId.value !== 'sheet_all') return false;
  if (!shipmentStore.currentShipmentSections || shipmentStore.currentShipmentSections.length <= 1) return false;
  if (index === 0) return true;
  const prevItem = displayedItems.value[index - 1];
  return (prevItem as any)?.sectionId !== item.sectionId;
};

const getSectionItemCount = (sectionId?: number | null) => {
  const items = shipmentStore.currentShipmentItems || [];
  return items.filter((it) => (it.section_id ?? null) === (sectionId ?? null)).length;
};

const getSectionTotalQty = (sectionId?: number | null) => {
  const items = shipmentStore.currentShipmentItems || [];
  return items
    .filter((it) => (it.section_id ?? null) === (sectionId ?? null))
    .reduce((sum, it) => sum + (Number(it.ordered_quantity) || 0), 0);
};

const getSectionTotalPurchase = (sectionId?: number | null) => {
  const items = shipmentStore.currentShipmentItems || [];
  return items
    .filter((it) => (it.section_id ?? null) === (sectionId ?? null))
    .reduce((sum, it) => sum + (Number(it.purchase_price) || 0) * (Number(it.ordered_quantity) || 0), 0);
};

const resolveLineUnitCostBdt = (
  item: GlobalShipmentItem,
  allItems: GlobalShipmentItem[],
): number => {
  const shipment = shipmentStore.currentShipment;
  if (!shipment) {
    return Number(item.purchase_price) || 0;
  }

  if (!isShipmentCostsLocked(shipment)) {
    const forCosting = costingShipmentForPreview(
      shipment,
      shipmentStore.currentCostEntries,
      shipmentStore.settingsFinanceCachedApFx,
      allItems,
    );
    return calculateLineLandedCostBdt(item, forCosting, allItems);
  }

  const stamped = item.landed_cost_bdt;
  if (stamped != null && Number.isFinite(Number(stamped))) {
    return Number(stamped);
  }

  const forCosting = costingShipmentForPreview(
    shipment,
    shipmentStore.currentCostEntries,
    shipmentStore.settingsFinanceCachedApFx,
    allItems,
  );
  return calculateLineLandedCostBdt(item, forCosting, allItems);
};

// Dynamic table rows
const displayedItems = computed(() => {
  const storeItems = shipmentStore.currentShipmentItems;
  const costEntries = shipmentStore.currentCostEntries;
  const shipment = shipmentStore.currentShipment;
  const cargoWeightKg =
    shipment?.total_weight_kg ?? shipment?.received_weight ?? null;
  const costsLocked = isShipmentCostsLocked(shipment);
  void costEntries;
  void cargoWeightKg;
  if (storeItems && storeItems.length > 0) {
    const activeSection = sheets.value.find((s) => s.id === activeSheetId.value);
    const activeSectionDbId = activeSection?.dbId;

    const firstSectionDbId = shipmentStore.currentShipmentSections?.[0]?.id ?? null;

    let filtered = storeItems;
    if (activeSectionDbId != null) {
      filtered = storeItems.filter(
        (it) => it.section_id === activeSectionDbId || (it.section_id == null && activeSectionDbId === firstSectionDbId),
      );
    }

    return filtered.map((item, idx) => {
      const pPrice = Number(item.purchase_price) || 0;
      const oQty = Number(item.ordered_quantity) || 0;
      const unitCost = resolveLineUnitCostBdt(item, storeItems);
      const forCostingTooltip =
        shipment != null
          ? costingShipmentForPreview(
              shipment,
              costEntries,
              shipmentStore.settingsFinanceCachedApFx,
              storeItems,
            )
          : null;
      const unitCostTooltip =
        forCostingTooltip != null
          ? formatLineLandedCostTooltip(
              calculateLineLandedCostBreakdown(item, forCostingTooltip, storeItems),
              currentPurchaseCurrencySymbol.value,
              currentCostCurrencySymbol.value,
              {
                quantity: oQty,
                productName: item.name,
                unitKg:
                  ((Number(item.product_weight) || 0) + (Number(item.package_weight) || 0)) / 1000,
                freightBdtPerKg: forCostingTooltip.freight_bdt_per_kg ?? null,
              },
            )
          : null;
      const totalCost = unitCost * oQty;
      const vendorName = getSectionVendor(item.section_id);
      const vendorInitials = vendorName
        .split(' ')
        .map((w) => w[0])
        .join('')
        .slice(0, 2)
        .toUpperCase();

      return {
        id: item.id || idx + 1,
        sl: idx + 1,
        sort_order: item.sort_order ?? idx + 1,
        selected: selectedItemIds.value.includes(item.id),
        name: item.name || 'Unnamed Product',
        code: item.product_code || item.barcode || `ITEM-${item.id}`,
        style_code: item.style_code,
        sku: item.sku,
        barcode: item.barcode,
        product_code: item.product_code,
        product_id: item.product_id,
        purchase_price: item.purchase_price,
        ordered_quantity: oQty,
        received_quantity: item.received_quantity ?? null,
        product_weight: item.product_weight,
        package_weight: item.package_weight,
        landed_cost_bdt: costsLocked ? (item.landed_cost_bdt ?? unitCost) : unitCost,
        category: getSectionTitle(item.section_id),
        sectionId: item.section_id ?? null,
        vendor: vendorName,
        vendorInitials: vendorInitials || 'PV',
        quantity: oQty,
        price: pPrice,
        cost: totalCost,
        unitCost,
        unitCostTooltip,
        image_url: item.image_url,
        image: item.image_url || null,
        rawItem: item,
      };
    });
  }

  return [];
});

const batchCodeItemsQuery = useBatchCodeItemsByShipmentQuery(shipmentId, {
  workspaceHydratedShipmentId: computed(() => shipmentStore.workspaceHydratedShipmentId),
});

const batchCodeItemsForShipment = computed(() => {
  if (shipmentStore.workspaceHydratedShipmentId === shipmentId) {
    return shipmentStore.currentBatchCodeItems;
  }
  return batchCodeItemsQuery.data.value ?? [];
});

const emptyBatchSummary: BatchCodeLineSummary = {
  compactLabel: '—',
  summaryLabel: '—',
  subLabel: null,
  lineCount: 0,
  toneClass: 'text-grey-5',
};

const queryClient = useQueryClient();
const tenantStore = useTenantStore();
const createBatchListMutation = useCreateBatchCodeListMutation();

type BatchDialogLine = {
  name: string;
  barcode?: string | null;
  product_code?: string | null;
};

const batchCodeDialogOpen = ref(false);
const batchCodeDialogProductName = ref('');
const batchCodeDialogLine = ref<BatchDialogLine | null>(null);
const batchCodeDialogAdding = ref(false);
const batchCodeDialogTogglingId = ref<number | null>(null);

const shipmentLineHasBatchCodes = (item: { barcode?: string | null; product_code?: string | null }) =>
  Boolean(item.barcode?.trim() || item.product_code?.trim());

const batchCodeDialogRows = computed<BatchCodeMatchTableRow[]>(() => {
  if (!batchCodeDialogLine.value) return [];
  const matches = matchBatchItemsForShipmentLine(
    batchCodeDialogLine.value,
    batchCodeItemsForShipment.value,
  );
  return batchMatchTableRows(matches);
});

const batchCodeDialogCanAdd = computed(
  () => batchCodeDialogLine.value !== null && shipmentLineHasBatchCodes(batchCodeDialogLine.value),
);

const resolveBatchParentTenantId = (): number => {
  const tenantId = authStore.tenantId;
  if (!tenantId) throw new Error('No tenant found');
  return tenantId;
};

const extraOutcomesByItemId = ref<Record<number, ShipmentItemOutcome[]>>({});
const addingExtraItemId = ref<number | null>(null);

const extraOutcomesForItem = (itemId: number) =>
  (extraOutcomesByItemId.value[itemId] ?? []).filter((row) => row.reason !== 'ordered');

const shipmentVendorCredits = ref<ShipmentOutcomeVendorCredit[]>([]);

const loadShipmentVendorCredits = async () => {
  if (!shipmentId || Number.isNaN(shipmentId)) {
    shipmentVendorCredits.value = [];
    return;
  }
  try {
    shipmentVendorCredits.value = await globalShipmentRepository.listShipmentOutcomeVendorCredits(
      shipmentId,
    );
  } catch {
    shipmentVendorCredits.value = [];
  }
};

const vendorCreditsForItem = (itemId: number) =>
  shipmentVendorCredits.value.filter((row) => row.shipment_item_id === itemId);

const showOutcomeColumns = computed(
  () =>
    Object.values(extraOutcomesByItemId.value).some((rows) =>
      rows.some((row) => row.reason !== 'ordered'),
    ) || shipmentVendorCredits.value.length > 0,
);

const showLineActionsColumn = computed(
  () => (canAddSplit.value || isShipmentReceived.value) && !showOutcomeColumns.value,
);

const allShipmentOutcomesFlat = computed(() =>
  Object.values(extraOutcomesByItemId.value).flat(),
);

const showLandSplitLineHints = computed(() => {
  const status = shipmentStore.currentShipment?.status;
  return status === 'in_transit';
});

const landSplitIssueByItemId = computed(() => {
  const issues = findLandSplitQtyMismatches(
    shipmentStore.currentShipmentItems,
    allShipmentOutcomesFlat.value,
  );
  return new Map(issues.map((issue) => [issue.itemId, issue]));
});

const landSplitReceiveBlockCount = computed(() =>
  showLandSplitLineHints.value ? landSplitIssueByItemId.value.size : 0,
);

const landSplitAttentionForItem = (itemId: number): string | null => {
  if (!showLandSplitLineHints.value) return null;
  const issue = landSplitIssueByItemId.value.get(itemId);
  return issue ? describeLandSplitIssueShort(issue) : null;
};

const bulkApplyingLandSplits = ref(false);

const groupOutcomesByItemId = (rows: ShipmentItemOutcome[]) => {
  const next: Record<number, ShipmentItemOutcome[]> = {};
  for (const row of rows) {
    (next[row.shipment_item_id] ??= []).push(row);
  }
  return next;
};

const mergeOutcomeRows = (rows: ShipmentItemOutcome[]) => {
  if (rows.length === 0) return;
  const next = { ...extraOutcomesByItemId.value };
  for (const row of rows) {
    const existing = next[row.shipment_item_id] ?? [];
    if (existing.some((r) => r.id === row.id)) continue;
    (next[row.shipment_item_id] ??= []).push(row);
  }
  extraOutcomesByItemId.value = next;
};

const hydrateWorkspaceFromStore = () => {
  if (shipmentStore.workspaceHydratedShipmentId !== shipmentId || Number.isNaN(shipmentId)) return;
  extraOutcomesByItemId.value = groupOutcomesByItemId(shipmentStore.currentShipmentItemOutcomes);
  shipmentVendorCredits.value = [...shipmentStore.currentShipmentVendorCredits];
  queryClient.setQueryData(
    procurementStockQueryKeys.batchCodeItemsByShipment(shipmentId),
    shipmentStore.currentBatchCodeItems,
  );
};

const patchOrderedOutcomeRow = (outcome: ShipmentItemOutcome) => {
  const next = { ...extraOutcomesByItemId.value };
  const rows = [...(next[outcome.shipment_item_id] ?? [])];
  const idx = rows.findIndex((r) => r.reason === 'ordered');
  if (idx >= 0) {
    rows[idx] = outcome;
  } else {
    rows.push(outcome);
  }
  next[outcome.shipment_item_id] = rows;
  extraOutcomesByItemId.value = next;
};

const reloadShipmentItemOutcomes = async () => {
  const ids = shipmentStore.currentShipmentItems.map((i) => i.id);
  if (ids.length === 0) {
    extraOutcomesByItemId.value = {};
    return;
  }
  const rows = await globalShipmentRepository.listShipmentItemOutcomes(ids);
  const map: Record<number, ShipmentItemOutcome[]> = {};
  for (const row of rows) {
    (map[row.shipment_item_id] ??= []).push(row);
  }
  extraOutcomesByItemId.value = map;
};

const bulkApplySellableLandSplits = async () => {
  if (!canEditSplits.value) return;
  const issues = Array.from(landSplitIssueByItemId.value.values());
  if (issues.length === 0) return;

  const fillable = issues.filter((issue) => issue.orderedQty > issue.splitQty);
  const skippedOver = issues.length - fillable.length;
  if (fillable.length === 0) {
    showWarningNotification(
      'These lines are over-split. Reduce quantities on the line before receive.',
    );
    return;
  }

  const confirmed = await requestConfirmation(
    `Add sellable splits for ${fillable.length} product${fillable.length === 1 ? '' : 's'} (full ordered qty where none yet, or the remaining qty where partially split). You can edit splits after.`,
    'Fill sellable land splits',
    'Fill splits',
  );
  if (!confirmed) return;

  const itemsById = new Map(shipmentStore.currentShipmentItems.map((item) => [item.id, item]));
  const tenantId = resolveBatchParentTenantId();
  const fullQtyItems: Array<{
    id: number;
    ordered_quantity: number;
    purchase_price: number;
    landed_cost_bdt?: number | null;
  }> = [];
  const gapRows: Array<{
    tenant_id: number;
    shipment_item_id: number;
    quantity: number;
    kind: 'sellable';
    reason: 'general';
    purchase_price: number;
    cost: number | null;
  }> = [];

  for (const issue of fillable) {
    const item = itemsById.get(issue.itemId);
    if (!item) continue;
    const gap = issue.orderedQty - issue.splitQty;
    const purchasePrice = Number(item.purchase_price) || 0;
    const cost = preferLiveUnitCost.value
      ? resolveLineUnitCostBdt(item, shipmentStore.currentShipmentItems)
      : (item.landed_cost_bdt ?? resolveLineUnitCostBdt(item, shipmentStore.currentShipmentItems));

    if (issue.splitQty === 0) {
      fullQtyItems.push({
        id: item.id,
        ordered_quantity: issue.orderedQty,
        purchase_price: purchasePrice,
        landed_cost_bdt: cost,
      });
      continue;
    }

    gapRows.push({
      tenant_id: tenantId,
      shipment_item_id: item.id,
      quantity: gap,
      kind: 'sellable',
      reason: 'general',
      purchase_price: purchasePrice,
      cost: cost ?? null,
    });
  }

  bulkApplyingLandSplits.value = true;
  try {
    const createdFull = fullQtyItems.length
      ? await globalShipmentRepository.ensureReceivedGeneralOutcomes(tenantId, fullQtyItems)
      : [];
    const createdGaps = gapRows.length
      ? await globalShipmentRepository.createShipmentItemOutcomesBulk(gapRows)
      : [];
    await reloadShipmentItemOutcomes();
    const added = createdFull.length + createdGaps.length;
    if (added === 0) {
      showWarningNotification('No new splits were added. Refresh the page or adjust lines manually.');
    } else {
      let msg = `Added ${added} sellable split${added === 1 ? '' : 's'}. Review and adjust if needed.`;
      if (skippedOver > 0) {
        msg += ` ${skippedOver} over-split line${skippedOver === 1 ? '' : 's'} skipped.`;
      }
      showSuccessNotification(msg);
    }
  } catch (err) {
    showErrorNotification((err as Error).message || 'Could not fill land splits');
  } finally {
    bulkApplyingLandSplits.value = false;
  }
};

watch(
  () => shipmentStore.workspaceHydratedShipmentId,
  () => {
    hydrateWorkspaceFromStore();
  },
  { immediate: true },
);

watch(
  () => shipmentStore.currentShipmentItems.map((i) => i.id).join(','),
  async (key, prevKey) => {
    const ids = key ? key.split(',').map(Number) : [];
    if (ids.length === 0) {
      extraOutcomesByItemId.value = {};
      return;
    }
    if (
      !prevKey &&
      shipmentStore.workspaceHydratedShipmentId === shipmentId &&
      !Number.isNaN(shipmentId)
    ) {
      hydrateWorkspaceFromStore();
      return;
    }
    try {
      const prevIds = prevKey ? prevKey.split(',').map(Number).filter(Boolean) : [];
      const addedIds = prevKey ? ids.filter((id) => !prevIds.includes(id)) : [];
      if (addedIds.length > 0) {
        const seeded: ShipmentItemOutcome[] = [];
        const needFetch: number[] = [];
        for (const id of addedIds) {
          const seed = shipmentStore.takeOrderedOutcomeSeed(id);
          if (seed) seeded.push(seed);
          else needFetch.push(id);
        }
        mergeOutcomeRows(seeded);
        if (needFetch.length > 0) {
          const rows = await globalShipmentRepository.listShipmentItemOutcomes(needFetch);
          mergeOutcomeRows(rows);
        }
        return;
      }
      await reloadShipmentItemOutcomes();
    } catch (err) {
      extraOutcomesByItemId.value = {};
      console.error(err);
    }
  },
  { immediate: true },
);

const outcomeOnHandById = ref<Record<number, number>>({});
const lineStockOnHandByItemId = ref<Record<number, number>>({});

const refreshOutcomeOnHand = async () => {
  if (!isShipmentReceived.value) {
    outcomeOnHandById.value = {};
    lineStockOnHandByItemId.value = {};
    return;
  }
  const ids = shipmentStore.currentShipmentItems.map((i) => i.id);
  try {
    const snapshot = await globalShipmentRepository.sumOutcomeOnHandByShipmentItemIds(ids);
    outcomeOnHandById.value = snapshot.byOutcomeId;
    lineStockOnHandByItemId.value = snapshot.byShipmentItemId;
  } catch (err) {
    outcomeOnHandById.value = {};
    lineStockOnHandByItemId.value = {};
    console.error(err);
  }
};

const onHandForOutcome = (itemId: number, outcomeId: number, outcomeQty: number) => {
  const direct = outcomeOnHandById.value[outcomeId] ?? 0;
  if (direct > 0) return direct;
  const lineTotal = lineStockOnHandByItemId.value[itemId] ?? 0;
  if (lineTotal <= 0) return 0;
  const sellableExtras = extraOutcomesForItem(itemId).filter((r) => r.kind === 'sellable');
  if (sellableExtras.length === 1 && sellableExtras[0]?.id === outcomeId) {
    return lineTotal;
  }
  return direct;
};

watch(
  () =>
    [
      shipmentStore.currentShipmentItems.map((i) => i.id).join(','),
      isShipmentReceived.value,
      shipmentStore.currentShipment?.stock_ready,
    ] as const,
  () => {
    void refreshOutcomeOnHand();
  },
  { immediate: true },
);

const canDeleteVendorCredit = computed(
  () => isShipmentReceived.value && canEditLineCostFields.value,
);

const canShowVendorDiscountForItem = (itemId: number) => {
  if (!canDeleteVendorCredit.value) return false;
  return extraOutcomesForItem(itemId).some(
    (row) => row.kind === 'sellable' && Number(row.quantity) > 0,
  );
};

const vendorDiscountDialogOpen = ref(false);
const vendorDiscountDialogRef = ref<InstanceType<typeof ShipmentVendorDiscountDialog> | null>(null);
const vendorDiscountLine = ref<GlobalShipmentItem | null>(null);
const vendorDiscountSubmitting = ref(false);

const vendorDiscountLineLabel = computed(() => {
  const line = vendorDiscountLine.value;
  if (!line) return '';
  const name = (line as { product_name?: string; name?: string }).product_name
    ?? (line as { name?: string }).name;
  return name ? String(name) : `Line #${line.id}`;
});

const vendorDiscountExtras = computed(() => {
  const line = vendorDiscountLine.value;
  if (!line) return [];
  return extraOutcomesForItem(line.id);
});

const openVendorDiscount = (item: Record<string, unknown>) => {
  vendorDiscountLine.value = item as unknown as GlobalShipmentItem;
  vendorDiscountDialogOpen.value = true;
};

const reloadExtrasForItems = async (itemIds: number[]) => {
  if (itemIds.length === 0) return;
  const rows = await globalShipmentRepository.listShipmentItemOutcomes(itemIds);
  const next = { ...extraOutcomesByItemId.value };
  for (const id of itemIds) {
    next[id] = rows.filter((r) => r.shipment_item_id === id);
  }
  extraOutcomesByItemId.value = next;
};

const onVendorDiscountSubmit = async (payload: {
  sourceOutcomeId: number;
  quantity: number;
  newPurchasePrice: number;
}) => {
  vendorDiscountSubmitting.value = true;
  try {
    const result = await globalShipmentRepository.applyShipmentOutcomeVendorDiscount(
      shipmentId,
      payload.sourceOutcomeId,
      payload.quantity,
      payload.newPurchasePrice,
    );
    await vendorDiscountDialogRef.value?.loadCredits?.();
    await loadShipmentVendorCredits();
    const cnPart = result.credit_note_no
      ? ` Added to ${result.credit_note_no} (${result.credit_note_status ?? 'draft'}).`
      : '';
    showSuccessNotification(
      `Vendor credit recorded (${currentPurchaseCurrencySymbol.value}${Number(result.credit_amount).toFixed(2)}).${cnPart}`,
    );
  } catch (err) {
    showErrorNotification((err as Error).message || 'Could not apply vendor discount');
  } finally {
    vendorDiscountSubmitting.value = false;
  }
};

const addExtraOutcome = async (item: Record<string, unknown>) => {
  const id = Number(item.id);
  if (!Number.isFinite(id)) return;
  addingExtraItemId.value = id;
  try {
    const created = await globalShipmentRepository.createShipmentItemOutcome({
      tenant_id: resolveBatchParentTenantId(),
      shipment_item_id: id,
      quantity: 0,
      kind: 'sellable',
      reason: 'general',
      purchase_price: Number(item.purchase_price) || 0,
      cost: (
        preferLiveUnitCost.value
          ? (item.unitCost ?? item.landed_cost_bdt)
          : (item.landed_cost_bdt ?? item.unitCost)
      ) as number | null,
    });
    extraOutcomesByItemId.value = {
      ...extraOutcomesByItemId.value,
      [id]: [...(extraOutcomesByItemId.value[id] ?? []), created],
    };
  } catch (err) {
    showErrorNotification((err as Error).message || 'Could not add price');
  } finally {
    addingExtraItemId.value = null;
  }
};

const updateExtraOutcome = async (id: number, patch: Partial<ShipmentItemOutcome>) => {
  const isPriceOnlyPatch = Object.keys(patch).every(
    (k) => k === 'purchase_price' || k === 'cost',
  );
  const canEdit = canEditSplits.value || (isPriceOnlyPatch && canEditShipmentOrderLineFields.value);
  if (!canEdit) {
    showErrorNotification(
      isShipmentReceived.value
        ? 'Splits are locked after receive. Use Record vendor credit for vendor price agreements.'
        : 'Splits cannot be edited right now.',
    );
    return;
  }
  try {
    const updated = await globalShipmentRepository.updateShipmentItemOutcome(id, patch, {
      shipmentId,
    });
    const list = extraOutcomesByItemId.value[updated.shipment_item_id] ?? [];
    extraOutcomesByItemId.value = {
      ...extraOutcomesByItemId.value,
      [updated.shipment_item_id]: list.map((row) => (row.id === updated.id ? updated : row)),
    };
  } catch (err) {
    showErrorNotification((err as Error).message || 'Could not update price');
  }
};

const deleteVendorCredit = async (id: number) => {
  if (!canDeleteVendorCredit.value) {
    showErrorNotification('Vendor credits cannot be removed in this state.');
    return;
  }
  const confirmed = await requestConfirmation(
    'Remove this vendor credit record? Land splits and stock stay unchanged.',
    'Remove vendor credit',
    'Remove',
  );
  if (!confirmed) return;
  try {
    await globalShipmentRepository.deleteShipmentOutcomeVendorCredit(id);
    await loadShipmentVendorCredits();
    await vendorDiscountDialogRef.value?.loadCredits?.();
    showSuccessNotification('Vendor credit removed.');
  } catch (err) {
    showErrorNotification((err as Error).message || 'Could not remove vendor credit');
  } finally {
    vendorDiscountDialogRef.value?.clearDeleting?.();
  }
};

const deleteExtraOutcome = async (id: number) => {
  if (!canEditSplits.value) {
    showErrorNotification('Splits cannot be removed after receive.');
    return;
  }
  try {
    await globalShipmentRepository.deleteShipmentItemOutcome(id);
    const next: Record<number, ShipmentItemOutcome[]> = {};
    for (const [itemId, rows] of Object.entries(extraOutcomesByItemId.value)) {
      next[Number(itemId)] = rows.filter((row) => row.id !== id);
    }
    extraOutcomesByItemId.value = next;
  } catch (err) {
    showErrorNotification((err as Error).message || 'Could not remove price');
  }
};

const ensureBatchCodeListForShipment = async (): Promise<number> => {
  const existing = await batchCodeRepository.getByShipmentId(shipmentId);
  if (existing) return existing.id;

  const tenantId = resolveBatchParentTenantId();
  const shipment = shipmentStore.currentShipment;
  if (!shipment) throw new Error('Shipment not found');

  const created = await createBatchListMutation.mutateAsync({
    tenantId,
    payload: {
      tenant_id: tenantId,
      shipment_id: shipmentId,
    },
    relations: {
      shipment: {
        id: shipment.id,
        name: shipment.name,
        tenant_shipment_id: shipment.tenant_shipment_id ?? null,
      },
    },
  });
  return created.id;
};

const patchBatchItemsByShipment = (updater: (items: BatchCodeItem[]) => BatchCodeItem[]) => {
  const key = procurementStockQueryKeys.batchCodeItemsByShipment(shipmentId);
  queryClient.setQueryData<BatchCodeItem[]>(key, (old) => updater(old ?? []));
  if (shipmentStore.workspaceHydratedShipmentId === shipmentId) {
    shipmentStore.currentBatchCodeItems = updater(shipmentStore.currentBatchCodeItems);
  }
};

const patchBatchItemInListCache = (updated: BatchCodeItem) => {
  const listItemsKey = procurementStockQueryKeys.batchCodeItems(updated.list_id);
  queryClient.setQueryData<BatchCodeItem[]>(listItemsKey, (old) =>
    old ? old.map((row) => (row.id === updated.id ? updated : row)) : old,
  );
};

const onToggleBatchArrivedFromDialog = async (itemId: number, value: boolean) => {
  const current = batchCodeItemsForShipment.value.find((row) => row.id === itemId);
  if (!current || current.is_arrived === value || batchCodeDialogTogglingId.value !== null) return;

  batchCodeDialogTogglingId.value = itemId;
  try {
    const updated = await batchCodeRepository.updateItem(itemId, { is_arrived: value });
    patchBatchItemsByShipment((items) =>
      items.map((row) => (row.id === updated.id ? updated : row)),
    );
    patchBatchItemInListCache(updated);
  } catch (error: unknown) {
    showErrorNotification((error as Error).message || 'Failed to update arrived.');
  } finally {
    batchCodeDialogTogglingId.value = null;
  }
};

const onAddBatchFromDialog = async (payload: { batch_id: string; expire_date: string }) => {
  const line = batchCodeDialogLine.value;
  if (!line || batchCodeDialogAdding.value) return;

  batchCodeDialogAdding.value = true;
  try {
    const listId = await ensureBatchCodeListForShipment();
    const expireIso = payload.expire_date ? toIsoDate(payload.expire_date) : null;

    const created = await batchCodeRepository.createItem({
      list_id: listId,
      barcode: line.barcode?.trim() || null,
      product_code: line.product_code?.trim() || null,
      batch_id: payload.batch_id.trim() || null,
      manufacturing_date: null,
      expire_date: expireIso,
      is_arrived: true,
    });

    patchBatchItemsByShipment((items) => [...items, created]);
    queryClient.setQueryData<BatchCodeItem[]>(procurementStockQueryKeys.batchCodeItems(listId), (old) => [
      ...(old ?? []),
      created,
    ]);

    showSuccessNotification('Batch line added.');
  } catch (error: unknown) {
    showErrorNotification((error as Error).message || 'Failed to add batch line.');
  } finally {
    batchCodeDialogAdding.value = false;
  }
};

const openBatchCodeDialog = (item: Record<string, unknown>) => {
  const name = typeof item.name === 'string' ? item.name : '';
  if (!shipmentLineHasBatchCodes(item)) return;
  batchCodeDialogLine.value = {
    name,
    barcode: (item.barcode as string | null | undefined) ?? null,
    product_code: (item.product_code as string | null | undefined) ?? null,
  };
  batchCodeDialogProductName.value = name;
  batchCodeDialogOpen.value = true;
};

const batchSummaryByItemId = computed(() =>
  buildBatchSummaryMapForLines(displayedItems.value, batchCodeItemsForShipment.value),
);

const batchSummaryForItem = (item: { id: number }) =>
  batchSummaryByItemId.value.get(item.id) ?? emptyBatchSummary;

const allSelected = computed({
  get: () => displayedItems.value.length > 0 && displayedItems.value.every((i) => i.selected),
  set: (val: boolean) => {
    if (val) {
      selectedItemIds.value = displayedItems.value.map((i) => i.id);
    } else {
      selectedItemIds.value = [];
    }
  },
});

// Cell Draft Values & Direct Edit Handlers
const cellDraftValues = reactive<Record<number, Record<string, string | number | null>>>({});

const getCellDraftValue = (item: any, field: string) => {
  if (cellDraftValues[item.id]?.[field] !== undefined) {
    return cellDraftValues[item.id][field];
  }
  return item[field];
};

const onCellDirectInput = (item: any, field: string, val: string | number | null) => {
  if (!cellDraftValues[item.id]) {
    cellDraftValues[item.id] = {};
  }
  cellDraftValues[item.id][field] = val;
};

const ORDER_LINE_FIELDS = new Set([
  'purchase_price',
  'ordered_quantity',
  'product_weight',
  'package_weight',
]);

const onCellDirectBlur = async (item: any, field: string) => {
  if (field === 'ordered_quantity' && !canEditLineStructure.value) return;
  if (ORDER_LINE_FIELDS.has(field) && !canEditShipmentOrderLineFields.value) return;
  if (!cellDraftValues[item.id] || cellDraftValues[item.id][field] === undefined) return;
  const draftVal = cellDraftValues[item.id][field];
  delete cellDraftValues[item.id][field];

  let parsedVal: number | null = null;
  if (draftVal !== null && draftVal !== '' && draftVal !== undefined) {
    const num = Number(draftVal);
    if (!isNaN(num)) {
      parsedVal = num;
    }
  }

  const rawOriginal = item.rawItem ? item.rawItem[field] : item[field];
  const currentNum = rawOriginal != null ? Number(rawOriginal) : null;
  if (parsedVal === currentNum) return;

  if (field === 'ordered_quantity' && parsedVal !== null && parsedVal < 1) {
    $q.notify({
      type: 'warning',
      message: 'Quantity must be at least 1',
      position: 'bottom',
    });
    return;
  }

  try {
    const payload: Record<string, unknown> = {
      [field]: parsedVal,
    };
    await shipmentStore.updateShipmentItem(item.id, payload as any);
    const seeded = shipmentStore.takeOrderedOutcomeSeed(item.id);
    if (seeded) {
      patchOrderedOutcomeRow(seeded);
    }
    $q.notify({
      type: 'positive',
      message: 'Updated item',
      position: 'bottom',
      timeout: 1000,
    });
  } catch (err: unknown) {
    console.error(`Failed to update ${field}:`, err);
    $q.notify({
      type: 'negative',
      message: (err as Error)?.message || `Failed to update ${field}`,
      position: 'bottom',
    });
  }
};

const onSlInputChange = async (item: any, newSlValue: any) => {
  const currentIndex = displayedItems.value.findIndex((it) => it.id === item.id);
  if (currentIndex === -1) return;
  const targetPos = parseInt(String(newSlValue), 10);
  const items = displayedItems.value || [];
  if (isNaN(targetPos) || targetPos < 1 || targetPos > items.length) return;
  const targetIndex = targetPos - 1;
  if (targetIndex === currentIndex) return;

  const fullItems = [...(shipmentStore.currentShipmentItems || [])];
  const currentItem = items[currentIndex];
  if (!currentItem) return;

  const fullCurrentIndex = fullItems.findIndex((it) => it.id === currentItem.id);
  if (fullCurrentIndex === -1) return;

  const [removed] = fullItems.splice(fullCurrentIndex, 1);

  const targetItem = items[targetIndex];
  let fullTargetIndex = fullItems.findIndex((it) => it.id === targetItem.id);
  if (fullTargetIndex === -1) {
    fullTargetIndex = targetIndex;
  } else if (targetIndex > currentIndex) {
    fullTargetIndex += 1;
  }

  fullItems.splice(fullTargetIndex, 0, removed);

  if (shipmentId && !isNaN(shipmentId)) {
    const itemsOrder = fullItems.map((it, idx) => ({
      id: it.id,
      sort_order: idx * 10,
    }));
    try {
      await shipmentStore.reorderShipmentItems(shipmentId, itemsOrder);
      $q.notify({
        message: `Moved item to position #${targetPos}`,
        color: 'positive',
        icon: 'ph ph-arrows-down-up',
        position: 'bottom',
        timeout: 1000,
      });
    } catch (err: unknown) {
      console.error('Failed to reorder items', err);
      $q.notify({
        message: 'Failed to reorder item',
        color: 'negative',
        icon: 'ph ph-warning-circle',
        position: 'bottom',
      });
    }
  }
};

const editSingleSelectedItem = () => {
  if (selectedItemIds.value.length !== 1) return;
  const targetId = selectedItemIds.value[0];
  const item = (shipmentStore.currentShipmentItems ?? []).find((it) => it.id === targetId);
  if (item) {
    openEditItem(item);
  }
};

const bulkDeleteSelectedItems = () => {
  if (selectedItemIds.value.length === 0) return;
  const count = selectedItemIds.value.length;
  $q.dialog({
    title: 'Confirm Bulk Deletion',
    message: `Are you sure you want to delete ${count} selected item${count === 1 ? '' : 's'}?`,
    cancel: true,
    persistent: true,
    ok: {
      label: 'Delete',
      color: 'negative',
      flat: true,
    },
  }).onOk(() => {
    void (async () => {
      if (shipmentId && !isNaN(shipmentId)) {
        try {
          await shipmentStore.deleteShipmentItemsBulk(shipmentId, selectedItemIds.value);
          $q.notify({
            message: `Deleted ${count} items successfully`,
            color: 'positive',
            icon: 'ph ph-check-circle',
          });
          selectedItemIds.value = [];
        } catch (err: unknown) {
          $q.notify({
            message: (err as Error).message || 'Failed to delete items',
            color: 'negative',
            icon: 'ph ph-warning-circle',
          });
        }
      }
    })();
  });
};

// Excel Sheets Management
const tableScrollContainerRef = ref<HTMLElement | null>(null);
const hasUserSelectedSheet = ref(false);
const activeSheetId = ref('sheet_all');
const sheets = ref<SheetTabItem[]>([
  { id: 'sheet_all', name: 'All Items' },
]);

const activeSectionDbId = computed(() => {
  const activeSection = sheets.value.find((s) => s.id === activeSheetId.value);
  return activeSection?.dbId ?? null;
});

const firstSectionSheetId = (sections: typeof shipmentStore.currentShipmentSections) =>
  sections?.length ? `section_${sections[0].id}` : null;

const hasShipmentLineItems = computed(
  () => (shipmentStore.currentShipmentItems?.length ?? 0) > 0,
);

const hasMultipleShipmentSections = computed(
  () => (shipmentStore.currentShipmentSections?.length ?? 0) > 1,
);

const shipmentSectionDownloadOptions = computed(() =>
  (shipmentStore.currentShipmentSections ?? []).map((sec) => ({
    sheetId: `section_${sec.id}`,
    name: sec.title || `Section #${sec.id}`,
  })),
);

const copyShipmentItemsMarkdown = async () => {
  const rows = displayedItems.value;
  if (rows.length === 0) {
    showErrorNotification('No items to copy');
    return;
  }
  const md = buildShipmentItemsMarkdownTable(
    rows.map((row) => ({
      sl: row.sl,
      name: row.name,
      price: Number(row.price) || 0,
      quantity: Number(row.quantity) || 0,
      weightKg: calculateLineGrossWeightKg(row.rawItem),
    })),
    {
      purchaseSymbol: currentPurchaseCurrencySymbol.value,
    },
  );
  try {
    await copyToClipboard(md);
    showSuccessNotification('Markdown copied to clipboard');
  } catch {
    showErrorNotification('Could not copy to clipboard');
  }
};

const downloadDefaultShipmentExcel = () => {
  void downloadExcel({ mode: 'section' });
};

const downloadWholeShipmentExcel = () => {
  void downloadExcel({ mode: 'whole' });
};

const downloadWholeShipmentQtyBySectionExcel = () => {
  void downloadExcel({ mode: 'whole_all_rows' });
};

const downloadShipmentSectionExcel = (sec: { sheetId: string; name: string }) => {
  void downloadExcel({
    mode: 'section',
    sheetId: sec.sheetId,
    sheetName: sec.name,
  });
};

const downloadSheetExcel = (sheet: SheetTabItem) => {
  if (sheet.id === 'sheet_all') {
    if (hasMultipleShipmentSections.value) {
      downloadWholeShipmentExcel();
      return;
    }
    downloadDefaultShipmentExcel();
    return;
  }
  void downloadExcel({
    mode: 'section',
    sheetId: sheet.id,
    sheetName: sheet.name,
  });
};

const onSheetTabChange = (id: string) => {
  hasUserSelectedSheet.value = true;
  activeSheetId.value = id;
  selectedItemIds.value = [];
  void setSectionRouteQuery(id);
};

const syncActiveSheetFromRoute = () => {
  const sections = shipmentStore.currentShipmentSections;
  if (!sections?.length) return;
  const fromRoute = sheetIdFromRouteSection(sectionFromRoute(), sections);
  if (!fromRoute) return;
  if (!sheets.value.some((s) => s.id === fromRoute)) return;
  if (activeSheetId.value === fromRoute) return;
  hasUserSelectedSheet.value = true;
  activeSheetId.value = fromRoute;
  selectedItemIds.value = [];
};

watch(() => route.query.section, syncActiveSheetFromRoute);

watch(
  () => shipmentStore.currentShipmentSections,
  (sections) => {
    if (sections && sections.length > 0) {
      const generated: SheetTabItem[] = [
        { id: 'sheet_all', name: 'All Items' },
        ...sections.map((sec) => ({
          id: `section_${sec.id}`,
          dbId: sec.id,
          name: sec.title || `Section #${sec.id}`,
          invoiceNumber: (sec as any).invoice_number || sec.metadata?.invoice_number || '',
          invoiceDate: (sec as any).invoice_date || sec.metadata?.invoice_date || '',
          notes: (sec as any).notes || sec.metadata?.notes || '',
        })),
      ];
      sheets.value = generated;
      const defaultSectionId = firstSectionSheetId(sections);
      const fromRoute = sheetIdFromRouteSection(sectionFromRoute(), sections);

      if (fromRoute && generated.some((s) => s.id === fromRoute)) {
        hasUserSelectedSheet.value = true;
        activeSheetId.value = fromRoute;
        return;
      }

      const activeStillValid = generated.some((s) => s.id === activeSheetId.value);

      if (!activeStillValid) {
        const next = defaultSectionId ?? 'sheet_all';
        activeSheetId.value = next;
        if (hasUserSelectedSheet.value) {
          void setSectionRouteQuery(next);
        }
      } else if (!hasUserSelectedSheet.value && activeSheetId.value === 'sheet_all' && defaultSectionId) {
        activeSheetId.value = defaultSectionId;
      }
    }
  },
  { immediate: true },
);

const scrollThumbWidth = ref(30);
const scrollThumbLeft = ref(0);

const updateScrollbarFromTable = () => {
  const el = tableScrollContainerRef.value;
  if (!el) return;
  const maxScrollLeft = el.scrollWidth - el.clientWidth;
  if (maxScrollLeft <= 0) {
    scrollThumbWidth.value = 100;
    scrollThumbLeft.value = 0;
    return;
  }
  const ratio = el.clientWidth / el.scrollWidth;
  const thumbWidthPct = Math.max(15, Math.min(80, ratio * 100));
  scrollThumbWidth.value = thumbWidthPct;
  const scrollFraction = el.scrollLeft / maxScrollLeft;
  const availableTrackPct = 100 - thumbWidthPct;
  scrollThumbLeft.value = scrollFraction * availableTrackPct;
};

const onTableScroll = () => {
  updateScrollbarFromTable();
};

onMounted(() => {
  if (shipmentId && !isNaN(shipmentId)) {
    void shipmentStore.fetchShipmentDetails(shipmentId, { skipIfHydrated: true }).then(() => {
      queryClient.setQueryData(
        procurementStockQueryKeys.batchCodeItemsByShipment(shipmentId),
        shipmentStore.currentBatchCodeItems,
      );
    });
  }
  updateScrollbarFromTable();
  window.addEventListener('resize', updateScrollbarFromTable);
});

onUnmounted(() => {
  window.removeEventListener('resize', updateScrollbarFromTable);
});

const scrollTableByStep = (delta: number) => {
  if (tableScrollContainerRef.value) {
    tableScrollContainerRef.value.scrollBy({ left: delta, behavior: 'smooth' });
  }
};

const onTrackClick = (fraction: number) => {
  const table = tableScrollContainerRef.value;
  if (!table) return;
  const maxScrollLeft = table.scrollWidth - table.clientWidth;
  table.scrollTo({ left: fraction * maxScrollLeft, behavior: 'smooth' });
};

const startThumbDrag = (e: MouseEvent) => {
  e.preventDefault();
  e.stopPropagation();
  const table = tableScrollContainerRef.value;
  const track = excelBottomBarRef.value?.scrollTrackRef;
  if (!track || !table) return;

  const startX = e.clientX;
  const startScrollLeft = table.scrollLeft;
  const trackRect = track.getBoundingClientRect();
  const availableTrackWidth = trackRect.width * (1 - scrollThumbWidth.value / 100);
  const maxScrollLeft = table.scrollWidth - table.clientWidth;

  const onMouseMove = (moveEvent: MouseEvent) => {
    if (availableTrackWidth <= 0) return;
    const deltaX = moveEvent.clientX - startX;
    const deltaScroll = (deltaX / availableTrackWidth) * maxScrollLeft;
    table.scrollLeft = Math.max(0, Math.min(maxScrollLeft, startScrollLeft + deltaScroll));
  };

  const onMouseUp = () => {
    window.removeEventListener('mousemove', onMouseMove);
    window.removeEventListener('mouseup', onMouseUp);
  };

  window.addEventListener('mousemove', onMouseMove);
  window.addEventListener('mouseup', onMouseUp);
};

// Section / Invoice Sheet actions
const openViewSectionDialog = (sheet: SheetTabItem) => {
  viewingSectionData.value = { ...sheet };
  showViewSectionDialog.value = true;
};

const switchToEditFromView = () => {
  showViewSectionDialog.value = false;
  if (viewingSectionData.value) {
    openEditSectionDialog(viewingSectionData.value);
  }
};

const openAddSectionDialog = () => {
  isEditingSection.value = false;
  editingSectionData.value = {
    title: `Invoice Section ${sheets.value.length + 1}`,
    invoiceNumber: '',
    invoiceDate: '',
    notes: '',
  };
  showAddSectionDialog.value = true;
};

const openEditSectionDialog = (sheet: SheetTabItem) => {
  isEditingSection.value = true;
  editingSectionData.value = {
    id: sheet.id,
    dbId: sheet.dbId,
    title: sheet.name,
    invoiceNumber: sheet.invoiceNumber || '',
    invoiceDate: sheet.invoiceDate || '',
    notes: sheet.notes || '',
  };
  showAddSectionDialog.value = true;
};

const onSaveSectionSheet = async (data: SectionFormData) => {
  if (isEditingSection.value && data.id) {
    const target = sheets.value.find((s) => s.id === data.id);
    if (target) {
      target.name = data.title;
      target.invoiceNumber = data.invoiceNumber;
      target.invoiceDate = data.invoiceDate;
      target.notes = data.notes;

      if (shipmentId && target.dbId) {
        try {
          await shipmentStore.updateSection(target.dbId, {
            title: data.title,
            metadata: {
              invoice_number: data.invoiceNumber,
              invoice_date: data.invoiceDate,
              notes: data.notes,
            },
          });
          await shipmentStore.fetchShipmentDetails(shipmentId);
          $q.notify({
            type: 'positive',
            message: 'Section updated successfully',
          });
        } catch (err: unknown) {
          console.error('Failed to update section in DB', err);
          $q.notify({
            type: 'negative',
            message: err instanceof Error ? err.message : 'Failed to update section',
          });
        }
      }
    }
  } else {
    let createdDbId: number | undefined;
    if (shipmentId && !isNaN(shipmentId)) {
      try {
        const tenantId = currentTenantId.value ?? shipmentStore.currentShipment?.tenant_id;
        const vendorId = shipmentStore.currentShipment?.vendor_id ?? shipmentStore.currentShipmentSections[0]?.vendor_id;
        const created = await shipmentStore.createSection({
          tenant_id: tenantId ?? undefined,
          shipment_id: shipmentId,
          vendor_id: vendorId ?? undefined,
          title: data.title,
          metadata: {
            invoice_number: data.invoiceNumber,
            invoice_date: data.invoiceDate,
            notes: data.notes,
          },
        });
        createdDbId = created?.id;
        await shipmentStore.fetchShipmentDetails(shipmentId);
        $q.notify({
          type: 'positive',
          message: `Created section "${data.title}"`,
        });
      } catch (err: unknown) {
        console.error('Failed to create section in DB', err);
        $q.notify({
          type: 'negative',
          message: err instanceof Error ? err.message : 'Failed to create section',
        });
      }
    }

    if (createdDbId) {
      const sheetId = `section_${createdDbId}`;
      hasUserSelectedSheet.value = true;
      activeSheetId.value = sheetId;
      void setSectionRouteQuery(sheetId);
    }
    setTimeout(() => excelBottomBarRef.value?.scrollToTab('end'), 50);
  }
};

const removeSheet = async (id: string) => {
  const target = sheets.value.find((s) => s.id === id);
  if (!target) return;

  if (shipmentId && target.dbId) {
    try {
      await shipmentStore.deleteSection(target.dbId);
      await shipmentStore.fetchShipmentDetails(shipmentId);
      $q.notify({
        type: 'positive',
        message: 'Section deleted successfully',
      });
    } catch (err: unknown) {
      console.error('Failed to delete section in DB', err);
      $q.notify({
        type: 'negative',
        message: err instanceof Error ? err.message : 'Failed to delete section',
      });
    }
  }
};

</script>

<style scoped>
.shipment-items-v2-page {
  background: #fff;
  color: var(--tf-theme-ink);
}

.shipment-items-top-section {
  background: #fff;
}

.shipment-settings-trigger {
  width: 28px;
  height: 28px;
  min-width: 28px;
  min-height: 28px;
}

.shipment-settings-trigger :deep(.q-icon) {
  font-size: 17px;
}

.shipment-items-middle-section,
.shipment-items-markup-table {
  background: #fff;
  color: var(--tf-theme-ink);
}

.shipment-header-workflow :deep(.shipment-status-toolbar) {
  border: none;
  padding-left: 0;
  padding-right: 0;
}

.land-split-guard-banner {
  background: color-mix(in srgb, var(--tf-warning, #b45309) 12%, #fff);
  color: var(--tf-theme-ink);
  font-size: 12px;
  font-weight: 600;
}
.land-split-guard-banner :deep(.q-banner__content) {
  min-width: 0;
}
.land-split-guard-banner :deep(.q-banner__actions) {
  flex-shrink: 0;
  padding-left: 8px;
}
.land-split-guard-banner__action {
  font-weight: 600;
  border-radius: 6px;
  padding: 0 10px;
}
.line-sheet-selection-bar {
  background: color-mix(in srgb, var(--q-primary) 10%, #fff);
  border-bottom: 1px solid var(--tf-theme-border);
}
.line-sheet-sticky-top {
  position: sticky;
  top: 0;
  z-index: 2;
  background: #fff;
}
.line-sheet-head {
  position: relative;
  display: grid;
  grid-template-columns: 22px 32px 1in minmax(220px, 1fr) 68px 68px 76px 76px 60px;
  column-gap: 8px;
  align-items: center;
  padding: 6px 8px;
  background: #fff;
  border-bottom: 1px solid var(--tf-theme-border);
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.03em;
  text-transform: uppercase;
  color: var(--tf-neutral-chrome, #64748b);
  text-align: right;
}
.line-sheet-head--actions {
  grid-template-columns: 22px 32px 1in minmax(220px, 1fr) 68px 68px 76px 76px 60px 96px;
}
.line-sheet-head--outcomes {
  grid-template-columns: 22px 32px 1in minmax(200px, 1fr) 68px 68px 76px 76px 60px 92px minmax(120px, auto) 28px;
}
.line-sheet-head__select {
  justify-self: center;
}
.line-sheet-head__hint {
  cursor: help;
  text-decoration: underline dotted rgba(0, 0, 0, 0.25);
  text-underline-offset: 2px;
}
.section-break-card {
  background: color-mix(in srgb, var(--tf-theme-surface) 88%, var(--tf-theme-base) 12%);
  border-bottom: 1px solid var(--tf-theme-border);
  border-radius: 0;
  user-select: none;
}
.section-break-row {
  background: color-mix(in srgb, var(--tf-theme-surface) 88%, var(--tf-theme-base) 12%) !important;
  border-top: 2px solid var(--tf-theme-border) !important;
  border-bottom: 1px solid var(--tf-theme-border) !important;
  user-select: none;
}
.section-break-row td {
  background: color-mix(in srgb, var(--tf-theme-surface) 88%, var(--tf-theme-base) 12%) !important;
  height: 38px !important;
  color: var(--tf-theme-ink);
}
.border-bottom {
  border-bottom: 1px solid var(--tf-theme-border);
}
.border-top {
  border-top: 1px solid var(--tf-theme-border);
}
.border-grey {
  border: 1px solid var(--tf-theme-border);
  border-radius: 8px;
}
.shrink-0 {
  flex-shrink: 0;
}
.avatar-soft-sq {
  border-radius: 6px;
}
.text-xxs {
  font-size: 11px;
}
.font-mono {
  font-family: monospace;
}
.hide-native-scrollbar {
  scrollbar-width: none;
  -ms-overflow-style: none;
}
.hide-native-scrollbar::-webkit-scrollbar {
  display: none;
}

.shipment-items-markup-table th,
.shipment-items-markup-table td {
  padding: 4px 4px !important;
  height: 48px;
  color: var(--tf-theme-ink);
}

.shipment-items-markup-table tbody td:not([class*='tf-ops-col-tint']) {
  background-color: var(--tf-theme-surface) !important;
}

.shipment-items-markup-table thead th:not([class*='tf-ops-col-tint']) {
  background: color-mix(in srgb, var(--tf-theme-surface) 92%, var(--tf-theme-base) 8%) !important;
  color: var(--tf-theme-muted) !important;
  border-bottom: 1px solid var(--tf-theme-border);
}

.shipment-items-markup-table thead th[class*='tf-ops-col-tint'] {
  color: var(--tf-theme-muted) !important;
  border-bottom: 1px solid var(--tf-theme-border);
}

.shipment-items-markup-table tr.row-selected td:not([class*='tf-ops-col-tint']) {
  background-color: color-mix(in srgb, var(--tf-theme-surface) 82%, var(--tf-theme-primary) 18%) !important;
}

.shipment-items-markup-table tr:hover td {
  filter: brightness(0.98);
}

/* Hide number input spinners */
:deep(input[type='number']::-webkit-outer-spin-button),
:deep(input[type='number']::-webkit-inner-spin-button) {
  -webkit-appearance: none !important;
  margin: 0 !important;
}

:deep(input[type='number']) {
  -moz-appearance: textfield !important;
  appearance: textfield !important;
}

:deep(.inline-edit-input .q-field__control) {
  height: 28px !important;
  min-height: 28px !important;
  padding: 0 4px !important;
}

:deep(.excel-cell-input .q-field__control) {
  border-radius: 0 !important;
  border: none !important;
  background-color: transparent !important;
  transition: all 0.1s ease-in-out;
}

:deep(.excel-cell-input .q-field__control:before),
:deep(.excel-cell-input .q-field__control:after) {
  border: none !important;
}

:deep(.excel-cell-input:hover .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-theme-ink) 6%, transparent) !important;
}

:deep(.excel-cell-input.q-field--focused .q-field__control) {
  background-color: var(--tf-theme-surface) !important;
  border: 1.5px solid var(--tf-theme-primary) !important;
  box-shadow: none !important;
}

:deep(.excel-cell-input--weight-tint .q-field__control) {
  border-radius: 6px !important;
  background-color: color-mix(in srgb, var(--tf-ops-hue-weight) 78%, var(--tf-theme-surface)) !important;
  box-shadow: none !important;
}
:deep(.excel-cell-input--weight-tint:hover .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-weight) 88%, var(--tf-theme-surface)) !important;
}
:deep(.excel-cell-input--weight-tint.q-field--focused .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-weight) 88%, var(--tf-theme-surface)) !important;
  border: 1.5px solid var(--tf-ops-accent-weight) !important;
  box-shadow: none !important;
}

:deep(.excel-cell-input--price-tint .q-field__control) {
  border-radius: 6px !important;
  background-color: color-mix(in srgb, var(--tf-ops-hue-price) 78%, var(--tf-theme-surface)) !important;
  box-shadow: none !important;
}
:deep(.excel-cell-input--price-tint:hover .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-price) 88%, var(--tf-theme-surface)) !important;
}
:deep(.excel-cell-input--price-tint.q-field--focused .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-price) 88%, var(--tf-theme-surface)) !important;
  border: 1.5px solid var(--tf-ops-accent-price) !important;
  box-shadow: none !important;
}

:deep(.excel-cell-input--qty-tint .q-field__control) {
  border-radius: 6px !important;
  background-color: color-mix(in srgb, var(--tf-ops-hue-qty) 78%, var(--tf-theme-surface)) !important;
  box-shadow: none !important;
}
:deep(.excel-cell-input--qty-tint:hover .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-qty) 88%, var(--tf-theme-surface)) !important;
}
:deep(.excel-cell-input--qty-tint.q-field--focused .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-qty) 88%, var(--tf-theme-surface)) !important;
  border: 1.5px solid var(--tf-ops-accent-qty) !important;
  box-shadow: none !important;
}

.hover-bright {
  transition: filter 0.15s ease, transform 0.15s ease;
}
.hover-bright:hover {
  filter: brightness(0.92);
  transform: translateY(-1px);
}

.bulk-paste-header-btn {
  opacity: 0.6;
  transition: opacity 0.15s ease-in-out, transform 0.15s ease-in-out;
  padding: 0 !important;
  min-height: 18px !important;
  min-width: 18px !important;
}

.bulk-paste-header-btn:hover {
  opacity: 1 !important;
  color: var(--q-primary) !important;
  transform: scale(1.1);
}

.shipment-name-container {
  display: inline-flex;
  align-items: center;
  max-width: 400px;
}

.shipment-name-display-btn {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  background: transparent;
  border: 1px solid transparent;
  padding: 3px 6px;
  border-radius: 6px;
  cursor: pointer;
  max-width: 100%;
  text-align: left;
  transition: all 0.15s ease;
}

.shipment-name-display-btn:hover {
  background: var(--tf-neutral-surface-hover, rgba(0, 0, 0, 0.05));
  border-color: #E2E8F0;
}

.shipment-name-display-btn:hover .shipment-name-icon {
  opacity: 1;
  color: var(--q-primary, #0F172A);
}

.shipment-name-text {
  font-size: 15px;
  font-weight: 800;
  color: #0F172A;
  letter-spacing: -0.01em;
  line-height: 1.2;
}

.shipment-name-icon {
  color: #94A3B8;
  opacity: 0.6;
  flex-shrink: 0;
  transition: all 0.15s ease;
}

.shipment-name-input {
  font-size: 15px;
  font-weight: 800;
  color: #0F172A;
  letter-spacing: -0.01em;
  background: #FFFFFF;
  border: 1.5px solid var(--q-primary, #2563EB);
  border-radius: 6px;
  padding: 2px 8px;
  line-height: 1.2;
  height: 28px;
  outline: none;
  box-shadow: 0 0 0 2px rgba(37, 99, 235, 0.15);
  width: 100%;
  min-width: 220px;
}

/* Item Image Cell & Expand Button (1 inch) */
.item-img-cell {
  width: 1.1in;
  min-width: 1.1in;
  max-width: 1.1in;
  padding: 4px 6px;
  overflow: hidden;
}

.item-img-container {
  position: relative;
  width: 1in;
  height: 1in;
  max-width: 1in;
  max-height: 1in;
  border-radius: 8px;
  overflow: hidden;
  background: var(--tf-neutral-surface-subtle, #F1F5F9);
  border: 1px solid var(--tf-theme-border, #E2E8F0);
  display: flex;
  align-items: center;
  justify-content: center;
  margin: 0 auto;
}

.item-img-container :deep(.item-img-smart),
.item-img-container :deep(.item-img-element),
.item-img-container :deep(.smart-image-wrapper) {
  display: block !important;
  width: 100% !important;
  height: 100% !important;
  max-width: 100% !important;
  max-height: 100% !important;
  overflow: hidden;
  border-radius: 8px;
}

.item-img-container :deep(.smart-image__img) {
  width: 100% !important;
  height: 100% !important;
  max-width: 100% !important;
  max-height: 100% !important;
  object-fit: contain !important;
  object-position: center;
}

.bulk-paste-overlay {
  min-height: 0;
  background: #fff;
}

.bulk-paste-overlay__footer {
  border-top: 1px solid #e2e8f0;
  background: #f8fafc;
}

.bulk-paste-overlay__body .bulk-paste-grid-wrap {
  max-height: none;
  min-height: 12rem;
}

.bulk-paste-grid-wrap {
  max-height: 420px;
  overflow: auto;
  border: 1px solid #e2e8f0;
  border-radius: 8px;
}

.bulk-paste-grid {
  width: 100%;
  border-collapse: collapse;
  table-layout: fixed;
}

.bulk-paste-grid--wide {
  table-layout: auto;
  min-width: 640px;
}

.bulk-paste-grid--wide th {
  white-space: nowrap;
  min-width: 88px;
}

.bulk-paste-grid th {
  position: sticky;
  top: 0;
  z-index: 1;
  background: #f8fafc;
  font-size: 11px;
  font-weight: 700;
  color: #475569;
  text-align: left;
  padding: 6px 8px;
  border-bottom: 1px solid #cbd5e1;
}

.bulk-paste-grid td {
  padding: 0;
  border-bottom: 1px solid #e2e8f0;
  border-right: 1px solid #e2e8f0;
}

.bulk-paste-grid td:last-child {
  border-right: none;
}

.bulk-paste-cell {
  width: 100%;
  height: 28px;
  border: none;
  outline: none;
  padding: 0 8px;
  font-size: 12px;
  font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
  background: #fff;
  color: #0f172a;
}

.bulk-paste-cell:focus {
  box-shadow: inset 0 0 0 2px var(--q-primary, #2563eb);
}

.bulk-paste-cell--value {
  font-weight: 700;
}

/* SL In-Place Editable Input */
.sl-input {
  width: 32px;
  height: 24px;
  text-align: center;
  font-size: 12px;
  font-weight: 700;
  color: #475569;
  border: 1px solid transparent;
  border-radius: 4px;
  background: transparent;
  outline: none;
  transition: all 0.15s ease;
  padding: 0;
}

.sl-input:hover {
  background: rgba(0, 0, 0, 0.04);
  border-color: #CBD5E1;
}

.sl-input:focus {
  background: #FFFFFF;
  border-color: var(--q-primary, #2563EB);
  box-shadow: 0 0 0 1.5px rgba(37, 99, 235, 0.2);
}

.batch-code-tone--warn {
  color: #b42318;
}

.batch-code-tone--ok {
  color: #047857;
}

.batch-code-tone--unset {
  color: #1d4ed8;
}

.batch-code-cell--active {
  cursor: pointer;
}

.batch-code-cell--active:hover {
  background: rgba(15, 23, 42, 0.04);
}

/* Hide number spin buttons on SL input */
.sl-input::-webkit-outer-spin-button,
.sl-input::-webkit-inner-spin-button {
  -webkit-appearance: none;
  margin: 0;
}
.sl-input {
  -moz-appearance: textfield;
}

/* Skeleton Rows & Empty Placeholder */
.shipment-skeleton-row td {
  padding: 8px !important;
  border-bottom: 1px solid #F1F5F9;
}

.empty-state-table-row td {
  background: var(--tf-neutral-surface, #FFFFFF);
}

.empty-placeholder-wrapper {
  user-select: none;
}

.empty-illustration-svg {
  filter: drop-shadow(0 2px 8px rgba(0, 0, 0, 0.04));
  animation: floatIllustration 4s ease-in-out infinite alternate;
}

@keyframes floatIllustration {
  0% {
    transform: translateY(0);
  }
  100% {
    transform: translateY(-4px);
  }
}
</style>
