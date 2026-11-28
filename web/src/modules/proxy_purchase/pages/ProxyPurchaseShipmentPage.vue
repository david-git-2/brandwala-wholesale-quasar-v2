<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap">
    <header v-if="shipment" class="row items-center q-gutter-sm q-pb-sm flex-shrink-0">
      <div class="col min-width-0">
        <div class="text-h6 text-weight-medium text-ellipsis">
          {{ shipment.name }}
        </div>
        <div class="text-caption text-grey-7">
          {{ shipment.shipment_code }}
          <span
            class="pp-shipment-status-pill q-ml-xs"
            :class="`pp-shipment-status-pill--${statusSlug(shipment.status)}`"
          >
            {{ PP_SHIPMENT_STATUS_LABELS[shipment.status] }}
          </span>
        </div>
      </div>
    </header>

    <div v-if="shipmentQuery.isPending.value && !shipment" class="col flex flex-center">
      <q-spinner color="primary" size="32px" />
    </div>

    <TfEmptyState
      v-else-if="!shipment"
      class="col"
      title="Shipment not found"
      message="It may have been removed."
      icon="ph ph-truck"
    />

    <template v-else>
      <q-card flat bordered class="q-pa-md q-mb-sm">
        <div class="text-body2 text-weight-medium q-mb-sm">Shipment</div>
        <div class="row q-col-gutter-md items-start">
          <q-select
            v-model="localStatus"
            class="col-12 col-sm-4"
            dense
            outlined
            emit-value
            map-options
            label="Status"
            :options="statusOptions"
            @update:model-value="saveStatus"
          />
          <q-select
            v-model="localCargoGroupId"
            class="col-12 col-sm-4"
            dense
            outlined
            emit-value
            map-options
            clearable
            label="Cargo group"
            :options="cargoOptions"
            :loading="cargoGroupsQuery.isPending.value"
            @update:model-value="saveCargoGroup"
          />
        </div>
      </q-card>

      <q-card flat bordered class="q-pa-md q-mb-sm">
        <div class="text-body2 text-weight-medium q-mb-xs">Cargo AP bill</div>
        <p class="text-caption text-grey-7 q-mb-sm">
          From the cargo company invoice for this shipment (default GBP).
        </p>
        <div
          v-if="shipment.cargo_bill_id && !cargoBillIsDraft"
          class="row items-center q-gutter-sm"
        >
          <span class="text-body2 text-grey-8">Cargo bill ({{ shipment.cargo_bill_status }}).</span>
          <TfBtn
            variant="secondary"
            size="sm"
            icon="ph ph-receipt"
            label="View bill"
            @click="openCargoBill(shipment.cargo_bill_id)"
          />
        </div>
        <template v-else-if="shipment.cargo_bill_id && cargoBillIsDraft">
          <div class="row q-col-gutter-md items-end">
            <q-input
              v-model.number="cargoAmount"
              class="col-12 col-sm-3"
              dense
              outlined
              type="number"
              min="0"
              label="Cargo cost *"
            />
            <q-select
              v-model="cargoCurrency"
              class="col-12 col-sm-3"
              dense
              outlined
              emit-value
              map-options
              label="Currency"
              :options="currencyOptions"
            />
            <q-input v-model="cargoNote" class="col min-width-0" dense outlined label="Note" />
            <TfBtn
              class="col-12 col-sm-auto"
              variant="primary"
              size="md"
              label="Save draft"
              :loading="updateCargoBill.isPending.value"
              :disable="!canSaveCargoBillAmount"
              @click="saveCargoBillDraft"
            />
            <TfBtn
              class="col-12 col-sm-auto"
              variant="secondary"
              size="sm"
              icon="ph ph-receipt"
              label="View bill"
              @click="openCargoBill(shipment.cargo_bill_id)"
            />
          </div>
        </template>
        <template v-else>
          <div class="row q-col-gutter-md items-end">
            <q-input
              v-model.number="cargoAmount"
              class="col-12 col-sm-3"
              dense
              outlined
              type="number"
              min="0"
              label="Cargo cost *"
            />
            <q-select
              v-model="cargoCurrency"
              class="col-12 col-sm-3"
              dense
              outlined
              emit-value
              map-options
              label="Currency"
              :options="currencyOptions"
            />
            <q-input
              v-model="cargoNote"
              class="col min-width-0"
              dense
              outlined
              label="Note"
            />
            <TfBtn
              class="col-12 col-sm-auto"
              variant="primary"
              size="md"
              label="Save cargo bill"
              :loading="createCargoBill.isPending.value"
              :disable="!canSaveCargoBill"
              @click="saveCargoBill"
            />
          </div>
          <div v-if="!shipment.pp_cargo_group_id" class="text-caption text-negative q-mt-xs">
            Assign a cargo group on this shipment before creating a bill.
          </div>
        </template>
      </q-card>

      <q-card flat bordered class="col min-h-0 column no-wrap">
        <div class="q-px-md q-pt-sm q-pb-xs row items-center justify-between flex-shrink-0">
          <span class="text-body2 text-weight-medium">Items on this shipment</span>
          <span class="text-caption text-grey-7">
            Add products from the main Proxy Purchase line list (Add to shipment).
          </span>
        </div>

        <TfEmptyState
          v-if="!linesQuery.isPending.value && !lines.length"
          title="No items yet"
          message="Use Add to shipment on the home line list to allocate products here."
          icon="ph ph-package"
        />

        <q-markup-table v-else flat dense class="col-scroll">
          <thead>
            <tr>
              <th class="text-left">Item</th>
              <th class="text-left">Customer</th>
              <th class="text-right">Qty on shipment</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="line in lines" :key="line.id">
              <td>
                <div class="row items-center no-wrap q-gutter-xs">
                  <q-avatar v-if="line.image_url" square size="32px">
                    <img :src="line.image_url" alt="" />
                  </q-avatar>
                  <span>{{ line.product_name || line.description || '—' }}</span>
                </div>
              </td>
              <td class="text-caption">{{ line.customer_group_name || '—' }}</td>
              <td class="text-right">
                <q-input
                  :model-value="qtyDraft[line.id] ?? ppOrderLineQtyOnShipment(line, shipmentId)"
                  dense
                  outlined
                  type="number"
                  min="0"
                  class="pp-shipment-line-qty"
                  :loading="qtySavingLineId === line.id"
                  @update:model-value="(v) => onQtyInput(line.id, v)"
                  @blur="() => commitQty(line)"
                  @keyup.enter="() => commitQty(line)"
                />
              </td>
            </tr>
          </tbody>
        </q-markup-table>
      </q-card>
    </template>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useMutation, useQueryClient } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import { usePpShipmentDetailQuery } from '../composables/usePpShipmentDetailQuery';
import { usePpShipmentMutations } from '../composables/usePpShipmentMutations';
import { usePpPeopleGroupsQuery } from '../composables/usePpPeopleGroupsQuery';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import {
  PP_SHIPMENT_STATUS_LABELS,
  type PpShipmentStatus,
} from '../types/ppShipment';
import type { PpPeopleGroupType } from '../types/ppPeople';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { PP_ORDER_LINE_CURRENCY_OPTIONS } from '../utils/ppOrderLineCurrencies';
import {
  ppOrderLineQtyOnShipment,
  ppOrderLineShippableCap,
  ppOrderLineShippedQty,
} from '../utils/ppShipmentAllocations';

const route = useRoute();
const router = useRouter();
const queryClient = useQueryClient();

const shipmentId = computed(() => {
  const raw = route.params.shipmentId;
  const id = typeof raw === 'string' ? Number(raw) : NaN;
  return Number.isFinite(id) && id > 0 ? id : null;
});

const { shipmentQuery, linesQuery, tenantId } = usePpShipmentDetailQuery(shipmentId);
const shipment = computed(() => shipmentQuery.data.value ?? null);
const lines = computed(() => linesQuery.data.value ?? []);

const { updateShipment, setShipmentLineQty } = usePpShipmentMutations();

const cargoTab = ref<PpPeopleGroupType>('cargo');
const cargoGroupsQuery = usePpPeopleGroupsQuery(cargoTab);
const cargoOptions = computed(() =>
  (cargoGroupsQuery.data.value ?? []).map((g) => ({ label: g.name, value: g.id })),
);

const statusOptions = (Object.entries(PP_SHIPMENT_STATUS_LABELS) as [PpShipmentStatus, string][]).map(
  ([value, label]) => ({ label, value }),
);

const localStatus = ref<PpShipmentStatus>('draft');
const localCargoGroupId = ref<number | null>(null);

watch(
  shipment,
  (s) => {
    if (!s) return;
    localStatus.value = s.status;
    localCargoGroupId.value = s.pp_cargo_group_id ?? null;
  },
  { immediate: true },
);

const statusSlug = (status: PpShipmentStatus) => (status === 'in_transit' ? 'transit' : status);

const openCargoBill = (billId: number) => {
  void router.push(billDetailRoute(billId));
};

const saveStatus = async (status: PpShipmentStatus) => {
  const id = shipmentId.value;
  if (!id || !shipment.value || status === shipment.value.status) return;
  try {
    await updateShipment.mutateAsync({ shipmentId: id, status });
    void shipmentQuery.refetch();
  } catch {
    localStatus.value = shipment.value.status;
  }
};

const saveCargoGroup = async (groupId: number | null) => {
  const id = shipmentId.value;
  const prev = shipment.value?.pp_cargo_group_id ?? null;
  if (!id || groupId === prev) return;
  try {
    await updateShipment.mutateAsync({
      shipmentId: id,
      pp_cargo_group_id: groupId ?? undefined,
      clear_cargo_group: groupId == null,
    });
    void shipmentQuery.refetch();
  } catch {
    localCargoGroupId.value = prev;
  }
};

const qtyDraft = ref<Record<number, number>>({});
const qtySavingLineId = ref<number | null>(null);

const onQtyInput = (lineId: number, value: string | number | null) => {
  const n = typeof value === 'number' ? value : Number(value);
  qtyDraft.value = { ...qtyDraft.value, [lineId]: Number.isFinite(n) ? n : 0 };
};

const maxQtyForLine = (line: PpOrderLine): number => {
  const cap = ppOrderLineShippableCap(line);
  const shipped = ppOrderLineShippedQty(line);
  const onThis = ppOrderLineQtyOnShipment(line, shipmentId.value!);
  return Math.max(0, cap - shipped + onThis);
};

const commitQty = async (line: PpOrderLine) => {
  const sid = shipmentId.value;
  if (!sid) return;
  const draft = qtyDraft.value[line.id];
  const current = ppOrderLineQtyOnShipment(line, sid);
  const next = draft ?? current;
  delete qtyDraft.value[line.id];
  if (next === current) return;
  if (next > maxQtyForLine(line)) {
    showErrorNotification(`Qty cannot exceed ${maxQtyForLine(line)} for this line.`);
    return;
  }
  qtySavingLineId.value = line.id;
  try {
    await setShipmentLineQty.mutateAsync({
      shipmentId: sid,
      orderLineId: line.id,
      qty: next,
    });
    void linesQuery.refetch();
  } catch {
    /* notified */
  } finally {
    qtySavingLineId.value = null;
  }
};

const currencyOptions = PP_ORDER_LINE_CURRENCY_OPTIONS;
const cargoAmount = ref<number | null>(null);
const cargoCurrency = ref('GBP');
const cargoNote = ref('');

const cargoBillIsDraft = computed(() => shipment.value?.cargo_bill_status === 'draft');

watch(
  shipment,
  (s) => {
    if (!s?.cargo_bill_id || s.cargo_bill_status !== 'draft') return;
    cargoAmount.value =
      s.cargo_bill_total_amount != null && Number.isFinite(s.cargo_bill_total_amount)
        ? s.cargo_bill_total_amount
        : null;
    cargoCurrency.value = s.cargo_bill_currency_code?.trim() || 'GBP';
    cargoNote.value = s.cargo_bill_note?.trim() ?? '';
  },
  { immediate: true },
);

const canSaveCargoBillAmount = computed(() => {
  const a = cargoAmount.value;
  return a != null && Number.isFinite(a) && a > 0 && cargoCurrency.value.trim().length > 0;
});

const canSaveCargoBill = computed(() => {
  const s = shipment.value;
  return (
    s != null
    && s.pp_cargo_group_id != null
    && !s.cargo_bill_id
    && canSaveCargoBillAmount.value
  );
});

const createCargoBill = useMutation({
  mutationFn: async () => {
    const tid = tenantId.value;
    const sid = shipmentId.value;
    const amount = cargoAmount.value;
    if (!tid || !sid || amount == null) throw new Error('Missing shipment or amount.');
    return ppBillsRepository.createCargoBillFromShipment(
      tid,
      sid,
      amount,
      cargoCurrency.value,
      cargoNote.value.trim() || null,
    );
  },
  onSuccess: () => {
    showSuccessNotification('Cargo bill created.');
    cargoAmount.value = null;
    cargoNote.value = '';
    void shipmentQuery.refetch();
    void queryClient.invalidateQueries({ queryKey: ['pp-shipment'] });
  },
  onError: (error: unknown) => {
    showErrorNotification(error instanceof Error ? error.message : 'Could not create cargo bill.');
  },
});

const updateCargoBill = useMutation({
  mutationFn: async () => {
    const tid = tenantId.value;
    const sid = shipmentId.value;
    const amount = cargoAmount.value;
    if (!tid || !sid || amount == null) throw new Error('Missing shipment or amount.');
    return ppBillsRepository.updateCargoBillDraft(
      tid,
      sid,
      amount,
      cargoCurrency.value,
      cargoNote.value.trim() || null,
    );
  },
  onSuccess: () => {
    showSuccessNotification('Cargo bill updated.');
    void shipmentQuery.refetch();
    void queryClient.invalidateQueries({ queryKey: ['pp-shipment'] });
  },
  onError: (error: unknown) => {
    showErrorNotification(error instanceof Error ? error.message : 'Could not update cargo bill.');
  },
});

const saveCargoBill = async () => {
  if (!canSaveCargoBill.value) return;
  try {
    await createCargoBill.mutateAsync();
  } catch {
    /* notified */
  }
};

const saveCargoBillDraft = async () => {
  if (!canSaveCargoBillAmount.value) return;
  try {
    await updateCargoBill.mutateAsync();
  } catch {
    /* notified */
  }
};
</script>

<style scoped>
.pp-shipment-line-qty {
  max-width: 120px;
  margin-left: auto;
}

.pp-shipment-status-pill {
  display: inline-block;
  font-size: 11px;
  font-weight: 600;
  line-height: 1.4;
  padding: 2px 8px;
  border-radius: 4px;
  text-transform: capitalize;
}

.pp-shipment-status-pill--draft {
  color: var(--q-grey-8);
  background: color-mix(in srgb, var(--q-grey-6) 18%, transparent);
}

.pp-shipment-status-pill--transit {
  color: var(--q-warning);
  background: color-mix(in srgb, var(--q-warning) 16%, transparent);
}

.pp-shipment-status-pill--received {
  color: var(--q-positive);
  background: color-mix(in srgb, var(--q-positive) 16%, transparent);
}

.pp-shipment-status-pill--cancelled {
  color: var(--q-negative);
  background: color-mix(in srgb, var(--q-negative) 14%, transparent);
}
</style>