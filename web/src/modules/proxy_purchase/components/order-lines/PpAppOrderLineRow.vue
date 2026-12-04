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
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--tracking"
        @click.stop
      >
        <div class="pp-app-order-line-row__tracking-stack full-width">
          <div class="row items-center justify-between no-wrap q-gutter-x-xs pp-app-order-line-row__ordered-summary">
            <span class="text-caption text-grey-7">Ordered</span>
            <span class="font-mono text-caption text-weight-medium">
              {{ placedQtyDisplay === '' ? 0 : placedQtyDisplay }} / {{ line.needed_qty }}
            </span>
          </div>
          <PpOrderLineBatchesCell
            :batches="lineBatches"
            :needed-qty="line.needed_qty"
            :has-supplier="line.pp_supplier_group_id != null"
            :supplier-group-id="line.pp_supplier_group_id"
            :store-host="hostLabel"
            :default-web-price="line.unit_price"
            :disabled="updating"
            :saving="batchSaving"
            show-trackers
            can-receive
            @save-batch="onSaveBatch"
            @delete-batch="onDeleteBatch"
            @save-parcel="onSaveParcel"
            @delete-parcel="onDeleteParcel"
            @receive-parcel="onReceiveParcel"
          />
        </div>
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center"
        @click.stop
      >
        <div class="row items-center justify-center no-wrap q-gutter-xs full-width">
          <q-input
            :model-value="receivedQtyDraft ?? 0"
            type="number"
            min="0"
            step="1"
            dense
            outlined
            hide-bottom-space
            label="Recv"
            input-class="font-mono text-center"
            class="pp-app-order-line-row__uk-qty-input"
            :disable="updating"
            aria-label="UK received quantity"
            @update:model-value="(v) => (receivedQtyDraft = parseOptionalQty(v))"
            @blur="saveUkQty('received_qty')"
            @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
          />
          <q-input
            :model-value="ukRefundQtyDraft ?? 0"
            type="number"
            min="0"
            step="1"
            dense
            outlined
            hide-bottom-space
            label="Ref"
            input-class="font-mono text-center"
            class="pp-app-order-line-row__uk-qty-input"
            :disable="updating"
            aria-label="UK refund quantity"
            @update:model-value="(v) => (ukRefundQtyDraft = parseOptionalQty(v))"
            @blur="saveUkQty('uk_refund_qty')"
            @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
          />
          <q-input
            :model-value="ukLostQtyDraft ?? 0"
            type="number"
            min="0"
            step="1"
            dense
            outlined
            hide-bottom-space
            label="Lost"
            input-class="font-mono text-center"
            class="pp-app-order-line-row__uk-qty-input"
            :disable="updating"
            aria-label="UK lost quantity"
            @update:model-value="(v) => (ukLostQtyDraft = parseOptionalQty(v))"
            @blur="saveUkQty('uk_lost_qty')"
            @keydown.enter="(e) => (e.target as HTMLInputElement).blur()"
          />
        </div>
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
          aria-label="Customer unit price"
          @update:model-value="onUnitPriceInput"
          @blur="saveUnitPrice"
          @keydown.enter.prevent="onPriceStep($event, 1)"
          @keydown.down.prevent="onPriceStep($event, 1)"
          @keydown.up.prevent="onPriceStep($event, -1)"
          @keydown.esc.prevent="cancelUnitPriceEdit"
        />
      </div>

      <div
        class="pp-app-order-line-row__cell pp-app-order-line-row__cell--center pp-app-order-line-row__cell--price tf-num"
        @click.stop
      >
        <q-input
          v-if="(line.purchase_batches?.length ?? 0) > 0"
          :model-value="webPriceDisplay"
          type="number"
          min="0"
          step="0.01"
          dense
          borderless
          hide-bottom-space
          placeholder="—"
          input-class="font-mono text-center excel-cell-input-native"
          class="excel-cell-input excel-cell-input--price-tint pp-app-order-line-row__price-input"
          :disable="updating || batchSaving"
          data-pp-web-price-input
          aria-label="Web purchase price"
          @update:model-value="onWebPriceInput"
          @blur="saveWebPrice"
          @keydown.enter.prevent="($event.target as HTMLInputElement | null)?.blur()"
          @keydown.esc.prevent="cancelWebPriceEdit"
        />
        <span
          v-else
          class="font-mono text-caption text-grey-6"
        >
          —
          <q-tooltip>Add an order first to set Web price</q-tooltip>
        </span>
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
import { usePpStaffOrderLineMutations } from '../../composables/usePpStaffOrderLineMutations';
import PpOrderLineBatchesCell from './PpOrderLineBatchesCell.vue';
import PpOrderLineStageBreakdown from './PpOrderLineStageBreakdown.vue';
import { derivePpLineQuantityStatus } from '../../utils/ppOrderLineQuantityStatus';
import {
  openPpOrderLineUrl,
  ppOrderLineHostLabel,
} from '../../utils/ppOrderLineUrl';
import { buildPpStaffOrderLineUpdate } from '../../utils/ppStaffOrderLineUpdate';
import { ppOrderLineCheckoutWebPrice } from '../../utils/ppOrderLineWebPrice';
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
const receivedQtyDraft = ref<number | null>(props.line.received_qty ?? 0);
const ukRefundQtyDraft = ref<number | null>(props.line.uk_refund_qty ?? 0);
const ukLostQtyDraft = ref<number | null>(props.line.uk_lost_qty ?? 0);
const resolvedWebPrice = computed(() =>
  parseLineUnitPrice(ppOrderLineCheckoutWebPrice(props.line)),
);
const unitPriceDraft = ref<number | null>(parseLineUnitPrice(props.line.unit_price));
const webPriceDraft = ref<number | null>(resolvedWebPrice.value);

const { upsertBatch, deleteBatch, upsertParcel, deleteParcel, receiveParcel } =
  usePpStaffOrderLineMutations();
const lineBatches = computed(() => props.line.purchase_batches ?? []);
const batchSaving = computed(
  () =>
    upsertBatch.isPending.value ||
    deleteBatch.isPending.value ||
    upsertParcel.isPending.value ||
    deleteParcel.isPending.value ||
    receiveParcel.isPending.value,
);
const onSaveBatch = (payload: {
  batchId?: number | null;
  originOrderNumber: string;
  placedQty: number;
  paymentRef?: string | null;
  webPurchasePrice?: number | null;
  orderUrl?: string | null;
}) => {
  upsertBatch.mutate({
    orderLineId: props.line.id,
    originOrderNumber: payload.originOrderNumber,
    placedQty: payload.placedQty,
    batchId: payload.batchId ?? null,
    paymentRef: payload.paymentRef ?? null,
    webPurchasePrice: payload.webPurchasePrice ?? null,
    orderUrl: payload.orderUrl ?? null,
  });
};
const onDeleteBatch = (batchId: number) => {
  deleteBatch.mutate(batchId);
};
const onSaveParcel = (payload: {
  batchId: number;
  parcelId?: number | null;
  trackingNumber: string;
  trackingUrl?: string | null;
  dispatchedAt?: string | null;
  estimatedArrivalAt?: string | null;
}) => {
  upsertParcel.mutate(payload);
};
const onDeleteParcel = (parcelId: number) => {
  deleteParcel.mutate(parcelId);
};
const onReceiveParcel = (payload: {
  parcelId: number;
  batchId: number;
  receivedQty: number;
  itemCondition: 'good' | 'damaged' | 'wrong_item';
  comment?: string;
}) => {
  receiveParcel.mutate(payload);
};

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
  () => props.line.received_qty,
  (value) => {
    receivedQtyDraft.value = value ?? 0;
  },
);
watch(
  () => props.line.uk_refund_qty,
  (value) => {
    ukRefundQtyDraft.value = value ?? 0;
  },
);
watch(
  () => props.line.uk_lost_qty,
  (value) => {
    ukLostQtyDraft.value = value ?? 0;
  },
);
watch(
  () => props.line.unit_price,
  (value) => {
    unitPriceDraft.value = parseLineUnitPrice(value);
  },
);
watch(resolvedWebPrice, (value) => {
  webPriceDraft.value = value;
});

const neededQtyDisplay = computed(() => (neededQtyDraft.value == null ? '' : neededQtyDraft.value));
const cartQtyDisplay = computed(() => (cartQtyDraft.value == null ? '' : cartQtyDraft.value));
const placedQtyDisplay = computed(() => {
  if (lineBatches.value.length > 0) {
    return lineBatches.value.reduce((sum, b) => sum + b.placed_qty, 0);
  }
  return props.line.placed_qty == null ? '' : props.line.placed_qty;
});
const unitPriceDisplay = computed(() => (unitPriceDraft.value == null ? '' : unitPriceDraft.value));
const webPriceDisplay = computed(() => (webPriceDraft.value == null ? '' : webPriceDraft.value));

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
const onUnitPriceInput = (value: string | number | null) => {
  unitPriceDraft.value = parseOptionalQty(value);
};
const onWebPriceInput = (value: string | number | null) => {
  webPriceDraft.value = parseOptionalQty(value);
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

const saveUkQty = (field: 'received_qty' | 'uk_refund_qty' | 'uk_lost_qty') => {
  const draftRef =
    field === 'received_qty'
      ? receivedQtyDraft
      : field === 'uk_refund_qty'
        ? ukRefundQtyDraft
        : ukLostQtyDraft;
  const prev = Number(props.line[field] ?? 0);
  const next = draftRef.value ?? 0;
  if (!Number.isFinite(next) || next < 0) {
    draftRef.value = prev;
    return;
  }
  if (next === prev) return;
  emit('patch', buildPpStaffOrderLineUpdate(props.line, { [field]: next }));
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

const saveWebPrice = async () => {
  const next = webPriceDraft.value;
  const prev = resolvedWebPrice.value;
  if (next != null && (!Number.isFinite(next) || next < 0)) {
    webPriceDraft.value = prev;
    return;
  }
  if (next === prev) return;
  const batches = props.line.purchase_batches ?? [];
  if (batches.length === 0) return;
  for (const b of batches) {
    await upsertBatch.mutateAsync({
      orderLineId: props.line.id,
      batchId: b.id,
      originOrderNumber: b.origin_order_number,
      placedQty: b.placed_qty,
      webPurchasePrice: next,
    });
  }
};

const cancelWebPriceEdit = (event: KeyboardEvent) => {
  webPriceDraft.value = resolvedWebPrice.value;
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
    minmax(7.5rem, 0.8fr)
    4.25rem
    4.25rem
    minmax(25rem, 2.2fr)
    minmax(13.5rem, 1.25fr)
    5.25rem
    5.25rem
    minmax(3.5rem, 0.5fr)
    minmax(6.5rem, 0.72fr)
    minmax(11.5rem, 1.15fr)
    minmax(10rem, 1.05fr);
  align-items: stretch;
  min-width: 0;
}

.pp-app-order-line-row__ordered-summary {
  padding: 2px 4px;
  border-radius: 4px;
  background: var(--tf-disabled-bg);
}

.pp-app-order-line-row__uk-qty-input {
  flex: 1 1 0;
  min-width: 3.5rem;
}

.pp-app-order-line-row__order-tracking-divider {
  height: 1px;
  background: var(--tf-neutral-border);
  margin: 2px 0;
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
