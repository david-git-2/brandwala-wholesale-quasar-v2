<template>
  <div class="pp-app-order-line-row">
    <div class="pp-app-order-line-row__grid">
      <div class="pp-app-order-line-row__cell pp-app-order-line-row__cell--select">
        <q-checkbox
          dense
          :model-value="selected"
          :aria-label="`Select line ${line.id}`"
          @update:model-value="emit('toggle-select', line.id, Boolean($event))"
        />
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--product pp-app-order-line-row__cell--clickable"
        @click="openEdit"
      >
        <div class="pp-app-order-line-row__product row items-center">
          <div class="pp-app-order-line-row__thumb shrink-0">
            <q-img
              v-if="line.image_url?.trim()"
              :src="line.image_url"
              ratio="1"
              class="pp-app-order-line-row__thumb-img"
            />
            <div v-else class="pp-app-order-line-row__thumb-placeholder">
              <q-icon name="ph ph-image" size="16px" color="grey-6" aria-hidden="true" />
            </div>
          </div>
          <div class="col min-width-0">
            <div class="pp-app-order-line-row__title text-weight-medium">
              {{ titleLabel }}
            </div>
            <div class="pp-app-order-line-row__meta row items-center wrap">
              <span class="pp-app-order-line-row__id">#{{ line.id }}</span>
              <span v-if="line.url.trim()" class="pp-app-order-line-row__dot" aria-hidden="true">·</span>
              <TfBtn
                v-if="line.url.trim()"
                variant="link"
                size="sm"
                :label="linkLabel"
                icon="ph ph-arrow-square-out"
                class="pp-app-order-line-row__link"
                :aria-label="`Open product link for line ${line.id}`"
                @click.stop="openPpOrderLineUrl(line.url)"
              />
              <span
                v-if="supplierCheckoutLabel"
                class="pp-app-order-line-row__checkout text-caption text-grey-7"
              >
                · {{ supplierCheckoutLabel }}
              </span>
            </div>
          </div>
        </div>
      </div>

      <div class="pp-app-order-line-row__cell pp-app-order-line-row__cell--description">
        <div class="pp-app-order-line-row__description-stack column min-width-0 full-width">
          <div v-if="customerDescription" class="pp-app-order-line-row__description">
            {{ customerDescription }}
          </div>
          <span
            v-else-if="!requestInstructionDisplays.length"
            class="pp-app-order-line-row__empty"
          >—</span>
          <q-btn
            v-if="requestInstructionDisplays.length"
            flat
            dense
            no-caps
            size="sm"
            color="primary"
            icon="ph ph-info"
            label="Additional info"
            class="pp-app-order-line-row__additional-info q-mt-xs"
            :aria-label="`Additional info for line ${line.id}`"
            @click.stop
          >
            <q-menu
              ref="additionalInfoMenuRef"
              anchor="bottom left"
              self="top left"
              :offset="[0, 4]"
              content-class="pp-app-order-line-row__instructions-menu-panel"
              @click.stop
            >
              <div class="pp-app-order-line-row__instructions-menu-body column q-gutter-y-sm">
                <div
                  class="pp-app-order-line-row__instructions-menu-head row items-center justify-between no-wrap"
                >
                  <span class="pp-app-order-line-row__instructions-menu-title">Additional info</span>
                  <TfBtn
                    variant="icon"
                    size="sm"
                    icon="ph ph-x"
                    aria-label="Close additional info"
                    @click="closeAdditionalInfoMenu"
                  />
                </div>
                <div
                  v-for="(item, idx) in requestInstructionDisplays"
                  :key="`${item.storeLabel}-${idx}`"
                  class="row no-wrap items-start q-gutter-x-sm min-width-0"
                >
                  <span class="pp-app-order-line-row__instructions-label">{{ item.storeLabel }}</span>
                  <span class="pp-app-order-line-row__instructions-text">{{ item.description }}</span>
                </div>
              </div>
            </q-menu>
          </q-btn>
        </div>
      </div>

      <div class="pp-app-order-line-row__cell pp-app-order-line-row__cell--store">
        <span v-if="storeLabel" class="pp-app-order-line-row__store-text">{{ storeLabel }}</span>
        <span v-else class="pp-app-order-line-row__empty">—</span>
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--quantities tf-num"
        @click.stop
      >
        <div class="pp-app-order-line-row__qty-tier">
          <span class="pp-app-order-line-row__qty-tier-label">Customer</span>
          <q-input
            :model-value="neededQtyDraft"
            type="number"
            min="1"
            step="1"
            dense
            borderless
            hide-bottom-space
            input-class="font-mono text-center excel-cell-input-native"
            class="excel-cell-input excel-cell-input--qty-tint pp-app-order-line-row__qty-input"
            :disable="updating"
            @update:model-value="onNeededQtyInput"
            @blur="saveNeededQty"
            @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
          />
        </div>
        <div class="pp-app-order-line-row__qty-tier">
          <span class="pp-app-order-line-row__qty-tier-label">Ordered</span>
          <q-input
            :model-value="placedQtyDisplay"
            type="number"
            min="0"
            step="1"
            dense
            borderless
            hide-bottom-space
            placeholder="—"
            input-class="font-mono text-center excel-cell-input-native"
            class="excel-cell-input excel-cell-input--qty-tint pp-app-order-line-row__qty-input"
            :disable="updating"
            @update:model-value="onPlacedQtyInput"
            @blur="savePlacedQty"
            @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
          />
        </div>
        <div class="pp-app-order-line-row__qty-tier">
          <span class="pp-app-order-line-row__qty-tier-label">UK refund</span>
          <q-input
            :model-value="ukRefundDisplay"
            type="number"
            min="0"
            step="1"
            dense
            borderless
            hide-bottom-space
            placeholder="0"
            input-class="font-mono text-center excel-cell-input-native"
            class="excel-cell-input excel-cell-input--qty-tint pp-app-order-line-row__qty-input"
            :disable="updating"
            @update:model-value="onUkRefundInput"
            @blur="saveUkRefund"
            @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
          />
        </div>
        <div class="pp-app-order-line-row__qty-tier">
          <span class="pp-app-order-line-row__qty-tier-label">UK lost</span>
          <q-input
            :model-value="ukLostDisplay"
            type="number"
            min="0"
            step="1"
            dense
            borderless
            hide-bottom-space
            placeholder="0"
            input-class="font-mono text-center excel-cell-input-native"
            class="excel-cell-input excel-cell-input--qty-tint pp-app-order-line-row__qty-input"
            :disable="updating"
            @update:model-value="onUkLostInput"
            @blur="saveUkLost"
            @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
          />
        </div>
      </div>

      <div class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--price tf-num">
        {{ priceLabel }}
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--currency"
        :style="currencyCellStyle"
        @click.stop
      >
        <q-select
          :model-value="line.currency_code"
          dense
          borderless
          emit-value
          map-options
          options-dense
          :options="currencyOptions"
          :disable="updating"
          dropdown-icon="none"
          class="pp-app-order-line-row__select pp-app-order-line-row__select--center"
          :style="currencyCellStyle"
          @update:model-value="onCurrencyChange"
        />
      </div>

      <div class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--customer">
        <span class="pp-app-order-line-row__customer-text">{{ customerLabel }}</span>
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--tracking"
        @click.stop
      >
        <div class="pp-app-order-line-row__tracking-row">
          <q-input
            :model-value="trackingUrlDraft"
            dense
            borderless
            hide-bottom-space
            placeholder="—"
            input-class="excel-cell-input-native"
            class="excel-cell-input pp-app-order-line-row__tracking-input"
            :disable="updating"
            @update:model-value="onTrackingUrlInput"
            @blur="saveTrackingUrl"
            @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
          />
          <TfBtn
            v-if="trackingUrlOpenable"
            variant="icon"
            size="sm"
            icon="ph ph-arrow-square-out"
            class="pp-app-order-line-row__tracking-open shrink-0"
            :aria-label="`Open tracking link for line ${line.id}`"
            @click="openPpOrderLineUrl(trackingUrlDraft)"
          />
        </div>
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--placement"
        @click.stop
      >
        <TfToneSelect
          v-if="!placementDerived"
          :model-value="placementSelectValue"
          :options="placementOptions"
          :tone-class="placementCellClass"
          :disable="updating"
          aria-label="Fulfillment status"
          @update:model-value="onPlacementChange"
        />
        <span
          v-else
          class="text-caption text-weight-medium"
          :class="placementCellClass"
        >
          {{ PP_ORDER_LINE_PLACEMENT_LABELS[line.placement_status] }}
        </span>
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--supplier"
        @click.stop
      >
        <q-select
          :model-value="line.pp_supplier_group_id"
          dense
          borderless
          emit-value
          map-options
          options-dense
          :options="supplierOptions"
          :loading="supplierLoading"
          :disable="updating"
          dropdown-icon="none"
          class="pp-app-order-line-row__select pp-app-order-line-row__select--center"
          @update:model-value="onSupplierChange"
        />
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--shipment"
        :class="singleShipmentCellToneClass"
        @click.stop
      >
        <div class="column items-center justify-center full-width q-gutter-xs pp-app-order-line-row__shipments">
          <div
            v-for="alloc in line.shipment_allocations ?? []"
            :key="`${alloc.shipment_id}-${alloc.qty}`"
            class="pp-app-order-line-row__shipment-pill"
            :class="hasSingleShipmentFill ? undefined : shipmentToneClass(alloc.status)"
          >
            <div class="pp-app-order-line-row__shipment-status">
              {{ shipmentAllocParts(alloc).status }}
            </div>
            <div class="pp-app-order-line-row__shipment-meta">
              {{ shipmentAllocParts(alloc).codeQty }}<template v-if="shipmentAllocParts(alloc).extras"> · {{ shipmentAllocParts(alloc).extras }}</template>
            </div>
          </div>
          <span
            v-if="localReceivedSummary > 0"
            class="text-caption"
            :class="hasSingleShipmentFill ? 'text-weight-medium' : 'text-positive'"
          >
            local {{ localReceivedSummary }}
          </span>
          <span
            v-if="remainingShipQty > 0"
            class="text-caption"
            :class="hasSingleShipmentFill ? 'text-weight-medium' : 'text-grey-7'"
          >
            +{{ remainingShipQty }} open
          </span>
          <span
            v-else-if="!(line.shipment_allocations?.length)"
            class="text-caption text-grey-6"
          >
            —
          </span>
        </div>
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--bill"
        @click.stop
      >
        <div
          v-if="apBills.length || arBills.length"
          class="column items-center gap-xs pp-app-order-line-row__bills"
        >
          <router-link
            v-for="bill in apBills"
            :key="`ap-${bill.bill_id}`"
            class="pp-app-order-line-row__bill-link"
            :to="billDetailRoute(bill.bill_id)"
            target="_blank"
            rel="noopener noreferrer"
          >
            AP {{ billLabel(bill) }}
          </router-link>
          <router-link
            v-for="bill in arBills"
            :key="`ar-${bill.bill_id}`"
            class="pp-app-order-line-row__bill-link"
            :to="billDetailRoute(bill.bill_id)"
            target="_blank"
            rel="noopener noreferrer"
          >
            AR {{ billLabel(bill) }}
          </router-link>
        </div>
        <span v-else class="pp-app-order-line-row__empty">—</span>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfToneSelect from 'src/components/ui/TfToneSelect.vue';
import {
  openPpOrderLineUrl,
  ppOrderLineHostLabel,
} from '../../utils/ppOrderLineUrl';
import {
  PP_ORDER_LINE_PLACEMENT_LABELS,
  PP_ORDER_LINE_STAFF_MANUAL_PLACEMENT_OPTIONS,
  ppStaffPlacementIsDerived,
} from '../../utils/ppOrderLinePlacement';
import { ppPlacementCellClass } from '../../utils/ppOrderLineSelectTones';
import { buildPpStaffOrderLineUpdate } from '../../utils/ppStaffOrderLineUpdate';
import {
  PP_ORDER_LINE_CURRENCY_OPTIONS,
  ppOrderLineCurrencyStyle,
} from '../../utils/ppOrderLineCurrencies';
import { ppBucketInstructionsForLine } from '../../utils/ppBucketInstructions';
import type { PpShipmentSelectOption } from '../../types/ppShipment';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import {
  ppOrderLineApBills,
  ppOrderLineArBills,
  ppOrderLineBillLabel,
} from '../../utils/ppOrderLineBills';
import type {
  PpOrderLine,
  PpOrderLinePlacementStatus,
  PpStaffOrderLineUpdatePayload,
} from '../../types/ppPurchaseRequest';
import {
  ppOrderLineLocalReceivedSum,
  ppOrderLineRemainingShipQty,
  ppShipmentAllocationParts,
} from '../../utils/ppShipmentAllocations';

type SelectOption = { label: string; value: number | string | null };

const props = defineProps<{
  line: PpOrderLine;
  selected?: boolean;
  updating?: boolean;
  supplierOptions: SelectOption[];
  shipmentOptions: PpShipmentSelectOption[];
  supplierLoading?: boolean;
  shipmentLoading?: boolean;
}>();

const emit = defineEmits<{
  edit: [line: PpOrderLine];
  patch: [payload: PpStaffOrderLineUpdatePayload];
  'toggle-select': [lineId: number, selected: boolean];
}>();

const openEdit = () => {
  emit('edit', props.line);
};

const additionalInfoMenuRef = ref<{ hide: () => void } | null>(null);

const closeAdditionalInfoMenu = () => {
  additionalInfoMenuRef.value?.hide();
};

const placementOptions = PP_ORDER_LINE_STAFF_MANUAL_PLACEMENT_OPTIONS;
const placementDerived = computed(() => ppStaffPlacementIsDerived(props.line.placement_status));
const localReceivedSummary = computed(() => ppOrderLineLocalReceivedSum(props.line));
const currencyOptions = PP_ORDER_LINE_CURRENCY_OPTIONS;
const currencyCellStyle = computed(() => ppOrderLineCurrencyStyle(props.line.currency_code));

const placementSelectValue = computed((): PpOrderLinePlacementStatus =>
  props.line.placement_status === 'none' ? 'requested' : props.line.placement_status,
);

const placementCellClass = computed(() => ppPlacementCellClass(props.line.placement_status));

const hostLabel = computed(() => ppOrderLineHostLabel(props.line.url));
const storeLabel = computed(() => hostLabel.value);

const titleLabel = computed(() => {
  const name = props.line.product_name?.trim();
  if (name) return name;
  return hostLabel.value || '—';
});

const linkLabel = computed(() => {
  const host = hostLabel.value;
  if (!host) return 'View link';
  if (!props.line.product_name?.trim()) return 'View link';
  return host;
});

const supplierCheckoutLabel = computed(() => {
  const orderNo = props.line.origin_order_number?.trim();
  const payment = props.line.payment_ref?.trim();
  if (!orderNo && !payment) return '';
  if (orderNo && payment) return `UK #${orderNo} · ${payment}`;
  return orderNo ? `UK #${orderNo}` : payment ?? '';
});

const priceLabel = computed(() => {
  const price = props.line.unit_price;
  if (price == null || Number.isNaN(Number(price))) return '—';
  return Number(price).toLocaleString(undefined, {
    minimumFractionDigits: 0,
    maximumFractionDigits: 2,
  });
});

const customerLabel = computed(() => {
  const name = props.line.customer_group_name?.trim();
  if (name) return name;
  return `#${props.line.pp_customer_group_id}`;
});

const apBills = computed(() => ppOrderLineApBills(props.line));
const arBills = computed(() => ppOrderLineArBills(props.line));
const billLabel = ppOrderLineBillLabel;

const customerDescription = computed(() => props.line.description?.trim() || '');

const requestInstructionDisplays = computed(() =>
  ppBucketInstructionsForLine(props.line.request_bucket_instructions, props.line.url),
);

const neededQtyDraft = ref<number>(props.line.needed_qty);
const placedQtyDraft = ref<number | null>(props.line.placed_qty);
const ukRefundDraft = ref<number>(props.line.uk_refund_qty ?? 0);
const ukLostDraft = ref<number>(props.line.uk_lost_qty ?? 0);
const trackingUrlDraft = ref(props.line.tracking_url?.trim() ?? '');

const trackingUrlOpenable = computed(() => trackingUrlDraft.value.trim().length > 0);

const placedQtyDisplay = computed(() =>
  placedQtyDraft.value == null ? '' : placedQtyDraft.value,
);

const ukRefundDisplay = computed(() => ukRefundDraft.value);
const ukLostDisplay = computed(() => ukLostDraft.value);

watch(
  () => props.line.needed_qty,
  (value) => {
    neededQtyDraft.value = value;
  },
);

watch(
  () => props.line.placed_qty,
  (value) => {
    placedQtyDraft.value = value;
  },
);

watch(
  () => props.line.uk_refund_qty,
  (value) => {
    ukRefundDraft.value = value ?? 0;
  },
);
watch(
  () => props.line.uk_lost_qty,
  (value) => {
    ukLostDraft.value = value ?? 0;
  },
);

watch(
  () => props.line.tracking_url,
  (value) => {
    trackingUrlDraft.value = value?.trim() ?? '';
  },
);

const parseOptionalQty = (value: string | number | null | undefined): number | null => {
  if (value === '' || value == null) return null;
  const n = Number(value);
  if (!Number.isFinite(n)) return null;
  return n;
};

const onNeededQtyInput = (value: string | number | null) => {
  const n = parseOptionalQty(value);
  neededQtyDraft.value = n == null ? props.line.needed_qty : n;
};

const onPlacedQtyInput = (value: string | number | null) => {
  placedQtyDraft.value = parseOptionalQty(value);
};

const saveNeededQty = () => {
  const next = Number(neededQtyDraft.value);
  if (!Number.isFinite(next) || next < 1) {
    neededQtyDraft.value = props.line.needed_qty;
    return;
  }
  if (next === props.line.needed_qty) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { needed_qty: next }));
};

const savePlacedQty = () => {
  const next = placedQtyDraft.value;
  if (next != null && (!Number.isFinite(next) || next < 0)) {
    placedQtyDraft.value = props.line.placed_qty;
    return;
  }
  if (next === props.line.placed_qty) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { placed_qty: next }));
};

const saveUkRefund = () => {
  const next = Number(ukRefundDraft.value);
  if (!Number.isFinite(next) || next < 0) {
    ukRefundDraft.value = props.line.uk_refund_qty ?? 0;
    return;
  }
  if (next === (props.line.uk_refund_qty ?? 0)) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { uk_refund_qty: next }));
};

const onUkRefundInput = (value: string | number | null) => {
  const n = parseOptionalQty(value);
  ukRefundDraft.value = n == null ? 0 : n;
};

const saveUkLost = () => {
  const next = Number(ukLostDraft.value);
  if (!Number.isFinite(next) || next < 0) {
    ukLostDraft.value = props.line.uk_lost_qty ?? 0;
    return;
  }
  if (next === (props.line.uk_lost_qty ?? 0)) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { uk_lost_qty: next }));
};

const onUkLostInput = (value: string | number | null) => {
  const n = parseOptionalQty(value);
  ukLostDraft.value = n == null ? 0 : n;
};

const onTrackingUrlInput = (value: string | number | null) => {
  trackingUrlDraft.value = value == null ? '' : String(value);
};

const normalizeTrackingUrl = (raw: string): string | null => {
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed : null;
};

const saveTrackingUrl = () => {
  const next = normalizeTrackingUrl(trackingUrlDraft.value);
  const prev = props.line.tracking_url?.trim() || null;
  if (next === prev) return;
  trackingUrlDraft.value = next ?? '';
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { tracking_url: next }));
};

const onPlacementChange = (value: string | number | null) => {
  if (typeof value !== 'string') return;
  const placement = value as PpOrderLinePlacementStatus;
  if (placement === placementSelectValue.value) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { placement_status: placement }));
};

const onSupplierChange = (value: number | null) => {
  const next = value == null ? null : Number(value);
  if (next === props.line.pp_supplier_group_id) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { pp_supplier_group_id: next }));
};

const remainingShipQty = computed(() => ppOrderLineRemainingShipQty(props.line));

const shipmentAllocParts = (alloc: NonNullable<PpOrderLine['shipment_allocations']>[number]) =>
  ppShipmentAllocationParts(alloc);

const shipmentToneClass = (status: string | null | undefined): string => {
  const normalized =
    status === 'in_transit'
      ? 'in_flight'
      : status === 'received'
        ? 'local_warehouse'
        : status || 'draft';
  return `pp-order-line-tone--shipment-${normalized}`;
};

const hasSingleShipmentFill = computed(
  () => (props.line.shipment_allocations?.length ?? 0) === 1,
);

const singleShipmentCellToneClass = computed(() => {
  const allocs = props.line.shipment_allocations ?? [];
  if (allocs.length !== 1) return undefined;
  return shipmentToneClass(allocs[0]?.status);
});

const onCurrencyChange = (value: string | null) => {
  if (value === props.line.currency_code) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { currency_code: value }));
};

</script>

<style scoped>
.pp-app-order-line-row {
  min-width: 0;
}

.pp-app-order-line-row__grid {
  display: grid;
  grid-template-columns:
    2.5rem
    minmax(15rem, 2.4fr)
    minmax(11rem, 1.2fr)
    minmax(6.5rem, 0.65fr)
    minmax(11rem, 1.25fr)
    4.25rem
    minmax(3.5rem, 0.5fr)
    minmax(6.5rem, 0.72fr)
    minmax(8.5rem, 0.85fr)
    minmax(6.75rem, 0.75fr)
    minmax(6.5rem, 0.72fr)
    minmax(11rem, 1.15fr)
    minmax(10rem, 1.05fr);
  align-items: stretch;
  min-width: 0;
}

.pp-app-order-line-row__cell {
  min-width: 0;
  padding: 0.4rem 0.5rem;
  border-right: 1px solid var(--tf-neutral-border);
  font-size: 12px;
  color: var(--tf-neutral-ink);
  align-self: stretch;
  display: flex;
  align-items: center;
}

.pp-app-order-line-row__cell--center {
  justify-content: center;
  text-align: center;
}

.pp-app-order-line-row__cell--description {
  align-items: flex-start;
  padding-top: 0.45rem;
  padding-bottom: 0.45rem;
}

.pp-app-order-line-row__cell--product {
  align-items: center;
  padding-top: 0.45rem;
  padding-bottom: 0.45rem;
}

.pp-app-order-line-row__cell:last-child {
  border-right: none;
}

.pp-app-order-line-row__bills {
  width: 100%;
  max-width: 100%;
  padding-top: 0.15rem;
  padding-bottom: 0.15rem;
}

.pp-app-order-line-row__cell--bill {
  align-items: flex-start;
  justify-content: center;
}

.pp-app-order-line-row__bill-link {
  min-width: 0;
  max-width: 100%;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  color: var(--q-primary);
  text-decoration: none;
  font-weight: 600;
  font-size: 11px;
  line-height: 1.25;
}

.pp-app-order-line-row__cell--quantities,
.pp-app-order-line-row__cell--price {
  font-weight: 600;
}

.pp-app-order-line-row__cell--clickable {
  cursor: pointer;
}

.pp-app-order-line-row__cell--select {
  display: flex;
  justify-content: center;
  align-items: center;
  padding-left: 0.25rem;
  padding-right: 0.25rem;
}

.pp-app-order-line-row__product {
  gap: 8px;
  min-width: 0;
}

.pp-app-order-line-row__thumb {
  width: 1in;
  flex-shrink: 0;
}

.pp-app-order-line-row__thumb-img,
.pp-app-order-line-row__thumb-placeholder {
  width: 1in;
  height: 1in;
  border-radius: 4px;
  overflow: hidden;
}

.pp-app-order-line-row__thumb-placeholder {
  display: flex;
  align-items: center;
  justify-content: center;
  background: var(--tf-disabled-bg);
  border: 1px solid var(--tf-neutral-border);
}

.pp-app-order-line-row__thumb-placeholder .q-icon {
  font-size: 1.25rem;
}

.pp-app-order-line-row__title {
  font-size: 12px;
  line-height: 1.35;
  white-space: normal;
  overflow-wrap: anywhere;
  word-break: break-word;
}

.pp-app-order-line-row__description {
  font-size: 12px;
  font-weight: 600;
  line-height: 1.4;
  color: var(--tf-neutral-ink);
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  word-break: break-word;
}

.pp-app-order-line-row__empty {
  color: var(--tf-neutral-muted);
}

.pp-app-order-line-row__description-stack {
  gap: 2px;
}

.pp-app-order-line-row__additional-info {
  align-self: flex-start;
  padding: 0 4px;
  min-height: 0;
  font-size: 11px;
}

.pp-app-order-line-row__instructions-menu-body {
  max-width: min(22rem, 80vw);
  padding: 0.5rem 0.65rem 0.65rem;
  font-size: 11px;
  line-height: 1.4;
  color: var(--tf-neutral-ink);
}

.pp-app-order-line-row__instructions-menu-head {
  gap: 0.5rem;
  padding-bottom: 0.35rem;
  border-bottom: 1px solid var(--tf-neutral-border);
  margin-bottom: 0.15rem;
}

.pp-app-order-line-row__instructions-menu-title {
  font-size: 11px;
  font-weight: 600;
  color: var(--tf-neutral-ink);
}

.pp-app-order-line-row__instructions-label {
  display: inline-block;
  margin-right: 6px;
  font-size: 9px;
  font-weight: 700;
  text-transform: uppercase;
  letter-spacing: 0.03em;
  color: var(--tf-neutral-muted);
  vertical-align: top;
}

.pp-app-order-line-row__instructions-text {
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  word-break: break-word;
}

.pp-app-order-line-row__meta {
  gap: 4px;
  margin-top: 1px;
  min-width: 0;
}

.pp-app-order-line-row__id,
.pp-app-order-line-row__dot {
  flex-shrink: 0;
  font-size: 10px;
  color: var(--tf-neutral-muted);
}

.pp-app-order-line-row__id {
  font-weight: 600;
  font-variant-numeric: tabular-nums;
  font-family: var(--tf-font-mono);
}

.pp-app-order-line-row__link :deep(.q-btn) {
  max-width: 100%;
  min-height: 18px;
  height: auto;
  padding: 0;
  font-size: 10px;
  justify-content: flex-start;
  white-space: normal;
  text-align: left;
}

.pp-app-order-line-row__link :deep(.q-btn__content) {
  min-width: 0;
  flex-wrap: wrap;
  white-space: normal;
  overflow-wrap: anywhere;
  word-break: break-word;
}

.pp-app-order-line-row__link :deep(.q-btn__content > span:not(.q-icon)) {
  white-space: normal;
  overflow-wrap: anywhere;
  word-break: break-word;
}

.pp-app-order-line-row__cell--quantities {
  flex-direction: column;
  justify-content: center;
  align-items: stretch;
  gap: 3px;
  padding-top: 0.35rem;
  padding-bottom: 0.35rem;
}

.pp-app-order-line-row__qty-tier {
  display: flex;
  flex-direction: row;
  align-items: center;
  gap: 6px;
  min-width: 0;
}

.pp-app-order-line-row__qty-tier-label {
  flex: 0 0 4.5rem;
  font-size: 9px;
  font-weight: 700;
  text-transform: uppercase;
  letter-spacing: 0.03em;
  color: var(--tf-neutral-muted);
  text-align: left;
  line-height: 1.2;
}

.pp-app-order-line-row__customer-text {
  width: 100%;
  white-space: normal;
  overflow-wrap: anywhere;
  word-break: break-word;
  line-height: 1.35;
}

.pp-app-order-line-row__cell--customer {
  font-size: 11px;
  font-weight: 600;
}

.pp-app-order-line-row__cell--store {
  align-items: flex-start;
  padding-top: 0.45rem;
  padding-bottom: 0.45rem;
}

.pp-app-order-line-row__store-text {
  font-size: 11px;
  font-weight: 600;
  line-height: 1.35;
  white-space: normal;
  overflow-wrap: anywhere;
  word-break: break-word;
}

.pp-app-order-line-row__cell--tracking {
  align-items: center;
  padding-left: 0.35rem;
  padding-right: 0.35rem;
}

.pp-app-order-line-row__tracking-row {
  display: flex;
  flex-direction: row;
  align-items: center;
  gap: 2px;
  width: 100%;
  min-width: 0;
}

.pp-app-order-line-row__tracking-input {
  flex: 1 1 auto;
  min-width: 0;
}

.pp-app-order-line-row__tracking-input :deep(.q-field__control) {
  min-height: 28px !important;
  height: auto !important;
  padding: 0 2px !important;
}

.pp-app-order-line-row__tracking-input :deep(.excel-cell-input-native) {
  font-size: 11px;
  line-height: 1.3;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.pp-app-order-line-row__cell--placement {
  padding: 0;
  overflow: hidden;
}

.pp-app-order-line-row__cell--shipment {
  padding: 4px 6px;
}

.pp-app-order-line-row__shipment-pill {
  width: 100%;
  padding: 4px 6px;
  border-radius: 6px;
  text-align: center;
  white-space: normal;
  overflow-wrap: anywhere;
}

.pp-app-order-line-row__shipment-status {
  font-size: 13px;
  font-weight: 700;
  line-height: 1.25;
}

.pp-app-order-line-row__shipment-meta {
  font-size: 11px;
  font-weight: 500;
  line-height: 1.3;
  opacity: 0.85;
}

.pp-app-order-line-row__select {
  width: 100%;
}

.pp-app-order-line-row__select :deep(.q-field__control) {
  min-height: 28px;
  height: auto;
  padding: 2px 0;
}

.pp-app-order-line-row__select :deep(.q-field__native),
.pp-app-order-line-row__select :deep(.q-field__input) {
  min-height: 28px;
  padding: 0;
  font-size: 11px;
  line-height: 1.3;
  white-space: normal;
  overflow-wrap: anywhere;
  word-break: break-word;
}

.pp-app-order-line-row__select :deep(.q-select__dropdown-icon),
.pp-app-order-line-row__select :deep(.q-field__append .q-icon.q-select__dropdown-icon) {
  display: none !important;
}

.pp-app-order-line-row__select :deep(.q-field__append:not(:has(.q-icon:not(.q-select__dropdown-icon)))) {
  display: none;
  width: 0;
  min-width: 0;
  padding: 0;
  margin: 0;
}

.pp-app-order-line-row__select--center :deep(.q-field__control) {
  justify-content: center;
  padding-left: 0.25rem;
  padding-right: 0.25rem;
}

.pp-app-order-line-row__select--center :deep(.q-field__control-container) {
  justify-content: center;
  flex: 1 1 auto;
}

.pp-app-order-line-row__select--center :deep(.q-field__native),
.pp-app-order-line-row__select--center :deep(.q-field__input) {
  text-align: center;
  justify-content: center;
}

.pp-app-order-line-row__select--shipment :deep(.q-field__control) {
  min-height: 32px;
}

.pp-app-order-line-row__select--shipment :deep(.q-field__native) {
  min-height: 32px;
  padding-top: 2px;
  padding-bottom: 2px;
}

.pp-shipment-opt {
  width: 100%;
  line-height: 1.25;
}

.pp-shipment-opt--selected {
  text-align: center;
}

.pp-shipment-opt__name {
  font-size: 11px;
  font-weight: 600;
  color: var(--tf-neutral-ink);
  white-space: normal;
  overflow-wrap: anywhere;
  word-break: break-word;
}

.pp-shipment-opt__id {
  margin-top: 1px;
  font-size: 9px;
  font-weight: 600;
  font-variant-numeric: tabular-nums;
  font-family: var(--tf-font-mono);
  color: var(--tf-neutral-muted);
}

.pp-shipment-opt-item {
  min-height: 36px;
}

.pp-app-order-line-row__cell--quantities {
  padding-left: 0.2rem;
  padding-right: 0.2rem;
}

.pp-app-order-line-row__qty-tier .pp-app-order-line-row__qty-input {
  flex: 1 1 auto;
  min-width: 0;
  width: auto;
}

.pp-app-order-line-row__qty-tier :deep(.q-field) {
  width: 100%;
}

.pp-app-order-line-row__cell--quantities :deep(.q-field__control),
.pp-app-order-line-row__cell--quantities :deep(.q-field__control) {
  min-height: 28px !important;
  height: 28px !important;
  padding: 0 4px !important;
  border-radius: 6px;
}

.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input .q-field__control),
.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input .q-field__control) {
  border: none !important;
  background-color: transparent !important;
  transition: background-color 0.1s ease-in-out, border-color 0.1s ease-in-out;
}

.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input .q-field__control:before),
.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input .q-field__control:after),
.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input .q-field__control:before),
.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input .q-field__control:after) {
  border: none !important;
}

.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input--qty-tint .q-field__control),
.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input--qty-tint .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-qty) 42%, var(--tf-neutral-surface)) !important;
}

.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input--qty-tint:hover .q-field__control),
.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input--qty-tint:hover .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-qty) 55%, var(--tf-neutral-surface)) !important;
}

.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input--qty-tint.q-field--focused .q-field__control),
.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input--qty-tint.q-field--focused .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-qty) 55%, var(--tf-neutral-surface)) !important;
  border: 1.5px solid var(--tf-ops-accent-qty) !important;
}

.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input-native),
.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input-native) {
  font-size: 12px;
  font-weight: 700;
  padding: 0 !important;
}
</style>

<style>
.pp-app-order-line-row__instructions-menu-panel {
  border: 1px solid var(--tf-neutral-border);
  border-radius: 8px;
  background: var(--tf-disabled-bg);
  box-shadow: 0 6px 20px color-mix(in srgb, var(--tf-neutral-ink) 10%, transparent);
  overflow: hidden;
}
</style>
