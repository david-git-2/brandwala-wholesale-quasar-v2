<template>
  <q-page class="q-pa-md page-fixed-layout column no-wrap overflow-hidden">
    <header class="column q-gutter-y-xs q-pb-sm flex-shrink-0">
      <div class="row items-center q-gutter-sm wrap">
        <h1 class="text-h6 q-ma-none col-auto">AR Bills</h1>
        <q-select
          v-model="selectedCustomerId"
          class="tf-ar-bills__customer-select"
          dense
          outlined
          options-dense
          hide-bottom-space
          clearable
          use-input
          input-debounce="0"
          emit-value
          map-options
          label="Select customer"
          :options="filteredCustomerOptions"
          :loading="customersQuery.isPending.value"
          @filter="onFilterCustomers"
        />
        <div
          v-if="selectedCustomerId != null"
          class="row items-center q-gutter-xs"
          data-test="selected-customer-total-due"
        >
          <q-skeleton
            v-if="selectedCustomerReportDetailQuery.isPending.value"
            type="QChip"
            width="110px"
            height="24px"
          />
          <template v-else>
            <span
              v-for="entry in selectedCustomerDueByCurrency"
              :key="entry.currencyCode"
              class="tf-ar-bills__kpi-pill font-mono"
              :class="entry.totalDue > 0 ? 'tf-ar-bills__kpi-pill--due' : 'tf-ar-bills__kpi-pill--clear'"
            >
              Total Due {{ entry.currencyCode }} {{ formatAmountBdt(entry.totalDue) }}
            </span>
            <template v-if="customerProfileId != null">
              <q-skeleton
                v-if="customerCashbookBundlesQuery.isPending.value"
                type="QChip"
                width="110px"
                height="24px"
              />
              <template v-else>
                <span
                  v-for="entry in selectedCustomerBalanceByCurrency"
                  :key="`bal-${entry.currencyCode}`"
                  class="tf-ar-bills__kpi-pill font-mono"
                  :class="entry.balance > 0 ? 'tf-ar-bills__kpi-pill--balance' : 'tf-ar-bills__kpi-pill--neutral'"
                  data-test="selected-customer-balance"
                >
                  Balance {{ entry.currencyCode }} {{ formatAmountBdt(entry.balance) }}
                </span>
              </template>
            </template>
            <TfBtn
              v-if="customerBalancePayPlans.length > 0"
              variant="secondary"
              size="sm"
              icon="ph ph-wallet"
              label="Pay from balance"
              :loading="applyBalanceToBillsMutation.isPending.value"
              data-test="customer-pay-from-balance-btn"
              @click="openApplyBalanceDialog"
            />
            <TfBtn
              v-if="selectedCustomerDraftBillIds.length > 0"
              variant="primary"
              size="sm"
              icon="ph ph-check-circle"
              :label="`Issue all drafts (${selectedCustomerDraftBillIds.length})`"
              :loading="issueArBillsMutation.isPending.value"
              data-test="customer-issue-all-drafts-btn"
              @click="openIssueArDialog(selectedCustomerDraftBillIds, `all ${selectedCustomerDraftBillIds.length} draft bills for ${selectedCustomerName || 'this customer'}`)"
            />
          </template>
        </div>
      </div>
      <p v-if="selectedCustomerId == null" class="text-caption q-ma-none tf-ar-bills__muted">
        Select a customer to bill store orders from local warehouse or manage shipment bundles and AR cargo bills.
      </p>
      <template v-if="selectedCustomerId != null">
        <TfDrawerSectionTabs
          v-model="workspaceTab"
          :tabs="workspaceTabs"
          aria-label="AR Bills views"
          class="q-mt-xs"
          @update:model-value="onWorkspaceTabChange"
        />
        <q-banner
          v-if="selectedCustomer != null && !selectedCustomerProfileGate.ok"
          dense
          rounded
          class="q-mt-xs tf-ar-bills__warn-banner"
        >
          <template #avatar>
            <q-icon name="ph ph-warning" color="warning" size="18px" />
          </template>
          <div class="text-caption">{{ selectedCustomerProfileGate.reason }}</div>
          <template #action>
            <TfBtn
              variant="tertiary"
              size="sm"
              label="Open People & Profiles"
              @click="router.push({ name: 'app-people' })"
            />
          </template>
        </q-banner>
      </template>
    </header>

    <TfEmptyState
      v-if="selectedCustomerId == null"
      class="col"
      icon="ph ph-user"
      title="Select a customer"
      message="Choose a customer above to view their bundles and store orders."
    />

    <q-splitter
      v-else
      v-model="splitterModel"
      :limits="[20, 38]"
      class="col overflow-hidden tf-ar-bills__splitter"
    >
      <template #before>
        <PpArBillsSidebar
          :workspace-tab="workspaceTab"
          :active-view="activeView"
          :can-create-bundle="tenantId != null"
          :bundles="bundles"
          :bundles-loading="bundlesQuery.isPending.value"
          :has-more-bundles="Boolean(bundlesQuery.hasNextPage.value)"
          :fetching-more-bundles="bundlesQuery.isFetchingNextPage.value"
          :selected-bundle-id="selectedBundleId"
          :total-store-order-count="storeOrderGroups.length"
          :store-order-filter="storeOrderFilter"
          :store-order-filter-options="storeOrderFilterOptions"
          :store-orders-loading="storeOrderGroupsQuery.isPending.value"
          :orders-by-store="ordersByStore"
          :has-more-store-orders="Boolean(storeOrderGroupsQuery.hasNextPage.value)"
          :fetching-more-store-orders="storeOrderGroupsQuery.isFetchingNextPage.value"
          :collapsed-stores="collapsedStores"
          :collapsed-orders="collapsedOrders"
          :selected-order-key="selectedOrderKey"
          :selected-bill-id="selectedBillId"
          @create-bundle="openCreateBundleDialog"
          @select-bundle="selectBundle"
          @load-more-bundles="onLoadMoreBundles"
          @update:store-order-filter="storeOrderFilter = $event"
          @load-more-store-orders="onLoadMoreStoreOrders"
          @toggle-store="toggleStoreNode"
          @toggle-order="toggleOrderNode"
          @select-order="selectStoreOrder"
          @select-bill="selectBillForEdit"
        />
      </template>

      <template #after>
        <div class="q-pl-sm tf-ar-bills__pane tf-ar-bills__detail-pane column no-wrap">
          <div class="col overflow-auto min-h-0">
            <!-- MODE A: STORE ORDER DETAIL & DRAFT AR BILL CREATION -->
            <PpArStoreOrderPane
              v-if="activeView === 'order' && selectedOrderGroup"
              :order-group="selectedOrderGroup"
              :order-group-draft-bill-ids="orderGroupDraftBillIds"
              :credit-notes-by-bill-id="groupCreditNotesByBillId"
              :open-bundle-options="openBundleOptions"
              :inline-bundle-target-by-bill-id="inlineBundleTargetByBillId"
              :issuing-bills="issueArBillsMutation.isPending.value"
              :voiding="voidArBillMutation.isPending.value"
              :stapling-bill="stapleBillMutation.isPending.value"
              :display-order-lines="displayOrderLines"
              :all-selected="allCreateSelected"
              :selected-id-set="createSelectedIdSet"
              :selected-line-count="createSelectedLines.length"
              :bulk-order-no-input="bulkOrderNoInput"
              :assigning-order-no="assignOrderNoMutation.isPending.value"
              :create-bill-qty="createBillQty"
              :profit-pct="createProfitPct"
              :rate="createRate"
              :source-currency="createSourceCurrency"
              :effective-rate="createEffectiveRate"
              :existing-group-ar-bill-count="existingGroupArBillCount"
              :ap-extras-summary="createApExtrasSummary"
              :shipping-fee="createShippingFee"
              :tax-fee="createTaxFee"
              :other-fee="createOtherFee"
              :apply-profit-on-fees="createApplyProfitOnFees"
              :target-bundle-id="createTargetBundleId"
              :note="createNote"
              :available-qty-for-line="availableQtyForLine"
              :create-line-bdt="createLineBdt"
              @issue-bills="openIssueArDialog"
              @select-bill="selectBillForEdit"
              @open-bill="openBillDetail"
              @select-bundle="selectBundle"
              @set-inline-bundle-target="(billId, val) => (inlineBundleTargetByBillId[billId] = val)"
              @staple-bill="onStapleExistingBill"
              @void-bill="openVoidArDialog"
              @credit-note="openCreditNoteDialog"
              @update:bulk-order-no-input="bulkOrderNoInput = $event"
              @bulk-assign-order-no="onBulkAssignOrderNo"
              @toggle-all-lines="toggleAllCreateLines"
              @toggle-line="toggleCreateLine"
              @set-bill-qty="setCreateBillQty"
              @update:profit-pct="createProfitPct = $event"
              @update:rate="createRate = $event"
              @update:shipping-fee="createShippingFee = $event"
              @update:tax-fee="createTaxFee = $event"
              @update:other-fee="createOtherFee = $event"
              @update:apply-profit-on-fees="createApplyProfitOnFees = $event"
              @update:ap-fee-allocations="createApFeeAllocations = $event"
              @update:target-bundle-id="createTargetBundleId = $event"
              @update:note="createNote = $event"
            />

            <!-- MODE B: BUNDLE DETAIL & AR CARGO BILL CREATION -->
            <PpArBundleDetailPane
              v-else-if="activeView === 'bundle' && selectedBundleId != null"
              :loading="bundleDetailQuery.isPending.value"
              :tenant-id="tenantId"
              :bundle-detail="bundleDetail"
              :sorted-bundle-bills="sortedBundleBills"
              :bundle-draft-bill-ids="bundleDraftBillIds"
              :downloading-bundle-pdf="downloadingBundlePdf"
              :updating-status="updateBundleStatusMutation.isPending.value"
              :issuing-bills="issueArBillsMutation.isPending.value"
              :deleting-draft="deleteDraftBillMutation.isPending.value"
              :removing-bill="removeBillMutation.isPending.value"
              @download-pdf="onDownloadBundlePdf"
              @create-cargo="openCreateCargoDialog"
              @update-status="updateBundleStatusMutation.mutate($event)"
              @packing-changed="() => void bundleDetailQuery.refetch()"
              @issue-bills="openIssueArDialog"
              @open-bill-new-tab="openBillDetailInNewTab"
              @open-bill="openBillDetail"
              @edit-bill="selectBillForEdit"
              @delete-draft="deleteDraftBillMutation.mutate($event)"
              @remove-bill="removeBillMutation.mutate($event)"
            />

            <!-- MODE C: AR BILL EDIT / VIEW -->
            <PpArBillDetailPane
              v-else-if="activeView === 'bill' && selectedBillId != null"
              :loading="editBillQuery.isPending.value"
              :workspace-tab="workspaceTab"
              :selected-bundle-id="selectedBundleId"
              :order-context="selectedBillOrderContext"
              :bill-header="editBillHeader"
              :is-cargo-bill="isEditCargoBill"
              :list-row="editBillListRow"
              :action-row="editBillActionRow"
              :working-lines="editWorkingLines"
              :source-currency="editSourceCurrency"
              :profit-pct="editProfitPct"
              :rate="editRate"
              :effective-rate="editEffectiveRate"
              :cargo-weight-kg="editCargoWeightKg"
              :cargo-rate-per-kg="editCargoRatePerKg"
              :shipping-fee="editShippingFee"
              :tax-fee="editTaxFee"
              :other-fee="editOtherFee"
              :apply-profit-on-fees="editApplyProfitOnFees"
              :ap-extras-summary="editApExtrasSummary"
              :note="editNote"
              :source-subtotal="editSourceSubtotal"
              :after-profit-subtotal="editAfterProfitSubtotal"
              :bdt-total="editBdtTotal"
              :cargo-bdt-total="editCargoBdtTotal"
              :open-bundle-options="openBundleOptions"
              :inline-bundle-target="editBillHeader ? inlineBundleTargetByBillId[editBillHeader.bill_id] : null"
              :deleting-draft="deleteDraftBillMutation.isPending.value"
              :voiding="voidArBillMutation.isPending.value"
              :saving-draft="updateBillMutation.isPending.value"
              :can-save="canEditSave"
              :issuing-bills="issueArBillsMutation.isPending.value"
              :stapling-bill="stapleBillMutation.isPending.value"
              :max-qty-for-line="editMaxQtyForLine"
              @select-order="selectStoreOrder"
              @select-bundle="selectBundle"
              @delete-draft="deleteDraftBillMutation.mutate($event)"
              @void-bill="openVoidArDialog"
              @credit-note="openCreditNoteDialog"
              @print-bill="openArBillPrint"
              @open-bill="openBillDetail"
              @save-draft="updateBillMutation.mutate()"
              @issue-bill="openIssueArDialog"
              @staple-bill="onStapleExistingBill"
              @update:inline-bundle-target="
                (val) => {
                  if (editBillHeader) inlineBundleTargetByBillId[editBillHeader.bill_id] = val;
                }
              "
              @update:cargo-weight-kg="editCargoWeightKg = $event"
              @update:cargo-rate-per-kg="editCargoRatePerKg = $event"
              @update:profit-pct="editProfitPct = $event"
              @update:rate="editRate = $event"
              @update:shipping-fee="editShippingFee = $event"
              @update:tax-fee="editTaxFee = $event"
              @update:other-fee="editOtherFee = $event"
              @update:apply-profit-on-fees="editApplyProfitOnFees = $event"
              @update:ap-fee-allocations="editApFeeAllocations = $event"
              @update:note="editNote = $event"
              @set-line-qty="setEditLineQty"
            />

            <TfEmptyState
              v-else
              class="col"
              :icon="workspaceTab === 'bundles' ? 'ph ph-paperclip' : 'ph ph-storefront'"
              :title="workspaceTab === 'bundles' ? 'Select a bundle' : 'Select a store order'"
              :message="
                workspaceTab === 'bundles'
                  ? 'Choose a bundle on the left to inspect packing boxes, bundled bills, or add an AR cargo bill.'
                  : 'Choose a store order on the left to view existing AR bills or create a new draft AR bill.'
              "
            />
          </div>

          <!-- STICKY BOTTOM ACTION BAR FOR MODE A -->
          <div
            v-if="activeView === 'order' && selectedOrderGroup && selectableLinesForGroup(selectedOrderGroup).length > 0"
            class="tf-ar-bills__sticky-bar row items-center justify-between q-gutter-sm q-pt-sm q-mt-xs flex-shrink-0 wrap"
          >
            <div class="row items-center q-gutter-md text-body2 wrap">
              <span>
                Selected: <strong class="font-mono">{{ createSelectedLines.length }}</strong>
              </span>
              <span>
                Items:
                <strong class="font-mono">
                  {{ createSourceSubtotal.toFixed(2) }} {{ createSourceCurrency }}
                </strong>
              </span>
              <span>
                After {{ Number(createProfitPct || 0) }}%:
                <strong class="font-mono">
                  {{ createAfterProfitSubtotal.toFixed(2) }} {{ createSourceCurrency }}
                </strong>
              </span>
              <span>
                Bill total:
                <strong class="font-mono text-primary">{{ createBdtTotal.toFixed(0) }} BDT</strong>
              </span>
              <span v-if="!createGate.ok && createSelectedLines.length > 0" class="text-negative text-caption">
                {{ createGate.reason }}
              </span>
              <span
                v-else-if="createSelectedLines.length > 0 && createSourceCurrency !== 'BDT' && createEffectiveRate <= 0"
                class="text-warning text-caption"
              >
                Enter conversion rate to create bill.
              </span>
            </div>
            <TfBtn
              variant="primary"
              size="md"
              icon="ph ph-receipt"
              label="Create draft AR bill"
              :loading="createMutation.isPending.value"
              :disable="!canCreateSubmit"
              @click="onCreateSubmit"
            />
          </div>
        </div>
      </template>
    </q-splitter>

    <!-- CREATE BUNDLE DIALOG -->
    <q-dialog v-model="showCreateBundleDialog">
      <q-card class="tf-ar-bills__dialog">
        <q-card-section>
          <div class="text-h6">Create Bundle</div>
          <div class="text-caption tf-ar-bills__muted">
            Create a new bill bundle for {{ selectedCustomerName || 'this customer' }}.
          </div>
        </q-card-section>
        <q-card-section class="q-gutter-sm">
          <q-select
            v-model="newBundleCustomerId"
            dense
            outlined
            options-dense
            use-input
            emit-value
            map-options
            input-debounce="0"
            label="Customer"
            :options="filteredCustomerOptions"
            @filter="onFilterCustomers"
          />
          <div v-if="selectedBundleCustomer" class="text-caption tf-ar-bills__muted">
            Customer Profile:
            <span v-if="selectedBundleCustomer.profile_id != null" class="font-mono text-weight-medium">
              #{{ selectedBundleCustomer.profile_id }} ({{ selectedBundleCustomer.name }})
            </span>
            <span v-else class="text-negative">No profile linked</span>
          </div>
          <q-banner
            v-if="selectedBundleCustomer && !selectedBundleCustomerProfileGate.ok"
            dense
            rounded
            class="tf-ar-bills__warn-banner"
          >
            <template #avatar>
              <q-icon name="ph ph-warning" color="warning" size="18px" />
            </template>
            <div class="text-caption">{{ selectedBundleCustomerProfileGate.reason }}</div>
            <template #action>
              <TfBtn
                variant="tertiary"
                size="sm"
                label="Open People & Profiles"
                @click="router.push({ name: 'app-people' })"
              />
            </template>
          </q-banner>
          <q-input
            v-model="newBundleTitle"
            dense
            outlined
            label="Bundle title (optional)"
            placeholder="e.g. Dec Shipment #1"
          />
          <q-input
            v-model="newBundleNote"
            dense
            outlined
            type="textarea"
            rows="2"
            label="Note (optional)"
          />
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="tertiary" label="Cancel" @click="showCreateBundleDialog = false" />
          <TfBtn
            variant="primary"
            label="Create bundle"
            :disable="newBundleCustomerId == null || !selectedBundleCustomerProfileGate.ok"
            :loading="createBundleMutation.isPending.value"
            @click="createBundleMutation.mutate()"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <!-- CREATE AR CARGO BILL DIALOG -->
    <q-dialog v-model="showCreateCargoDialog">
      <q-card class="tf-ar-bills__dialog">
        <q-card-section>
          <div class="text-h6">Create AR Cargo Bill</div>
          <div class="text-caption tf-ar-bills__muted">
            Creates an AR cargo bill and assigns it to {{ bundleDetail?.bundle.bundle_no }}.
          </div>
        </q-card-section>
        <q-card-section class="q-gutter-sm">
          <div class="row q-col-gutter-sm">
            <div class="col-6">
              <q-input
                v-model.number="cargoWeightKg"
                type="number"
                dense
                outlined
                label="Weight (kg)"
                :min="0"
                step="any"
              />
            </div>
            <div class="col-6">
              <q-input
                v-model.number="cargoRatePerKg"
                type="number"
                dense
                outlined
                label="Rate per kg"
                :min="0"
                step="any"
              />
            </div>
          </div>
          <div class="row q-col-gutter-sm">
            <div class="col-6">
              <q-select
                v-model="cargoCurrency"
                dense
                outlined
                options-dense
                label="Currency"
                :options="['BDT', 'GBP', 'USD', 'EUR']"
              />
            </div>
            <div class="col-6">
              <q-input
                v-model.number="cargoExchangeRate"
                type="number"
                dense
                outlined
                label="Conversion rate"
                :disable="cargoCurrency === 'BDT'"
                :min="0"
                step="any"
              />
            </div>
          </div>
          <q-input
            v-model="cargoNote"
            dense
            outlined
            label="Note (optional)"
          />
          <div class="text-body2 q-pt-xs">
            Total (BDT):
            <strong class="font-mono text-primary">{{ cargoBdtTotal.toFixed(2) }} BDT</strong>
          </div>
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="tertiary" label="Cancel" @click="showCreateCargoDialog = false" />
          <TfBtn
            variant="primary"
            label="Create & assign cargo bill"
            :disable="!canSubmitCargo"
            :loading="createCargoMutation.isPending.value"
            @click="createCargoMutation.mutate()"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <q-dialog v-model="voidArDialogOpen">
      <q-card style="min-width: min(400px, 92vw)">
        <q-card-section>
          <div class="text-h6">Void Store AR Bill</div>
          <div class="text-caption tf-ar-bills__muted">
            Voiding {{ voidArTarget?.invoice_no || `#${voidArTarget?.bill_id ?? ''}` }} will unlink
            it from any open bundle, restore available qty, and restore 1st-bill store extras if it
            was the only active bill in the group.
          </div>
        </q-card-section>
        <q-card-section class="q-pt-none">
          <q-input
            v-model="voidArReason"
            dense
            outlined
            label="Reason (optional)"
            placeholder="e.g. Incorrect quantities or wrong customer"
          />
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="tertiary" label="Cancel" @click="voidArDialogOpen = false" />
          <TfBtn
            variant="danger-trigger"
            icon="ph ph-prohibit"
            label="Confirm Void"
            :loading="voidArBillMutation.isPending.value"
            @click="onConfirmVoidArBill"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <q-dialog v-model="issueArDialogOpen">
      <q-card style="min-width: min(400px, 92vw)" data-test="issue-ar-confirm-dialog">
        <q-card-section>
          <div class="text-h6">
            {{ issueArTargetBillIds.length === 1 ? 'Issue AR Bill' : 'Issue Draft AR Bills' }}
          </div>
          <div class="text-caption tf-ar-bills__muted q-mt-xs">
            Are you sure you want to issue {{ issueArTargetLabel }}? Once issued,
            {{ issueArTargetBillIds.length === 1 ? 'this bill' : 'these bills' }} will be posted to
            the customer's balance and can no longer be edited as a draft.
          </div>
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn
            variant="tertiary"
            label="Cancel"
            :disable="issueArBillsMutation.isPending.value"
            data-test="issue-ar-cancel-btn"
            @click="issueArDialogOpen = false"
          />
          <TfBtn
            variant="primary"
            icon="ph ph-check-circle"
            :label="issueArTargetBillIds.length === 1 ? 'Confirm Issue' : `Confirm Issue (${issueArTargetBillIds.length})`"
            :loading="issueArBillsMutation.isPending.value"
            data-test="issue-ar-confirm-btn"
            @click="onConfirmIssueArBills"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <q-dialog v-model="applyBalanceDialogOpen">
      <q-card style="min-width: min(520px, 94vw); max-width: 640px" data-test="apply-balance-confirm-dialog">
        <q-card-section>
          <div class="text-h6">Pay AR Bills from Customer Balance</div>
          <div class="text-caption tf-ar-bills__muted q-mt-xs">
            Available balance from {{ selectedCustomerName || 'this customer' }}'s cashbook will be
            applied oldest-first to open AR bills and deposited into the tenant's
            <strong>Main</strong> bundle.
          </div>
        </q-card-section>
        <q-card-section class="q-pt-none column q-gutter-md">
          <div
            v-for="plan in customerBalancePayPlans"
            :key="`plan-${plan.currencyCode}`"
            class="column q-gutter-xs"
          >
            <div class="row items-center q-gutter-sm wrap text-body2">
              <span>
                Available:
                <strong class="font-mono">
                  {{ plan.currencyCode }} {{ formatAmountBdt(plan.availableBalance) }}
                </strong>
              </span>
              <span>
                Total Due:
                <strong class="font-mono">
                  {{ plan.currencyCode }} {{ formatAmountBdt(plan.totalDue) }}
                </strong>
              </span>
              <span class="text-positive">
                Applying:
                <strong class="font-mono">
                  {{ plan.currencyCode }} {{ formatAmountBdt(plan.applyAmount) }}
                </strong>
              </span>
            </div>
            <div class="row items-center q-gutter-sm wrap text-caption tf-ar-bills__muted">
              <span>
                {{ plan.fullyPaidCount }} bill{{ plan.fullyPaidCount === 1 ? '' : 's' }} fully paid
                <template v-if="plan.partiallyPaidCount > 0">
                  · {{ plan.partiallyPaidCount }} partially paid
                </template>
              </span>
              <span>
                · Remaining due:
                <strong class="font-mono">
                  {{ plan.currencyCode }} {{ formatAmountBdt(plan.remainingDue) }}
                </strong>
              </span>
              <span>
                · Remaining balance:
                <strong class="font-mono">
                  {{ plan.currencyCode }} {{ formatAmountBdt(plan.remainingBalance) }}
                </strong>
              </span>
            </div>
            <div style="max-height: 240px; overflow: auto">
              <q-markup-table flat bordered dense>
                <thead>
                  <tr>
                    <th class="text-left">Invoice #</th>
                    <th class="text-right">Due</th>
                    <th class="text-right">Applying</th>
                    <th class="text-right">Result</th>
                  </tr>
                </thead>
                <tbody>
                  <tr v-for="alloc in plan.allocations" :key="alloc.bill_id">
                    <td class="font-mono">{{ alloc.invoice_no || `#${alloc.bill_id}` }}</td>
                    <td class="text-right font-mono">{{ formatAmountBdt(alloc.due_amount) }}</td>
                    <td class="text-right font-mono text-weight-medium">
                      {{ formatAmountBdt(alloc.amount) }}
                    </td>
                    <td class="text-right">
                      <TfStatusBadge
                        :status="alloc.willFullyPay ? 'paid' : 'partial'"
                        :label="alloc.willFullyPay ? 'Paid' : 'Partial'"
                      />
                    </td>
                  </tr>
                </tbody>
              </q-markup-table>
            </div>
          </div>
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn
            variant="tertiary"
            label="Cancel"
            :disable="applyBalanceToBillsMutation.isPending.value"
            data-test="apply-balance-cancel-btn"
            @click="applyBalanceDialogOpen = false"
          />
          <TfBtn
            variant="primary"
            icon="ph ph-check-circle"
            label="Confirm & Pay"
            :loading="applyBalanceToBillsMutation.isPending.value"
            :disable="customerBalancePayPlans.length === 0"
            data-test="apply-balance-confirm-btn"
            @click="onConfirmApplyBalance"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <PpArCreditNoteDialog
      v-if="tenantId != null && creditNoteTarget != null"
      v-model="creditNoteDialogOpen"
      :tenant-id="tenantId"
      :bill-id="creditNoteTarget.bill_id"
      :bill-invoice-no="creditNoteTarget.invoice_no"
      :currency-code="creditNoteTarget.currency_code"
      :total-amount="creditNoteTarget.total_amount"
      :due-amount="creditNoteTarget.due_amount"
      :bill-lines="creditNoteBillQuery.data.value?.bill_lines ?? []"
      :already-credited-amount="
        (groupCreditNotesByBillId.get(creditNoteTarget.bill_id) ?? []).reduce(
          (sum, cn) => sum + cn.total_amount,
          0,
        )
      "
      @created="onArCreditNoteCreated"
    />
  </q-page>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useMutation, useQuery, useQueryClient, type InfiniteData } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs, { type TfDrawerSectionTab } from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { formatAmountBdt } from 'src/utils/currency';
import {
  profileCashbookBundlesQueryKey,
  useProfileCashbookBundlesQuery,
} from 'src/modules/people/composables/useProfileCashbookBundlesQuery';
import { moneyKernelRepository } from 'src/modules/finance/submodules/bills_pays/repositories/moneyKernelRepository';
import { createPayIdempotencyKey } from 'src/modules/finance/submodules/bills_pays/repositories/paysRepository';
import { buildCustomerBalancePayPlans } from '../utils/arBalancePayPlan';
import PpArCreditNoteDialog from '../components/PpArCreditNoteDialog.vue';
import PpArBillsSidebar from '../components/ar-bills/PpArBillsSidebar.vue';
import PpArStoreOrderPane from '../components/ar-bills/PpArStoreOrderPane.vue';
import PpArBundleDetailPane from '../components/ar-bills/PpArBundleDetailPane.vue';
import PpArBillDetailPane from '../components/ar-bills/PpArBillDetailPane.vue';
import {
  selectableLinesForGroup,
  type ArBillsStoreOrderGroup as StoreOrderGroup,
} from '../components/ar-bills/arBillsTypes';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  billBundleRepository,
  type KernelBillBundleDetail,
  type KernelBillBundleListItem,
} from 'src/modules/finance/submodules/bills_pays/repositories/billBundleRepository';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { billsRepository } from 'src/modules/finance/submodules/bills_pays/repositories/billsRepository';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppPeopleRepository } from '../repositories/ppPeopleRepository';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import {
  usePpArStoreOrderGroupsInfiniteQuery,
  usePpCustomerBundlesInfiniteQuery,
  type PpArStoreOrderGroupFilter,
} from '../composables/usePpArBillsPageQuery';
import {
  ppBillsRepository,
  type PpApExtrasSummaryRow,
  type PpArApFeeAllocation,
  type PpArBillBundle,
  type PpArBillListRow,
  type PpArBillableLine,
  type PpArCreditNoteSummary,
  type PpArStoreOrderGroupRow,
} from '../repositories/ppBillsRepository';
import { sumBundleBoxWeightKg } from '../utils/bundleWeight';
import {
  downloadBundleAllBillsPdf,
  type BundlePdfBillEntry,
} from '../utils/buildBundleAllBillsPdf';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import { ppShipmentQueryKeys } from '../shared/queryKeys/ppShipmentQueryKeys';
import { ppPeopleQueryKeys } from '../shared/queryKeys/ppPeopleQueryKeys';
import { gatePpArBillSelection } from '../utils/ppArBillSelection';
import { gateCustomerFinanceProfile } from '../utils/ppArProfileGuardrail';
import {
  ppArAfterProfitSubtotal,
  ppArBdtGrandTotal,
  ppArBillableQty,
  ppArLineTotalBdt,
  ppArExtrasBdtTotal,
  ppArSourceSubtotal,
} from '../utils/ppArBillMath';
import {
  ppArBatchStoreFeesFromLines,
  ppArDescriptionStoreFeesFromLines,
} from '../utils/ppArStoreExtrasFallback';
import {
  buildPpArBillQuantities,
  normalizePpArBillWorkingLine,
  type PpArBillWorkingLine,
} from '../utils/ppBillQuantities';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const parsePositiveIntQuery = (val: unknown): number | null => {
  const raw = Array.isArray(val) ? val[0] : val;
  if (typeof raw !== 'string' || !raw.trim()) return null;
  const n = Number(raw);
  return Number.isInteger(n) && n > 0 ? n : null;
};

const parseStringQuery = (val: unknown): string | null => {
  const raw = Array.isArray(val) ? val[0] : val;
  return typeof raw === 'string' && raw.trim().length > 0 ? raw : null;
};

const initialCustomerId = parsePositiveIntQuery(route.query.customer);
const initialOrderKey = parseStringQuery(route.query.order);
const initialBundleId = parsePositiveIntQuery(route.query.bundle);
const initialBillId = parsePositiveIntQuery(route.query.bill);
const initialViewParam = parseStringQuery(route.query.view);
const initialActiveView: 'order' | 'bundle' | 'bill' | null =
  initialCustomerId == null
    ? null
    : initialViewParam === 'order' && initialOrderKey
      ? 'order'
      : initialViewParam === 'bundle' && initialBundleId != null
        ? 'bundle'
        : initialViewParam === 'bill' && initialBillId != null
          ? 'bill'
          : null;

const splitterModel = ref(26);
const selectedCustomerId = ref<number | null>(initialCustomerId);
const customerSearch = ref('');
const workspaceTab = ref<string | number>(initialActiveView === 'bundle' ? 'bundles' : 'orders');
const activeView = ref<'order' | 'bundle' | 'bill' | null>(initialActiveView);
const selectedOrderKey = ref<string | null>(initialActiveView === 'order' ? initialOrderKey : null);
const selectedBundleId = ref<number | null>(initialActiveView === 'bundle' ? initialBundleId : null);
const selectedBillId = ref<number | null>(initialActiveView === 'bill' ? initialBillId : null);
const collapsedStores = reactive<Record<string, boolean>>({});
const collapsedOrders = reactive<Record<string, boolean>>({});

const toggleStoreNode = (storeHost: string) => {
  collapsedStores[storeHost] = !collapsedStores[storeHost];
};

const toggleOrderNode = (orderKey: string) => {
  collapsedOrders[orderKey] = !collapsedOrders[orderKey];
};

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const customersQuery = useQuery({
  queryKey: computed(() => ppPeopleQueryKeys.groups(tenantId.value ?? 0, 'customer')),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null) return [];
    return ppPeopleRepository.listGroups(id, 'customer');
  },
  enabled: computed(() => tenantId.value != null),
});

const customerGroups = computed(() => customersQuery.data.value ?? []);
const selectedCustomer = computed(
  () => customerGroups.value.find((g) => g.id === selectedCustomerId.value) ?? null,
);
const customerProfileId = computed(() => selectedCustomer.value?.profile_id ?? null);
const selectedCustomerProfileGate = computed(() => gateCustomerFinanceProfile(selectedCustomer.value));
const selectedCustomerName = computed(() => selectedCustomer.value?.name ?? null);

const allCustomerOptions = computed(() =>
  customerGroups.value.map((g) => ({ label: g.name, value: g.id })),
);

const filteredCustomerOptions = computed(() => {
  const needle = customerSearch.value.trim().toLowerCase();
  if (!needle) return allCustomerOptions.value;
  return allCustomerOptions.value.filter((o) => o.label.toLowerCase().includes(needle));
});

const onFilterCustomers = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    customerSearch.value = val;
  });
};

// ---------------- QUERIES FOR SELECTED CUSTOMER ----------------
const selectedCustomerReportDetailQuery = useQuery({
  queryKey: computed(() => [
    'pp-ar-customer-total-due',
    tenantId.value ?? 0,
    selectedCustomerId.value ?? 0,
  ]),
  queryFn: async () => {
    const id = tenantId.value;
    const custId = selectedCustomerId.value;
    if (id == null || custId == null) return [];
    return ppBillsRepository.getCustomerReportDetail(id, custId);
  },
  enabled: computed(() => tenantId.value != null && selectedCustomerId.value != null),
});

const selectedCustomerDueByCurrency = computed(() => {
  const billsList = selectedCustomerReportDetailQuery.data.value ?? [];
  const totals = new Map<string, number>();
  for (const bill of billsList) {
    if (bill.status === 'draft' || bill.status === 'voided') continue;
    const ccy = bill.currency_code?.trim().toUpperCase() || 'BDT';
    totals.set(ccy, (totals.get(ccy) ?? 0) + Number(bill.due_amount ?? 0));
  }
  if (totals.size === 0) {
    const fallbackCcy = selectedCustomer.value?.currency_code?.trim().toUpperCase() || 'BDT';
    return [{ currencyCode: fallbackCcy, totalDue: 0 }];
  }
  return Array.from(totals.entries())
    .map(([currencyCode, totalDue]) => ({
      currencyCode,
      totalDue: Math.round(totalDue * 100) / 100,
    }))
    .sort((a, b) => b.totalDue - a.totalDue || a.currencyCode.localeCompare(b.currencyCode));
});

const selectedCustomerDraftBillIds = computed(() =>
  (selectedCustomerReportDetailQuery.data.value ?? [])
    .filter((b) => b.status === 'draft' && b.bill_id > 0)
    .map((b) => b.bill_id),
);

const booksTenantIdRef = computed(() => tenantId.value ?? 0);
const customerCashbookEnabled = computed(
  () => tenantId.value != null && customerProfileId.value != null,
);
const customerCashbookBundlesQuery = useProfileCashbookBundlesQuery(
  booksTenantIdRef,
  customerProfileId,
  customerCashbookEnabled,
);

const selectedCustomerBalanceByCurrency = computed(() => {
  const rows = customerCashbookBundlesQuery.data.value ?? [];
  const totals = new Map<string, number>();
  for (const row of rows) {
    const ccy = row.currencyCode?.trim().toUpperCase() || 'BDT';
    totals.set(ccy, (totals.get(ccy) ?? 0) + Number(row.amount ?? 0));
  }
  if (totals.size === 0) {
    const fallbackCcy = selectedCustomer.value?.currency_code?.trim().toUpperCase() || 'BDT';
    return [{ currencyCode: fallbackCcy, balance: 0 }];
  }
  return Array.from(totals.entries())
    .map(([currencyCode, balance]) => ({
      currencyCode,
      balance: Math.round(balance * 100) / 100,
    }))
    .sort((a, b) => b.balance - a.balance || a.currencyCode.localeCompare(b.currencyCode));
});

const customerBalancePayPlans = computed(() => {
  if (customerProfileId.value == null) return [];
  return buildCustomerBalancePayPlans(
    selectedCustomerReportDetailQuery.data.value ?? [],
    customerCashbookBundlesQuery.data.value ?? [],
  );
});

const bundlesQuery = usePpCustomerBundlesInfiniteQuery(tenantId, customerProfileId);

const bundles = bundlesQuery.items;
const onLoadMoreBundles = async (_index: number, done: (stop?: boolean) => void) => {
  if (!bundlesQuery.hasNextPage.value) {
    done(true);
    return;
  }
  try {
    await bundlesQuery.fetchNextPage();
  } finally {
    done(!bundlesQuery.hasNextPage.value);
  }
};

const openBundleOptions = computed(() =>
  bundles.value
    .filter((b) => b.status === 'open')
    .map((b) => ({
      label: b.title && b.title !== b.bundle_no ? `${b.bundle_no} — ${b.title}` : b.bundle_no ?? `#${b.id}`,
      value: b.id,
    })),
);

const storeOrderFilter = ref<PpArStoreOrderGroupFilter>('store');
const storeOrderFilterOptions: ReadonlyArray<{ value: PpArStoreOrderGroupFilter; label: string }> = [
  { value: 'store', label: 'All' },
  { value: 'ready', label: 'Ready' },
  { value: 'billed', label: 'Billed' },
  { value: 'not_billed_not_ready', label: 'Pending' },
];

const storeOrderGroupsQuery = usePpArStoreOrderGroupsInfiniteQuery(
  tenantId,
  selectedCustomerId,
  storeOrderFilter,
);

const onLoadMoreStoreOrders = async (_index: number, done: (stop?: boolean) => void) => {
  if (!storeOrderGroupsQuery.hasNextPage.value) {
    done(true);
    return;
  }
  try {
    await storeOrderGroupsQuery.fetchNextPage();
  } finally {
    done(!storeOrderGroupsQuery.hasNextPage.value);
  }
};

const storeOrderGroups = computed<StoreOrderGroup[]>(() =>
  storeOrderGroupsQuery.items.value.map((row) => ({
    key: row.key,
    storeHost: row.store_host,
    orderNo: row.order_no,
    orderLines: row.order_lines,
    billableLines: row.billable_lines,
    bills: row.bills,
    hasChargesBill: row.has_charges_bill,
  })),
);

const ordersByStore = computed(() => {
  const byStore = new Map<string, StoreOrderGroup[]>();
  for (const grp of storeOrderGroups.value) {
    const list = byStore.get(grp.storeHost);
    if (list) {
      list.push(grp);
    } else {
      byStore.set(grp.storeHost, [grp]);
    }
  }
  return [...byStore.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([storeHost, orders]) => ({
      storeHost,
      orders,
    }));
});

const selectedOrderGroup = computed(
  () => storeOrderGroups.value.find((g) => g.key === selectedOrderKey.value) ?? null,
);

watch(selectedCustomerId, (newId, oldId) => {
  if (newId === oldId) return;
  workspaceTab.value = 'orders';
  activeView.value = null;
  selectedOrderKey.value = null;
  selectedBundleId.value = null;
  selectedBillId.value = null;
  createTargetBundleId.value = null;
  createRate.value = null;
  createNote.value = '';
  createApplyProfitOnFees.value = true;
});

const workspaceTabs = computed<TfDrawerSectionTab[]>(() => [
  {
    name: 'orders',
    icon: 'ph ph-storefront',
    label: 'Store Orders & Billing',
    count: storeOrderGroups.value.length,
    activeColor: 'primary',
  },
  {
    name: 'bundles',
    icon: 'ph ph-paperclip',
    label: 'Bundles & Cargo',
    count: bundles.value.length,
    activeColor: 'secondary',
  },
]);

const onWorkspaceTabChange = (tab: string | number) => {
  if (tab === 'orders') {
    if (activeView.value === 'bundle') {
      activeView.value = selectedOrderKey.value ? 'order' : null;
    }
  } else if (activeView.value === 'order') {
    activeView.value = selectedBundleId.value != null ? 'bundle' : null;
  }
};

watch(
  [selectedCustomerId, activeView, selectedOrderKey, selectedBundleId, selectedBillId],
  ([customerId, view, orderKey, bundleId, billId]) => {
    const nextQuery: Record<string, any> = { ...route.query };
    delete nextQuery.customer;
    delete nextQuery.view;
    delete nextQuery.order;
    delete nextQuery.bundle;
    delete nextQuery.bill;

    if (customerId != null) {
      nextQuery.customer = String(customerId);
      if (view === 'order' && orderKey) {
        nextQuery.view = 'order';
        nextQuery.order = orderKey;
      } else if (view === 'bundle' && bundleId != null) {
        nextQuery.view = 'bundle';
        nextQuery.bundle = String(bundleId);
      } else if (view === 'bill' && billId != null) {
        nextQuery.view = 'bill';
        nextQuery.bill = String(billId);
      }
    }

    const same =
      (route.query.customer ?? undefined) === nextQuery.customer &&
      (route.query.view ?? undefined) === nextQuery.view &&
      (route.query.order ?? undefined) === nextQuery.order &&
      (route.query.bundle ?? undefined) === nextQuery.bundle &&
      (route.query.bill ?? undefined) === nextQuery.bill;

    if (!same) {
      void router.replace({ query: nextQuery });
    }
  },
);

const selectBundle = (bundleId: number) => {
  workspaceTab.value = 'bundles';
  activeView.value = 'bundle';
  selectedBundleId.value = bundleId;
};

const selectStoreOrder = (key: string) => {
  workspaceTab.value = 'orders';
  activeView.value = 'order';
  selectedOrderKey.value = key;
};

const selectBillForEdit = (billId: number, orderKey?: string | null) => {
  activeView.value = 'bill';
  selectedBillId.value = billId;
  if (orderKey) {
    selectedOrderKey.value = orderKey;
  }
};

// ---------------- STORE ORDER MODE: CREATE DRAFT AR BILL ----------------
const createSelectedIds = ref<number[]>([]);
const createBillQty = reactive<Record<number, number>>({});
const createProfitPct = ref<number>(0);

watch(
  selectedCustomer,
  (cust) => {
    createProfitPct.value = Number(cust?.profit_rate ?? 8);
  },
  { immediate: true },
);
const createRate = ref<number | null>(null);
const createNote = ref('');
const createTargetBundleId = ref<number | null>(null);
const createShippingFee = ref<number>(0);
const createTaxFee = ref<number>(0);
const createOtherFee = ref<number>(0);
const createApplyProfitOnFees = ref(true);
const createApFeeAllocations = ref<PpArApFeeAllocation[]>([]);
const extrasAutoAppliedSig = ref('');
const bulkOrderNoInput = ref('');
const inlineBundleTargetByBillId = reactive<Record<number, number | null>>({});

const resetCreateFormState = () => {
  for (const k of Object.keys(createBillQty)) delete createBillQty[Number(k)];
  createProfitPct.value = Number(selectedCustomer.value?.profit_rate ?? 8);
  createRate.value = null;
  createNote.value = '';
  createTargetBundleId.value = null;
  createShippingFee.value = 0;
  createTaxFee.value = 0;
  createOtherFee.value = 0;
  createApplyProfitOnFees.value = true;
  createApFeeAllocations.value = [];
  extrasAutoAppliedSig.value = '';
  bulkOrderNoInput.value = '';
};

watch(
  () => selectedOrderGroup.value?.key ?? null,
  () => {
    const grp = selectedOrderGroup.value;
    resetCreateFormState();
    if (!grp) {
      createSelectedIds.value = [];
      return;
    }
    const selectable = selectableLinesForGroup(grp);
    createSelectedIds.value = selectable.map((l) => l.id);
    for (const l of selectable) {
      createBillQty[l.id] = ppArBillableQty(l);
    }
  },
  { immediate: true },
);

const billableLineById = computed(() => {
  const map = new Map<number, PpArBillableLine>();
  for (const l of selectedOrderGroup.value?.billableLines ?? []) {
    map.set(l.id, l);
  }
  return map;
});

const availableQtyForLine = (lineId: number) => {
  const billable = billableLineById.value.get(lineId);
  const orderLine = selectedOrderGroup.value?.orderLines.find((l) => l.id === lineId);
  if (!billable && !orderLine) return 0;
  return ppArBillableQty({ ...(orderLine ?? billable), ...(billable ?? {}) } as any);
};

const displayOrderLines = computed<PpOrderLine[]>(() => {
  const orderLines = selectedOrderGroup.value?.orderLines ?? [];
  if (orderLines.length > 0) return orderLines;
  return selectedOrderGroup.value?.billableLines ?? [];
});

const createSelectedIdSet = computed(() => new Set(createSelectedIds.value));
const createSelectedLines = computed(() => {
  const grp = selectedOrderGroup.value;
  if (!grp) return [];
  return selectableLinesForGroup(grp).filter((l) => createSelectedIdSet.value.has(l.id));
});

const allCreateSelected = computed(() => {
  const grp = selectedOrderGroup.value;
  if (!grp) return false;
  const lines = selectableLinesForGroup(grp);
  return lines.length > 0 && createSelectedIds.value.length === lines.length;
});

const toggleAllCreateLines = (val: boolean) => {
  const grp = selectedOrderGroup.value;
  const lines = grp ? selectableLinesForGroup(grp) : [];
  createSelectedIds.value = val ? lines.map((l) => l.id) : [];
};

const toggleCreateLine = (lineId: number) => {
  if (availableQtyForLine(lineId) <= 0) return;
  if (createSelectedIdSet.value.has(lineId)) {
    createSelectedIds.value = createSelectedIds.value.filter((id) => id !== lineId);
  } else {
    createSelectedIds.value = [...createSelectedIds.value, lineId];
  }
};

const setCreateBillQty = (lineId: number, raw: string | number | null, max: number) => {
  const n = Number(raw);
  createBillQty[lineId] = Number.isFinite(n) && n >= 0 ? Math.min(n, max) : 0;
};

const createSourceCurrency = computed(() => {
  const first = createSelectedLines.value[0]?.currency_code?.trim().toUpperCase();
  return first || '';
});

const createEffectiveRate = computed(() =>
  createSourceCurrency.value === 'BDT' ? 1 : Number(createRate.value || 0),
);

const createApExtrasSummaryQuery = useQuery({
  queryKey: computed(() => [
    'pp-ar-ap-extras-summary',
    tenantId.value,
    selectedCustomerId.value,
    createSelectedIds.value.join(','),
  ]),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null || createSelectedIds.value.length === 0) {
      return [] as PpApExtrasSummaryRow[];
    }
    return ppBillsRepository.getArApExtrasSummary(
      id,
      selectedCustomerId.value,
      createSelectedIds.value,
    );
  },
  enabled: computed(
    () =>
      activeView.value === 'order' &&
      tenantId.value != null &&
      createSelectedIds.value.length > 0,
  ),
});

const createApExtrasSummary = computed(() => createApExtrasSummaryQuery.data.value ?? []);

const existingGroupArBillCount = computed(() => {
  const summaryCount = createApExtrasSummary.value[0]?.existing_group_ar_bill_count;
  if (summaryCount != null) return summaryCount;
  return selectedOrderGroup.value?.bills.length ?? 0;
});

watch(
  [createApExtrasSummary, createSelectedLines, () => selectedOrderGroup.value?.key],
  ([summaries, lines, key]) => {
    if (!key || lines.length === 0) return;
    const sig = `${key}:${[...lines].map((l) => l.id).sort((a, b) => a - b).join(',')}`;
    if (extrasAutoAppliedSig.value === sig) return;

    const groupBillCount =
      summaries[0]?.existing_group_ar_bill_count ??
      selectedOrderGroup.value?.bills.length ??
      0;

    if (groupBillCount > 0) {
      createShippingFee.value = 0;
      createTaxFee.value = 0;
      createOtherFee.value = 0;
      createApFeeAllocations.value = [];
      extrasAutoAppliedSig.value = sig;
      return;
    }

    let ship = 0;
    let tax = 0;
    let other = 0;
    const allocations: PpArApFeeAllocation[] = [];
    for (const s of summaries) {
      const sRem = Math.max(0, Number(s.remaining_shipping_fee || 0));
      const tRem = Math.max(0, Number(s.remaining_tax_fee || 0));
      const oRem = Math.max(0, Number(s.remaining_other_fee || 0));
      ship += sRem;
      tax += tRem;
      other += oRem;
      if (sRem > 0 || tRem > 0 || oRem > 0) {
        allocations.push({
          ap_bill_id: s.ap_bill_id,
          shipping_fee: sRem,
          tax_fee: tRem,
          other_fee: oRem,
        });
      }
    }
    if (ship === 0 && tax === 0 && other === 0) {
      const fromBatch = ppArBatchStoreFeesFromLines(lines);
      ship = fromBatch.shippingFee;
      tax = fromBatch.taxFee;
      other = fromBatch.otherFee;
    }
    if (ship === 0 && tax === 0 && other === 0) {
      ship = ppArDescriptionStoreFeesFromLines(lines).shippingFee;
    }
    createShippingFee.value = Math.round(ship * 10000) / 10000;
    createTaxFee.value = Math.round(tax * 10000) / 10000;
    createOtherFee.value = Math.round(other * 10000) / 10000;
    createApFeeAllocations.value = allocations;
    extrasAutoAppliedSig.value = sig;
  },
);

const createLineBdt = (line: PpOrderLine) => {
  const avail = availableQtyForLine(line.id);
  const qty =
    avail > 0
      ? createBillQty[line.id] ?? avail
      : Math.max(0, Number(line.ar_billed_qty ?? 0));
  if (qty <= 0) return 0;
  return ppArLineTotalBdt(
    line,
    Number(createProfitPct.value || 0),
    createEffectiveRate.value,
    qty,
  );
};

const qtyOfLine = (l: PpOrderLine) => createBillQty[l.id] ?? ppArBillableQty(l);

const createSourceSubtotal = computed(() =>
  ppArSourceSubtotal(createSelectedLines.value, qtyOfLine),
);
const createAfterProfitSubtotal = computed(() =>
  ppArAfterProfitSubtotal(createSourceSubtotal.value, Number(createProfitPct.value || 0)),
);
const createBdtTotal = computed(
  () =>
    ppArBdtGrandTotal(
      createSelectedLines.value,
      Number(createProfitPct.value || 0),
      createEffectiveRate.value,
      qtyOfLine,
    ) +
    ppArExtrasBdtTotal(
      createShippingFee.value,
      createTaxFee.value,
      createOtherFee.value,
      Number(createProfitPct.value || 0),
      createApplyProfitOnFees.value,
      createEffectiveRate.value,
    ),
);

const createGate = computed(() => gatePpArBillSelection(createSelectedLines.value));

const canCreateSubmit = computed(
  () =>
    tenantId.value != null &&
    selectedCustomerId.value != null &&
    selectedCustomerProfileGate.value.ok &&
    createSelectedLines.value.length > 0 &&
    createGate.value.ok &&
    createEffectiveRate.value > 0 &&
    createSelectedLines.value.every((l) => (createBillQty[l.id] ?? 0) > 0),
);

const syncBundleBoxesIfSelected = async (bundleId?: number | null) => {
  const id = tenantId.value;
  const bndId = bundleId ?? selectedBundleId.value;
  if (id == null || bndId == null) return;
  await ppBillsRepository.syncBundleBoxesToBilled(id, bndId);
};

type ArBundlesPageData = InfiniteData<{
  data: KernelBillBundleListItem[];
  meta: unknown;
}>;

type ArStoreOrderGroupsPageData = InfiniteData<{
  data: PpArStoreOrderGroupRow[];
  meta: unknown;
}>;

const toBundleListItem = (detail: KernelBillBundleDetail): KernelBillBundleListItem => ({
  ...detail.bundle,
  bill_count: detail.bills.length,
  total_amount: detail.summary.total_amount,
  paid_amount: detail.summary.paid_amount,
  due_amount: detail.summary.due_amount,
  written_off_amount: detail.summary.written_off_amount,
});

const patchArBundlesCache = (
  tId: number,
  profId: number | null,
  detail: KernelBillBundleDetail,
) => {
  queryClient.setQueryData(['pp-bundle-detail', tId, detail.bundle.id], detail);
  const item = toBundleListItem(detail);
  queryClient.setQueriesData<ArBundlesPageData | undefined>(
    { queryKey: ppPurchaseQueryKeys.arBundlesPage(tId, profId) },
    (prev) => {
      if (!prev) return prev;
      let found = false;
      const pages = prev.pages.map((page) => ({
        ...page,
        data: page.data.map((b) => {
          if (b.id !== item.id) return b;
          found = true;
          return item;
        }),
      }));
      if (!found && pages.length > 0) {
        pages[0] = { ...pages[0]!, data: [item, ...pages[0]!.data] };
      }
      return { ...prev, pages };
    },
  );
};

const patchArStoreOrderGroupsCache = (
  tId: number,
  custId: number | null,
  mapRow: (row: PpArStoreOrderGroupRow) => PpArStoreOrderGroupRow,
) => {
  queryClient.setQueriesData<ArStoreOrderGroupsPageData | undefined>(
    { queryKey: ppPurchaseQueryKeys.arStoreOrderGroupsPage(tId, custId) },
    (prev) => {
      if (!prev) return prev;
      return {
        ...prev,
        pages: prev.pages.map((page) => ({
          ...page,
          data: page.data.map(mapRow),
        })),
      };
    },
  );
};

const markOffscreenArListsStale = async (tId: number | null) => {
  try {
    await syncBundleBoxesIfSelected();
  } catch {
    // ignore when bundle context is stale
  }
  await Promise.all([
    queryClient.invalidateQueries({
      queryKey: ['pp-purchase-ar-bills-list', tId],
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-purchase-ar-billable-lines', tId],
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ppShipmentQueryKeys.all,
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-customer-bundles', tId],
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-bundle-boxes', tId],
      refetchType: 'none',
    }),
    // bandwidth-ok: customer total due and draft bill list are displayed in page header
    queryClient.invalidateQueries({
      queryKey: ['pp-ar-customer-total-due', tId],
    }),
    ...(tId != null && customerProfileId.value != null
      ? [
          // bandwidth-ok: customer available balance is displayed in page header
          queryClient.invalidateQueries({
            queryKey: profileCashbookBundlesQueryKey(tId, customerProfileId.value),
          }),
        ]
      : []),
  ]);
};

let latestArPageSeq = 0;

const createMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    if (id == null) throw new Error('No tenant');
    const seq = ++latestArPageSeq;
    const custId = selectedCustomerId.value;
    const profId = customerProfileId.value;
    const quantities: Record<number, number> = {};
    for (const l of createSelectedLines.value) {
      quantities[l.id] = createBillQty[l.id] ?? ppArBillableQty(l);
    }
    const submitNonce = crypto.randomUUID();
    const res = await ppBillsRepository.createArBillFromLines(
      id,
      createSelectedLines.value.map((l) => l.id),
      createProfitPct.value,
      createEffectiveRate.value,
      createNote.value,
      quantities,
      {
        shippingFee: createShippingFee.value,
        taxFee: createTaxFee.value,
        otherFee: createOtherFee.value,
        applyProfitOnFees: createApplyProfitOnFees.value,
        apFeeAllocations: createApFeeAllocations.value,
      },
      submitNonce,
    );
    let bundleDetailRes: KernelBillBundleDetail | null = null;
    if (createTargetBundleId.value != null) {
      bundleDetailRes = await billBundleRepository.addBillsToBundle(
        id,
        createTargetBundleId.value,
        [res.bill_id],
      );
      await syncBundleBoxesIfSelected(createTargetBundleId.value);
    }
    return { res, bundleDetailRes, tId: id, custId, profId, seq };
  },
  onSuccess: async ({ res, bundleDetailRes, tId, custId, profId, seq }) => {
    if (seq !== latestArPageSeq) return;
    showSuccessNotification(`Created draft AR bill ${res.invoice_no ?? `#${res.bill_id}`}.`);
    createSelectedIds.value = [];
    resetCreateFormState();
    if (bundleDetailRes?.bundle?.id) {
      patchArBundlesCache(tId, profId, bundleDetailRes);
    }
    await Promise.all([
      markOffscreenArListsStale(tId),
      // bandwidth-ok: creating AR bill updates order group bill list and line billable quantities
      queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.arStoreOrderGroupsPage(tId, custId),
      }),
    ]);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not create AR bill.');
  },
});

const onCreateSubmit = () => {
  if (!canCreateSubmit.value || createMutation.isPending.value) return;
  createMutation.mutate();
};

const groupBillIds = computed(() => {
  const ids = new Set((selectedOrderGroup.value?.bills ?? []).map((b) => b.bill_id));
  if (activeView.value === 'bill' && selectedBillId.value != null) {
    ids.add(selectedBillId.value);
  }
  return [...ids];
});

const groupCreditNotesQuery = useQuery({
  queryKey: computed(() => [
    'pp-ar-group-credit-notes',
    tenantId.value,
    groupBillIds.value.join(','),
  ]),
  queryFn: async () => {
    if (tenantId.value == null || !groupBillIds.value.length) return [] as PpArCreditNoteSummary[];
    return ppBillsRepository.listArCreditNotes(tenantId.value, groupBillIds.value);
  },
  enabled: computed(() => tenantId.value != null && groupBillIds.value.length > 0),
});

const groupCreditNotesByBillId = computed(() => {
  const map = new Map<number, PpArCreditNoteSummary[]>();
  for (const cn of groupCreditNotesQuery.data.value ?? []) {
    if (cn.parent_bill_id == null) continue;
    const list = map.get(cn.parent_bill_id) ?? [];
    list.push(cn);
    map.set(cn.parent_bill_id, list);
  }
  return map;
});

const voidArDialogOpen = ref(false);
const voidArTarget = ref<PpArBillListRow | null>(null);
const voidArReason = ref('');

const openVoidArDialog = (bill: PpArBillListRow) => {
  if (bill.paid_amount > 0) return;
  voidArTarget.value = bill;
  voidArReason.value = '';
  voidArDialogOpen.value = true;
};

const voidArBillMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const target = voidArTarget.value;
    if (id == null || !target) throw new Error('No bill selected');
    const seq = ++latestArPageSeq;
    const custId = selectedCustomerId.value;
    const bndId = selectedBundleId.value;
    const res = await ppBillsRepository.voidArBill(id, target.bill_id, voidArReason.value);
    return { res, tId: id, custId, bndId, targetBillId: target.bill_id, seq };
  },
  onSuccess: async ({ res, tId, custId, bndId, targetBillId, seq }) => {
    if (seq !== latestArPageSeq) return;
    if (res == null) {
      // bandwidth-ok: fallback refetch when void returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.arStoreOrderGroupsPage(tId, custId),
      });
      return;
    }
    voidArDialogOpen.value = false;
    showSuccessNotification('Store AR Bill voided.');
    patchArStoreOrderGroupsCache(tId, custId, (row) => ({
      ...row,
      bills: row.bills.map((b) =>
        b.bill_id === targetBillId ? { ...b, status: 'voided', due_amount: 0 } : b,
      ),
    }));
    if (bndId != null) {
      queryClient.setQueryData<KernelBillBundleDetail | null | undefined>(
        ['pp-bundle-detail', tId, bndId],
        (prev) =>
          prev
            ? {
                ...prev,
                bills: prev.bills.map((b) =>
                  b.bill_id === targetBillId ? { ...b, status: 'voided', due_amount: 0 } : b,
                ),
              }
            : prev,
      );
    }
    await Promise.all([
      markOffscreenArListsStale(tId),
      queryClient.invalidateQueries({
        queryKey: ['pp-purchase-staff-order-lines'],
        refetchType: 'none',
      }),
    ]);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to void AR bill.');
  },
});

const onConfirmVoidArBill = () => {
  if (voidArBillMutation.isPending.value) return;
  voidArBillMutation.mutate();
};

const creditNoteDialogOpen = ref(false);
const creditNoteTarget = ref<PpArBillListRow | null>(null);

const creditNoteBillQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.editArBill(tenantId.value, creditNoteTarget.value?.bill_id ?? null),
  ),
  queryFn: async () => {
    if (tenantId.value == null || creditNoteTarget.value == null) return null;
    return ppBillsRepository.getArBill(tenantId.value, creditNoteTarget.value.bill_id);
  },
  enabled: computed(
    () => creditNoteDialogOpen.value && tenantId.value != null && creditNoteTarget.value != null,
  ),
});

const openCreditNoteDialog = (bill: PpArBillListRow) => {
  creditNoteTarget.value = bill;
  creditNoteDialogOpen.value = true;
};

const onArCreditNoteCreated = async () => {
  await Promise.all([
    markOffscreenArListsStale(tenantId.value),
    // bandwidth-ok: credit note creation updates group credit notes list and totals
    queryClient.invalidateQueries({ queryKey: ['pp-ar-group-credit-notes', tenantId.value] }),
    queryClient.invalidateQueries({
      queryKey: ['pp-purchase-staff-order-lines'],
      refetchType: 'none',
    }),
  ]);
};

const assignOrderNoMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const orderNo = bulkOrderNoInput.value.trim();
    if (id == null || !orderNo) throw new Error('Order number is required');
    const seq = ++latestArPageSeq;
    const custId = selectedCustomerId.value;
    for (const line of createSelectedLines.value) {
      await ppPurchaseRequestRepository.updateLineForStaff(id, {
        lineId: line.id,
        url: line.url,
        needed_qty: line.needed_qty,
        is_added_to_cart: line.is_added_to_cart,
        placement_status: line.placement_status,
        status: line.status,
        origin_order_number: orderNo,
      });
    }
    return { orderNo, tId: id, custId, seq };
  },
  onSuccess: async ({ orderNo, tId, custId, seq }) => {
    if (seq !== latestArPageSeq) return;
    showSuccessNotification(`Assigned Order #${orderNo}.`);
    bulkOrderNoInput.value = '';
    await Promise.all([
      markOffscreenArListsStale(tId),
      // bandwidth-ok: assigning order number regroups lines into store order groups
      queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.arStoreOrderGroupsPage(tId, custId),
      }),
    ]);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not update Order #.');
  },
});

const onBulkAssignOrderNo = () => {
  if (assignOrderNoMutation.isPending.value) return;
  assignOrderNoMutation.mutate();
};

const stapleBillMutation = useMutation({
  mutationFn: async ({ bundleId, billId }: { bundleId: number; billId: number }) => {
    const id = tenantId.value;
    if (id == null) throw new Error('No tenant');
    const seq = ++latestArPageSeq;
    const custId = selectedCustomerId.value;
    const profId = customerProfileId.value;
    const detail = await billBundleRepository.addBillsToBundle(id, bundleId, [billId]);
    return { detail, tId: id, custId, profId, billId, seq };
  },
  onSuccess: async ({ detail, tId, custId, profId, billId, seq }) => {
    if (seq !== latestArPageSeq) return;
    if (!detail?.bundle?.id) {
      // bandwidth-ok: fallback refetch when staple returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.arStoreOrderGroupsPage(tId, custId),
      });
      return;
    }
    showSuccessNotification('Bill assigned to bundle.');
    patchArBundlesCache(tId, profId, detail);
    const summary = {
      bundle_id: detail.bundle.id,
      bundle_no: detail.bundle.bundle_no,
      title: detail.bundle.title,
      status: detail.bundle.status,
    };
    patchArStoreOrderGroupsCache(tId, custId, (row) => ({
      ...row,
      bills: row.bills.map((b) =>
        b.bill_id === billId
          ? {
              ...b,
              bundles: [...b.bundles.filter((bnd) => bnd.bundle_id !== detail.bundle.id), summary],
            }
          : b,
      ),
    }));
    await markOffscreenArListsStale(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not assign bill to bundle.');
  },
});

const onStapleExistingBill = (billId: number) => {
  if (stapleBillMutation.isPending.value) return;
  const bundleId = inlineBundleTargetByBillId[billId];
  if (bundleId == null) return;
  stapleBillMutation.mutate({ bundleId, billId });
};

// ---------------- BUNDLE MODE ----------------
const bundleDetailQuery = useQuery({
  queryKey: computed(() => ['pp-bundle-detail', tenantId.value, selectedBundleId.value]),
  queryFn: async () => {
    const id = tenantId.value;
    const bndId = selectedBundleId.value;
    if (id == null || bndId == null) return null;
    return billBundleRepository.getBundle(id, bndId);
  },
  enabled: computed(
    () => activeView.value === 'bundle' && tenantId.value != null && selectedBundleId.value != null,
  ),
});

const bundleDetail = computed(() => bundleDetailQuery.data.value ?? null);

const sortedBundleBills = computed(() => {
  const bills = bundleDetail.value?.bills ?? [];
  return [...bills].sort((a, b) => {
    const aCargo = a.kind === 'proxy_purchase_ar_cargo' ? 0 : 1;
    const bCargo = b.kind === 'proxy_purchase_ar_cargo' ? 0 : 1;
    return aCargo - bCargo;
  });
});

const downloadingBundlePdf = ref(false);

const onDownloadBundlePdf = async () => {
  const tId = tenantId.value;
  const detail = bundleDetail.value;
  if (tId == null || !detail || sortedBundleBills.value.length === 0 || downloadingBundlePdf.value) {
    return;
  }
  downloadingBundlePdf.value = true;
  try {
    const entries: BundlePdfBillEntry[] = await Promise.all(
      sortedBundleBills.value.map(async (item): Promise<BundlePdfBillEntry> => {
        if (item.kind === 'proxy_purchase_ar_cargo') {
          const cargo = await ppBillsRepository.getArCargoBill(tId, item.bill_id);
          return { kind: 'cargo', detail: cargo };
        }
        const product = await ppBillsRepository.getArBill(tId, item.bill_id);
        const host = typeof item.meta?.pp_store_host === 'string' ? item.meta.pp_store_host : null;
        const orderNo =
          typeof item.meta?.pp_origin_order_number === 'string'
            ? item.meta.pp_origin_order_number
            : null;
        return {
          kind: 'product',
          detail: product,
          storeHost: host,
          orderNo,
        };
      }),
    );
    await downloadBundleAllBillsPdf({
      bundleDetail: detail,
      customerName: selectedCustomerName.value,
      sortedBills: sortedBundleBills.value,
      entries,
    });
  } catch (err: unknown) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not download bundle PDF.');
  } finally {
    downloadingBundlePdf.value = false;
  }
};

const bundleDraftBillIds = computed(() =>
  (bundleDetail.value?.bills ?? [])
    .filter((b) => b.status === 'draft' && b.bill_id > 0)
    .map((b) => b.bill_id),
);

const orderGroupDraftBillIds = computed(() =>
  (selectedOrderGroup.value?.bills ?? [])
    .filter((b) => b.status === 'draft' && b.bill_id > 0)
    .map((b) => b.bill_id),
);

const issueArBillsMutation = useMutation({
  mutationFn: async (billIds: number[]) => {
    const tId = tenantId.value;
    if (tId == null) throw new Error('No tenant');
    const uniqueIds = Array.from(new Set(billIds.filter((id) => Number.isInteger(id) && id > 0)));
    if (uniqueIds.length === 0) throw new Error('No draft bills to issue.');
    const custId = selectedCustomerId.value;
    const bndId = selectedBundleId.value;
    const issuedIds: number[] = [];
    for (const billId of uniqueIds) {
      try {
        await billsRepository.issueBill(billId, { tenantId: tId });
        issuedIds.push(billId);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Failed to issue AR bill.';
        const prefix =
          issuedIds.length > 0
            ? `Issued ${issuedIds.length} of ${uniqueIds.length} bills before error: `
            : '';
        throw Object.assign(new Error(`${prefix}${msg}`), {
          issuedIds,
          tId,
          custId,
          bndId,
        });
      }
    }
    return { issuedIds, tId, custId, bndId };
  },
  onSuccess: async ({ issuedIds, tId, custId, bndId }) => {
    showSuccessNotification(
      issuedIds.length === 1 ? 'AR bill issued.' : `Issued ${issuedIds.length} AR bills.`,
    );
    const issuedSet = new Set(issuedIds);
    patchArStoreOrderGroupsCache(tId, custId, (row) => ({
      ...row,
      bills: row.bills.map((b) =>
        issuedSet.has(b.bill_id) ? { ...b, status: 'issued' } : b,
      ),
    }));
    if (bndId != null) {
      queryClient.setQueryData<KernelBillBundleDetail | null | undefined>(
        ['pp-bundle-detail', tId, bndId],
        (prev) =>
          prev
            ? {
                ...prev,
                bills: prev.bills.map((b) =>
                  issuedSet.has(b.bill_id) ? { ...b, status: 'issued' } : b,
                ),
              }
            : prev,
      );
    }
    await Promise.all([
      markOffscreenArListsStale(tId),
      ...issuedIds.map((billId) =>
        // bandwidth-ok: issued bill detail pane needs refreshed status and server fields
        queryClient.invalidateQueries({
          queryKey: ppPurchaseQueryKeys.editArBill(tId, billId),
        }),
      ),
      ...(bndId != null
        ? [
            // bandwidth-ok: issuing bills updates active bundle bill statuses and totals
            queryClient.invalidateQueries({ queryKey: ['pp-bundle-detail', tId, bndId] }),
          ]
        : []),
      queryClient.invalidateQueries({
        queryKey: ['pp-purchase-staff-order-lines'],
        refetchType: 'none',
      }),
    ]);
  },
  onError: async (err: unknown) => {
    const partial = err as { issuedIds?: number[]; tId?: number; bndId?: number | null };
    if (partial?.issuedIds?.length && partial.tId != null) {
      await markOffscreenArListsStale(partial.tId);
      if (partial.bndId != null) {
        // bandwidth-ok: partial issue failure requires resyncing active bundle detail
        await queryClient.invalidateQueries({
          queryKey: ['pp-bundle-detail', partial.tId, partial.bndId],
        });
      }
    }
    showErrorNotification(err instanceof Error ? err.message : 'Failed to issue AR bill.');
  },
});

const issueArDialogOpen = ref(false);
const issueArTargetBillIds = ref<number[]>([]);
const issueArTargetLabel = ref('');

const openIssueArDialog = (billIds: number[], label?: string) => {
  const uniqueIds = Array.from(new Set(billIds.filter((id) => Number.isInteger(id) && id > 0)));
  if (uniqueIds.length === 0) return;
  issueArTargetBillIds.value = uniqueIds;
  issueArTargetLabel.value =
    label
    ?? (uniqueIds.length === 1 ? `bill #${uniqueIds[0]}` : `${uniqueIds.length} draft bills`);
  issueArDialogOpen.value = true;
};

const onConfirmIssueArBills = () => {
  if (issueArBillsMutation.isPending.value) return;
  issueArBillsMutation.mutate(issueArTargetBillIds.value, {
    onSuccess: () => {
      issueArDialogOpen.value = false;
      issueArTargetBillIds.value = [];
      issueArTargetLabel.value = '';
    },
  });
};

const applyBalanceDialogOpen = ref(false);

const openApplyBalanceDialog = () => {
  if (customerBalancePayPlans.value.length === 0) return;
  applyBalanceDialogOpen.value = true;
};

const applyBalanceToBillsMutation = useMutation({
  mutationFn: async () => {
    const tId = tenantId.value;
    const profId = customerProfileId.value;
    const custId = selectedCustomerId.value;
    const bndId = selectedBundleId.value;
    if (tId == null || profId == null) {
      throw new Error('Customer finance profile is not ready.');
    }
    const plans = customerBalancePayPlans.value;
    if (plans.length === 0) {
      throw new Error('No available balance to apply to open AR bills.');
    }
    const appliedSummaries: string[] = [];
    let totalBillsCount = 0;
    for (const plan of plans) {
      await moneyKernelRepository.payBills({
        tenantId: tId,
        payerProfileId: profId,
        fromPotId: plan.fromPotId,
        amount: plan.applyAmount,
        allocations: plan.allocations.map((a) => ({ bill_id: a.bill_id, amount: a.amount })),
        bundleDebits: plan.bundleDebits,
        toPotId: undefined,
        meta: {
          source: 'pp_ar_apply_balance',
          method_code: 'cashbook',
          note: 'Applied available customer balance to AR bills (tenant main bundle)',
        },
        idempotencyKey: createPayIdempotencyKey(),
      });
      appliedSummaries.push(`${plan.currencyCode} ${formatAmountBdt(plan.applyAmount)}`);
      totalBillsCount += plan.allocations.length;
    }
    return { tId, profId, custId, bndId, appliedSummaries, totalBillsCount };
  },
  onSuccess: async ({ tId, profId, custId, bndId, appliedSummaries, totalBillsCount }) => {
    applyBalanceDialogOpen.value = false;
    showSuccessNotification(
      `Applied ${appliedSummaries.join(', ')} across ${totalBillsCount} bill${totalBillsCount === 1 ? '' : 's'} to tenant Main bundle.`,
    );
    await Promise.all([
      markOffscreenArListsStale(tId),
      // bandwidth-ok: applying balance updates customer cashbook balance shown in header
      queryClient.invalidateQueries({ queryKey: profileCashbookBundlesQueryKey(tId, profId) }),
      ...(custId != null
        ? [
            // bandwidth-ok: applying balance updates bill paid/due amounts in store order groups
            queryClient.invalidateQueries({
              queryKey: ppPurchaseQueryKeys.arStoreOrderGroupsPage(tId, custId),
            }),
          ]
        : []),
      ...(bndId != null
        ? [
            // bandwidth-ok: applying balance updates bill paid/due amounts in active bundle
            queryClient.invalidateQueries({ queryKey: ['pp-bundle-detail', tId, bndId] }),
          ]
        : []),
      // bandwidth-ok: applying balance updates open bill detail paid/due amounts
      queryClient.invalidateQueries({ queryKey: ['pp-purchase-edit-ar-bill', tId] }),
    ]);
  },
  onError: (err: unknown) => {
    showErrorNotification(
      err instanceof Error ? err.message : 'Failed to apply customer balance to AR bills.',
    );
  },
});

const onConfirmApplyBalance = () => {
  if (applyBalanceToBillsMutation.isPending.value) return;
  applyBalanceToBillsMutation.mutate();
};

const deleteDraftBillMutation = useMutation({
  mutationFn: async (billId: number) => {
    const tId = tenantId.value;
    const custId = selectedCustomerId.value;
    const bndId = selectedBundleId.value;
    await billsRepository.deleteDraftBill(billId);
    return { billId, tId, custId, bndId };
  },
  onSuccess: async ({ billId, tId, custId, bndId }) => {
    showSuccessNotification('Draft bill deleted.');
    if (activeView.value === 'bill' && selectedBillId.value === billId) {
      selectedBillId.value = null;
      activeView.value =
        workspaceTab.value === 'bundles' && bndId != null
          ? 'bundle'
          : selectedOrderKey.value
            ? 'order'
            : null;
    }
    if (tId != null) {
      await markOffscreenArListsStale(tId);
      if (bndId != null) {
        // bandwidth-ok: deleting a bundled draft bill updates bundle bill list and totals
        await queryClient.invalidateQueries({ queryKey: ['pp-bundle-detail', tId, bndId] });
      }
      if (custId != null) {
        // bandwidth-ok: deleting a draft bill restores available line quantities in store order groups
        await queryClient.invalidateQueries({
          queryKey: ppPurchaseQueryKeys.arStoreOrderGroupsPage(tId, custId),
        });
      }
    }
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not delete draft bill.');
  },
});

const updateBundleStatusMutation = useMutation({
  mutationFn: async (status: 'open' | 'closed') => {
    const id = tenantId.value;
    const bndId = selectedBundleId.value;
    if (id == null || bndId == null) throw new Error('No bundle');
    const seq = ++latestArPageSeq;
    const profId = customerProfileId.value;
    const detail = await billBundleRepository.updateBundle({ tenantId: id, bundleId: bndId, status });
    return { detail, tId: id, bndId, profId, seq };
  },
  onSuccess: async ({ detail, tId, bndId, profId, seq }) => {
    if (seq !== latestArPageSeq) return;
    if (!detail?.bundle?.id) {
      // bandwidth-ok: fallback refetch when bundle update returns empty response
      await queryClient.invalidateQueries({ queryKey: ['pp-bundle-detail', tId, bndId] });
      return;
    }
    showSuccessNotification('Bundle updated.');
    patchArBundlesCache(tId, profId, detail);
    await markOffscreenArListsStale(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not update bundle.');
  },
});

const removeBillMutation = useMutation({
  mutationFn: async (billId: number) => {
    const id = tenantId.value;
    const bndId = selectedBundleId.value;
    if (id == null || bndId == null) throw new Error('No bundle');
    const seq = ++latestArPageSeq;
    const custId = selectedCustomerId.value;
    const profId = customerProfileId.value;
    const detail = await billBundleRepository.removeBillFromBundle(id, bndId, billId);
    return { detail, tId: id, bndId, custId, profId, billId, seq };
  },
  onSuccess: async ({ detail, tId, bndId, custId, profId, billId, seq }) => {
    if (seq !== latestArPageSeq) return;
    if (!detail?.bundle?.id) {
      // bandwidth-ok: fallback refetch when remove bill returns empty response
      await queryClient.invalidateQueries({ queryKey: ['pp-bundle-detail', tId, bndId] });
      return;
    }
    showSuccessNotification('Bill removed from bundle.');
    patchArBundlesCache(tId, profId, detail);
    patchArStoreOrderGroupsCache(tId, custId, (row) => ({
      ...row,
      bills: row.bills.map((b) =>
        b.bill_id === billId
          ? { ...b, bundles: b.bundles.filter((bnd) => bnd.bundle_id !== bndId) }
          : b,
      ),
    }));
    await markOffscreenArListsStale(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not remove bill.');
  },
});

// ---------------- DIALOGS: CREATE BUNDLE & CREATE AR CARGO BILL ----------------
const showCreateBundleDialog = ref(false);
const newBundleCustomerId = ref<number | null>(null);
const newBundleTitle = ref('');
const newBundleNote = ref('');
const selectedBundleCustomer = computed(
  () => customerGroups.value.find((g) => g.id === newBundleCustomerId.value) ?? null,
);
const selectedBundleCustomerProfileGate = computed(() =>
  gateCustomerFinanceProfile(selectedBundleCustomer.value),
);

const openCreateBundleDialog = () => {
  customerSearch.value = '';
  newBundleCustomerId.value = selectedCustomerId.value;
  newBundleTitle.value = '';
  newBundleNote.value = '';
  showCreateBundleDialog.value = true;
};

const createBundleMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const custId = newBundleCustomerId.value;
    const cust = (customersQuery.data.value ?? []).find((c) => c.id === custId) ?? null;
    if (id == null || cust == null) throw new Error('Select a customer for this bundle');
    if (cust.profile_id == null) throw new Error('Customer has no profile');
    const seq = ++latestArPageSeq;
    const detail = await billBundleRepository.createBundle({
      tenantId: id,
      bundleKind: 'proxy_purchase_ar',
      title: newBundleTitle.value.trim() || null,
      counterpartyProfileId: cust.profile_id,
      currencyCode: 'BDT',
      note: newBundleNote.value.trim() || null,
      meta: {
        pp_customer_group_id: cust.id,
        customer_name: cust.name,
        profile_id: cust.profile_id,
        profile_name: cust.name,
      },
    });
    return { detail, tId: id, profId: cust.profile_id, seq };
  },
  onSuccess: async ({ detail, tId, profId, seq }) => {
    if (seq !== latestArPageSeq) return;
    if (!detail?.bundle?.id) {
      // bandwidth-ok: fallback refetch when create bundle returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.arBundlesPage(tId, profId),
      });
      return;
    }
    showCreateBundleDialog.value = false;
    showSuccessNotification(`Created bundle ${detail.bundle.bundle_no}.`);
    if (newBundleCustomerId.value != null && newBundleCustomerId.value !== selectedCustomerId.value) {
      selectedCustomerId.value = newBundleCustomerId.value;
    }
    selectBundle(detail.bundle.id);
    patchArBundlesCache(tId, profId, detail);
    await markOffscreenArListsStale(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not create bundle.');
  },
});

const showCreateCargoDialog = ref(false);
const cargoWeightKg = ref<number>(0);
const cargoRatePerKg = ref<number>(0);
const cargoCurrency = ref('GBP');
const cargoExchangeRate = ref<number>(1);
const cargoNote = ref('');

const openCreateCargoDialog = async () => {
  cargoWeightKg.value = 0;
  cargoRatePerKg.value = 0;
  cargoCurrency.value = 'GBP';
  cargoExchangeRate.value = 1;
  cargoNote.value = '';
  showCreateCargoDialog.value = true;

  const id = tenantId.value;
  const bndId = selectedBundleId.value;
  if (id == null || bndId == null) return;
  try {
    const status = (bundleDetail.value as any)?.status === 'closed' ? 'closed' : 'open';
    const snapshot = await ppBillsRepository.loadBundleBoxesForUi(id, bndId, status);
    const totalBoxWeight = sumBundleBoxWeightKg(snapshot.boxes);
    if (totalBoxWeight > 0) {
      cargoWeightKg.value = totalBoxWeight;
    }
  } catch {
    // Keep 0 if box weights cannot be loaded; user can enter weight manually.
  }
};

const cargoEffectiveRate = computed(() =>
  cargoCurrency.value === 'BDT' ? 1 : Number(cargoExchangeRate.value || 0),
);
const cargoBdtTotal = computed(
  () => Number(cargoWeightKg.value || 0) * Number(cargoRatePerKg.value || 0) * cargoEffectiveRate.value,
);
const canSubmitCargo = computed(
  () =>
    tenantId.value != null &&
    selectedCustomerId.value != null &&
    selectedBundleId.value != null &&
    Number(cargoWeightKg.value || 0) > 0 &&
    Number(cargoRatePerKg.value || 0) > 0 &&
    cargoEffectiveRate.value > 0,
);

const createCargoMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const custId = selectedCustomerId.value;
    const bndId = selectedBundleId.value;
    if (id == null || custId == null || bndId == null) throw new Error('Missing context');
    const res = await ppBillsRepository.createArCargoBill({
      tenantId: id,
      customerGroupId: custId,
      weightKg: Number(cargoWeightKg.value),
      cargoRatePerKg: Number(cargoRatePerKg.value),
      txnCurrencyCode: cargoCurrency.value,
      booksExchangeRate: cargoEffectiveRate.value,
      note: cargoNote.value.trim() || null,
      bundleId: bndId,
    });
    return { res, tId: id, bndId };
  },
  onSuccess: async ({ res, tId, bndId }) => {
    showCreateCargoDialog.value = false;
    showSuccessNotification(`Created AR cargo bill ${res.invoice_no ?? `#${res.bill_id}`}.`);
    await Promise.all([
      markOffscreenArListsStale(tId),
      // bandwidth-ok: creating cargo bill adds a new bill and updates totals on the active bundle
      queryClient.invalidateQueries({ queryKey: ['pp-bundle-detail', tId, bndId] }),
    ]);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not create AR cargo bill.');
  },
});

const openBillDetail = (billId: number) => {
  const rawSlug = route.params.slug;
  const slug = typeof rawSlug === 'string' && rawSlug.length > 0 ? rawSlug : undefined;
  void router.push(billDetailRoute(billId, slug));
};

const openBillDetailInNewTab = (billId: number) => {
  const rawSlug = route.params.slug;
  const slug = typeof rawSlug === 'string' && rawSlug.length > 0 ? rawSlug : undefined;
  const resolved = router.resolve(billDetailRoute(billId, slug));
  const popup = window.open(resolved.href, '_blank', 'noopener,noreferrer');
  if (!popup) {
    void router.push(billDetailRoute(billId, slug));
  }
};

const openArBillPrint = (billId: number) => {
  void router.push({
    name: 'proxy-purchase-ar-bill-print-page',
    params: { billId: String(billId) },
  });
};

// ---------------- BILL EDIT / VIEW MODE ----------------
const editProfitPct = ref<number>(0);
const editRate = ref<number>(1);
const editNote = ref('');
const editShippingFee = ref<number>(0);
const editTaxFee = ref<number>(0);
const editOtherFee = ref<number>(0);
const editApplyProfitOnFees = ref(false);
const editApFeeAllocations = ref<PpArApFeeAllocation[]>([]);
const editWorkingLines = ref<PpArBillWorkingLine[]>([]);

const editBillQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.editArBill(tenantId.value, selectedBillId.value)),
  queryFn: async () => {
    const tId = tenantId.value;
    const bId = selectedBillId.value;
    if (tId == null || bId == null) throw new Error('Missing bill');
    return ppBillsRepository.getArBill(tId, bId);
  },
  enabled: computed(
    () => activeView.value === 'bill' && tenantId.value != null && selectedBillId.value != null,
  ),
});

const editBillHeader = computed(() => editBillQuery.data.value?.bill ?? null);
const isEditCargoBill = computed(
  () => editBillHeader.value?.kind === 'proxy_purchase_ar_cargo',
);
const editCargoWeightKg = ref<number>(0);
const editCargoRatePerKg = ref<number>(0);
const editBillListRow = computed(() => {
  const id = selectedBillId.value;
  if (id == null) return null;
  for (const grp of storeOrderGroups.value) {
    const found = grp.bills.find((b) => b.bill_id === id);
    if (found) return found;
  }
  return null;
});

const selectedBillOrderContext = computed(() => {
  const id = selectedBillId.value;
  if (id != null) {
    for (const grp of storeOrderGroups.value) {
      if (grp.bills.some((b) => b.bill_id === id)) {
        return { key: grp.key, storeHost: grp.storeHost, orderNo: grp.orderNo };
      }
    }
  }
  if (selectedOrderKey.value) {
    const grp = storeOrderGroups.value.find((g) => g.key === selectedOrderKey.value);
    if (grp) return { key: grp.key, storeHost: grp.storeHost, orderNo: grp.orderNo };
  }
  return null;
});

const editBillActionRow = computed<PpArBillListRow | null>(() => {
  if (editBillListRow.value) return editBillListRow.value;
  const h = editBillHeader.value;
  if (!h) return null;
  const total = Number(h.total_amount ?? 0);
  const due = Number(h.due_amount ?? 0);
  return {
    bill_id: h.bill_id,
    kind: 'proxy_purchase_ar',
    invoice_no: h.invoice_no ?? null,
    status: h.status,
    currency_code: h.currency_code ?? 'BDT',
    invoice_date: h.invoice_date ?? null,
    note: h.note ?? null,
    total_amount: total,
    paid_amount: Math.max(0, total - due),
    due_amount: due,
    written_off_amount: 0,
    created_at: '',
    updated_at: '',
    meta: {},
    counterparty_profile_id: null,
    pp_customer_group_id: selectedCustomerId.value,
    customer_group_name: selectedCustomerName.value,
    pp_store_host: null,
    pp_origin_order_number: null,
    pp_ar_bill_group_key: null,
    pp_is_group_charges_bill: false,
    bundles: [],
  };
});

watch(
  () => editBillQuery.data.value,
  (bundle) => {
    if (!bundle) return;
    editProfitPct.value = bundle.bill.profit_pct ?? 0;
    editCargoWeightKg.value = bundle.bill.weight_kg ?? 0;
    editCargoRatePerKg.value = bundle.bill.cargo_rate_per_kg ?? 0;
    editRate.value = bundle.bill.books_exchange_rate ?? 1;
    editNote.value = bundle.bill.note ?? '';
    editShippingFee.value = Number(bundle.bill.shipping_fee ?? 0);
    editTaxFee.value = Number(bundle.bill.tax_fee ?? 0);
    editOtherFee.value = Number(bundle.bill.other_fee ?? 0);
    editApplyProfitOnFees.value = Boolean(bundle.bill.apply_profit_on_fees ?? false);
    editApFeeAllocations.value = [];
    editWorkingLines.value = bundle.lines.map((l) =>
      normalizePpArBillWorkingLine({ ...l, ar_bill_id: bundle.bill.bill_id }),
    );
  },
  { immediate: true },
);

const editSourceCurrency = computed(() => {
  const fromBill = editBillHeader.value?.txn_currency_code?.trim().toUpperCase();
  if (fromBill) return fromBill;
  return editWorkingLines.value[0]?.currency_code?.trim().toUpperCase() || '';
});

const editEffectiveRate = computed(() =>
  editSourceCurrency.value === 'BDT' ? 1 : Math.max(0, Number(editRate.value) || 0),
);

const editLineIds = computed(() => editWorkingLines.value.map((l) => l.id));

const editApExtrasSummaryQuery = useQuery({
  queryKey: computed(() => [
    'pp-ar-edit-ap-extras-summary',
    tenantId.value,
    selectedCustomerId.value,
    selectedBillId.value,
    editLineIds.value.join(','),
  ]),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null || editLineIds.value.length === 0) return [] as PpApExtrasSummaryRow[];
    return ppBillsRepository.getArApExtrasSummary(
      id,
      selectedCustomerId.value,
      editLineIds.value,
      selectedBillId.value,
    );
  },
  enabled: computed(
    () =>
      activeView.value === 'bill' &&
      tenantId.value != null &&
      selectedBillId.value != null &&
      editLineIds.value.length > 0,
  ),
});

const editApExtrasSummary = computed(() => editApExtrasSummaryQuery.data.value ?? []);

const editMaxQtyForLine = (line: PpArBillWorkingLine) => {
  const billable = ppArBillableQty(line);
  return Math.max(billable, line.ar_bill_qty);
};

const setEditLineQty = (lineId: number, raw: string | number | null, max: number) => {
  const n = Number(raw);
  const clamped = Number.isFinite(n) && n >= 0 ? Math.min(n, max) : 0;
  editWorkingLines.value = editWorkingLines.value.map((l) =>
    l.id === lineId ? { ...l, ar_bill_qty: clamped } : l,
  );
};

const editSourceSubtotal = computed(() =>
  ppArSourceSubtotal(editWorkingLines.value, (l) => (l as PpArBillWorkingLine).ar_bill_qty),
);
const editAfterProfitSubtotal = computed(() =>
  ppArAfterProfitSubtotal(editSourceSubtotal.value, Number(editProfitPct.value || 0)),
);
const editBdtTotal = computed(
  () =>
    ppArBdtGrandTotal(
      editWorkingLines.value,
      Number(editProfitPct.value || 0),
      editEffectiveRate.value,
      (l) => (l as PpArBillWorkingLine).ar_bill_qty,
    ) +
    ppArExtrasBdtTotal(
      editShippingFee.value,
      editTaxFee.value,
      editOtherFee.value,
      Number(editProfitPct.value || 0),
      editApplyProfitOnFees.value,
      editEffectiveRate.value,
    ),
);

const editCargoBdtTotal = computed(
  () =>
    Math.round(
      Math.max(0, Number(editCargoWeightKg.value) || 0) *
        Math.max(0, Number(editCargoRatePerKg.value) || 0) *
        editEffectiveRate.value *
        100,
    ) / 100,
);

const canEditSave = computed(() => {
  if (editBillHeader.value?.status !== 'draft') return false;
  if (isEditCargoBill.value) {
    return (
      Number(editCargoWeightKg.value) > 0 &&
      Number(editCargoRatePerKg.value) > 0 &&
      editEffectiveRate.value > 0
    );
  }
  return (
    editWorkingLines.value.length > 0 &&
    editWorkingLines.value.every((l) => l.ar_bill_qty > 0) &&
    editEffectiveRate.value > 0 &&
    Number(editProfitPct.value ?? 0) >= 0
  );
});

const updateBillMutation = useMutation({
  mutationFn: async () => {
    const tId = tenantId.value;
    const bId = selectedBillId.value;
    if (tId == null || bId == null) throw new Error('Missing bill');
    const seq = ++latestArPageSeq;
    const custId = selectedCustomerId.value;
    const rate = editEffectiveRate.value;
    const noteText = editNote.value.trim() || null;

    if (isEditCargoBill.value) {
      const weightKg = Number(editCargoWeightKg.value || 0);
      const cargoRatePerKg = Number(editCargoRatePerKg.value || 0);
      const result = await ppBillsRepository.updateArCargoBillDraft({
        tenantId: tId,
        billId: bId,
        weightKg,
        cargoRatePerKg,
        txnCurrencyCode: editSourceCurrency.value || 'GBP',
        booksExchangeRate: rate,
        note: noteText,
      });
      return {
        result,
        tId,
        bId,
        custId,
        seq,
        isCargo: true as const,
        weightKg,
        cargoRatePerKg,
        pct: 0,
        rate,
        noteText,
        shipping: 0,
        tax: 0,
        other: 0,
        applyOnFees: false,
        submittedLines: [] as PpArBillWorkingLine[],
      };
    }

    const submittedLines = editWorkingLines.value.map((l) => ({ ...l }));
    const pct = Number(editProfitPct.value || 0);
    const shipping = Number(editShippingFee.value || 0);
    const tax = Number(editTaxFee.value || 0);
    const other = Number(editOtherFee.value || 0);
    const applyOnFees = editApplyProfitOnFees.value;
    const result = await ppBillsRepository.updateArBillDraft(
      tId,
      bId,
      submittedLines.map((l) => l.id),
      pct,
      rate,
      noteText,
      null,
      buildPpArBillQuantities(submittedLines),
      {
        shippingFee: shipping,
        taxFee: tax,
        otherFee: other,
        applyProfitOnFees: applyOnFees,
        apFeeAllocations: editApFeeAllocations.value,
      },
    );
    return {
      result,
      tId,
      bId,
      custId,
      seq,
      isCargo: false as const,
      weightKg: 0,
      cargoRatePerKg: 0,
      pct,
      rate,
      noteText,
      shipping,
      tax,
      other,
      applyOnFees,
      submittedLines,
    };
  },
  onSuccess: async ({
    result,
    tId,
    bId,
    custId,
    seq,
    isCargo,
    weightKg,
    cargoRatePerKg,
    pct,
    rate,
    noteText,
    shipping,
    tax,
    other,
    applyOnFees,
    submittedLines,
  }) => {
    if (seq !== latestArPageSeq) return;
    if (!result || typeof result !== 'object' || result.bill_id == null) {
      // bandwidth-ok: fallback refetch when update returns empty response
      await queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.editArBill(tId, bId),
      });
      return;
    }
    showSuccessNotification('Updated draft AR bill.');
    queryClient.setQueryData<PpArBillBundle | undefined>(
      ppPurchaseQueryKeys.editArBill(tId, bId),
      (prev) =>
        prev
          ? {
              ...prev,
              bill: {
                ...prev.bill,
                bill_id: result.bill_id,
                invoice_no: result.invoice_no ?? prev.bill.invoice_no,
                status: result.status ?? prev.bill.status,
                profit_pct: isCargo ? prev.bill.profit_pct : pct,
                weight_kg: isCargo ? weightKg : prev.bill.weight_kg,
                cargo_rate_per_kg: isCargo ? cargoRatePerKg : prev.bill.cargo_rate_per_kg,
                books_exchange_rate: rate,
                note: noteText,
                total_amount: result.total_amount ?? prev.bill.total_amount,
                due_amount: result.due_amount ?? prev.bill.due_amount,
                shipping_fee: isCargo ? prev.bill.shipping_fee : (result.shipping_fee ?? shipping),
                tax_fee: isCargo ? prev.bill.tax_fee : (result.tax_fee ?? tax),
                other_fee: isCargo ? prev.bill.other_fee : (result.other_fee ?? other),
                apply_profit_on_fees: isCargo ? prev.bill.apply_profit_on_fees : applyOnFees,
              },
              lines: submittedLines,
            }
          : prev,
    );
    patchArStoreOrderGroupsCache(tId, custId, (row) => ({
      ...row,
      bills: row.bills.map((b) =>
        b.bill_id === bId
          ? {
              ...b,
              invoice_no: result.invoice_no ?? b.invoice_no,
              status: result.status ?? b.status,
              total_amount: result.total_amount ?? b.total_amount,
              due_amount: result.due_amount ?? b.due_amount,
            }
          : b,
      ),
    }));
    await markOffscreenArListsStale(tId);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not update draft AR bill.');
  },
});
</script>

<style lang="scss">
@use '../components/ar-bills/arBillsShared.scss';
</style>
