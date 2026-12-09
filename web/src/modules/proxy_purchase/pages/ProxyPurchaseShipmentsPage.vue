<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <header class="row items-center justify-between q-pb-sm flex-shrink-0 q-gutter-sm">
      <div>
        <h1 class="text-h6 q-ma-none">Shipments</h1>
        <p class="text-caption q-ma-none tf-cargo-ap-bill__muted">
          Select a shipment to manage items, weight, status, and cargo AP bills.
        </p>
      </div>
    </header>

    <q-splitter
      v-model="splitterModel"
      :limits="[18, 45]"
      class="col overflow-hidden"
    >
      <template #before>
        <div class="q-pr-md full-height column no-wrap overflow-hidden">
          <div class="q-pb-sm row items-center justify-between">
            <div class="row items-center q-gutter-xs">
              <span class="text-subtitle2">Shipments</span>
              <span class="text-caption tf-cargo-ap-bill__muted">({{ shipments.length }})</span>
            </div>
            <TfBtn
              variant="primary"
              size="md"
              icon="ph ph-plus"
              label="Create shipment"
              @click="openCreateShipmentDialog"
            />
          </div>
          <q-separator />

          <TfSkeletonRows v-if="shipmentsQuery.isPending.value" :rows="6" :cols="1" class="q-py-sm" />

          <q-list
            v-else-if="shipments.length > 0"
            separator
            class="col overflow-auto"
          >
            <q-item
              v-for="s in shipments"
              :key="s.id"
              clickable
              :active="selectedShipmentId === s.id"
              active-class="tf-cargo-ap-bill__row--active"
              @click="selectedShipmentId = s.id"
            >
              <q-item-section>
                <q-item-label class="text-weight-medium">
                  {{ s.shipment_code }} — {{ s.name }}
                </q-item-label>
                <q-item-label caption class="tf-cargo-ap-bill__muted">
                  {{ PP_SHIPMENT_STATUS_LABELS[s.status] ?? s.status }}
                  <span v-if="s.total_weight_kg != null">
                    · {{ s.total_weight_kg }} kg
                  </span>
                </q-item-label>
              </q-item-section>
              <q-item-section side>
                <TfStatusBadge
                  v-if="s.cargo_bill_id != null"
                  status="completed"
                  label="Billed"
                />
              </q-item-section>
            </q-item>
          </q-list>

          <TfEmptyState
            v-else
            icon="ph ph-package"
            title="No shipments yet"
            message="Create a shipment to record weight and add a draft cargo AP bill."
            class="q-py-lg"
          />
        </div>
      </template>

      <template #after>
        <div class="q-pl-md full-height column no-wrap overflow-auto">
          <template v-if="selectedShipment">
            <div class="row items-center justify-between q-gutter-sm q-pb-sm">
              <div>
                <div class="text-subtitle1 text-weight-medium">
                  {{ selectedShipment.shipment_code }} — {{ selectedShipment.name }}
                </div>
                <div class="row items-center q-gutter-xs q-mt-xs">
                  <TfStatusBadge
                    :status="selectedShipment.status"
                    :label="PP_SHIPMENT_STATUS_LABELS[selectedShipment.status] ?? selectedShipment.status"
                  />
                  <span
                    v-if="selectedShipment.cargo_bill_id != null"
                    class="text-caption tf-cargo-ap-bill__muted"
                  >
                    · Draft/AP Bill #{{ selectedShipment.cargo_bill_id }}
                  </span>
                </div>
              </div>
              <div class="row items-center q-gutter-sm">
                <q-select
                  :model-value="selectedShipment.status"
                  dense
                  outlined
                  emit-value
                  map-options
                  options-dense
                  label="Status"
                  class="tf-shipments-page__status-select"
                  :options="shipmentStatusOptions"
                  :loading="updateStatusMutation.isPending.value"
                  :disable="updateStatusMutation.isPending.value"
                  @update:model-value="onStatusChange"
                />
                <TfBtn
                  v-if="
                    selectedShipment &&
                    (selectedShipment.status === 'draft' ||
                      selectedShipment.status === 'cargo_warehouse')
                  "
                  variant="danger-trigger"
                  size="md"
                  icon="ph ph-x-circle"
                  label="Cancel Flight"
                  :disable="Boolean(cancelFlightGuardReason)"
                  :loading="cancelShipmentMutation.isPending.value"
                  @click="onCancelFlightClick"
                >
                  <q-tooltip v-if="cancelFlightGuardReason">{{ cancelFlightGuardReason }}</q-tooltip>
                </TfBtn>
                <TfBtn
                  variant="danger-trigger"
                  size="md"
                  icon="ph ph-trash"
                  aria-label="Delete shipment"
                  :loading="deleteShipmentMutation.isPending.value"
                  @click="openDeleteConfirm"
                />
              </div>
            </div>

            <q-separator />

            <div class="q-pt-md column q-gutter-y-md">
              <div class="row items-center q-gutter-sm">
                <q-input
                  v-model.number="weightKgInput"
                  type="number"
                  outlined
                  dense
                  label="Total weight"
                  suffix="kg"
                  :min="0"
                  step="any"
                  :disable="selectedShipment.status === 'in_flight'"
                  style="width: 200px"
                />
                <TfBtn
                  variant="primary"
                  size="md"
                  label="Save weight"
                  :loading="saveWeightMutation.isPending.value"
                  :disable="
                    selectedShipment.status === 'in_flight' ||
                    weightKgInput == null ||
                    !Number.isFinite(weightKgInput) ||
                    weightKgInput < 0
                  "
                  @click="onSaveWeight"
                />
              </div>

              <div class="q-pt-sm">
                <div class="row items-center justify-between q-mb-xs">
                  <div class="text-subtitle2">Bills</div>
                  <TfBtn
                    variant="primary"
                    size="md"
                    icon="ph ph-plus"
                    label="Add cargo AP bill"
                    :disable="selectedShipment.cargo_bill_id != null"
                    @click="openCreateBillDialog"
                  />
                </div>
                <q-separator />
                <q-list v-if="shipmentBills.length > 0" separator>
                  <q-item v-for="bill in shipmentBills" :key="bill.id" class="q-px-none">
                    <q-item-section>
                      <q-item-label class="row items-center q-gutter-xs">
                        <span class="text-weight-medium">
                          {{ bill.invoice_no || `Bill #${bill.id}` }}
                        </span>
                        <TfStatusBadge :status="bill.status" :label="bill.status" />
                      </q-item-label>
                      <q-item-label caption class="tf-cargo-ap-bill__muted">
                        <span class="font-mono text-weight-medium">
                          {{ bill.currency_code }} {{ bill.total_amount.toFixed(2) }}
                        </span>
                        <span v-if="bill.note"> · {{ bill.note }}</span>
                      </q-item-label>
                    </q-item-section>
                    <q-item-section side>
                      <div class="row items-center q-gutter-xs">
                        <TfBtn
                          v-if="bill.status === 'draft'"
                          variant="tertiary"
                          size="sm"
                          icon="ph ph-pencil-simple"
                          aria-label="Edit bill"
                          @click="openEditBillDialog(bill)"
                        />
                        <TfBtn
                          v-if="bill.status === 'draft'"
                          variant="danger-trigger"
                          size="sm"
                          icon="ph ph-trash"
                          aria-label="Delete bill"
                          :loading="deleteBillMutation.isPending.value"
                          @click="openDeleteBillConfirm"
                        />
                        <TfBtn
                          variant="tertiary"
                          size="sm"
                          icon="ph ph-arrow-square-out"
                          aria-label="View bill"
                          @click="openBillInNewTab(bill.id)"
                        />
                      </div>
                    </q-item-section>
                  </q-item>
                </q-list>
                <TfEmptyState
                  v-else
                  icon="ph ph-receipt"
                  title="No bills yet"
                  message="Click Add cargo AP bill to create a draft bill for this shipment."
                  class="q-py-md"
                />
              </div>

              <div class="q-pt-md">
                <div class="row items-center justify-between q-mb-xs">
                  <div class="row items-center q-gutter-xs">
                    <span class="text-subtitle2">Items</span>
                    <span class="text-caption tf-cargo-ap-bill__muted">
                      ({{ shipmentLines.length }})
                    </span>
                  </div>
                  <div class="row items-center q-gutter-xs">
                    <TfBtn
                      v-if="hasQtyChanges && !addItemsDialogOpen"
                      variant="primary"
                      size="md"
                      icon="ph ph-check"
                      label="Save"
                      :loading="saveLineQtysMutation.isPending.value"
                      :disable="!canSaveLineQtys"
                      @click="onSaveLineQtys"
                    />
                    <TfBtn
                      v-if="!addItemsDialogOpen"
                      variant="primary"
                      size="md"
                      icon="ph ph-plus"
                      label="Add item"
                      :disable="isManifestLocked"
                      @click="openAddItemsDialog"
                    >
                      <q-tooltip v-if="isManifestLocked">
                        Manifest is locked after draft.
                      </q-tooltip>
                    </TfBtn>
                  </div>
                </div>
                <q-separator />

                <PpAddShipmentItemsPanel
                  v-if="addItemsDialogOpen"
                  :shipment-id="selectedShipment.id"
                  :existing-lines="shipmentLines"
                  :lines="eligibleAddItemLines"
                  :loading="eligibleLinesQuery.isPending.value"
                  :submitting="addShipmentLinesMutation.isPending.value"
                  @cancel="addItemsDialogOpen = false"
                  @submit="onAddShipmentItems"
                />

                <TfSkeletonRows
                  v-else-if="shipmentLinesQuery.isPending.value"
                  :rows="4"
                  :cols="1"
                  class="q-py-sm"
                />

                <q-list v-else-if="shipmentLines.length > 0" separator>
                  <q-item v-for="line in shipmentLines" :key="line.id" class="q-px-none">
                    <q-item-section v-if="line.image_url" avatar>
                      <q-avatar square size="96px" class="rounded-borders">
                        <img :src="line.image_url" alt="" style="object-fit: cover" />
                      </q-avatar>
                    </q-item-section>
                    <q-item-section>
                      <q-item-label class="row items-center q-gutter-xs">
                        <span class="text-weight-medium">
                          {{ shipmentLineTitle(line) }}
                        </span>
                        <TfStatusBadge
                          :status="shipmentLineStatusBadge(line).status"
                          :label="shipmentLineStatusBadge(line).label"
                        />
                      </q-item-label>
                      <q-item-label caption class="tf-cargo-ap-bill__muted">
                        <span>
                          {{ ppOrderLineShippedQty(line) }}/{{ ppOrderLineAllocatableCap(line) }}
                          shipped
                        </span>
                        <span v-if="line.request_number"> · {{ line.request_number }}</span>
                        <span v-if="line.customer_group_name">
                          · {{ line.customer_group_name }}
                        </span>
                      </q-item-label>
                      <q-item-label
                        v-if="receiveSummaryText(line)"
                        caption
                        class="tf-cargo-ap-bill__muted"
                      >
                        {{ receiveSummaryText(line) }}
                      </q-item-label>
                    </q-item-section>
                    <q-item-section side>
                      <div class="row items-center no-wrap q-gutter-xs">
                        <q-input
                          :model-value="getDraftQty(line)"
                          type="number"
                          dense
                          outlined
                          hide-bottom-space
                          :disable="isManifestLocked"
                          :label="isManifestLocked ? 'Manifested Qty' : undefined"
                          class="tf-cargo-ap-bill__qty-input pp-qty-tone pp-qty-tone--in-ship"
                          input-class="text-right font-mono"
                          :min="1"
                          :max="maxEditableQty(line)"
                          step="any"
                          aria-label="Quantity in shipment"
                          @update:model-value="(val) => setDraftQty(line, val)"
                        />
                        <q-input
                          v-if="showCargoQtyInput"
                          :model-value="getDraftCargoReceived(line)"
                          type="number"
                          dense
                          outlined
                          hide-bottom-space
                          :disable="selectedShipment.status !== 'cargo_warehouse'"
                          label="Cargo"
                          class="tf-cargo-ap-bill__qty-input pp-qty-tone pp-qty-tone--cargo"
                          input-class="text-right font-mono"
                          :min="0"
                          :max="getDraftQty(line)"
                          step="any"
                          :error="selectedShipment.status === 'cargo_warehouse' && !isCargoCheckInValid(line)"
                          aria-label="Cargo arrived quantity"
                          @update:model-value="(val) => setDraftCargoReceived(line, val)"
                        />
                        <template v-if="selectedShipment.status === 'local_warehouse'">
                          <q-input
                            :model-value="getDraftLocalReceived(line)"
                            type="number"
                            dense
                            outlined
                            hide-bottom-space
                            label="Arrived"
                            class="tf-cargo-ap-bill__qty-input pp-qty-tone pp-qty-tone--arrived"
                            input-class="text-right font-mono"
                            :min="0"
                            :max="Math.max(0, savedCargoQty(line) - getDraftLocalDamaged(line) - getDraftFlightLost(line))"
                            step="any"
                            :error="!isLocalReceiveValid(line)"
                            aria-label="Local arrived (good) quantity"
                            @update:model-value="(val) => setDraftLocalReceived(line, val)"
                          />
                          <q-input
                            :model-value="getDraftLocalDamaged(line)"
                            type="number"
                            dense
                            outlined
                            hide-bottom-space
                            label="Damaged"
                            class="tf-cargo-ap-bill__qty-input pp-qty-tone pp-qty-tone--damaged"
                            input-class="text-right font-mono"
                            :min="0"
                            :max="Math.max(0, savedCargoQty(line) - getDraftLocalReceived(line) - getDraftFlightLost(line))"
                            step="any"
                            :error="!isLocalReceiveValid(line)"
                            aria-label="Local damaged quantity"
                            @update:model-value="(val) => setDraftLocalDamaged(line, val)"
                          />
                          <q-input
                            :model-value="getDraftFlightLost(line)"
                            type="number"
                            dense
                            outlined
                            hide-bottom-space
                            label="Flight Lost"
                            class="tf-cargo-ap-bill__qty-input pp-qty-tone pp-qty-tone--uk-lost"
                            input-class="text-right font-mono"
                            :min="0"
                            :max="Math.max(0, savedCargoQty(line) - getDraftLocalReceived(line) - getDraftLocalDamaged(line))"
                            step="any"
                            :error="!isLocalReceiveValid(line)"
                            aria-label="In-flight lost quantity"
                            @update:model-value="(val) => setDraftFlightLost(line, val)"
                          />
                          <q-input
                            v-if="getDraftLocalDamaged(line) > 0 || getDraftFlightLost(line) > 0"
                            :model-value="getDraftCargoClaimAmount(line)"
                            type="number"
                            dense
                            outlined
                            hide-bottom-space
                            label="Claim Amt"
                            class="tf-cargo-ap-bill__qty-input"
                            input-class="text-right font-mono"
                            :min="0.01"
                            step="any"
                            :error="!isLocalArrivalClaimValid(line)"
                            aria-label="Cargo claim amount for damaged or flight lost items"
                            @update:model-value="(val) => setDraftCargoClaimAmount(line, val)"
                          />
                        </template>
                        <TfBtn
                          variant="danger-trigger"
                          size="sm"
                          icon="ph ph-trash"
                          aria-label="Remove item"
                          :disable="isManifestLocked"
                          :loading="removeLineMutation.isPending.value"
                          @click="openRemoveLineConfirm(line)"
                        >
                          <q-tooltip v-if="isManifestLocked">
                            Manifest is locked after draft.
                          </q-tooltip>
                        </TfBtn>
                      </div>
                    </q-item-section>
                  </q-item>
                </q-list>

                <TfEmptyState
                  v-else
                  icon="ph ph-package"
                  title="No items in this shipment"
                  message="Click Add item to link UK warehouse items to this shipment."
                  class="q-py-md"
                />
              </div>
            </div>
          </template>

          <TfEmptyState
            v-else
            icon="ph ph-cursor-click"
            title="No shipment selected"
            message="Select a shipment from the left panel to view details."
            class="col"
          />
        </div>
      </template>
    </q-splitter>

    <!-- Create shipment dialog -->
    <q-dialog v-model="createShipmentDialogOpen">
      <q-card flat bordered style="min-width: 380px; max-width: 95vw">
        <q-card-section class="row items-center justify-between">
          <div class="text-subtitle1 text-weight-medium">Create shipment</div>
          <TfBtn v-close-popup variant="tertiary" size="sm" icon="ph ph-x" aria-label="Close" />
        </q-card-section>
        <q-separator />
        <q-card-section class="q-gutter-md">
          <q-input
            v-model="newShipmentName"
            outlined
            dense
            label="Shipment name"
            autofocus
          />
          <q-select
            v-model="newShipmentCargoGroupId"
            outlined
            dense
            label="Cargo *"
            :options="cargoOptions"
            option-value="id"
            option-label="name"
            emit-value
            map-options
            :loading="cargoQuery.isPending.value"
            :rules="[(v) => v != null || 'Cargo is required']"
          />
        </q-card-section>
        <q-separator />
        <q-card-actions align="right" class="q-gutter-sm">
          <TfBtn v-close-popup variant="tertiary" size="md" label="Cancel" />
          <TfBtn
            variant="primary"
            size="md"
            label="Create"
            :loading="createShipmentMutation.isPending.value"
            :disable="!newShipmentName.trim() || newShipmentCargoGroupId == null"
            @click="onCreateShipment"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <!-- Create / Edit cargo AP bill dialog -->
    <q-dialog v-model="createDialogOpen">
      <q-card flat bordered style="min-width: 400px; max-width: 95vw">
        <q-card-section class="row items-center justify-between">
          <div class="text-subtitle1 text-weight-medium">
            {{ isEditingBill ? 'Edit draft cargo AP bill' : 'Create draft cargo AP bill' }}
          </div>
          <TfBtn v-close-popup variant="tertiary" size="sm" icon="ph ph-x" aria-label="Close" />
        </q-card-section>
        <q-separator />
        <q-card-section class="q-gutter-md">
          <q-banner
            v-if="!isEditingBill && dialogCargoDebitBalance > 0"
            dense
            rounded
            class="bg-amber-1 text-amber-10"
          >
            <template #avatar>
              <q-icon name="ph ph-info" color="amber-9" />
            </template>
            <div class="text-caption">
              Open Cargo Company Debit Balance:
              <strong class="font-mono">{{ dialogCargoDebitBalance.toFixed(2) }}</strong> — will be
              auto-applied to reduce this Cargo AP Bill.
            </div>
          </q-banner>
          <q-select
            v-if="!isEditingBill"
            v-model="billCargoGroupId"
            outlined
            dense
            label="Cargo"
            :options="cargoOptions"
            option-value="id"
            option-label="name"
            emit-value
            map-options
            :loading="cargoQuery.isPending.value"
          />
          <q-input
            v-model.number="billTotalAmount"
            type="number"
            outlined
            dense
            label="Total amount"
            :min="0"
            step="any"
          />
          <q-select
            v-model="billCurrencyCode"
            outlined
            dense
            label="Currency"
            :options="currencyOptions"
            option-value="code"
            option-label="label"
            emit-value
            map-options
            :loading="loadingCurrencies"
          />
          <q-input
            v-model="billNote"
            outlined
            dense
            label="Note (optional)"
          />
        </q-card-section>
        <q-separator />
        <q-card-actions align="right" class="q-gutter-sm">
          <TfBtn v-close-popup variant="tertiary" size="md" label="Cancel" />
          <TfBtn
            variant="primary"
            size="md"
            :label="isEditingBill ? 'Save changes' : 'Create draft bill'"
            :loading="saveBillMutation.isPending.value"
            :disable="!canSubmitBill"
            @click="onSubmitBill"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <TfConfirmDialog
      v-model="deleteConfirmOpen"
      title="Delete shipment"
      :message="deleteConfirmMessage"
      confirm-label="Delete"
      confirm-variant="danger"
      :confirm-loading="deleteShipmentMutation.isPending.value"
      @confirm="onConfirmDeleteShipment"
    />

    <TfConfirmDialog
      v-model="deleteBillConfirmOpen"
      title="Delete draft cargo AP bill"
      :message="deleteBillConfirmMessage"
      confirm-label="Delete"
      confirm-variant="danger"
      :confirm-loading="deleteBillMutation.isPending.value"
      @confirm="onConfirmDeleteBill"
    />

    <TfConfirmDialog
      v-model="removeLineConfirmOpen"
      title="Remove item from shipment"
      :message="removeLineConfirmMessage"
      confirm-label="Remove"
      confirm-variant="danger"
      :confirm-loading="removeLineMutation.isPending.value"
      @confirm="onConfirmRemoveLine"
    />
  </q-page>
</template>

<script setup lang="ts">
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { Notify } from 'quasar';
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { useMoneyKernelCurrenciesQuery } from 'src/modules/finance/submodules/bills_pays/composables/useMoneyKernelCurrenciesQuery';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import PpAddShipmentItemsPanel, {
  type PpAddShipmentItemsSubmitPayload,
} from '../components/PpAddShipmentItemsPanel.vue';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import { ppPeopleRepository } from '../repositories/ppPeopleRepository';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppShipmentRepository, type PpShipmentLineReceivePatch } from '../repositories/ppShipmentRepository';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { emptyPpAppOrderLineListFilters } from '../types/ppAppOrderLineFilters';
import {
  PP_SHIPMENT_STATUS_LABELS,
  ppLineLabelFromShipmentStatus,
  type PpShipmentStatus,
} from '../types/ppShipment';
import { derivePpLineQuantityStatus } from '../utils/ppOrderLineQuantityStatus';
import {
  ppOrderLineAllocatableCap,
  ppOrderLineQtyOnShipment,
  ppOrderLineRemainingUkReadyQty,
  ppOrderLineShipmentAllocation,
  ppOrderLineShippedQty,
  ppShipmentAllocationDerivedLoss,
} from '../utils/ppShipmentAllocations';
import '../styles/ppQtyFieldTones.css';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();
const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const shipmentsQuery = useQuery({
  queryKey: computed(() => ['pp-cargo-ap-bill-shipments', tenantId.value] as const),
  queryFn: () => {
    const id = tenantId.value;
    if (id == null) return Promise.resolve([]);
    return ppShipmentRepository.listShipments(id);
  },
  enabled: computed(() => tenantId.value != null),
});

const splitterModel = ref(24);
const shipments = computed(() => shipmentsQuery.data.value ?? []);
const selectedShipmentId = ref<number | null>(null);

watch(
  () => route.query.shipmentId,
  (raw) => {
    const parsed = typeof raw === 'string' ? Number(raw) : NaN;
    if (Number.isInteger(parsed) && parsed > 0) {
      selectedShipmentId.value = parsed;
    }
  },
  { immediate: true },
);

watch(
  shipments,
  (list) => {
    if (selectedShipmentId.value == null && list.length > 0) {
      selectedShipmentId.value = list[0]?.id ?? null;
    }
  },
  { immediate: true },
);

const selectedShipmentDetailQuery = useQuery({
  queryKey: computed(
    () => ['pp-cargo-ap-bill-shipment-detail', tenantId.value, selectedShipmentId.value] as const,
  ),
  queryFn: () => {
    const id = tenantId.value;
    const shipmentId = selectedShipmentId.value;
    if (id == null || shipmentId == null) throw new Error('Missing shipment id');
    return ppShipmentRepository.getShipment(id, shipmentId);
  },
  enabled: computed(() => tenantId.value != null && selectedShipmentId.value != null),
});

const selectedShipment = computed(
  () =>
    selectedShipmentDetailQuery.data.value ??
    shipments.value.find((s) => s.id === selectedShipmentId.value) ??
    null,
);

const weightKgInput = ref<number | null>(null);

watch(
  selectedShipment,
  (s) => {
    weightKgInput.value = s?.total_weight_kg ?? null;
  },
  { immediate: true },
);

const saveWeightMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const s = selectedShipment.value;
    if (id == null || !s || weightKgInput.value == null) {
      throw new Error('Missing shipment or weight');
    }
    return ppShipmentRepository.updateShipment(id, s.id, {
      total_weight_kg: Number(weightKgInput.value),
    });
  },
  onSuccess: async () => {
    await queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipments', tenantId.value],
    });
    await queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipment-detail', tenantId.value, selectedShipmentId.value],
    });
    Notify.create({ type: 'positive', message: 'Total weight saved' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to save weight',
    });
  },
});

const onSaveWeight = () => {
  saveWeightMutation.mutate();
};

const SHIPMENT_STATUS_ORDER: PpShipmentStatus[] = [
  'draft',
  'cargo_warehouse',
  'in_flight',
  'local_warehouse',
  'delivered',
  'cancelled',
];

const DRAFT_SKIP_BLOCKED_STATUSES = new Set<PpShipmentStatus>([
  'in_flight',
  'local_warehouse',
  'delivered',
]);

const shipmentStatusOptions = computed(() => {
  const current = selectedShipment.value?.status;
  return SHIPMENT_STATUS_ORDER.map((status) => ({
    label: PP_SHIPMENT_STATUS_LABELS[status],
    value: status,
    disable: current === 'draft' && DRAFT_SKIP_BLOCKED_STATUSES.has(status),
  }));
});

const updateStatusMutation = useMutation({
  mutationFn: async (status: PpShipmentStatus) => {
    const id = tenantId.value;
    const s = selectedShipment.value;
    if (id == null || !s) throw new Error('Missing shipment');
    return ppShipmentRepository.updateShipment(id, s.id, { status });
  },
  onSuccess: async () => {
    await Promise.all([
      queryClient.invalidateQueries({
        queryKey: ['pp-cargo-ap-bill-shipments', tenantId.value],
      }),
      queryClient.invalidateQueries({
        queryKey: ['pp-cargo-ap-bill-shipment-detail', tenantId.value, selectedShipmentId.value],
      }),
      queryClient.invalidateQueries({
        queryKey: ['pp-cargo-ap-bill-shipment-lines', tenantId.value, selectedShipmentId.value],
      }),
      queryClient.invalidateQueries({
        queryKey: ['pp-shipments', tenantId.value],
      }),
    ]);
    Notify.create({ type: 'positive', message: 'Shipment status updated' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to update shipment status',
    });
  },
});

const onStatusChange = (status: PpShipmentStatus | null) => {
  const s = selectedShipment.value;
  if (!status || status === s?.status) return;
  if (s?.status === 'cargo_warehouse' && status === 'in_flight') {
    if (hasQtyChanges.value) {
      Notify.create({
        type: 'negative',
        message: 'Save pending airport check-in quantities before moving to In Flight.',
      });
      return;
    }
    const unaccounted = shipmentLines.value.some((line) => {
      const alloc = lineAllocation(line);
      if (!alloc) return false;
      return (alloc.cargo_received_qty ?? 0) !== alloc.qty;
    });
    if (unaccounted) {
      Notify.create({
        type: 'negative',
        message:
          'All manifest lines must have cargo received equal to manifested qty before moving to In Flight.',
      });
      return;
    }
  }
  if (status === 'delivered' && s?.status !== 'delivered') {
    if (hasQtyChanges.value) {
      Notify.create({
        type: 'negative',
        message: 'Save pending BD arrival quantities before closing the flight as Delivered.',
      });
      return;
    }
    const unaccounted = shipmentLines.value.some((line) => {
      const alloc = lineAllocation(line);
      if (!alloc) return false;
      const sum =
        (alloc.local_received_qty ?? 0) +
        (alloc.local_damaged_qty ?? 0) +
        (alloc.flight_lost_qty ?? 0);
      return sum !== (alloc.cargo_received_qty ?? 0);
    });
    if (unaccounted) {
      Notify.create({
        type: 'negative',
        message:
          'All manifest lines must be fully accounted for (Arrived + Damaged + Flight Lost = Cargo Received) before closing as Delivered.',
      });
      return;
    }
  }
  updateStatusMutation.mutate(status);
};

const cargoQuery = useQuery({
  queryKey: computed(() => ['pp-cargo-ap-bill-cargos', tenantId.value] as const),
  queryFn: () => {
    const id = tenantId.value;
    if (id == null) return Promise.resolve([]);
    return ppPeopleRepository.listGroups(id, 'cargo');
  },
  enabled: computed(() => tenantId.value != null),
});

const cargoOptions = computed(() => cargoQuery.data.value ?? []);

const createShipmentDialogOpen = ref(false);
const newShipmentName = ref('');
const newShipmentCargoGroupId = ref<number | null>(null);

const openCreateShipmentDialog = () => {
  newShipmentName.value = '';
  newShipmentCargoGroupId.value = null;
  createShipmentDialogOpen.value = true;
};

const createShipmentMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    if (id == null || !newShipmentName.value.trim()) {
      throw new Error('Missing shipment name');
    }
    return ppShipmentRepository.createShipment(
      id,
      newShipmentName.value.trim(),
      newShipmentCargoGroupId.value,
    );
  },
  onSuccess: async (created) => {
    createShipmentDialogOpen.value = false;
    await queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipments', tenantId.value],
    });
    selectedShipmentId.value = created.id;
    Notify.create({ type: 'positive', message: 'Shipment created' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to create shipment',
    });
  },
});

const onCreateShipment = () => {
  createShipmentMutation.mutate();
};

const deleteConfirmOpen = ref(false);

const deleteConfirmMessage = computed(() => {
  const s = selectedShipment.value;
  if (!s) return '';
  const billNoteText =
    s.cargo_bill_id != null
      ? ` This will also delete the connected draft cargo bill #${s.cargo_bill_id}.`
      : '';
  return `Delete ${s.shipment_code} — ${s.name}?${billNoteText}`;
});

const openDeleteConfirm = () => {
  if (!selectedShipment.value) return;
  deleteConfirmOpen.value = true;
};

const deleteShipmentMutation = useMutation({
  mutationFn: async (shipmentId: number) => {
    const id = tenantId.value;
    if (id == null) throw new Error('Missing tenant');
    await ppShipmentRepository.deleteShipment(id, shipmentId);
  },
  onSuccess: async () => {
    deleteConfirmOpen.value = false;
    selectedShipmentId.value = null;
    await queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipments', tenantId.value],
    });
    Notify.create({ type: 'positive', message: 'Shipment deleted' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to delete shipment',
    });
  },
});

const cancelFlightGuardReason = computed(() => {
  const s = selectedShipment.value;
  if (!s) return null;
  if (s.status !== 'draft' && s.status !== 'cargo_warehouse') {
    return 'Only draft or cargo_warehouse flights can be cancelled.';
  }
  const hasCargoReceived = shipmentLines.value.some(
    (l) => (lineAllocation(l)?.cargo_received_qty ?? 0) > 0,
  );
  if (hasCargoReceived) {
    return 'Cannot cancel: one or more lines already have cargo_received_qty > 0.';
  }
  if (
    s.cargo_bill_id != null &&
    s.cargo_bill_status &&
    s.cargo_bill_status !== 'void' &&
    s.cargo_bill_status !== 'voided'
  ) {
    return `Cannot cancel: active Cargo AP Bill #${s.cargo_bill_id} (${s.cargo_bill_status}) exists.`;
  }
  return null;
});

const cancelShipmentMutation = useMutation({
  mutationFn: async (shipmentId: number) => {
    const id = tenantId.value;
    if (id == null) throw new Error('Missing tenant');
    await ppShipmentRepository.cancelShipment(id, shipmentId);
  },
  onSuccess: async () => {
    await queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipments', tenantId.value],
    });
    await invalidateShipmentItemQueries();
    Notify.create({ type: 'positive', message: 'Flight cancelled; items returned to UK warehouse pool.' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to cancel flight',
    });
  },
});

const cargoDebitBalanceQuery = useQuery({
  queryKey: computed(() => [
    'pp-cargo-debit-balance',
    tenantId.value,
    selectedShipment.value?.pp_cargo_group_id ?? null,
  ]),
  enabled: computed(
    () => tenantId.value != null && selectedShipment.value?.pp_cargo_group_id != null,
  ),
  queryFn: () =>
    ppShipmentRepository.getCargoCompanyDebitBalance(
      tenantId.value!,
      selectedShipment.value!.pp_cargo_group_id!,
    ),
});

const cargoCompanyDebitBalance = computed(() => cargoDebitBalanceQuery.data.value ?? 0);

const createDialogOpen = ref(false);
const isEditingBill = ref(false);
const billCargoGroupId = ref<number | null>(null);
const billTotalAmount = ref<number | null>(null);
const billCurrencyCode = ref<string>('');
const billNote = ref<string>('');

const dialogCargoDebitBalanceQuery = useQuery({
  queryKey: computed(() => [
    'pp-cargo-debit-balance-dialog',
    tenantId.value,
    billCargoGroupId.value ?? null,
  ]),
  enabled: computed(
    () => createDialogOpen.value && tenantId.value != null && billCargoGroupId.value != null,
  ),
  queryFn: () =>
    ppShipmentRepository.getCargoCompanyDebitBalance(
      tenantId.value!,
      billCargoGroupId.value!,
    ),
});

const dialogCargoDebitBalance = computed(
  () => dialogCargoDebitBalanceQuery.data.value ?? cargoCompanyDebitBalance.value,
);

const onCancelFlightClick = () => {
  const s = selectedShipment.value;
  if (!s || cancelFlightGuardReason.value) return;
  cancelShipmentMutation.mutate(s.id);
};

const onConfirmDeleteShipment = () => {
  const s = selectedShipment.value;
  if (!s) return;
  deleteShipmentMutation.mutate(s.id);
};

const { data: currencies, isLoading: loadingCurrencies } = useMoneyKernelCurrenciesQuery();
const currencyOptions = computed(() =>
  (currencies.value ?? []).map((c) => ({
    code: c.code,
    label: `${c.code}${c.symbol ? ` (${c.symbol})` : ''} — ${c.name}`,
  })),
);

const defaultCargoBillCurrencyCode = computed(() => {
  const opts = currencyOptions.value;
  const preferred = opts.find((o) => o.code === 'GBP');
  return preferred?.code ?? opts[0]?.code ?? '';
});

watch(defaultCargoBillCurrencyCode, (code) => {
  if (!createDialogOpen.value || isEditingBill.value || billCurrencyCode.value.trim() !== '') return;
  if (code.trim() !== '') billCurrencyCode.value = code;
});

type ShipmentBillRow = {
  id: number;
  invoice_no: string | null;
  status: string;
  currency_code: string;
  total_amount: number;
  note: string | null;
};

const shipmentBills = computed<ShipmentBillRow[]>(() => {
  const s = selectedShipment.value;
  if (!s || s.cargo_bill_id == null) return [];
  return [
    {
      id: s.cargo_bill_id,
      invoice_no: s.cargo_bill_invoice_no ?? null,
      status: s.cargo_bill_status ?? 'draft',
      currency_code: s.cargo_bill_currency_code ?? '',
      total_amount: Number(s.cargo_bill_total_amount ?? 0),
      note: s.cargo_bill_note ?? null,
    },
  ];
});

const openBillInNewTab = (billId: number) => {
  const resolved = router.resolve(billDetailRoute(billId));
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};

const openCreateBillDialog = () => {
  const s = selectedShipment.value;
  if (!s) return;
  isEditingBill.value = false;
  billCargoGroupId.value = s.pp_cargo_group_id ?? cargoOptions.value[0]?.id ?? null;
  billTotalAmount.value = null;
  billCurrencyCode.value = defaultCargoBillCurrencyCode.value;
  billNote.value = '';
  createDialogOpen.value = true;
};

const openEditBillDialog = (bill: ShipmentBillRow) => {
  isEditingBill.value = true;
  billTotalAmount.value = bill.total_amount;
  billCurrencyCode.value = bill.currency_code || '';
  billNote.value = bill.note ?? '';
  createDialogOpen.value = true;
};

const canSubmitBill = computed(
  () =>
    (isEditingBill.value || billCargoGroupId.value != null) &&
    billTotalAmount.value != null &&
    Number.isFinite(billTotalAmount.value) &&
    billTotalAmount.value > 0 &&
    Boolean(billCurrencyCode.value),
);

const saveBillMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const s = selectedShipment.value;
    if (id == null || !s || billTotalAmount.value == null) {
      throw new Error('Missing shipment or amount');
    }
    if (isEditingBill.value) {
      return ppBillsRepository.updateCargoBillDraft(
        id,
        s.id,
        Number(billTotalAmount.value),
        billCurrencyCode.value,
        billNote.value,
      );
    }
    if (billCargoGroupId.value != null && billCargoGroupId.value !== s.pp_cargo_group_id) {
      await ppShipmentRepository.updateShipment(id, s.id, {
        pp_cargo_group_id: billCargoGroupId.value,
      });
    }
    const created = await ppBillsRepository.createCargoBillFromShipment(
      id,
      s.id,
      Number(billTotalAmount.value),
      billCurrencyCode.value,
      billNote.value,
    );
    const effectiveCargoGroupId = billCargoGroupId.value ?? s.pp_cargo_group_id;
    if (effectiveCargoGroupId != null && created?.bill_id != null) {
      const openClaims = await ppShipmentRepository.listOpenCargoClaimsForCargoGroup(
        id,
        effectiveCargoGroupId,
      );
      for (const claim of openClaims) {
        await ppShipmentRepository.applyCargoClaimDeduction(id, claim.id, created.bill_id);
      }
    }
    return created;
  },
  onSuccess: async () => {
    const wasEdit = isEditingBill.value;
    createDialogOpen.value = false;
    await Promise.all([
      queryClient.invalidateQueries({
        queryKey: ['pp-cargo-ap-bill-shipments', tenantId.value],
      }),
      queryClient.invalidateQueries({
        queryKey: ['pp-cargo-ap-bill-shipment-detail', tenantId.value, selectedShipmentId.value],
      }),
      queryClient.invalidateQueries({ queryKey: ['pp-cargo-debit-balance'] }),
      queryClient.invalidateQueries({ queryKey: ['pp-cargo-debit-balance-dialog'] }),
    ]);
    Notify.create({
      type: 'positive',
      message: wasEdit ? 'Draft cargo AP bill updated' : 'Draft cargo AP bill created',
    });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to save draft cargo AP bill',
    });
  },
});

const onSubmitBill = () => {
  saveBillMutation.mutate();
};

const deleteBillConfirmOpen = ref(false);

const deleteBillConfirmMessage = computed(() => {
  const s = selectedShipment.value;
  if (!s || s.cargo_bill_id == null) return '';
  const label = s.cargo_bill_invoice_no || `Bill #${s.cargo_bill_id}`;
  return `Delete draft cargo AP bill ${label}?`;
});

const openDeleteBillConfirm = () => {
  if (!selectedShipment.value || selectedShipment.value.cargo_bill_id == null) return;
  deleteBillConfirmOpen.value = true;
};

const deleteBillMutation = useMutation({
  mutationFn: async (shipmentId: number) => {
    const id = tenantId.value;
    if (id == null) throw new Error('Missing tenant');
    await ppBillsRepository.deleteCargoBillDraft(id, shipmentId);
  },
  onSuccess: async () => {
    deleteBillConfirmOpen.value = false;
    await queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipments', tenantId.value],
    });
    await queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipment-detail', tenantId.value, selectedShipmentId.value],
    });
    Notify.create({ type: 'positive', message: 'Draft cargo AP bill deleted' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to delete draft cargo AP bill',
    });
  },
});

const onConfirmDeleteBill = () => {
  const s = selectedShipment.value;
  if (!s) return;
  deleteBillMutation.mutate(s.id);
};

const shipmentLinesQuery = useQuery({
  queryKey: computed(
    () => ['pp-cargo-ap-bill-shipment-lines', tenantId.value, selectedShipmentId.value] as const,
  ),
  queryFn: () => {
    const id = tenantId.value;
    const shipmentId = selectedShipmentId.value;
    if (id == null || shipmentId == null) return Promise.resolve([] as PpOrderLine[]);
    return ppPurchaseRequestRepository.listLinesForStaff(id, {
      ...emptyPpAppOrderLineListFilters(),
      shipment_id: shipmentId,
    });
  },
  enabled: computed(() => tenantId.value != null && selectedShipmentId.value != null),
});

const shipmentLines = computed(() => shipmentLinesQuery.data.value ?? []);

const shipmentLineTitle = (line: PpOrderLine): string =>
  line.product_name?.trim() || line.description?.trim() || line.url || `#${line.id}`;

const invalidateShipmentItemQueries = async () => {
  const tid = tenantId.value;
  await Promise.all([
    queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipment-lines', tid, selectedShipmentId.value],
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-eligible-lines', tid],
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipments', tid],
    }),
    queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipment-detail', tid, selectedShipmentId.value],
    }),
    queryClient.invalidateQueries({
      predicate: (query) => {
        const key = query.queryKey;
        return (
          Array.isArray(key) &&
          typeof key[0] === 'string' &&
          key[0].startsWith('pp-purchase-') &&
          key[0].includes('order-lines') &&
          key[1] === tid
        );
      },
    }),
  ]);
};

const addItemsDialogOpen = ref(false);

watch(selectedShipmentId, () => {
  addItemsDialogOpen.value = false;
});

const addItemEligibleLineFilters = (): ReturnType<typeof emptyPpAppOrderLineListFilters> => ({
  ...emptyPpAppOrderLineListFilters(),
  stages: ['uk_ready'],
});

const eligibleLinesQuery = useQuery({
  queryKey: computed(
    () => ['pp-cargo-ap-bill-eligible-lines', tenantId.value, 'uk_ready'] as const,
  ),
  queryFn: () => {
    const id = tenantId.value;
    if (id == null) return Promise.resolve([] as PpOrderLine[]);
    return ppPurchaseRequestRepository.listLinesForStaff(id, addItemEligibleLineFilters());
  },
  enabled: computed(() => tenantId.value != null && addItemsDialogOpen.value),
});

const eligibleAddItemLines = computed(() => eligibleLinesQuery.data.value ?? []);

const openAddItemsDialog = () => {
  if (!selectedShipment.value) return;
  addItemsDialogOpen.value = true;
  void eligibleLinesQuery.refetch();
};

const addShipmentLinesMutation = useMutation({
  mutationFn: async (payload: PpAddShipmentItemsSubmitPayload) => {
    const id = tenantId.value;
    const s = selectedShipment.value;
    if (id == null || !s) throw new Error('Missing shipment');
    if (payload.additions.length > 0) {
      await ppShipmentRepository.addShipmentLines(id, s.id, payload.additions);
    }
    if (payload.updates.length > 0) {
      await Promise.all(
        payload.updates.map((u) =>
          ppShipmentRepository.setShipmentLineQty(id, s.id, u.order_line_id, u.qty),
        ),
      );
    }
    if (payload.removals.length > 0) {
      await Promise.all(
        payload.removals.map((lineId) =>
          ppShipmentRepository.removeShipmentLine(id, s.id, lineId),
        ),
      );
    }
  },
  onSuccess: async () => {
    addItemsDialogOpen.value = false;
    await invalidateShipmentItemQueries();
    Notify.create({ type: 'positive', message: 'Shipment items updated' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to update shipment items',
    });
  },
});

const onAddShipmentItems = (payload: PpAddShipmentItemsSubmitPayload) => {
  addShipmentLinesMutation.mutate(payload);
};

const draftQtyByLineId = ref<Record<number, number>>({});
const draftCargoReceivedByLineId = ref<Record<number, number>>({});
const draftCargoClaimAmountByLineId = ref<Record<number, number | null>>({});
const draftLocalReceivedByLineId = ref<Record<number, number>>({});
const draftLocalDamagedByLineId = ref<Record<number, number>>({});
const draftFlightLostByLineId = ref<Record<number, number>>({});

const clearLineDrafts = () => {
  draftQtyByLineId.value = {};
  draftCargoReceivedByLineId.value = {};
  draftCargoClaimAmountByLineId.value = {};
  draftLocalReceivedByLineId.value = {};
  draftLocalDamagedByLineId.value = {};
  draftFlightLostByLineId.value = {};
};

watch([shipmentLines, selectedShipmentId], clearLineDrafts);

const isManifestLocked = computed(() => selectedShipment.value?.status !== 'draft');

const showCargoQtyInput = computed(() => {
  const status = selectedShipment.value?.status;
  return status === 'cargo_warehouse' || status === 'in_flight';
});

const parseDraftNumber = (raw: string | number | null): number => {
  const parsed = Number(raw);
  return Number.isFinite(parsed) ? parsed : 0;
};

const maxEditableQty = (line: PpOrderLine): number => {
  const s = selectedShipment.value;
  if (!s) return 0;
  return ppOrderLineQtyOnShipment(line, s.id) + ppOrderLineRemainingUkReadyQty(line);
};

const getDraftQty = (line: PpOrderLine): number => {
  const s = selectedShipment.value;
  if (!s) return 0;
  return draftQtyByLineId.value[line.id] ?? ppOrderLineQtyOnShipment(line, s.id);
};

const setDraftQty = (line: PpOrderLine, raw: string | number | null) => {
  if (isManifestLocked.value) return;
  draftQtyByLineId.value = { ...draftQtyByLineId.value, [line.id]: parseDraftNumber(raw) };
};

const lineAllocation = (line: PpOrderLine) => {
  const s = selectedShipment.value;
  return s ? ppOrderLineShipmentAllocation(line, s.id) : undefined;
};

const shipmentLineStatusBadge = (line: PpOrderLine): { status: string; label: string } => {
  const alloc = lineAllocation(line);
  const shipStatus = alloc?.status as PpShipmentStatus | null | undefined;
  if (shipStatus && shipStatus !== 'cancelled') {
    return { status: shipStatus, label: ppLineLabelFromShipmentStatus(shipStatus) };
  }
  const derived = derivePpLineQuantityStatus(line);
  return { status: derived.statusKey, label: derived.label };
};

const savedCargoQty = (line: PpOrderLine): number =>
  lineAllocation(line)?.cargo_received_qty ?? 0;

const savedCargoClaimAmount = (line: PpOrderLine): number | null =>
  lineAllocation(line)?.claim_amount ?? null;

const savedLocalReceivedQty = (line: PpOrderLine): number =>
  lineAllocation(line)?.local_received_qty ?? 0;

const savedLocalDamagedQty = (line: PpOrderLine): number =>
  lineAllocation(line)?.local_damaged_qty ?? 0;

const savedFlightLostQty = (line: PpOrderLine): number =>
  lineAllocation(line)?.flight_lost_qty ?? 0;

const getDraftCargoReceived = (line: PpOrderLine): number =>
  draftCargoReceivedByLineId.value[line.id] ?? savedCargoQty(line);

const setDraftCargoReceived = (line: PpOrderLine, raw: string | number | null) => {
  if (selectedShipment.value?.status !== 'cargo_warehouse') return;
  draftCargoReceivedByLineId.value = {
    ...draftCargoReceivedByLineId.value,
    [line.id]: parseDraftNumber(raw),
  };
};

const getDraftCargoClaimAmount = (line: PpOrderLine): number | null =>
  line.id in draftCargoClaimAmountByLineId.value
    ? draftCargoClaimAmountByLineId.value[line.id] ?? null
    : savedCargoClaimAmount(line);

const setDraftCargoClaimAmount = (line: PpOrderLine, raw: string | number | null) => {
  if (selectedShipment.value?.status !== 'local_warehouse') return;
  const trimmed = raw === '' || raw == null ? null : parseDraftNumber(raw);
  draftCargoClaimAmountByLineId.value = {
    ...draftCargoClaimAmountByLineId.value,
    [line.id]: trimmed,
  };
};

const getDraftLocalReceived = (line: PpOrderLine): number =>
  draftLocalReceivedByLineId.value[line.id] ?? savedLocalReceivedQty(line);

const setDraftLocalReceived = (line: PpOrderLine, raw: string | number | null) => {
  if (selectedShipment.value?.status !== 'local_warehouse') return;
  draftLocalReceivedByLineId.value = {
    ...draftLocalReceivedByLineId.value,
    [line.id]: parseDraftNumber(raw),
  };
};

const getDraftLocalDamaged = (line: PpOrderLine): number =>
  draftLocalDamagedByLineId.value[line.id] ?? savedLocalDamagedQty(line);

const setDraftLocalDamaged = (line: PpOrderLine, raw: string | number | null) => {
  if (selectedShipment.value?.status !== 'local_warehouse') return;
  draftLocalDamagedByLineId.value = {
    ...draftLocalDamagedByLineId.value,
    [line.id]: parseDraftNumber(raw),
  };
};

const getDraftFlightLost = (line: PpOrderLine): number =>
  draftFlightLostByLineId.value[line.id] ?? savedFlightLostQty(line);

const setDraftFlightLost = (line: PpOrderLine, raw: string | number | null) => {
  if (selectedShipment.value?.status !== 'local_warehouse') return;
  draftFlightLostByLineId.value = {
    ...draftFlightLostByLineId.value,
    [line.id]: parseDraftNumber(raw),
  };
};

const isCargoCheckInValid = (line: PpOrderLine): boolean => {
  const cargo = getDraftCargoReceived(line);
  const max = getDraftQty(line);
  return Number.isFinite(cargo) && cargo >= 0 && cargo <= max;
};

const isLocalArrivalClaimValid = (line: PpOrderLine): boolean => {
  if (getDraftLocalDamaged(line) + getDraftFlightLost(line) <= 0) return true;
  const claim = getDraftCargoClaimAmount(line);
  return claim != null && Number.isFinite(claim) && claim > 0;
};

const isLocalReceiveValid = (line: PpOrderLine): boolean => {
  const local = getDraftLocalReceived(line);
  const dmg = getDraftLocalDamaged(line);
  const flightLost = getDraftFlightLost(line);
  return (
    Number.isFinite(local) &&
    Number.isFinite(dmg) &&
    Number.isFinite(flightLost) &&
    local >= 0 &&
    dmg >= 0 &&
    flightLost >= 0 &&
    local + dmg + flightLost <= savedCargoQty(line) &&
    isLocalArrivalClaimValid(line)
  );
};

const receiveSummaryText = (line: PpOrderLine): string | null => {
  const s = selectedShipment.value;
  if (!s) return null;
  const alloc = lineAllocation(line);
  if (!alloc) return null;
  const cargo = alloc.cargo_received_qty ?? 0;
  const local = alloc.local_received_qty ?? 0;
  const dmg = alloc.local_damaged_qty ?? 0;

  if (s.status === 'in_flight') {
    return `Cargo arrived: ${cargo}`;
  }
  if (s.status === 'local_warehouse') {
    const draftLocal = getDraftLocalReceived(line);
    const draftDmg = getDraftLocalDamaged(line);
    const draftFlightLost = getDraftFlightLost(line);
    const unaccounted = Math.max(0, cargo - draftLocal - draftDmg - draftFlightLost);
    const parts = [`Cargo: ${cargo}`];
    if (draftFlightLost > 0) parts.push(`Flight Lost: ${draftFlightLost}`);
    if (unaccounted > 0) parts.push(`Unaccounted: ${unaccounted}`);
    return parts.join(' · ');
  }
  if (s.status === 'delivered') {
    const flightLost = alloc.flight_lost_qty ?? 0;
    const lost = ppShipmentAllocationDerivedLoss(alloc);
    const parts = [`Cargo: ${cargo}`, `Arrived: ${local}`, `Damaged: ${dmg}`];
    if (flightLost > 0) parts.push(`Flight Lost: ${flightLost}`);
    if (lost > 0) parts.push(`Lost: ${lost}`);
    return parts.join(' · ');
  }
  return null;
};

const dirtyLineUpdates = computed(() => {
  const s = selectedShipment.value;
  if (!s) return [];
  const updates: { lineId: number; qty: number; valid: boolean }[] = [];
  for (const line of shipmentLines.value) {
    const draft = draftQtyByLineId.value[line.id];
    if (draft == null) continue;
    const saved = ppOrderLineQtyOnShipment(line, s.id);
    if (draft !== saved) {
      const max = maxEditableQty(line);
      updates.push({
        lineId: line.id,
        qty: draft,
        valid: Number.isFinite(draft) && draft > 0 && draft <= max,
      });
    }
  }
  return updates;
});

const dirtyReceiveUpdates = computed(() => {
  const s = selectedShipment.value;
  if (!s) return [];
  const updates: { lineId: number; patch: PpShipmentLineReceivePatch; valid: boolean }[] = [];
  if (s.status === 'cargo_warehouse') {
    for (const line of shipmentLines.value) {
      const draftCargo = getDraftCargoReceived(line);
      if (draftCargo === savedCargoQty(line)) continue;
      updates.push({
        lineId: line.id,
        patch: { cargo_received_qty: draftCargo },
        valid: isCargoCheckInValid(line),
      });
    }
  } else if (s.status === 'local_warehouse') {
    for (const line of shipmentLines.value) {
      const draftLocal = getDraftLocalReceived(line);
      const draftDmg = getDraftLocalDamaged(line);
      const draftFlightLost = getDraftFlightLost(line);
      const draftClaim = getDraftCargoClaimAmount(line);
      const changed =
        draftLocal !== savedLocalReceivedQty(line) ||
        draftDmg !== savedLocalDamagedQty(line) ||
        draftFlightLost !== savedFlightLostQty(line) ||
        draftClaim !== savedCargoClaimAmount(line);
      if (changed) {
        const hasClaimable = draftDmg + draftFlightLost > 0;
        updates.push({
          lineId: line.id,
          patch: {
            local_received_qty: draftLocal,
            local_damaged_qty: draftDmg,
            flight_lost_qty: draftFlightLost,
            liability_party: hasClaimable ? 'cargo_company' : null,
            claim_amount: hasClaimable ? (draftClaim ?? null) : null,
          },
          valid: isLocalReceiveValid(line),
        });
      }
    }
  }
  return updates;
});

const hasQtyChanges = computed(
  () => dirtyLineUpdates.value.length > 0 || dirtyReceiveUpdates.value.length > 0,
);
const canSaveLineQtys = computed(
  () =>
    hasQtyChanges.value &&
    dirtyLineUpdates.value.every((u) => u.valid) &&
    dirtyReceiveUpdates.value.every((u) => u.valid),
);

const saveLineQtysMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const s = selectedShipment.value;
    if (id == null || !s) throw new Error('Missing shipment');
    const qtyUpdates = dirtyLineUpdates.value.filter((u) => u.valid);
    const receiveUpdates = dirtyReceiveUpdates.value.filter((u) => u.valid);
    if (qtyUpdates.length > 0) {
      await Promise.all(
        qtyUpdates.map((u) =>
          ppShipmentRepository.setShipmentLineQty(id, s.id, u.lineId, Number(u.qty)),
        ),
      );
    }
    if (receiveUpdates.length > 0) {
      await Promise.all(
        receiveUpdates.map((u) =>
          ppShipmentRepository.setShipmentLineReceive(id, s.id, u.lineId, u.patch),
        ),
      );
    }
  },
  onSuccess: async () => {
    clearLineDrafts();
    await invalidateShipmentItemQueries();
    Notify.create({ type: 'positive', message: 'Item quantities saved' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to save item quantities',
    });
  },
});

const onSaveLineQtys = () => {
  saveLineQtysMutation.mutate();
};

const removeLineConfirmOpen = ref(false);
const removingLine = ref<PpOrderLine | null>(null);

const removeLineConfirmMessage = computed(() => {
  const line = removingLine.value;
  if (!line) return '';
  return `Remove ${shipmentLineTitle(line)} from this shipment?`;
});

const openRemoveLineConfirm = (line: PpOrderLine) => {
  removingLine.value = line;
  removeLineConfirmOpen.value = true;
};

const removeLineMutation = useMutation({
  mutationFn: async (orderLineId: number) => {
    const id = tenantId.value;
    const s = selectedShipment.value;
    if (id == null || !s) throw new Error('Missing shipment');
    await ppShipmentRepository.removeShipmentLine(id, s.id, orderLineId);
  },
  onSuccess: async () => {
    removeLineConfirmOpen.value = false;
    removingLine.value = null;
    await invalidateShipmentItemQueries();
    Notify.create({ type: 'positive', message: 'Item removed from shipment' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to remove item from shipment',
    });
  },
});

const onConfirmRemoveLine = () => {
  const line = removingLine.value;
  if (!line) return;
  removeLineMutation.mutate(line.id);
};
</script>

<style scoped>
.tf-cargo-ap-bill__muted {
  color: var(--tf-text-muted, rgba(128, 128, 128, 0.85));
}

.tf-cargo-ap-bill__row--active {
  background: rgba(var(--q-primary-rgb, 25, 118, 210), 0.12);
}

.tf-cargo-ap-bill__billed-banner {
  background: rgba(var(--q-positive-rgb, 33, 186, 69), 0.12);
  border: 1px solid rgba(var(--q-positive-rgb, 33, 186, 69), 0.3);
}

.tf-cargo-ap-bill__qty-input {
  width: 76px;
}
.tf-shipments-page__status-select {
  min-width: 170px;
}
</style>
