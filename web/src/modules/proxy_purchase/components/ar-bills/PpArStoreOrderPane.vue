<template>
  <div class="row items-center justify-between q-gutter-sm q-pb-sm wrap">
    <div>
      <div class="text-subtitle1 text-weight-medium row items-center q-gutter-xs">
        <span
          v-if="readyLineCount > 0"
          class="tf-ar-bills__ready-chip font-mono"
        >
          New Draft AR Bill
        </span>
        <span>{{ orderGroup.storeHost }}</span>
        <span
          class="tf-ar-bills__meta-pill font-mono"
          :class="orderGroup.orderNo === 'NO_ORDER' ? 'tf-ar-bills__warn-text' : ''"
        >
          {{ orderGroup.orderNo === 'NO_ORDER' ? 'No Order #' : `#${orderGroup.orderNo}` }}
        </span>
      </div>
      <div class="text-caption tf-ar-bills__muted">
        {{ readyLineCount }} local-warehouse item(s) ready ·
        {{ orderGroup.bills.length }} existing AR bill(s) in this group
      </div>
    </div>
  </div>
  <q-separator />

  <div class="q-pt-sm column q-gutter-sm">
    <!-- EXISTING AR BILLS IN THIS GROUP -->
    <q-card v-if="orderGroup.bills.length > 0" flat bordered class="q-pa-sm tf-ar-bills__card-wrap">
      <div class="row items-center justify-between q-pb-xs">
        <div class="text-subtitle2">Existing AR Bills in this Store Order Group</div>
        <TfBtn
          v-if="orderGroupDraftBillIds.length > 0"
          variant="primary"
          size="sm"
          icon="ph ph-check-circle"
          :label="orderGroupDraftBillIds.length > 1 ? `Issue all (${orderGroupDraftBillIds.length})` : 'Issue draft'"
          :loading="issuingBills"
          data-test="order-issue-all-btn"
          @click="
            $emit(
              'issue-bills',
              orderGroupDraftBillIds,
              orderGroupDraftBillIds.length === 1
                ? `draft bill #${orderGroupDraftBillIds[0]}`
                : `${orderGroupDraftBillIds.length} draft bills in this order group`,
            )
          "
        />
      </div>
      <div class="tf-ar-bills__table-scroll">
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
            <tr v-for="b in orderGroup.bills" :key="b.bill_id">
              <td class="font-mono">
                <a
                  href="javascript:void(0)"
                  class="text-primary text-weight-medium"
                  @click="$emit('select-bill', b.bill_id, orderGroup.key)"
                >
                  {{ b.invoice_no || `#${b.bill_id}` }}
                </a>
                <div
                  v-if="(creditNotesByBillId.get(b.bill_id) ?? []).length > 0"
                  class="q-pt-xs row items-center q-gutter-xs"
                >
                  <span
                    v-for="cn in creditNotesByBillId.get(b.bill_id)"
                    :key="cn.bill_id"
                    class="tf-ar-bills__kpi-pill tf-ar-bills__kpi-pill--due tf-ar-bills__kpi-pill--sm cursor-pointer font-mono"
                    @click="$emit('open-bill', cn.bill_id)"
                  >
                    {{ `CN ${cn.invoice_no || `#${cn.bill_id}`} (-${cn.total_amount.toFixed(0)})` }}
                  </span>
                </div>
              </td>
              <td>
                <TfStatusBadge :status="b.status" :label="b.status" />
              </td>
              <td class="text-right font-mono">{{ b.total_amount.toFixed(0) }}</td>
              <td class="text-right font-mono">{{ b.paid_amount.toFixed(0) }}</td>
              <td class="text-right font-mono">{{ b.due_amount.toFixed(0) }}</td>
              <td>
                <span v-if="b.pp_is_group_charges_bill" class="tf-ar-bills__meta-pill">
                  Shipping &amp; Tax
                </span>
                <span v-else class="text-caption tf-ar-bills__muted">—</span>
              </td>
              <td>
                <template v-if="b.bundles.length > 0">
                  <button
                    v-for="bnd in b.bundles"
                    :key="bnd.bundle_id"
                    type="button"
                    class="tf-ar-bills__bundle-chip font-mono cursor-pointer q-mr-xs"
                    @click="$emit('select-bundle', bnd.bundle_id)"
                  >
                    <q-icon name="ph ph-package" size="12px" />
                    <span>{{ bnd.bundle_no || `#${bnd.bundle_id}` }}</span>
                    <q-icon name="ph ph-arrow-up-right" size="11px" />
                  </button>
                </template>
                <div v-else-if="openBundleOptions.length > 0" class="row items-center no-wrap q-gutter-xs">
                  <q-select
                    :model-value="inlineBundleTargetByBillId[b.bill_id]"
                    dense
                    outlined
                    options-dense
                    emit-value
                    map-options
                    placeholder="Select bundle"
                    :options="openBundleOptions"
                    class="tf-ar-bills__bundle-select"
                    @update:model-value="$emit('set-inline-bundle-target', b.bill_id, $event)"
                  />
                  <TfBtn
                    variant="secondary"
                    size="sm"
                    label="Assign"
                    :disable="!inlineBundleTargetByBillId[b.bill_id]"
                    :loading="staplingBill"
                    @click="$emit('staple-bill', b.bill_id)"
                  />
                </div>
                <span v-else class="text-caption tf-ar-bills__muted">No open bundle</span>
              </td>
              <td class="text-right">
                <div class="row items-center justify-end no-wrap q-gutter-xs">
                  <TfBtn
                    v-if="b.status === 'draft'"
                    variant="primary"
                    size="sm"
                    icon="ph ph-check-circle"
                    label="Issue"
                    :loading="issuingBills"
                    data-test="order-issue-bill-btn"
                    @click="$emit('issue-bills', [b.bill_id], b.invoice_no || `#${b.bill_id}`)"
                  />
                  <TfBtn
                    v-if="b.status !== 'voided' && b.paid_amount <= 0"
                    variant="danger-trigger"
                    size="sm"
                    icon="ph ph-prohibit"
                    label="Void"
                    :disable="voiding"
                    @click="$emit('void-bill', b)"
                  />
                  <TfBtn
                    v-if="['issued', 'partial', 'paid', 'written_off'].includes(b.status)"
                    variant="secondary"
                    size="sm"
                    icon="ph ph-receipt"
                    label="Credit Note"
                    @click="$emit('credit-note', b)"
                  />
                </div>
              </td>
            </tr>
          </tbody>
        </q-markup-table>
      </div>
    </q-card>

    <!-- STEP 1: ORDER ITEMS TABLE (first so selecting items never jumps the layout) -->
    <q-card
      v-if="displayOrderLines.length > 0"
      flat
      bordered
      class="tf-ar-bills__card-wrap"
      data-test="order-step-select-items"
    >
      <div class="row items-center justify-between q-px-sm q-py-xs tf-ar-bills__section-header">
        <span class="text-subtitle2">1. Select Items to Bill ({{ displayOrderLines.length }})</span>
        <span class="text-caption tf-ar-bills__muted">
          Select items &amp; enter bill quantity from local warehouse
        </span>
      </div>
      <q-separator />
      <q-banner
        v-if="orderGroup.orderNo === 'NO_ORDER' && readyLineCount > 0"
        dense
        class="q-ma-sm tf-ar-bills__warn-banner"
      >
        <template #avatar>
          <q-icon name="ph ph-warning" color="warning" size="20px" />
        </template>
        <div class="row items-center justify-between wrap q-gutter-sm">
          <span class="text-body2">
            These items have no Order #. Assign an Order # to selected rows or bill them as No Order #.
          </span>
          <div class="row items-center q-gutter-xs">
            <q-input
              :model-value="bulkOrderNoInput"
              dense
              outlined
              label="Order #"
              class="tf-ar-bills__field"
              @update:model-value="$emit('update:bulkOrderNoInput', String($event ?? ''))"
            />
            <TfBtn
              variant="secondary"
              size="sm"
              label="Apply to selected"
              :disable="!bulkOrderNoInput.trim() || selectedLineCount === 0"
              :loading="assigningOrderNo"
              @click="$emit('bulk-assign-order-no')"
            />
          </div>
        </div>
      </q-banner>
      <div class="tf-ar-bills__table-scroll">
        <q-markup-table flat dense>
          <thead>
            <tr>
              <th class="text-center" style="width: 40px">
                <q-checkbox
                  :model-value="allSelected"
                  dense
                  :disable="readyLineCount === 0"
                  @update:model-value="$emit('toggle-all-lines', Boolean($event))"
                />
              </th>
              <th class="text-left">Item</th>
              <th class="text-center">Status</th>
              <th class="text-right">Bill qty</th>
              <th class="text-right">Unit price</th>
              <th class="text-right">Line (BDT)</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="line in displayOrderLines" :key="line.id">
              <td class="text-center">
                <span
                  v-if="
                    availableQtyForLine(line.id) <= 0 &&
                    ((line.ar_billed_qty ?? 0) > 0 || (line.ar_bills?.length ?? 0) > 0)
                  "
                  class="tf-ar-bills__kpi-pill tf-ar-bills__kpi-pill--clear tf-ar-bills__kpi-pill--sm"
                >
                  In bill
                </span>
                <q-checkbox
                  v-else
                  :model-value="selectedIdSet.has(line.id)"
                  dense
                  :disable="availableQtyForLine(line.id) <= 0"
                  @update:model-value="$emit('toggle-line', line.id)"
                />
              </td>
              <td>
                <div class="row items-center no-wrap q-gutter-sm q-py-xs">
                  <q-avatar rounded size="56px" class="tf-ar-bills__thumb shrink-0">
                    <img
                      v-if="line.image_url"
                      :src="line.image_url"
                      :alt="line.product_name || 'Item image'"
                      style="object-fit: cover"
                    />
                    <q-icon v-else name="ph ph-image" size="24px" class="tf-ar-bills__muted" />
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
                      · WH: {{ lineLocalWarehouseQty(line) }}
                    </div>
                  </div>
                </div>
              </td>
              <td class="tf-ar-bills__status-cell">
                <div class="column items-center justify-center q-gutter-y-xs">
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
                  <span class="text-caption tf-ar-bills__muted">
                    {{ lineQtyStatusForCreate(line).description }}
                  </span>
                </div>
              </td>
              <td class="text-right">
                <template v-if="availableQtyForLine(line.id) > 0">
                  <q-input
                    :model-value="createBillQty[line.id] ?? availableQtyForLine(line.id)"
                    type="number"
                    dense
                    outlined
                    class="tf-ar-bills__qty"
                    input-class="text-right font-mono"
                    :min="0"
                    :max="availableQtyForLine(line.id)"
                    step="any"
                    @update:model-value="$emit('set-bill-qty', line.id, $event, availableQtyForLine(line.id))"
                  />
                  <div class="text-caption tf-ar-bills__muted font-mono q-mt-xs">
                    Avail: {{ availableQtyForLine(line.id) }}
                  </div>
                </template>
                <span v-else class="text-caption tf-ar-bills__muted font-mono">—</span>
              </td>
              <td class="text-right font-mono">
                <div>
                  {{ ((line.unit_price ?? 0) * (1 + Number(profitPct || 0) / 100)).toFixed(2) }}
                  {{ line.currency_code || '' }}
                </div>
                <div class="text-caption tf-ar-bills__muted">
                  Base: {{ (line.unit_price ?? 0).toFixed(2) }}
                </div>
              </td>
              <td class="text-right font-mono text-weight-medium">
                {{ createLineBdt(line) }}
              </td>
            </tr>
          </tbody>
        </q-markup-table>
      </div>
    </q-card>

    <!-- STEP 2: PRICING, BUNDLE & STORE EXTRAS -->
    <template v-if="readyLineCount > 0">
      <q-card flat bordered class="q-pa-md" data-test="order-step-pricing">
        <div class="text-subtitle2 q-pb-sm">2. Pricing, Bundle &amp; Store Extras</div>
        <div class="column q-gutter-sm">
          <div class="row items-center q-gutter-sm wrap">
            <q-input
              :model-value="profitPct"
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
              @update:model-value="$emit('update:profitPct', Number($event ?? 0))"
            />
            <q-input
              :model-value="rate"
              class="tf-ar-bills__field-wide"
              type="number"
              dense
              outlined
              hide-bottom-space
              :label="`Rate (BDT / 1 ${sourceCurrency || 'CCY'})`"
              :placeholder="sourceCurrency === 'BDT' ? '1' : 'Enter rate'"
              :disable="sourceCurrency === 'BDT'"
              input-class="font-mono"
              :min="0"
              step="any"
              @update:model-value="$emit('update:rate', Number($event ?? 0))"
            />
          </div>

          <div v-if="existingGroupArBillCount > 0" class="text-caption tf-ar-bills__muted">
            An earlier AR bill already exists in this store order group, so shipping &amp; tax/VAT default to 0.
          </div>

          <PpArStoreExtrasCard
            v-if="selectedLineCount > 0"
            :summaries="apExtrasSummary"
            :source-currency="sourceCurrency"
            :profit-pct="Number(profitPct || 0)"
            :books-exchange-rate="effectiveRate"
            :shipping-fee="shippingFee"
            :tax-fee="taxFee"
            :other-fee="otherFee"
            :apply-profit-on-fees="applyProfitOnFees"
            @update:shipping-fee="$emit('update:shippingFee', $event)"
            @update:tax-fee="$emit('update:taxFee', $event)"
            @update:other-fee="$emit('update:otherFee', $event)"
            @update:apply-profit-on-fees="$emit('update:applyProfitOnFees', $event)"
            @update:allocations="$emit('update:apFeeAllocations', $event)"
          />

          <q-separator class="q-my-xs" />

          <div class="row items-center q-gutter-sm wrap">
            <q-select
              :model-value="targetBundleId"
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
              @update:model-value="$emit('update:targetBundleId', $event)"
            />
            <q-input
              :model-value="note"
              class="tf-ar-bills__note"
              dense
              outlined
              hide-bottom-space
              label="Note"
              @update:model-value="$emit('update:note', String($event ?? ''))"
            />
          </div>
        </div>
      </q-card>
    </template>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import PpArStoreExtrasCard from '../PpArStoreExtrasCard.vue';
import type { PpOrderLine } from '../../types/ppPurchaseRequest';
import type {
  PpApExtrasSummaryRow,
  PpArApFeeAllocation,
  PpArBillListRow,
  PpArCreditNoteSummary,
} from '../../repositories/ppBillsRepository';
import {
  lineLocalWarehouseQty,
  lineQtyStatusForCreate,
  selectableLinesForGroup,
  type ArBillsBundleOption,
  type ArBillsStoreOrderGroup,
} from './arBillsTypes';

const props = defineProps<{
  orderGroup: ArBillsStoreOrderGroup;
  orderGroupDraftBillIds: number[];
  creditNotesByBillId: Map<number, PpArCreditNoteSummary[]>;
  openBundleOptions: ArBillsBundleOption[];
  inlineBundleTargetByBillId: Record<number, number | null>;
  issuingBills: boolean;
  voiding: boolean;
  staplingBill: boolean;
  displayOrderLines: PpOrderLine[];
  allSelected: boolean;
  selectedIdSet: Set<number>;
  selectedLineCount: number;
  bulkOrderNoInput: string;
  assigningOrderNo: boolean;
  createBillQty: Record<number, number>;
  profitPct: number;
  rate: number | null;
  sourceCurrency: string;
  effectiveRate: number;
  existingGroupArBillCount: number;
  apExtrasSummary: PpApExtrasSummaryRow[];
  shippingFee: number;
  taxFee: number;
  otherFee: number;
  applyProfitOnFees: boolean;
  targetBundleId: number | null;
  note: string;
  availableQtyForLine: (lineId: number) => number;
  createLineBdt: (line: PpOrderLine) => number | string;
}>();

const readyLineCount = computed(() => selectableLinesForGroup(props.orderGroup).length);

defineEmits<{
  (e: 'issue-bills', billIds: number[], label: string): void;
  (e: 'select-bill', billId: number, orderKey: string): void;
  (e: 'open-bill', billId: number): void;
  (e: 'select-bundle', bundleId: number): void;
  (e: 'set-inline-bundle-target', billId: number, value: number | null): void;
  (e: 'staple-bill', billId: number): void;
  (e: 'void-bill', bill: PpArBillListRow): void;
  (e: 'credit-note', bill: PpArBillListRow): void;
  (e: 'update:bulkOrderNoInput', value: string): void;
  (e: 'bulk-assign-order-no'): void;
  (e: 'toggle-all-lines', value: boolean): void;
  (e: 'toggle-line', lineId: number): void;
  (e: 'set-bill-qty', lineId: number, raw: string | number | null, max: number): void;
  (e: 'update:profitPct', value: number): void;
  (e: 'update:rate', value: number | null): void;
  (e: 'update:shippingFee', value: number): void;
  (e: 'update:taxFee', value: number): void;
  (e: 'update:otherFee', value: number): void;
  (e: 'update:applyProfitOnFees', value: boolean): void;
  (e: 'update:apFeeAllocations', value: PpArApFeeAllocation[]): void;
  (e: 'update:targetBundleId', value: number | null): void;
  (e: 'update:note', value: string): void;
}>();
</script>
