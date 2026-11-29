<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <header class="row items-center justify-between q-pb-sm flex-shrink-0 q-gutter-sm">
      <div>
        <h1 class="text-h6 q-ma-none">Cargo AP bill</h1>
        <p class="text-caption q-ma-none tf-cargo-ap-bill__muted">
          Select a shipment to record total weight (kg) and create a draft cargo AP bill.
        </p>
      </div>
    </header>

    <q-splitter
      v-model="splitterModel"
      :limits="[20, 50]"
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
              variant="secondary"
              size="sm"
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
                <TfBtn
                  variant="primary"
                  size="sm"
                  icon="ph ph-plus"
                  label="Add cargo AP bill"
                  :disable="selectedShipment.cargo_bill_id != null"
                  @click="openCreateBillDialog"
                />
                <TfBtn
                  variant="danger"
                  size="sm"
                  icon="ph ph-trash"
                  label="Delete"
                  :loading="deleteShipmentMutation.isPending.value"
                  @click="openDeleteConfirm"
                />
              </div>
            </div>

            <q-separator />

            <div class="q-pt-md q-gutter-md">
              <div class="row q-col-gutter-md items-end">
                <div class="col-12 col-sm-6">
                  <q-input
                    v-model.number="weightKgInput"
                    type="number"
                    outlined
                    dense
                    label="Total weight"
                    suffix="kg"
                    :min="0"
                    step="any"
                  />
                </div>
                <div class="col-auto">
                  <TfBtn
                    variant="secondary"
                    size="md"
                    label="Save weight"
                    :loading="saveWeightMutation.isPending.value"
                    :disable="weightKgInput == null || !Number.isFinite(weightKgInput) || weightKgInput < 0"
                    @click="onSaveWeight"
                  />
                </div>
              </div>

              <div v-if="selectedShipment.cargo_bill_id != null" class="q-mt-md">
                <q-banner rounded class="tf-cargo-ap-bill__billed-banner">
                  Cargo AP bill #{{ selectedShipment.cargo_bill_id }} is already linked to this shipment.
                </q-banner>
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
            clearable
            label="Cargo (optional)"
            :options="cargoOptions"
            option-value="id"
            option-label="name"
            emit-value
            map-options
            :loading="cargoQuery.isPending.value"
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
            :disable="!newShipmentName.trim()"
            @click="onCreateShipment"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <!-- Create cargo AP bill dialog -->
    <q-dialog v-model="createDialogOpen">
      <q-card flat bordered style="min-width: 400px; max-width: 95vw">
        <q-card-section class="row items-center justify-between">
          <div class="text-subtitle1 text-weight-medium">Create draft cargo AP bill</div>
          <TfBtn v-close-popup variant="tertiary" size="sm" icon="ph ph-x" aria-label="Close" />
        </q-card-section>
        <q-separator />
        <q-card-section class="q-gutter-md">
          <q-select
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
            label="Create draft bill"
            :loading="createBillMutation.isPending.value"
            :disable="!canSubmitBill"
            @click="onCreateDraftBill"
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
  </q-page>
</template>

<script setup lang="ts">
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { Notify } from 'quasar';
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { useGlobalCurrenciesQuery } from 'src/modules/tenant/submodules/global_reference/composables/useGlobalReferenceQuery';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import { ppPeopleRepository } from '../repositories/ppPeopleRepository';
import { ppShipmentRepository } from '../repositories/ppShipmentRepository';
import { PP_SHIPMENT_STATUS_LABELS } from '../types/ppShipment';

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

const splitterModel = ref(32);
const shipments = computed(() => shipmentsQuery.data.value ?? []);
const selectedShipmentId = ref<number | null>(null);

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

const onConfirmDeleteShipment = () => {
  const s = selectedShipment.value;
  if (!s) return;
  deleteShipmentMutation.mutate(s.id);
};

const { currencies, loadingCurrencies } = useGlobalCurrenciesQuery();
const currencyOptions = computed(() =>
  currencies.value.map((c) => ({
    code: c.code,
    label: `${c.code} — ${c.name}`,
  })),
);

const createDialogOpen = ref(false);
const billCargoGroupId = ref<number | null>(null);
const billTotalAmount = ref<number | null>(null);
const billCurrencyCode = ref<string>('GBP');
const billNote = ref<string>('');

const openCreateBillDialog = () => {
  const s = selectedShipment.value;
  if (!s) return;
  billCargoGroupId.value = s.pp_cargo_group_id ?? cargoOptions.value[0]?.id ?? null;
  billTotalAmount.value = null;
  billCurrencyCode.value = 'GBP';
  billNote.value = '';
  createDialogOpen.value = true;
};

const canSubmitBill = computed(
  () =>
    billCargoGroupId.value != null &&
    billTotalAmount.value != null &&
    Number.isFinite(billTotalAmount.value) &&
    billTotalAmount.value > 0 &&
    Boolean(billCurrencyCode.value),
);

const createBillMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const s = selectedShipment.value;
    if (id == null || !s || billTotalAmount.value == null) {
      throw new Error('Missing shipment or amount');
    }
    if (billCargoGroupId.value != null && billCargoGroupId.value !== s.pp_cargo_group_id) {
      await ppShipmentRepository.updateShipment(id, s.id, {
        pp_cargo_group_id: billCargoGroupId.value,
      });
    }
    return ppBillsRepository.createCargoBillFromShipment(
      id,
      s.id,
      Number(billTotalAmount.value),
      billCurrencyCode.value,
      billNote.value,
    );
  },
  onSuccess: async () => {
    createDialogOpen.value = false;
    await queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipments', tenantId.value],
    });
    await queryClient.invalidateQueries({
      queryKey: ['pp-cargo-ap-bill-shipment-detail', tenantId.value, selectedShipmentId.value],
    });
    Notify.create({ type: 'positive', message: 'Draft cargo AP bill created' });
  },
  onError: (err: unknown) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to create draft cargo AP bill',
    });
  },
});

const onCreateDraftBill = () => {
  createBillMutation.mutate();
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
</style>
