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
          <span class="pp-app-order-line-row__id shrink-0">#{{ line.id }}</span>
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
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--quantities pp-app-order-line-row__cell--qty-input tf-num"
        @click.stop
      >
        <q-input
          :model-value="neededQtyDisplay"
          type="number"
          min="1"
          step="1"
          dense
          borderless
          hide-bottom-space
          input-class="font-mono text-center excel-cell-input-native"
          class="excel-cell-input excel-cell-input--qty-tint pp-app-order-line-row__qty-input"
          :disable="updating"
          aria-label="Needed quantity"
          @update:model-value="onNeededQtyInput"
          @blur="saveNeededQty"
          @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
        />
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--quantities pp-app-order-line-row__cell--qty-input tf-num"
        @click.stop
      >
        <q-input
          :model-value="cartQtyDisplay"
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
          aria-label="Cart quantity"
          @update:model-value="onCartQtyInput"
          @blur="saveCartQty"
          @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
        />
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--quantities pp-app-order-line-row__cell--qty-input tf-num"
        @click.stop
      >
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
          aria-label="Ordered quantity"
          @update:model-value="onPlacedQtyInput"
          @blur="savePlacedQty"
          @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
        />
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--stages tf-num"
        @click.stop
      >
        <PpOrderLineStageBreakdown
          :tenant-id="Number(authStore.tenantId ?? 0)"
          :order-line-id="line.id"
          :needed-qty="line.needed_qty"
          :unplaced-open-qty="stageBreakdownProps.unplacedOpenQty"
          :uk-pending-qty="stageBreakdownProps.ukPendingQty"
          :uk-ready-qty="stageBreakdownProps.ukReadyQty"
          :in-flight-qty="stageBreakdownProps.inFlightQty"
          :open-complaint-qty="stageBreakdownProps.openComplaintQty"
          :cancelled-qty="stageBreakdownProps.cancelledQty"
          :uk-refund-qty="stageBreakdownProps.ukRefundQty"
          :uk-lost-qty="stageBreakdownProps.ukLostQty"
          @open-complaints="emit('open-complaints')"
        />
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--price tf-num"
        @click.stop
      >
        <q-input
          :model-value="unitPriceDisplay"
          type="number"
          min="0"
          step="0.01"
          dense
          borderless
          hide-bottom-space
          placeholder="—"
          input-class="font-mono text-center excel-cell-input-native"
          class="excel-cell-input excel-cell-input--price-tint pp-app-order-line-row__price-input"
          :disable="updating"
          data-pp-price-input
          aria-label="Unit price"
          @update:model-value="onUnitPriceInput"
          @blur="saveUnitPrice"
          @keydown.enter.prevent="onPriceStep($event, 1)"
          @keydown.down.prevent="onPriceStep($event, 1)"
          @keydown.up.prevent="onPriceStep($event, -1)"
          @keydown.esc.prevent="cancelUnitPriceEdit"
        />
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--currency"
        :style="currencyCellStyle"
        @click.stop
      >
        <q-select
          :model-value="line.currency_code || PP_ORDER_LINE_DEFAULT_CURRENCY"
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
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--order-number"
        @click.stop
      >
        <q-input
          :model-value="originOrderNumberDraft"
          dense
          borderless
          hide-bottom-space
          placeholder="—"
          input-class="excel-cell-input-native"
          class="excel-cell-input pp-app-order-line-row__tracking-input"
          :disable="updating"
          aria-label="Order number"
          @update:model-value="onOriginOrderNumberInput"
          @blur="saveOriginOrderNumber"
          @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
        />
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--tracking"
        @click.stop
      >
        <div class="pp-app-order-line-row__tracking-stack">
          <div
            v-for="idx in trackerIndices"
            :key="`row-${line.id}-track-${idx}`"
            class="pp-app-order-line-row__tracking-row"
          >
            <q-input
              :model-value="trackingUrlsDraft[idx] ?? ''"
              dense
              borderless
              hide-bottom-space
              :placeholder="idx === 0 ? 'Tracking URL' : `Tracker URL ${idx + 1}`"
              input-class="excel-cell-input-native"
              class="excel-cell-input pp-app-order-line-row__tracking-input"
              :disable="updating"
              @update:model-value="(val) => onTrackingUrlInput(idx, val)"
              @blur="saveTrackers"
              @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
            />
            <q-input
              :model-value="trackingIdsDraft[idx] ?? ''"
              dense
              borderless
              hide-bottom-space
              :placeholder="idx === 0 ? 'Tracking ID' : `ID ${idx + 1}`"
              input-class="excel-cell-input-native"
              class="excel-cell-input pp-app-order-line-row__tracking-input"
              :disable="updating"
              @update:model-value="(val) => onTrackingIdInput(idx, val)"
              @blur="saveTrackers"
              @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
            />
            <TfBtn
              v-if="(trackingUrlsDraft[idx] ?? '').trim().length > 0"
              variant="icon"
              size="sm"
              icon="ph ph-arrow-square-out"
              class="pp-app-order-line-row__tracking-open shrink-0"
              :aria-label="`Open tracking link ${idx + 1} for line ${line.id}`"
              @click="openPpOrderLineUrl(trackingUrlsDraft[idx] ?? '')"
            />
            <TfBtn
              v-if="trackerIndices.length > 1 || (trackingUrlsDraft[idx] ?? '').trim().length > 0 || (trackingIdsDraft[idx] ?? '').trim().length > 0"
              variant="icon"
              size="sm"
              icon="ph ph-x"
              class="pp-app-order-line-row__tracking-open shrink-0"
              :disable="updating"
              :aria-label="`Remove tracker ${idx + 1} for line ${line.id}`"
              @click="removeTracker(idx)"
            />
          </div>
          <TfBtn
            variant="tertiary"
            size="sm"
            icon="ph ph-plus"
            label="Add tracker"
            class="pp-app-order-line-row__tracking-add"
            :disable="updating"
            @click="addTracker"
          />
        </div>
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--placement"
        :class="ppPlacementCellClass(quantityStatus.statusKey)"
        @click.stop
      >
        <div class="column items-center q-gutter-xs q-pa-xs full-width">
          <div class="row items-center justify-center q-gutter-xs no-wrap">
            <TfStatusBadge
              :status="quantityStatus.statusKey"
              :label="quantityStatus.label"
            />
            <q-icon
              v-if="quantityStatus.warnings.length"
              name="ph ph-warning"
              color="warning"
              size="14px"
            >
              <q-tooltip>{{ quantityStatus.warnings.join(' | ') }}</q-tooltip>
            </q-icon>
          </div>
          <span class="text-caption text-grey-7 text-center pp-app-order-line-row__qty-desc">
            {{ quantityStatus.description }}
          </span>
        </div>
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
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import PpOrderLineStageBreakdown from './PpOrderLineStageBreakdown.vue';
import { derivePpLineQuantityStatus } from '../../utils/ppOrderLineQuantityStatus';
import {
  normalizePpTrackingUrls,
  openPpOrderLineUrl,
  ppOrderLineHostLabel,
} from '../../utils/ppOrderLineUrl';
import { buildPpStaffOrderLineUpdate } from '../../utils/ppStaffOrderLineUpdate';
import { ppPlacementCellClass } from '../../utils/ppOrderLineSelectTones';
import {
  PP_ORDER_LINE_CURRENCY_OPTIONS,
  PP_ORDER_LINE_DEFAULT_CURRENCY,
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
  PpStaffOrderLineUpdatePayload,
} from '../../types/ppPurchaseRequest';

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
  'open-complaints': [];
}>();

const authStore = useAuthStore();

const openEdit = () => {
  emit('edit', props.line);
};

const additionalInfoMenuRef = ref<{ hide: () => void } | null>(null);

const closeAdditionalInfoMenu = () => {
  additionalInfoMenuRef.value?.hide();
};

const currencyOptions = PP_ORDER_LINE_CURRENCY_OPTIONS;
const currencyCellStyle = computed(() =>
  ppOrderLineCurrencyStyle(props.line.currency_code || PP_ORDER_LINE_DEFAULT_CURRENCY),
);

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

const parseLineUnitPrice = (value: number | null | undefined): number | null => {
  if (value == null) return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
};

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

const quantityStatus = computed(() => derivePpLineQuantityStatus(props.line));

const stageBreakdownProps = computed(() => {
  const l = props.line;
  const needed = Number(l.needed_qty ?? 0);
  const placed = Number(l.placed_qty ?? 0);
  const received = Number(l.received_qty ?? 0);
  const inFlight = Number(l.in_flight_qty ?? 0);
  const cancelled = Number(l.cancelled_qty ?? 0);
  const ukRefund = Number(l.uk_refund_qty ?? 0);
  const ukLost = Number(l.uk_lost_qty ?? 0);
  const openComplaint = Number(l.open_complaint_qty ?? 0);
  return {
    unplacedOpenQty: l.unplaced_open_qty ?? Math.max(0, needed - placed - cancelled),
    ukPendingQty:
      l.uk_pending_qty ?? Math.max(0, placed - received - openComplaint - ukRefund - ukLost),
    ukReadyQty: l.uk_ready_qty ?? Math.max(0, received - inFlight),
    inFlightQty: inFlight,
    openComplaintQty: openComplaint,
    cancelledQty: cancelled,
    ukRefundQty: ukRefund,
    ukLostQty: ukLost,
  };
});
const neededQtyDraft = ref<number | null>(props.line.needed_qty);
const cartQtyDraft = ref<number | null>(props.line.cart_qty ?? 0);
const placedQtyDraft = ref<number | null>(props.line.placed_qty);
const unitPriceDraft = ref<number | null>(parseLineUnitPrice(props.line.unit_price));

watch(
  () => props.line.needed_qty,
  (value) => {
    neededQtyDraft.value = value;
  },
);
watch(
  () => props.line.cart_qty,
  (value) => {
    cartQtyDraft.value = value ?? 0;
  },
);
watch(
  () => props.line.placed_qty,
  (value) => {
    placedQtyDraft.value = value;
  },
);
watch(
  () => props.line.unit_price,
  (value) => {
    unitPriceDraft.value = parseLineUnitPrice(value);
  },
);

const neededQtyDisplay = computed(() => (neededQtyDraft.value == null ? '' : neededQtyDraft.value));
const cartQtyDisplay = computed(() => (cartQtyDraft.value == null ? '' : cartQtyDraft.value));
const placedQtyDisplay = computed(() => (placedQtyDraft.value == null ? '' : placedQtyDraft.value));
const unitPriceDisplay = computed(() => (unitPriceDraft.value == null ? '' : unitPriceDraft.value));

const parseOptionalQty = (value: string | number | null | undefined): number | null => {
  if (value === '' || value == null) return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
};

const onNeededQtyInput = (value: string | number | null) => {
  neededQtyDraft.value = parseOptionalQty(value);
};
const onCartQtyInput = (value: string | number | null) => {
  cartQtyDraft.value = parseOptionalQty(value);
};
const onPlacedQtyInput = (value: string | number | null) => {
  placedQtyDraft.value = parseOptionalQty(value);
};
const onUnitPriceInput = (value: string | number | null) => {
  unitPriceDraft.value = parseOptionalQty(value);
};

const saveNeededQty = () => {
  const next = neededQtyDraft.value;
  if (next == null || !Number.isFinite(next) || next <= 0) {
    neededQtyDraft.value = props.line.needed_qty;
    return;
  }
  if (next === props.line.needed_qty) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { needed_qty: next }));
};

const saveCartQty = () => {
  const next = cartQtyDraft.value ?? 0;
  if (!Number.isFinite(next) || next < 0) {
    cartQtyDraft.value = props.line.cart_qty ?? 0;
    return;
  }
  if (next === (props.line.cart_qty ?? 0)) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { cart_qty: next }));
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

const saveUnitPrice = () => {
  const next = unitPriceDraft.value;
  const prev = parseLineUnitPrice(props.line.unit_price);
  if (next != null && (!Number.isFinite(next) || next < 0)) {
    unitPriceDraft.value = prev;
    return;
  }
  if (next === prev) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { unit_price: next }));
};

const cancelUnitPriceEdit = (event: KeyboardEvent) => {
  unitPriceDraft.value = parseLineUnitPrice(props.line.unit_price);
  (event.target as HTMLInputElement | null)?.blur();
};

const onPriceStep = (event: KeyboardEvent, delta: 1 | -1) => {
  const currentInput = event.target as HTMLInputElement | null;
  if (!currentInput) return;
  const sheet = currentInput.closest('.pp-app-order-line-table__sheet');
  const inputs = sheet
    ? Array.from(sheet.querySelectorAll<HTMLInputElement>('[data-pp-price-input] input'))
    : [];
  const idx = inputs.indexOf(currentInput);
  const nextInput = idx >= 0 ? inputs[idx + delta] : undefined;
  if (nextInput && !nextInput.disabled) {
    nextInput.focus();
    nextInput.select();
    return;
  }
  currentInput.blur();
};

const originOrderNumberDraft = ref(props.line.origin_order_number?.trim() ?? '');
const syncTrackerDrafts = (
  urls?: readonly (string | null | undefined)[] | null,
  singleUrl?: string | null,
  ids?: readonly (string | null | undefined)[] | null,
  singleId?: string | null,
) => {
  const urlList = normalizePpTrackingUrls(urls, singleUrl);
  const idList = normalizePpTrackingUrls(ids, singleId);
  const count = Math.max(urlList.length, idList.length, 1);
  return {
    urls: Array.from({ length: count }, (_, i) => urlList[i] ?? ''),
    ids: Array.from({ length: count }, (_, i) => idList[i] ?? ''),
  };
};

const initialTrackers = syncTrackerDrafts(
  props.line.tracking_urls,
  props.line.tracking_url,
  props.line.tracking_ids,
  props.line.tracking_id,
);
const trackingUrlsDraft = ref<string[]>(initialTrackers.urls);
const trackingIdsDraft = ref<string[]>(initialTrackers.ids);

const trackerIndices = computed(() => {
  const count = Math.max(trackingUrlsDraft.value.length, trackingIdsDraft.value.length, 1);
  return Array.from({ length: count }, (_, i) => i);
});

watch(
  () => props.line.origin_order_number,
  (value) => {
    originOrderNumberDraft.value = value?.trim() ?? '';
  },
);

watch(
  () => [
    props.line.tracking_urls,
    props.line.tracking_url,
    props.line.tracking_ids,
    props.line.tracking_id,
  ] as const,
  ([urls, singleUrl, ids, singleId]) => {
    const synced = syncTrackerDrafts(urls, singleUrl, ids, singleId);
    trackingUrlsDraft.value = synced.urls;
    trackingIdsDraft.value = synced.ids;
  },
);

const onOriginOrderNumberInput = (value: string | number | null) => {
  originOrderNumberDraft.value = value == null ? '' : String(value);
};

const saveOriginOrderNumber = () => {
  const next = originOrderNumberDraft.value.trim() || null;
  const prev = props.line.origin_order_number?.trim() || null;
  if (next === prev) return;
  originOrderNumberDraft.value = next ?? '';
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { origin_order_number: next }));
};

const onTrackingUrlInput = (idx: number, value: string | number | null) => {
  const next = [...trackingUrlsDraft.value];
  next[idx] = value == null ? '' : String(value);
  trackingUrlsDraft.value = next;
};

const onTrackingIdInput = (idx: number, value: string | number | null) => {
  const next = [...trackingIdsDraft.value];
  next[idx] = value == null ? '' : String(value);
  trackingIdsDraft.value = next;
};

const addTracker = () => {
  trackingUrlsDraft.value = [...trackingUrlsDraft.value, ''];
  trackingIdsDraft.value = [...trackingIdsDraft.value, ''];
};

const saveTrackers = () => {
  const nextUrls = normalizePpTrackingUrls(trackingUrlsDraft.value);
  const prevUrls = normalizePpTrackingUrls(props.line.tracking_urls, props.line.tracking_url);
  const nextIds = normalizePpTrackingUrls(trackingIdsDraft.value);
  const prevIds = normalizePpTrackingUrls(props.line.tracking_ids, props.line.tracking_id);

  const urlsUnchanged =
    nextUrls.length === prevUrls.length && nextUrls.every((val, i) => val === prevUrls[i]);
  const idsUnchanged =
    nextIds.length === prevIds.length && nextIds.every((val, i) => val === prevIds[i]);

  const synced = syncTrackerDrafts(nextUrls, null, nextIds, null);
  trackingUrlsDraft.value = synced.urls;
  trackingIdsDraft.value = synced.ids;

  if (urlsUnchanged && idsUnchanged) return;

  emit(
    'patch',
    buildPpStaffOrderLineUpdate(props.line, {
      tracking_urls: nextUrls,
      tracking_url: nextUrls[0] ?? null,
      tracking_ids: nextIds,
      tracking_id: nextIds[0] ?? null,
    }),
  );
};

const removeTracker = (idx: number) => {
  const remainingUrls = trackingUrlsDraft.value.filter((_, i) => i !== idx);
  const remainingIds = trackingIdsDraft.value.filter((_, i) => i !== idx);
  const count = Math.max(remainingUrls.length, remainingIds.length, 1);
  trackingUrlsDraft.value = Array.from({ length: count }, (_, i) => remainingUrls[i] ?? '');
  trackingIdsDraft.value = Array.from({ length: count }, (_, i) => remainingIds[i] ?? '');
  saveTrackers();
};

const onSupplierChange = (value: number | null) => {
  const next = value == null ? null : Number(value);
  if (next === props.line.pp_supplier_group_id) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { pp_supplier_group_id: next }));
};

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
    minmax(12rem, 1.8fr)
    minmax(11rem, 1.2fr)
    minmax(6.5rem, 0.65fr)
    4.25rem
    4.25rem
    4.5rem
    minmax(11rem, 1.15fr)
    5rem
    minmax(3.5rem, 0.5fr)
    minmax(6.5rem, 0.72fr)
    minmax(7.5rem, 0.8fr)
    minmax(12rem, 1.2fr)
    minmax(10rem, 1fr)
    minmax(6.5rem, 0.72fr)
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
  position: sticky;
  left: 2.5rem;
  z-index: 1;
  background: var(--tf-neutral-surface);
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
  position: sticky;
  left: 0;
  z-index: 1;
  background: var(--tf-neutral-surface);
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
  padding-top: 0.35rem;
  padding-bottom: 0.35rem;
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

.pp-app-order-line-row__cell--order-number {
  align-items: center;
  padding-left: 0.35rem;
  padding-right: 0.35rem;
}

.pp-app-order-line-row__cell--tracking {
  align-items: center;
  padding: 0.3rem 0.35rem;
}

.pp-app-order-line-row__tracking-stack {
  display: flex;
  flex-direction: column;
  gap: 3px;
  width: 100%;
  min-width: 0;
}

.pp-app-order-line-row__tracking-add {
  align-self: flex-start;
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

.pp-app-order-line-row__qty-desc {
  font-size: 10px;
  line-height: 1.25;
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

.pp-app-order-line-row__cell--quantities,
.pp-app-order-line-row__cell--price {
  padding-left: 0.3rem;
  padding-right: 0.3rem;
}

.pp-app-order-line-row__qty-input,
.pp-app-order-line-row__price-input {
  width: 100%;
  min-width: 0;
}

.pp-app-order-line-row__cell--quantities :deep(.q-field--dense .q-field__control),
.pp-app-order-line-row__cell--quantities :deep(.q-field--dense .q-field__marginal),
.pp-app-order-line-row__cell--price :deep(.q-field--dense .q-field__control),
.pp-app-order-line-row__cell--price :deep(.q-field--dense .q-field__marginal) {
  height: 30px;
  min-height: 30px;
}

.pp-app-order-line-row__cell--quantities :deep(.q-field--dense .q-field__control),
.pp-app-order-line-row__cell--price :deep(.q-field--dense .q-field__control) {
  padding: 0 5px;
}

.pp-app-order-line-row__cell--quantities :deep(.q-field--dense.q-field--labeled .q-field__native),
.pp-app-order-line-row__cell--price :deep(.q-field--dense.q-field--labeled .q-field__native) {
  padding-top: 11px;
  padding-bottom: 1px;
  font-size: 12px;
}

.pp-app-order-line-row__cell--quantities :deep(.q-field--dense.q-field--float .q-field__label),
.pp-app-order-line-row__cell--price :deep(.q-field--dense.q-field--float .q-field__label) {
  top: 2px;
  font-size: 10px;
  transform: translateY(0) scale(0.85);
}

.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input--qty-tint:hover .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-qty) 55%, var(--tf-neutral-surface)) !important;
}

.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input--qty-tint.q-field--focused .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-qty) 55%, var(--tf-neutral-surface)) !important;
  border: 1.5px solid var(--tf-ops-accent-qty) !important;
}

.pp-app-order-line-row__cell--price :deep(.excel-cell-input--price-tint:hover .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-price) 55%, var(--tf-neutral-surface)) !important;
}

.pp-app-order-line-row__cell--price :deep(.excel-cell-input--price-tint.q-field--focused .q-field__control) {
  background-color: color-mix(in srgb, var(--tf-ops-hue-price) 55%, var(--tf-neutral-surface)) !important;
  border: 1.5px solid var(--tf-ops-accent-price) !important;
}

.pp-app-order-line-row__cell--quantities :deep(.excel-cell-input-native),
.pp-app-order-line-row__cell--price :deep(.excel-cell-input-native) {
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
