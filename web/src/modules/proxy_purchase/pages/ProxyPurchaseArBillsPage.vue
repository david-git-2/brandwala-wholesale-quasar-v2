<template>
  <q-page class="q-pa-md page-fixed-layout column no-wrap overflow-hidden">
    <header class="column q-gutter-y-xs q-pb-md flex-shrink-0">
      <div class="row items-center q-gutter-sm">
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
      </div>
      <p class="text-caption q-ma-none tf-ar-bills__muted">
        Select a customer to manage bundles, bill store orders from local warehouse, and add AR cargo bills.
      </p>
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
      :limits="[18, 36]"
      class="col overflow-hidden tf-ar-bills__splitter"
    >
      <template #before>
        <div class="q-pr-sm tf-ar-bills__pane tf-ar-bills__list-pane column no-wrap">
          <!-- BUNDLES SECTION -->
          <q-card flat bordered class="column no-wrap flex-shrink-0">
            <div class="row items-center justify-between q-px-sm q-py-xs tf-ar-bills__section-header">
              <div class="row items-center q-gutter-xs">
                <q-icon name="ph ph-paperclip" size="16px" />
                <span class="text-subtitle2">Bundles</span>
                <span class="text-caption tf-ar-bills__muted">({{ bundles.length }})</span>
              </div>
              <TfBtn
                v-if="tenantId != null"
                variant="secondary"
                size="sm"
                icon="ph ph-plus"
                label="New bundle"
                @click="openCreateBundleDialog"
              />
            </div>
            <q-separator />
            <q-banner
              v-if="selectedCustomer != null && !selectedCustomerProfileGate.ok"
              dense
              rounded
              class="q-ma-sm tf-ar-bills__warn-banner"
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
            <TfSkeletonRows v-else-if="bundlesQuery.isPending.value" :rows="2" :cols="1" class="q-pa-xs" />
            <div v-else-if="bundles.length > 0" class="tf-ar-bills__bundles-scroll overflow-auto">
              <q-infinite-scroll
                :offset="80"
                :disable="!bundlesQuery.hasNextPage.value || bundlesQuery.isFetchingNextPage.value"
                @load="onLoadMoreBundles"
              >
                <q-list separator dense>
                  <q-item
                    v-for="bnd in bundles"
                    :key="bnd.id"
                    clickable
                    :active="activeView === 'bundle' && selectedBundleId === bnd.id"
                    active-class="tf-ar-bills__row--active"
                    @click="selectBundle(bnd.id)"
                  >
                    <q-item-section>
                      <q-item-label class="row items-center q-gutter-xs">
                        <span class="font-mono text-weight-medium">{{ bnd.bundle_no }}</span>
                        <span v-if="bnd.title && bnd.title !== bnd.bundle_no" class="text-caption ellipsis">
                          · {{ bnd.title }}
                        </span>
                      </q-item-label>
                      <q-item-label caption class="tf-ar-bills__muted font-mono">
                        <span v-if="bnd.meta?.profile_name || bnd.meta?.customer_name" class="q-mr-xs">
                          {{ String(bnd.meta?.profile_name || bnd.meta?.customer_name) }} ·
                        </span>
                        {{ bnd.bill_count }} bill{{ bnd.bill_count === 1 ? '' : 's' }} ·
                        {{ bnd.currency_code }} {{ bnd.total_amount.toFixed(0) }}
                        <span v-if="bnd.due_amount > 0">
                          (Due {{ bnd.due_amount.toFixed(0) }})
                        </span>
                      </q-item-label>
                    </q-item-section>
                    <q-item-section side>
                      <TfStatusBadge :status="bnd.status" :label="bnd.status" />
                    </q-item-section>
                  </q-item>
                </q-list>
                <template #loading>
                  <div class="row justify-center q-py-xs">
                    <q-spinner-dots color="primary" size="20px" />
                  </div>
                </template>
              </q-infinite-scroll>
            </div>
            <div v-else class="q-pa-sm text-caption tf-ar-bills__muted">
              No bundles yet. Click "New bundle" to create one.
            </div>
          </q-card>

          <!-- STORE ORDERS SECTION -->
          <q-card flat bordered class="col min-h-0 column no-wrap">
            <div class="row items-center justify-between q-px-sm q-py-xs tf-ar-bills__section-header">
              <div class="row items-center q-gutter-xs">
                <q-icon name="ph ph-storefront" size="16px" />
                <span class="text-subtitle2">Store Orders</span>
                <span class="text-caption tf-ar-bills__muted">({{ storeOrderGroups.length }})</span>
              </div>
            </div>
            <q-separator />
            <TfSkeletonRows
              v-if="storeOrderGroupsQuery.isPending.value"
              :rows="5"
              :cols="1"
              class="q-pa-xs"
            />
            <div v-else-if="ordersByStore.length > 0" class="col overflow-auto">
              <q-infinite-scroll
                :offset="120"
                :disable="!storeOrderGroupsQuery.hasNextPage.value || storeOrderGroupsQuery.isFetchingNextPage.value"
                @load="onLoadMoreStoreOrders"
              >
                <q-list class="tf-ar-bills__tree q-py-xs">
              <div
                v-for="store in ordersByStore"
                :key="store.storeHost"
                class="tf-ar-bills__tree-store"
              >
                <!-- LEVEL 1: STORE -->
                <q-item
                  clickable
                  dense
                  class="tf-ar-bills__tree-store-row"
                  @click="toggleStoreNode(store.storeHost)"
                >
                  <q-item-section side class="tf-ar-bills__tree-caret">
                    <q-icon
                      :name="collapsedStores[store.storeHost] ? 'ph ph-caret-right' : 'ph ph-caret-down'"
                      size="14px"
                    />
                  </q-item-section>
                  <q-item-section class="tf-ar-bills__tree-label">
                    <q-item-label class="row items-center no-wrap tf-ar-bills__tree-line">
                      <span class="text-weight-medium ellipsis col min-width-0">
                        {{ store.storeHost }}
                      </span>
                      <span class="text-caption tf-ar-bills__muted shrink-0 q-pl-xs font-mono">
                        {{ store.orders.length }}
                      </span>
                    </q-item-label>
                  </q-item-section>
                </q-item>

                <!-- LEVEL 2: ORDERS UNDER STORE -->
                <div v-show="!collapsedStores[store.storeHost]" class="tf-ar-bills__tree-children">
                  <div
                    v-for="grp in store.orders"
                    :key="grp.key"
                    class="tf-ar-bills__tree-order"
                  >
                    <q-item
                      clickable
                      dense
                      :active="activeView === 'order' && selectedOrderKey === grp.key"
                      active-class="tf-ar-bills__row--active"
                      class="tf-ar-bills__tree-order-row"
                      @click="selectStoreOrder(grp.key)"
                    >
                      <q-item-section
                        side
                        class="tf-ar-bills__tree-caret"
                        @click.stop="grp.bills.length > 0 && toggleOrderNode(grp.key)"
                      >
                        <q-icon
                          v-if="grp.bills.length > 0"
                          :name="collapsedOrders[grp.key] ? 'ph ph-caret-right' : 'ph ph-caret-down'"
                          size="14px"
                        />
                        <span v-else class="tf-ar-bills__tree-caret-spacer" />
                      </q-item-section>
                      <q-item-section class="tf-ar-bills__tree-label">
                        <q-item-label class="row items-center no-wrap tf-ar-bills__tree-line">
                          <span
                            class="font-mono text-caption ellipsis col min-width-0"
                            :class="grp.orderNo === 'NO_ORDER' ? 'tf-ar-bills__warn-text' : ''"
                          >
                            {{
                              grp.orderNo === 'NO_ORDER' ? 'No Order #' : `#${grp.orderNo}`
                            }}
                          </span>
                          <TfStatusBadge
                            v-if="
                              grp.bills.length > 0 &&
                              collapsedOrders[grp.key] &&
                              uniqueBillStatuses(grp.bills)[0]
                            "
                            class="shrink-0"
                            :status="uniqueBillStatuses(grp.bills)[0]"
                            :label="uniqueBillStatuses(grp.bills)[0]"
                          />
                          <span
                            v-if="selectableLinesForGroup(grp).length > 0"
                            class="text-caption tf-ar-bills__muted shrink-0 q-pl-xs"
                          >
                            · {{ selectableLinesForGroup(grp).length }} ready
                          </span>
                        </q-item-label>
                      </q-item-section>
                    </q-item>

                    <!-- LEVEL 3: BILLS UNDER ORDER -->
                    <div
                      v-if="grp.bills.length > 0 && !collapsedOrders[grp.key]"
                      class="tf-ar-bills__tree-bills"
                    >
                      <q-item
                        v-for="b in grp.bills"
                        :key="b.bill_id"
                        clickable
                        dense
                        :active="activeView === 'bill' && selectedBillId === b.bill_id"
                        active-class="tf-ar-bills__row--active"
                        class="tf-ar-bills__tree-bill-row"
                        @click="selectBillForEdit(b.bill_id)"
                      >
                        <q-item-section side class="tf-ar-bills__tree-caret">
                          <span class="tf-ar-bills__tree-caret-spacer" />
                        </q-item-section>
                        <q-item-section class="tf-ar-bills__tree-label">
                          <q-item-label class="row items-center no-wrap tf-ar-bills__tree-line">
                            <span class="font-mono text-caption ellipsis col min-width-0">
                              {{ b.invoice_no || `#${b.bill_id}` }}
                            </span>
                            <TfStatusBadge
                              class="shrink-0"
                              :status="b.status"
                              :label="b.status"
                            />
                            <span
                              v-if="b.pp_is_group_charges_bill"
                              class="text-caption tf-ar-bills__muted shrink-0"
                            >
                              Fees
                            </span>
                            <span class="tf-ar-bills__tree-amount font-mono text-caption">
                              {{ b.total_amount.toFixed(0) }} BDT
                            </span>
                          </q-item-label>
                        </q-item-section>
                      </q-item>
                    </div>
                  </div>
                </div>
              </div>
            </q-list>
                <template #loading>
                  <div class="row justify-center q-py-sm">
                    <q-spinner-dots color="primary" size="24px" />
                  </div>
                </template>
              </q-infinite-scroll>
            </div>
            <TfEmptyState
              v-else
              icon="ph ph-package"
              title="No store orders"
              message="No local-warehouse items or AR bills found for this customer."
              class="q-pa-md"
            />
          </q-card>
        </div>
      </template>

      <template #after>
        <div class="q-pl-sm tf-ar-bills__pane tf-ar-bills__detail-pane column no-wrap">
          <div class="col overflow-auto min-h-0">
          <!-- MODE A: STORE ORDER DETAIL & DRAFT AR BILL CREATION -->
          <template v-if="activeView === 'order' && selectedOrderGroup">
            <div class="row items-center justify-between q-gutter-sm q-pb-sm wrap">
              <div>
                <div class="text-subtitle1 text-weight-medium row items-center q-gutter-xs">
                  <span>{{ selectedOrderGroup.storeHost }}</span>
                  <q-badge
                    outline
                    :color="selectedOrderGroup.orderNo === 'NO_ORDER' ? 'warning' : 'primary'"
                    class="font-mono"
                    :label="
                      selectedOrderGroup.orderNo === 'NO_ORDER'
                        ? 'No Order #'
                        : `#${selectedOrderGroup.orderNo}`
                    "
                  />
                </div>
                <div class="text-caption tf-ar-bills__muted">
                  {{ selectableLinesForGroup(selectedOrderGroup).length }} local-warehouse item(s) ready ·
                  {{ selectedOrderGroup.bills.length }} existing AR bill(s) in this group
                </div>
              </div>
              <TfBtn
                v-if="selectableLinesForGroup(selectedOrderGroup).length > 0"
                variant="primary"
                size="md"
                icon="ph ph-receipt"
                label="Create draft AR bill"
                :loading="createMutation.isPending.value"
                :disable="!canCreateSubmit"
                @click="onCreateSubmit"
              />
            </div>
            <q-separator />

            <div class="q-pt-sm column q-gutter-sm">
              <!-- MISSING FINANCE PROFILE GUARDRAIL -->
              <q-banner
                v-if="selectedCustomer != null && !selectedCustomerProfileGate.ok && selectableLinesForGroup(selectedOrderGroup).length > 0"
                dense
                rounded
                class="tf-ar-bills__warn-banner"
              >
                <template #avatar>
                  <q-icon name="ph ph-warning" color="warning" size="20px" />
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
              <!-- NO ORDER # HELPER BANNER -->
              <q-banner
                v-if="selectedOrderGroup.orderNo === 'NO_ORDER' && selectableLinesForGroup(selectedOrderGroup).length > 0"
                dense
                rounded
                class="tf-ar-bills__warn-banner"
              >
                <template #avatar>
                  <q-icon name="ph ph-warning" color="warning" size="20px" />
                </template>
                <div class="row items-center justify-between wrap q-gutter-sm">
                  <span class="text-body2">
                    These items have no Order #. Set an Order ID below to move them into a store order group, or bill them as No Order #.
                  </span>
                  <div class="row items-center q-gutter-xs">
                    <q-input
                      v-model="bulkOrderNoInput"
                      dense
                      outlined
                      label="Order #"
                      class="tf-ar-bills__field"
                    />
                    <TfBtn
                      variant="secondary"
                      size="sm"
                      label="Apply to selected"
                      :disable="!bulkOrderNoInput.trim() || createSelectedLines.length === 0"
                      :loading="assignOrderNoMutation.isPending.value"
                      @click="onBulkAssignOrderNo"
                    />
                  </div>
                </div>
              </q-banner>

              <!-- EXISTING AR BILLS IN THIS GROUP -->
              <q-card v-if="selectedOrderGroup.bills.length > 0" flat bordered class="q-pa-sm">
                <div class="text-subtitle2 q-pb-xs">Existing AR Bills in this Store Order Group</div>
                <q-markup-table flat dense>
                  <thead>
                    <tr>
                      <th class="text-left">Invoice #</th>
                      <th class="text-left">Status</th>
                      <th class="text-right">Total (BDT)</th>
                      <th class="text-right">Paid</th>
                      <th class="text-right">Due</th>
                      <th class="text-left">Charges</th>
                      <th class="text-left">Bundle</th>
                      <th class="text-right">Actions</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr v-for="b in selectedOrderGroup.bills" :key="b.bill_id">
                      <td class="font-mono">
                        <a
                          href="javascript:void(0)"
                          class="text-primary text-weight-medium"
                          @click="selectBillForEdit(b.bill_id)"
                        >
                          {{ b.invoice_no || `#${b.bill_id}` }}
                        </a>
                        <div v-if="(groupCreditNotesByBillId.get(b.bill_id) ?? []).length > 0" class="q-pt-xs row items-center q-gutter-xs">
                          <q-badge
                            v-for="cn in groupCreditNotesByBillId.get(b.bill_id)"
                            :key="cn.bill_id"
                            outline
                            color="deep-orange"
                            class="cursor-pointer font-mono"
                            :label="`CN ${cn.invoice_no || `#${cn.bill_id}`} (-${cn.total_amount.toFixed(0)})`"
                            @click="openBillDetail(cn.bill_id)"
                          />
                        </div>
                      </td>
                      <td>
                        <TfStatusBadge :status="b.status" :label="b.status" />
                      </td>
                      <td class="text-right font-mono">{{ b.total_amount.toFixed(0) }}</td>
                      <td class="text-right font-mono">{{ b.paid_amount.toFixed(0) }}</td>
                      <td class="text-right font-mono">{{ b.due_amount.toFixed(0) }}</td>
                      <td>
                        <q-badge
                          v-if="b.pp_is_group_charges_bill"
                          outline
                          color="secondary"
                          label="Shipping & Tax"
                        />
                        <span v-else class="text-caption tf-ar-bills__muted">—</span>
                      </td>
                      <td>
                        <template v-if="b.bundles.length > 0">
                          <q-badge
                            v-for="bnd in b.bundles"
                            :key="bnd.bundle_id"
                            outline
                            color="primary"
                            class="cursor-pointer q-mr-xs"
                            :label="bnd.bundle_no || `#${bnd.bundle_id}`"
                            @click="selectBundle(bnd.bundle_id)"
                          />
                        </template>
                        <div v-else-if="openBundleOptions.length > 0" class="row items-center no-wrap q-gutter-xs">
                          <q-select
                            v-model="inlineBundleTargetByBillId[b.bill_id]"
                            dense
                            outlined
                            options-dense
                            emit-value
                            map-options
                            placeholder="Select bundle"
                            :options="openBundleOptions"
                            class="tf-ar-bills__bundle-select"
                          />
                          <TfBtn
                            variant="secondary"
                            size="sm"
                            label="Assign"
                            :disable="!inlineBundleTargetByBillId[b.bill_id]"
                            :loading="stapleBillMutation.isPending.value"
                            @click="onStapleExistingBill(b.bill_id)"
                          />
                        </div>
                        <span v-else class="text-caption tf-ar-bills__muted">No open bundle</span>
                      </td>
                      <td class="text-right">
                        <div class="row items-center justify-end no-wrap q-gutter-xs">
                          <TfBtn
                            v-if="b.status !== 'voided'"
                            variant="danger-trigger"
                            size="sm"
                            icon="ph ph-prohibit"
                            label="Void"
                            :disable="b.paid_amount > 0 || voidArBillMutation.isPending.value"
                            @click="openVoidArDialog(b)"
                          >
                            <q-tooltip v-if="b.paid_amount > 0">
                              Cannot void a paid or partially paid AR bill. Issue an AR Credit Note instead.
                            </q-tooltip>
                          </TfBtn>
                          <TfBtn
                            v-if="['issued', 'partial', 'paid', 'written_off'].includes(b.status)"
                            variant="secondary"
                            size="sm"
                            icon="ph ph-receipt"
                            label="Credit Note"
                            @click="openCreditNoteDialog(b)"
                          />
                        </div>
                      </td>
                    </tr>
                  </tbody>
                </q-markup-table>
              </q-card>

              <!-- CREATE DRAFT AR BILL FORM -->
              <template v-if="selectableLinesForGroup(selectedOrderGroup).length > 0">
                <q-card flat bordered class="q-pa-md">
                  <div class="row items-center q-gutter-sm wrap">
                    <q-input
                      v-model.number="createProfitPct"
                      class="tf-ar-bills__field"
                      type="number"
                      dense
                      outlined
                      hide-bottom-space
                      label="Profit %"
                      suffix="%"
                      input-class="font-mono"
                      :min="0"
                      step="any"
                    />
                    <q-input
                      v-model.number="createRate"
                      class="tf-ar-bills__field-wide"
                      type="number"
                      dense
                      outlined
                      hide-bottom-space
                      :label="`Rate (BDT / 1 ${createSourceCurrency || 'CCY'})`"
                      :disable="createSourceCurrency === 'BDT'"
                      input-class="font-mono"
                      :min="0"
                      step="any"
                    />
                    <q-input
                      model-value="BDT"
                      class="tf-ar-bills__field-ccy"
                      dense
                      outlined
                      hide-bottom-space
                      readonly
                      label="Books currency"
                      input-class="font-mono"
                    />
                    <q-select
                      v-model="createTargetBundleId"
                      class="tf-ar-bills__bundle-select"
                      dense
                      outlined
                      hide-bottom-space
                      options-dense
                      clearable
                      emit-value
                      map-options
                      label="Assign to bundle"
                      :options="openBundleOptions"
                    />
                    <q-input
                      v-model="createNote"
                      class="tf-ar-bills__note"
                      dense
                      outlined
                      hide-bottom-space
                      label="Note"
                    />
                  </div>

                  <div class="row items-center q-gutter-md q-mt-sm text-body2 wrap">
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
                  </div>

                  <div
                    v-if="existingGroupArBillCount > 0"
                    class="text-caption tf-ar-bills__muted q-mt-xs"
                  >
                    An earlier AR bill already exists in this store order group, so shipping &amp; tax/VAT default to 0.
                  </div>

                  <PpArStoreExtrasCard
                    v-if="createSelectedLines.length > 0"
                    :summaries="createApExtrasSummary"
                    :source-currency="createSourceCurrency"
                    :profit-pct="Number(createProfitPct || 0)"
                    :books-exchange-rate="createEffectiveRate"
                    v-model:shipping-fee="createShippingFee"
                    v-model:tax-fee="createTaxFee"
                    v-model:other-fee="createOtherFee"
                    v-model:apply-profit-on-fees="createApplyProfitOnFees"
                    @update:allocations="createApFeeAllocations = $event"
                  />

                  <div v-if="!createGate.ok && createSelectedLines.length > 0" class="text-negative text-caption q-mt-xs">
                    {{ createGate.reason }}
                  </div>
                </q-card>
              </template>

              <!-- UNIFIED ORDER ITEMS TABLE -->
              <q-card v-if="displayOrderLines.length > 0" flat bordered>
                <div class="row items-center justify-between q-px-sm q-py-xs tf-ar-bills__section-header">
                  <span class="text-subtitle2">Order Items ({{ displayOrderLines.length }})</span>
                  <span class="text-caption tf-ar-bills__muted">
                    Select items &amp; enter delivered quantity to bill
                  </span>
                </div>
                <q-separator />
                <q-markup-table flat dense>
                  <thead>
                    <tr>
                      <th class="text-center" style="width: 40px">
                        <q-checkbox
                          :model-value="allCreateSelected"
                          dense
                          :disable="selectableLinesForGroup(selectedOrderGroup).length === 0"
                          @update:model-value="toggleAllCreateLines"
                        />
                      </th>
                      <th class="text-left">Item</th>
                      <th class="text-center">Status</th>
                      <th class="text-right">Local WH</th>
                      <th class="text-right">Delivered qty</th>
                      <th class="text-right">Customer price</th>
                      <th class="text-right">After profit</th>
                      <th class="text-right">Line (BDT)</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr v-for="line in displayOrderLines" :key="line.id">
                      <td class="text-center">
                        <q-badge
                          v-if="
                            availableQtyForLine(line.id) <= 0 &&
                            ((line.ar_billed_qty ?? 0) > 0 || (line.ar_bills?.length ?? 0) > 0)
                          "
                          outline
                          color="positive"
                          label="In bill"
                        />
                        <q-checkbox
                          v-else
                          :model-value="createSelectedIdSet.has(line.id)"
                          dense
                          :disable="availableQtyForLine(line.id) <= 0"
                          @update:model-value="toggleCreateLine(line.id)"
                        />
                      </td>
                      <td>
                        <div class="row items-center no-wrap q-gutter-sm q-py-xs">
                          <q-avatar rounded size="96px" class="tf-ar-bills__thumb shrink-0">
                            <img
                              v-if="line.image_url"
                              :src="line.image_url"
                              :alt="line.product_name || 'Item image'"
                              style="object-fit: cover"
                            />
                            <q-icon v-else name="ph ph-image" size="32px" color="grey-5" />
                          </q-avatar>
                          <div class="min-width-0">
                            <div class="text-weight-medium">
                              {{ line.product_name || line.description || line.url || `Line #${line.id}` }}
                            </div>
                            <div class="text-caption tf-ar-bills__muted font-mono">
                              Ordered: {{ line.needed_qty }}
                              <template v-if="(line.ar_billed_qty ?? 0) > 0">
                                · Billed: {{ line.ar_billed_qty }}
                              </template>
                            </div>
                          </div>
                        </div>
                      </td>
                      <td class="tf-ar-bills__status-cell">
                        <div
                          class="tf-ar-bills__status-fill column items-center justify-center q-gutter-xs"
                          :class="ppPlacementCellClass(lineQtyStatusForCreate(line).statusKey)"
                        >
                          <div class="row items-center justify-center q-gutter-xs no-wrap">
                            <TfStatusBadge
                              :status="lineQtyStatusForCreate(line).statusKey"
                              :label="lineQtyStatusForCreate(line).label"
                            />
                            <q-icon
                              v-if="lineQtyStatusForCreate(line).warnings.length"
                              name="ph ph-warning"
                              color="warning"
                              size="15px"
                            >
                              <q-tooltip>{{ lineQtyStatusForCreate(line).warnings.join(' | ') }}</q-tooltip>
                            </q-icon>
                          </div>
                          <span class="text-caption">
                            {{ lineQtyStatusForCreate(line).description }}
                          </span>
                        </div>
                      </td>
                      <td class="text-right font-mono">
                        <q-badge
                          :color="lineLocalWarehouseQty(line) > 0 ? 'positive' : 'grey-6'"
                          :outline="lineLocalWarehouseQty(line) === 0"
                          class="font-mono"
                          :label="`${lineLocalWarehouseQty(line)}`"
                        />
                        <div
                          v-if="
                            availableQtyForLine(line.id) > 0 &&
                            availableQtyForLine(line.id) !== lineLocalWarehouseQty(line)
                          "
                          class="text-caption tf-ar-bills__muted"
                        >
                          Avail: {{ availableQtyForLine(line.id) }}
                        </div>
                      </td>
                      <td class="text-right">
                        <q-input
                          v-if="availableQtyForLine(line.id) > 0"
                          :model-value="createBillQty[line.id] ?? availableQtyForLine(line.id)"
                          type="number"
                          dense
                          outlined
                          class="tf-ar-bills__qty"
                          input-class="text-right font-mono"
                          :min="0"
                          :max="availableQtyForLine(line.id)"
                          step="any"
                          @update:model-value="setCreateBillQty(line.id, $event, availableQtyForLine(line.id))"
                        />
                        <span v-else class="text-caption tf-ar-bills__muted font-mono">—</span>
                      </td>
                      <td class="text-right font-mono">
                        {{ (line.unit_price ?? 0).toFixed(2) }} {{ line.currency_code || '' }}
                      </td>
                      <td class="text-right font-mono">
                        {{ ((line.unit_price ?? 0) * (1 + Number(createProfitPct || 0) / 100)).toFixed(2) }}
                      </td>
                      <td class="text-right font-mono text-weight-medium">
                        {{ createLineBdt(line) }}
                      </td>
                    </tr>
                  </tbody>
                </q-markup-table>
              </q-card>
            </div>
          </template>

          <!-- MODE B: BUNDLE DETAIL & AR CARGO BILL CREATION -->
          <template v-else-if="activeView === 'bundle' && selectedBundleId != null">
            <TfSkeletonRows v-if="bundleDetailQuery.isPending.value" :rows="4" :cols="1" />
            <template v-else-if="bundleDetail">
              <div class="row items-center justify-between q-gutter-sm q-pb-sm wrap">
                <div class="row items-center q-gutter-xs">
                  <span class="text-h6 font-mono">{{ bundleDetail.bundle.bundle_no }}</span>
                  <span v-if="bundleDetail.bundle.title" class="text-subtitle1">
                    — {{ bundleDetail.bundle.title }}
                  </span>
                  <TfStatusBadge
                    :status="bundleDetail.bundle.status"
                    :label="bundleDetail.bundle.status"
                  />
                </div>
                <div class="row items-center q-gutter-xs">
                  <TfBtn
                    v-if="bundleDetail.bundle.status === 'open'"
                    variant="primary"
                    size="sm"
                    icon="ph ph-airplane-takeoff"
                    label="Create AR Cargo Bill"
                    @click="openCreateCargoDialog"
                  />
                  <TfBtn
                    v-if="bundleDetail.bundle.status === 'open'"
                    variant="tertiary"
                    size="sm"
                    icon="ph ph-lock-simple"
                    label="Close bundle"
                    :loading="updateBundleStatusMutation.isPending.value"
                    @click="updateBundleStatusMutation.mutate('closed')"
                  />
                  <TfBtn
                    v-else-if="bundleDetail.bundle.status === 'closed'"
                    variant="tertiary"
                    size="sm"
                    icon="ph ph-lock-simple-open"
                    label="Reopen"
                    :loading="updateBundleStatusMutation.isPending.value"
                    @click="updateBundleStatusMutation.mutate('open')"
                  />
                </div>
              </div>
              <q-separator />

              <div class="row q-gutter-lg text-body2 q-py-sm">
                <span>
                  Bills: <strong class="font-mono">{{ bundleDetail.summary.bill_count }}</strong>
                </span>
                <span>
                  Total:
                  <strong class="font-mono">
                    {{ bundleDetail.bundle.currency_code }} {{ bundleDetail.summary.total_amount.toFixed(2) }}
                  </strong>
                </span>
                <span>
                  Paid:
                  <strong class="font-mono">
                    {{ bundleDetail.bundle.currency_code }} {{ bundleDetail.summary.paid_amount.toFixed(2) }}
                  </strong>
                </span>
                <span>
                  Due:
                  <strong class="font-mono">
                    {{ bundleDetail.bundle.currency_code }} {{ bundleDetail.summary.due_amount.toFixed(2) }}
                  </strong>
                </span>
              </div>

              <PpBundlePackingCard
                v-if="tenantId != null"
                :tenant-id="tenantId"
                :bundle-id="bundleDetail.bundle.id"
                :bundle-status="bundleDetail.bundle.status"
                @changed="() => void bundleDetailQuery.refetch()"
              />

              <q-card flat bordered>
                <q-markup-table v-if="bundleDetail.bills.length > 0" flat dense>
                  <thead>
                    <tr>
                      <th class="text-left">Invoice #</th>
                      <th class="text-left">Type</th>
                      <th class="text-left">Store / Order</th>
                      <th class="text-left">Status</th>
                      <th class="text-right">Total</th>
                      <th class="text-right">Due</th>
                      <th class="text-right" />
                    </tr>
                  </thead>
                  <tbody>
                    <tr v-for="item in bundleDetail.bills" :key="item.bill_id">
                      <td class="font-mono">
                        <a
                          href="javascript:void(0)"
                          class="text-primary text-weight-medium"
                          @click="openBillDetail(item.bill_id)"
                        >
                          {{ item.invoice_no || `#${item.bill_id}` }}
                        </a>
                      </td>
                      <td>
                        {{ item.kind === 'proxy_purchase_ar_cargo' ? 'AR Cargo' : 'AR Product' }}
                      </td>
                      <td>
                        <q-badge
                          v-if="item.kind === 'proxy_purchase_ar' && item.meta?.pp_store_host"
                          outline
                          color="primary"
                          class="font-mono"
                          :label="`${String(item.meta.pp_store_host)} · ${
                            item.meta.pp_origin_order_number === 'NO_ORDER'
                              ? 'No Order #'
                              : `#${String(item.meta.pp_origin_order_number ?? '')}`
                          }`"
                        />
                        <span v-else class="text-caption tf-ar-bills__muted">—</span>
                      </td>
                      <td>
                        <TfStatusBadge :status="item.status" :label="item.status" />
                      </td>
                      <td class="text-right font-mono">
                        {{ item.currency_code }} {{ item.total_amount.toFixed(2) }}
                      </td>
                      <td class="text-right font-mono">
                        {{ item.currency_code }} {{ item.due_amount.toFixed(2) }}
                      </td>
                      <td class="text-right">
                        <TfBtn
                          v-if="bundleDetail.bundle.status === 'open'"
                          variant="tertiary"
                          size="sm"
                          icon="ph ph-link-break"
                          label="Unstaple"
                          :loading="removeBillMutation.isPending.value"
                          @click="removeBillMutation.mutate(item.bill_id)"
                        />
                      </td>
                    </tr>
                  </tbody>
                </q-markup-table>
                <TfEmptyState
                  v-else
                  icon="ph ph-paperclip"
                  title="Bundle is empty"
                  message="Assign AR product bills from Store Orders or click Create AR Cargo Bill above."
                  class="q-pa-lg"
                />
              </q-card>
            </template>
          </template>

          <!-- MODE C: AR BILL EDIT / VIEW -->
          <template v-else-if="activeView === 'bill' && selectedBillId != null">
            <TfSkeletonRows v-if="editBillQuery.isPending.value" :rows="5" :cols="1" />
            <template v-else-if="editBillHeader">
              <div class="row items-center justify-between q-gutter-sm q-pb-sm wrap">
                <div class="row items-center q-gutter-xs">
                  <span class="text-h6 font-mono">
                    {{ editBillHeader.invoice_no || `#${editBillHeader.bill_id}` }}
                  </span>
                  <TfStatusBadge :status="editBillHeader.status" :label="editBillHeader.status" />
                  <q-badge outline color="primary" class="font-mono" label="BDT" />
                </div>
                <div class="row items-center q-gutter-xs">
                  <TfBtn
                    variant="secondary"
                    size="md"
                    icon="ph ph-printer"
                    label="Print"
                    @click="openArBillPrint(editBillHeader.bill_id)"
                  />
                  <TfBtn
                    variant="secondary"
                    size="md"
                    icon="ph ph-arrow-square-out"
                    label="View bill details"
                    @click="openBillDetail(editBillHeader.bill_id)"
                  />
                  <TfBtn
                    v-if="editBillHeader.status === 'draft'"
                    variant="primary"
                    size="md"
                    icon="ph ph-floppy-disk"
                    label="Save draft changes"
                    :loading="updateBillMutation.isPending.value"
                    :disable="!canEditSave"
                    @click="updateBillMutation.mutate()"
                  />
                </div>
              </div>
              <q-separator />

              <div class="q-pt-sm column q-gutter-sm">
                <q-card flat bordered class="q-pa-md">
                  <div class="row items-center q-gutter-sm wrap">
                    <q-input
                      v-model.number="editProfitPct"
                      class="tf-ar-bills__field"
                      type="number"
                      dense
                      outlined
                      hide-bottom-space
                      label="Profit %"
                      suffix="%"
                      input-class="font-mono"
                      :disable="editBillHeader.status !== 'draft'"
                      :min="0"
                      step="any"
                    />
                    <q-input
                      v-model.number="editRate"
                      class="tf-ar-bills__field-wide"
                      type="number"
                      dense
                      outlined
                      hide-bottom-space
                      :label="`Rate (BDT / 1 ${editSourceCurrency || 'CCY'})`"
                      :disable="editBillHeader.status !== 'draft' || editSourceCurrency === 'BDT'"
                      input-class="font-mono"
                      :min="0"
                      step="any"
                    />
                    <div
                      v-if="editBillListRow && editBillListRow.bundles.length > 0"
                      class="row items-center q-gutter-xs"
                    >
                      <span class="text-caption tf-ar-bills__muted">Bundle:</span>
                      <q-badge
                        v-for="bnd in editBillListRow.bundles"
                        :key="bnd.bundle_id"
                        outline
                        color="primary"
                        class="cursor-pointer font-mono"
                        :label="bnd.bundle_no || `#${bnd.bundle_id}`"
                        @click="selectBundle(bnd.bundle_id)"
                      />
                    </div>
                    <div v-else class="row items-center no-wrap q-gutter-xs">
                      <q-select
                        v-model="inlineBundleTargetByBillId[editBillHeader.bill_id]"
                        class="tf-ar-bills__bundle-select"
                        dense
                        outlined
                        hide-bottom-space
                        options-dense
                        clearable
                        emit-value
                        map-options
                        label="Assign to bundle"
                        :disable="openBundleOptions.length === 0"
                        :options="openBundleOptions"
                      />
                      <TfBtn
                        v-if="openBundleOptions.length > 0"
                        variant="secondary"
                        size="md"
                        label="Assign"
                        :disable="!inlineBundleTargetByBillId[editBillHeader.bill_id]"
                        :loading="stapleBillMutation.isPending.value"
                        @click="onStapleExistingBill(editBillHeader.bill_id)"
                      />
                    </div>
                    <q-input
                      v-model="editNote"
                      class="tf-ar-bills__note"
                      dense
                      outlined
                      hide-bottom-space
                      label="Note"
                      :disable="editBillHeader.status !== 'draft'"
                    />
                  </div>

                  <div class="row items-center q-gutter-md q-mt-sm text-body2 wrap">
                    <span>
                      Items: <strong class="font-mono">{{ editWorkingLines.length }}</strong>
                    </span>
                    <span>
                      Subtotal:
                      <strong class="font-mono">
                        {{ editSourceSubtotal.toFixed(2) }} {{ editSourceCurrency }}
                      </strong>
                    </span>
                    <span>
                      After {{ Number(editProfitPct || 0) }}%:
                      <strong class="font-mono">
                        {{ editAfterProfitSubtotal.toFixed(2) }} {{ editSourceCurrency }}
                      </strong>
                    </span>
                    <span>
                      Bill total:
                      <strong class="font-mono text-primary">{{ editBdtTotal.toFixed(0) }} BDT</strong>
                    </span>
                  </div>

                  <PpArStoreExtrasCard
                    v-if="editWorkingLines.length > 0"
                    :summaries="editApExtrasSummary"
                    :source-currency="editSourceCurrency"
                    :profit-pct="Number(editProfitPct || 0)"
                    :books-exchange-rate="editEffectiveRate"
                    :readonly="editBillHeader.status !== 'draft'"
                    v-model:shipping-fee="editShippingFee"
                    v-model:tax-fee="editTaxFee"
                    v-model:other-fee="editOtherFee"
                    v-model:apply-profit-on-fees="editApplyProfitOnFees"
                    @update:allocations="editApFeeAllocations = $event"
                  />
                </q-card>

              <q-card flat bordered>
                  <div class="row items-center justify-between q-px-sm q-py-xs tf-ar-bills__section-header">
                    <span class="text-subtitle2">Bill Items ({{ editWorkingLines.length }})</span>
                    <span v-if="editBillHeader.status !== 'draft'" class="text-caption tf-ar-bills__muted">
                      Only draft bills can be edited
                    </span>
                  </div>
                  <q-separator />
                  <q-markup-table flat dense>
                    <thead>
                      <tr>
                        <th class="text-left">Item</th>
                        <th class="text-center">Status</th>
                        <th class="text-right">Local WH</th>
                        <th class="text-right">Delivered qty</th>
                        <th class="text-right">Customer price</th>
                        <th class="text-right">After profit</th>
                        <th class="text-right">Line (BDT)</th>
                      </tr>
                    </thead>
                    <tbody>
                      <tr v-for="line in editWorkingLines" :key="line.id">
                        <td>
                          <div class="row items-center no-wrap q-gutter-sm q-py-xs">
                            <q-avatar rounded size="96px" class="tf-ar-bills__thumb shrink-0">
                              <img
                                v-if="line.image_url"
                                :src="line.image_url"
                                :alt="line.product_name || 'Item image'"
                                style="object-fit: cover"
                              />
                              <q-icon v-else name="ph ph-image" size="32px" color="grey-5" />
                            </q-avatar>
                            <div class="min-width-0">
                              <div class="text-weight-medium">
                                {{ line.product_name || line.description || line.url || `Line #${line.id}` }}
                              </div>
                              <div class="text-caption tf-ar-bills__muted font-mono">
                                Ordered: {{ line.needed_qty }}
                              </div>
                            </div>
                          </div>
                        </td>
                        <td class="tf-ar-bills__status-cell">
                          <div
                            class="tf-ar-bills__status-fill column items-center justify-center q-gutter-xs"
                          :class="ppPlacementCellClass(lineQtyStatusForBill(line).statusKey)"
                        >
                          <div class="row items-center justify-center q-gutter-xs no-wrap">
                            <TfStatusBadge
                              :status="lineQtyStatusForBill(line).statusKey"
                              :label="lineQtyStatusForBill(line).label"
                            />
                            <q-icon
                              v-if="lineQtyStatusForBill(line).warnings.length"
                              name="ph ph-warning"
                              color="warning"
                              size="15px"
                            >
                              <q-tooltip>{{ lineQtyStatusForBill(line).warnings.join(' | ') }}</q-tooltip>
                            </q-icon>
                          </div>
                          <span class="text-caption">
                            {{ lineQtyStatusForBill(line).description }}
                          </span>
                        </div>
                      </td>
                      <td class="text-right font-mono">
                        <q-badge
                          :color="lineLocalWarehouseQty(line) > 0 ? 'positive' : 'grey-6'"
                          :outline="lineLocalWarehouseQty(line) === 0"
                          class="font-mono"
                          :label="`${lineLocalWarehouseQty(line)}`"
                        />
                      </td>
                      <td class="text-right">
                        <q-input
                          v-if="editBillHeader.status === 'draft'"
                          :model-value="line.ar_bill_qty"
                            type="number"
                            dense
                            outlined
                            class="tf-ar-bills__qty"
                            input-class="text-right font-mono"
                            :min="0"
                            :max="editMaxQtyForLine(line)"
                            step="any"
                            @update:model-value="setEditLineQty(line.id, $event, editMaxQtyForLine(line))"
                          />
                          <span v-else class="font-mono">{{ line.ar_bill_qty }}</span>
                        </td>
                        <td class="text-right font-mono">
                          {{ (line.unit_price ?? 0).toFixed(2) }} {{ line.currency_code || '' }}
                        </td>
                        <td class="text-right font-mono">
                          {{ ((line.unit_price ?? 0) * (1 + Number(editProfitPct || 0) / 100)).toFixed(2) }}
                        </td>
                        <td class="text-right font-mono text-weight-medium">
                          {{
                            Math.round(
                              Math.round(
                                (line.unit_price ?? 0) * (1 + Number(editProfitPct || 0) / 100) * 10000,
                              ) /
                                10000 *
                                editEffectiveRate *
                                line.ar_bill_qty,
                            )
                          }}
                        </td>
                      </tr>
                    </tbody>
                  </q-markup-table>
                </q-card>
              </div>
            </template>
          </template>

          <TfEmptyState
            v-else
            class="col"
            icon="ph ph-receipt"
            title="Select a bundle or store order"
            message="Choose a bundle or a store order on the left to view details or create draft AR bills."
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
            Creates an AR cargo bill and staples it to {{ bundleDetail?.bundle.bundle_no }}.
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
            label="Create & staple cargo bill"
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
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import PpArCreditNoteDialog from '../components/PpArCreditNoteDialog.vue';
import PpArStoreExtrasCard from '../components/PpArStoreExtrasCard.vue';
import PpBundlePackingCard from '../components/PpBundlePackingCard.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  billBundleRepository,
  type KernelBillBundleDetail,
  type KernelBillBundleListItem,
} from 'src/modules/finance/submodules/bills_pays/repositories/billBundleRepository';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppPeopleRepository } from '../repositories/ppPeopleRepository';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import {
  usePpArStoreOrderGroupsInfiniteQuery,
  usePpCustomerBundlesInfiniteQuery,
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
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import { ppPeopleQueryKeys } from '../shared/queryKeys/ppPeopleQueryKeys';
import { gatePpArBillSelection } from '../utils/ppArBillSelection';
import { gateCustomerFinanceProfile } from '../utils/ppArProfileGuardrail';
import { derivePpLineQuantityStatus } from '../utils/ppOrderLineQuantityStatus';
import { ppPlacementCellClass } from '../utils/ppOrderLineSelectTones';
import '../styles/ppOrderLinePlacementTones.css';
import {
  ppArAfterProfitSubtotal,
  ppArBdtGrandTotal,
  ppArBillableQty,
  ppArLineTotalBdt,
  ppArLocalWarehouseCap,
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

type StoreOrderGroup = {
  key: string;
  storeHost: string;
  orderNo: string;
  orderLines: PpOrderLine[];
  billableLines: PpArBillableLine[];
  bills: PpArBillListRow[];
  hasChargesBill: boolean;
};

const uniqueBillStatuses = (bills: PpArBillListRow[]): string[] =>
  [...new Set(bills.map((b) => b.status).filter((s) => s.length > 0))];

const lineQtyStatusForBill = (line: PpArBillWorkingLine) =>
  derivePpLineQuantityStatus({
    ...line,
    billed_qty: line.billed_qty ?? line.ar_bill_qty,
    ar_billed_qty:
      line.ar_billed_qty ??
      (line.ar_bill_qty > 0 ? line.ar_bill_qty : null),
  });

const lineQtyStatusForCreate = (line: PpOrderLine) => {
  const billed = line.ar_billed_qty ?? 0;
  if (billed > 0 && ppArBillableQty(line) <= 0) {
    return derivePpLineQuantityStatus({
      ...line,
      ar_billed_qty: billed,
    });
  }
  return derivePpLineQuantityStatus(line);
};

const lineLocalWarehouseQty = (line: PpOrderLine): number => ppArLocalWarehouseCap(line);

const selectableLinesForGroup = (grp: StoreOrderGroup): PpOrderLine[] => {
  const byId = new Map<number, PpOrderLine>();
  for (const l of grp.orderLines) byId.set(l.id, l);
  for (const l of grp.billableLines) {
    const prev = byId.get(l.id);
    byId.set(l.id, prev ? { ...prev, ...l } : l);
  }
  return [...byId.values()].filter((l) => ppArBillableQty(l) > 0);
};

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

const splitterModel = ref(22);
const selectedCustomerId = ref<number | null>(initialCustomerId);
const customerSearch = ref('');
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

const storeOrderGroupsQuery = usePpArStoreOrderGroupsInfiniteQuery(tenantId, selectedCustomerId);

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
  activeView.value = null;
  selectedOrderKey.value = null;
  selectedBundleId.value = null;
  selectedBillId.value = null;
});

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
  activeView.value = 'bundle';
  selectedBundleId.value = bundleId;
};

const selectStoreOrder = (key: string) => {
  activeView.value = 'order';
  selectedOrderKey.value = key;
};

const selectBillForEdit = (billId: number) => {
  activeView.value = 'bill';
  selectedBillId.value = billId;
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
const createRate = ref<number>(1);
const createNote = ref('');
const createTargetBundleId = ref<number | null>(null);
const createShippingFee = ref<number>(0);
const createTaxFee = ref<number>(0);
const createOtherFee = ref<number>(0);
const createApplyProfitOnFees = ref(false);
const createApFeeAllocations = ref<PpArApFeeAllocation[]>([]);
const extrasAutoAppliedSig = ref('');
const bulkOrderNoInput = ref('');
const inlineBundleTargetByBillId = reactive<Record<number, number | null>>({});

watch(
  () => selectedOrderGroup.value,
  (grp) => {
    if (!grp) {
      createSelectedIds.value = [];
      return;
    }
    const selectable = selectableLinesForGroup(grp);
    createSelectedIds.value = selectable.map((l) => l.id);
    for (const l of selectable) {
      createBillQty[l.id] = ppArBillableQty(l);
    }
    createShippingFee.value = 0;
    createTaxFee.value = 0;
    createOtherFee.value = 0;
    createApFeeAllocations.value = [];
    extrasAutoAppliedSig.value = '';
    bulkOrderNoInput.value = '';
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
      queryKey: ['pp-customer-bundles', tId],
      refetchType: 'none',
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-bundle-boxes', tId],
      refetchType: 'none',
    }),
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
    createNote.value = '';
    createSelectedIds.value = [];
    for (const k of Object.keys(createBillQty)) delete createBillQty[Number(k)];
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

const groupBillIds = computed(() =>
  (selectedOrderGroup.value?.bills ?? []).map((b) => b.bill_id),
);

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
const cargoCurrency = ref('BDT');
const cargoExchangeRate = ref<number>(1);
const cargoNote = ref('');

const openCreateCargoDialog = async () => {
  cargoWeightKg.value = 0;
  cargoRatePerKg.value = 0;
  cargoCurrency.value = 'BDT';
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
    return ppBillsRepository.createArCargoBill({
      tenantId: id,
      customerGroupId: custId,
      weightKg: Number(cargoWeightKg.value),
      cargoRatePerKg: Number(cargoRatePerKg.value),
      txnCurrencyCode: cargoCurrency.value,
      booksExchangeRate: cargoEffectiveRate.value,
      note: cargoNote.value.trim() || null,
      bundleId: bndId,
    });
  },
  onSuccess: async (res) => {
    showCreateCargoDialog.value = false;
    showSuccessNotification(`Created AR cargo bill ${res.invoice_no ?? `#${res.bill_id}`}.`);
    await invalidateCustomerQueries();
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
const editBillListRow = computed(() => {
  const id = selectedBillId.value;
  if (id == null) return null;
  for (const grp of storeOrderGroups.value) {
    const found = grp.bills.find((b) => b.bill_id === id);
    if (found) return found;
  }
  return null;
});

watch(
  () => editBillQuery.data.value,
  (bundle) => {
    if (!bundle) return;
    editProfitPct.value = bundle.bill.profit_pct ?? 0;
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

const canEditSave = computed(
  () =>
    editBillHeader.value?.status === 'draft' &&
    editWorkingLines.value.length > 0 &&
    editWorkingLines.value.every((l) => l.ar_bill_qty > 0) &&
    editEffectiveRate.value > 0 &&
    Number(editProfitPct.value ?? 0) >= 0,
);

const updateBillMutation = useMutation({
  mutationFn: async () => {
    const tId = tenantId.value;
    const bId = selectedBillId.value;
    if (tId == null || bId == null) throw new Error('Missing bill');
    const seq = ++latestArPageSeq;
    const custId = selectedCustomerId.value;
    const submittedLines = editWorkingLines.value.map((l) => ({ ...l }));
    const pct = Number(editProfitPct.value || 0);
    const rate = editEffectiveRate.value;
    const noteText = editNote.value.trim() || null;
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
                profit_pct: pct,
                books_exchange_rate: rate,
                note: noteText,
                total_amount: result.total_amount ?? prev.bill.total_amount,
                due_amount: result.due_amount ?? prev.bill.due_amount,
                shipping_fee: result.shipping_fee ?? shipping,
                tax_fee: result.tax_fee ?? tax,
                other_fee: result.other_fee ?? other,
                apply_profit_on_fees: applyOnFees,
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

<style scoped lang="scss">
.tf-ar-bills__muted {
  color: var(--tf-text-secondary, rgba(128, 128, 128, 0.85));
}

.tf-ar-bills__customer-select {
  min-width: 240px;
}

.tf-ar-bills__section-header {
  background: var(--tf-surface-subtle, rgba(128, 128, 128, 0.06));
}

.page-fixed-layout {
  height: calc(100vh - 55px);
  width: 100%;
  min-height: 0;
}

.tf-ar-bills__splitter {
  min-height: 0;
  height: 100%;
}

.tf-ar-bills__splitter :deep(.q-splitter__panel) {
  overflow: hidden;
  height: 100%;
  min-height: 0;
}

.tf-ar-bills__pane {
  height: 100%;
  min-height: 0;
}

.tf-ar-bills__list-pane {
  overflow: hidden;
  gap: 8px;
}

.tf-ar-bills__bundles-scroll {
  max-height: 240px;
}

.tf-ar-bills__detail-pane {
  overflow: hidden;
}

.tf-ar-bills__row--active {
  background: rgba(25, 118, 210, 0.12);
}

.tf-ar-bills__warn-banner {
  background: rgba(245, 158, 11, 0.12);
  border: 1px solid rgba(245, 158, 11, 0.35);
}

.tf-ar-bills__field {
  width: 7.5rem;
}

.tf-ar-bills__field-wide {
  width: 11.5rem;
}

.tf-ar-bills__field-ccy {
  width: 8.5rem;
}

.tf-ar-bills__bundle-select {
  width: 14rem;
}

.tf-ar-bills__note {
  min-width: 12rem;
  flex: 1 1 12rem;
}

.tf-ar-bills__qty {
  width: 90px;
  margin-left: auto;
}

.tf-ar-bills__status-cell {
  padding: 0 !important;
  vertical-align: middle;
  text-align: center;
}

.tf-ar-bills__status-fill {
  padding: 8px;
  min-height: 100%;
  text-align: center;
}

.tf-ar-bills__dialog {
  min-width: 380px;
  max-width: 92vw;
}

.tf-ar-bills__thumb {
  background: var(--tf-surface-subtle, rgba(128, 128, 128, 0.08));
  border: 1px solid var(--tf-border-subtle, rgba(128, 128, 128, 0.2));
}

.tf-ar-bills__tree-store + .tf-ar-bills__tree-store {
  border-top: 1px solid var(--tf-border-subtle, rgba(128, 128, 128, 0.16));
}

.tf-ar-bills__tree-store-row {
  background: var(--tf-surface-subtle, rgba(128, 128, 128, 0.05));
  min-height: 28px;
  padding-top: 2px;
  padding-bottom: 2px;
}

.tf-ar-bills__tree-children {
  margin-left: 8px;
  padding-left: 6px;
  border-left: 1px dashed var(--tf-border-subtle, rgba(128, 128, 128, 0.3));
}

.tf-ar-bills__tree-order-row {
  border-radius: var(--tf-radius-sm, 6px);
  margin: 1px 2px 1px 0;
  min-height: 28px;
  padding-top: 2px;
  padding-bottom: 2px;
}

.tf-ar-bills__tree-bills {
  margin-left: 8px;
  padding-left: 6px;
  margin-bottom: 2px;
  border-left: 1px solid var(--tf-border-subtle, rgba(128, 128, 128, 0.24));
}

.tf-ar-bills__tree-bill-row {
  border-radius: var(--tf-radius-sm, 6px);
  margin: 0 2px 0 0;
  min-height: 28px;
  padding-top: 2px;
  padding-bottom: 2px;
}

.tf-ar-bills__tree-label {
  min-width: 0;
  overflow: hidden;
}

.tf-ar-bills__tree :deep(.q-item__section) {
  min-width: 0;
}

.tf-ar-bills__tree-line {
  width: 100%;
  gap: 4px;
}

.tf-ar-bills__tree-caret {
  min-width: 18px;
  padding-right: 2px !important;
}

.tf-ar-bills__tree-caret-spacer {
  display: inline-block;
  width: 14px;
}

.tf-ar-bills__tree-amount {
  flex-shrink: 0;
  white-space: nowrap;
  margin-left: auto;
  font-weight: 500;
}

.tf-ar-bills__warn-text {
  color: var(--tf-warning, #b45309);
}
</style>
