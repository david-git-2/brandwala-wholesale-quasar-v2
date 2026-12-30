<template>
  <TfSkeletonRows v-if="loading" :rows="5" :cols="1" />
  <template v-else-if="billHeader">
    <div class="row items-center justify-between q-gutter-sm q-pb-sm wrap">
      <div class="column q-gutter-y-xs min-width-0">
        <div
          v-if="orderContext || (workspaceTab === 'bundles' && selectedBundleId != null)"
          class="row items-center q-gutter-xs text-caption tf-ar-bills__muted"
        >
          <button
            v-if="orderContext"
            type="button"
            class="tf-ar-bills__breadcrumb-btn row items-center q-gutter-xs"
            data-test="bill-back-to-order-btn"
            @click="$emit('select-order', orderContext.key)"
          >
            <q-icon name="ph ph-arrow-left" size="13px" />
            <span>{{ orderContext.storeHost }}</span>
            <span>·</span>
            <span class="font-mono">
              {{ orderContext.orderNo === 'NO_ORDER' ? 'No Order #' : `#${orderContext.orderNo}` }}
            </span>
          </button>
          <button
            v-else-if="workspaceTab === 'bundles' && selectedBundleId != null"
            type="button"
            class="tf-ar-bills__breadcrumb-btn row items-center q-gutter-xs"
            @click="$emit('select-bundle', selectedBundleId)"
          >
            <q-icon name="ph ph-arrow-left" size="13px" />
            <span>Back to bundle</span>
          </button>
        </div>
        <div class="row items-center q-gutter-xs wrap">
          <span class="text-h6 font-mono q-ma-none">
            {{ billHeader.invoice_no || `#${billHeader.bill_id}` }}
          </span>
          <TfStatusBadge :status="billHeader.status" :label="billHeader.status" />
          <span class="tf-ar-bills__meta-pill font-mono">
            {{ isCargoBill ? 'AR Cargo' : 'AR Bill' }} · BDT
          </span>
        </div>
      </div>

      <div class="row items-center q-gutter-xs wrap">
        <TfBtn
          v-if="billHeader.status === 'draft'"
          variant="danger-trigger"
          size="sm"
          icon="ph ph-trash"
          label="Delete draft"
          :loading="deletingDraft"
          @click="$emit('delete-draft', billHeader.bill_id)"
        />
        <TfBtn
          v-if="actionRow && billHeader.status !== 'voided' && actionRow.paid_amount <= 0"
          variant="danger-trigger"
          size="sm"
          icon="ph ph-prohibit"
          label="Void"
          :disable="voiding"
          data-test="edit-void-bill-btn"
          @click="$emit('void-bill', actionRow)"
        />
        <TfBtn
          v-if="actionRow && ['issued', 'partial', 'paid', 'written_off'].includes(billHeader.status)"
          variant="secondary"
          size="sm"
          icon="ph ph-receipt"
          label="Credit Note"
          @click="$emit('credit-note', actionRow)"
        />
        <TfBtn
          variant="secondary"
          size="sm"
          icon="ph ph-printer"
          label="Print"
          @click="$emit('print-bill', billHeader.bill_id)"
        />
        <TfBtn
          variant="secondary"
          size="sm"
          icon="ph ph-arrow-square-out"
          label="View bill details"
          @click="$emit('open-bill', billHeader.bill_id)"
        />
        <TfBtn
          v-if="billHeader.status === 'draft'"
          variant="primary"
          size="sm"
          icon="ph ph-floppy-disk"
          label="Save draft"
          :loading="savingDraft"
          :disable="!canSave"
          @click="$emit('save-draft')"
        />
        <TfBtn
          v-if="billHeader.status === 'draft'"
          variant="primary"
          size="sm"
          icon="ph ph-check-circle"
          label="Issue"
          :loading="issuingBills"
          data-test="edit-issue-bill-btn"
          @click="$emit('issue-bill', [billHeader.bill_id], billHeader.invoice_no || `#${billHeader.bill_id}`)"
        />
      </div>
    </div>
    <q-separator />

    <div class="q-pt-sm column q-gutter-sm">
      <!-- NON-DRAFT: CLEAN READ-ONLY FINANCIAL SUMMARY -->
      <q-card
        v-if="billHeader.status !== 'draft'"
        flat
        bordered
        class="q-pa-md"
        data-test="ar-bill-readonly-summary"
      >
        <div class="column q-gutter-sm">
          <div class="tf-ar-bills__kv-grid">
            <template v-if="isCargoBill">
              <div class="tf-ar-bills__kv-item">
                <span class="tf-ar-bills__kv-label">Weight</span>
                <span class="tf-ar-bills__kv-val font-mono">
                  {{ Number(cargoWeightKg || 0).toFixed(2) }} kg
                </span>
              </div>
              <div class="tf-ar-bills__kv-item">
                <span class="tf-ar-bills__kv-label">Cargo Rate / kg</span>
                <span class="tf-ar-bills__kv-val font-mono">
                  {{ Number(cargoRatePerKg || 0).toFixed(2) }} {{ sourceCurrency || 'CCY' }}
                </span>
              </div>
            </template>
            <template v-else>
              <div class="tf-ar-bills__kv-item">
                <span class="tf-ar-bills__kv-label">Profit</span>
                <span class="tf-ar-bills__kv-val font-mono">{{ Number(profitPct || 0) }}%</span>
              </div>
            </template>

            <div class="tf-ar-bills__kv-item">
              <span class="tf-ar-bills__kv-label">Exchange Rate</span>
              <span class="tf-ar-bills__kv-val font-mono">
                {{ effectiveRate }} BDT / 1 {{ sourceCurrency || 'BDT' }}
              </span>
            </div>

            <template v-if="!isCargoBill">
              <div v-if="Number(shippingFee || 0) > 0" class="tf-ar-bills__kv-item">
                <span class="tf-ar-bills__kv-label">Shipping</span>
                <span class="tf-ar-bills__kv-val font-mono">
                  {{ Number(shippingFee).toFixed(2) }} {{ sourceCurrency }}
                </span>
              </div>
              <div v-if="Number(taxFee || 0) > 0" class="tf-ar-bills__kv-item">
                <span class="tf-ar-bills__kv-label">Tax / VAT</span>
                <span class="tf-ar-bills__kv-val font-mono">
                  {{ Number(taxFee).toFixed(2) }} {{ sourceCurrency }}
                </span>
              </div>
              <div v-if="Number(otherFee || 0) > 0" class="tf-ar-bills__kv-item">
                <span class="tf-ar-bills__kv-label">Other Fee</span>
                <span class="tf-ar-bills__kv-val font-mono">
                  {{ Number(otherFee).toFixed(2) }} {{ sourceCurrency }}
                </span>
              </div>
              <div
                v-if="
                  applyProfitOnFees &&
                  (Number(shippingFee || 0) > 0 ||
                    Number(taxFee || 0) > 0 ||
                    Number(otherFee || 0) > 0)
                "
                class="tf-ar-bills__kv-item"
              >
                <span class="tf-ar-bills__kv-label">Store Fees</span>
                <span class="tf-ar-bills__kv-val">Profit % applied</span>
              </div>
            </template>

            <div class="tf-ar-bills__kv-item">
              <span class="tf-ar-bills__kv-label">Bundle</span>
              <div v-if="listRow && listRow.bundles.length > 0" class="row items-center q-gutter-xs">
                <button
                  v-for="bnd in listRow.bundles"
                  :key="bnd.bundle_id"
                  type="button"
                  class="tf-ar-bills__bundle-chip font-mono cursor-pointer"
                  @click="$emit('select-bundle', bnd.bundle_id)"
                >
                  <q-icon name="ph ph-package" size="13px" />
                  <span>{{ bnd.bundle_no || `#${bnd.bundle_id}` }}</span>
                  <q-icon name="ph ph-arrow-up-right" size="11px" />
                </button>
              </div>
              <div v-else-if="openBundleOptions.length > 0" class="row items-center no-wrap q-gutter-xs">
                <q-select
                  :model-value="inlineBundleTarget"
                  class="tf-ar-bills__bundle-select"
                  dense
                  outlined
                  hide-bottom-space
                  options-dense
                  clearable
                  emit-value
                  map-options
                  placeholder="Assign to bundle"
                  :options="openBundleOptions"
                  @update:model-value="$emit('update:inlineBundleTarget', $event)"
                />
                <TfBtn
                  variant="secondary"
                  size="sm"
                  label="Assign"
                  :disable="!inlineBundleTarget"
                  :loading="staplingBill"
                  @click="$emit('staple-bill', billHeader.bill_id)"
                />
              </div>
              <span v-else class="tf-ar-bills__muted text-caption">Unbundled</span>
            </div>

            <div v-if="note.trim()" class="tf-ar-bills__kv-item tf-ar-bills__kv-item--wide">
              <span class="tf-ar-bills__kv-label">Note</span>
              <span class="tf-ar-bills__kv-val">{{ note }}</span>
            </div>
          </div>

          <div class="tf-ar-bills__summary-strip row items-center justify-between q-gutter-sm q-pt-sm q-mt-xs wrap">
            <div v-if="isCargoBill" class="row items-center q-gutter-md text-caption tf-ar-bills__muted wrap">
              <span>
                Weight: <strong class="font-mono text-body2">{{ Number(cargoWeightKg || 0).toFixed(2) }} kg</strong>
              </span>
              <span>
                Rate:
                <strong class="font-mono text-body2">
                  {{ Number(cargoRatePerKg || 0).toFixed(2) }} {{ sourceCurrency }}/kg
                </strong>
              </span>
            </div>
            <div v-else class="row items-center q-gutter-md text-caption tf-ar-bills__muted wrap">
              <span>
                Items: <strong class="font-mono text-body2">{{ workingLines.length }}</strong>
              </span>
              <span>
                Subtotal:
                <strong class="font-mono text-body2">
                  {{ sourceSubtotal.toFixed(2) }} {{ sourceCurrency }}
                </strong>
              </span>
              <span>
                After {{ Number(profitPct || 0) }}%:
                <strong class="font-mono text-body2">
                  {{ afterProfitSubtotal.toFixed(2) }} {{ sourceCurrency }}
                </strong>
              </span>
            </div>
            <div class="text-body1">
              Bill total:
              <strong class="font-mono text-primary">
                {{ isCargoBill ? cargoBdtTotal.toFixed(2) : bdtTotal.toFixed(0) }} BDT
              </strong>
            </div>
          </div>
        </div>
      </q-card>

      <!-- DRAFT: EDITABLE BILL FORM -->
      <q-card
        v-else
        flat
        bordered
        class="q-pa-md"
        data-test="ar-bill-draft-editor"
      >
        <div class="column q-gutter-sm">
          <div class="row items-center q-gutter-sm wrap">
            <template v-if="isCargoBill">
              <q-input
                :model-value="cargoWeightKg"
                class="tf-ar-bills__field"
                type="number"
                dense
                outlined
                hide-bottom-space
                label="Weight (kg)"
                suffix="kg"
                input-class="font-mono"
                :min="0"
                step="any"
                @update:model-value="$emit('update:cargoWeightKg', Number($event ?? 0))"
              />
              <q-input
                :model-value="cargoRatePerKg"
                class="tf-ar-bills__field-wide"
                type="number"
                dense
                outlined
                hide-bottom-space
                :label="`Cargo rate / kg (${sourceCurrency || 'CCY'})`"
                input-class="font-mono"
                :min="0"
                step="any"
                @update:model-value="$emit('update:cargoRatePerKg', Number($event ?? 0))"
              />
            </template>
            <q-input
              v-else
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
              :disable="sourceCurrency === 'BDT'"
              input-class="font-mono"
              :min="0"
              step="any"
              @update:model-value="$emit('update:rate', Number($event ?? 0))"
            />
          </div>

          <PpArStoreExtrasCard
            v-if="!isCargoBill && workingLines.length > 0"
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
            <div v-if="listRow && listRow.bundles.length > 0" class="row items-center q-gutter-xs">
              <span class="text-caption tf-ar-bills__muted">Bundle:</span>
              <button
                v-for="bnd in listRow.bundles"
                :key="bnd.bundle_id"
                type="button"
                class="tf-ar-bills__bundle-chip font-mono cursor-pointer"
                @click="$emit('select-bundle', bnd.bundle_id)"
              >
                <q-icon name="ph ph-package" size="13px" />
                <span>{{ bnd.bundle_no || `#${bnd.bundle_id}` }}</span>
                <q-icon name="ph ph-arrow-up-right" size="11px" />
              </button>
            </div>
            <div v-else class="row items-center no-wrap q-gutter-xs">
              <q-select
                :model-value="inlineBundleTarget"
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
                @update:model-value="$emit('update:inlineBundleTarget', $event)"
              />
              <TfBtn
                v-if="openBundleOptions.length > 0"
                variant="secondary"
                size="sm"
                label="Assign"
                :disable="!inlineBundleTarget"
                :loading="staplingBill"
                @click="$emit('staple-bill', billHeader.bill_id)"
              />
            </div>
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

          <div class="tf-ar-bills__summary-strip row items-center justify-between q-gutter-sm q-pt-sm q-mt-xs wrap">
            <div v-if="isCargoBill" class="row items-center q-gutter-md text-caption tf-ar-bills__muted wrap">
              <span>
                Weight: <strong class="font-mono text-body2">{{ Number(cargoWeightKg || 0).toFixed(2) }} kg</strong>
              </span>
              <span>
                Rate:
                <strong class="font-mono text-body2">
                  {{ Number(cargoRatePerKg || 0).toFixed(2) }} {{ sourceCurrency }}/kg
                </strong>
              </span>
            </div>
            <div v-else class="row items-center q-gutter-md text-caption tf-ar-bills__muted wrap">
              <span>
                Items: <strong class="font-mono text-body2">{{ workingLines.length }}</strong>
              </span>
              <span>
                Subtotal:
                <strong class="font-mono text-body2">
                  {{ sourceSubtotal.toFixed(2) }} {{ sourceCurrency }}
                </strong>
              </span>
              <span>
                After {{ Number(profitPct || 0) }}%:
                <strong class="font-mono text-body2">
                  {{ afterProfitSubtotal.toFixed(2) }} {{ sourceCurrency }}
                </strong>
              </span>
            </div>
            <div class="text-body1">
              Bill total:
              <strong class="font-mono text-primary">
                {{ isCargoBill ? cargoBdtTotal.toFixed(2) : bdtTotal.toFixed(0) }} BDT
              </strong>
            </div>
          </div>
        </div>
      </q-card>

      <q-card v-if="!isCargoBill" flat bordered class="tf-ar-bills__card-wrap">
        <div class="row items-center justify-between q-px-sm q-py-xs tf-ar-bills__section-header">
          <span class="text-subtitle2">Bill Items ({{ workingLines.length }})</span>
          <span v-if="billHeader.status !== 'draft'" class="text-caption tf-ar-bills__muted">
            Read-only · {{ billHeader.status }}
          </span>
        </div>
        <q-separator />
        <div class="tf-ar-bills__table-scroll">
          <q-markup-table flat dense>
            <thead>
              <tr>
                <th class="text-left">Item</th>
                <th class="text-center">Status</th>
                <th class="text-right">Bill qty</th>
                <th class="text-right">Unit price</th>
                <th class="text-right">Line (BDT)</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="line in workingLines" :key="line.id">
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
                        Ordered: {{ line.needed_qty }} · WH: {{ lineLocalWarehouseQty(line) }}
                      </div>
                    </div>
                  </div>
                </td>
                <td class="tf-ar-bills__status-cell">
                  <div class="column items-center justify-center q-gutter-y-xs">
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
                    <span class="text-caption tf-ar-bills__muted">
                      {{ lineQtyStatusForBill(line).description }}
                    </span>
                  </div>
                </td>
                <td class="text-right">
                  <q-input
                    v-if="billHeader.status === 'draft'"
                    :model-value="line.ar_bill_qty"
                    type="number"
                    dense
                    outlined
                    class="tf-ar-bills__qty"
                    input-class="text-right font-mono"
                    :min="0"
                    :max="maxQtyForLine(line)"
                    step="any"
                    @update:model-value="$emit('set-line-qty', line.id, $event, maxQtyForLine(line))"
                  />
                  <span v-else class="font-mono">{{ line.ar_bill_qty }}</span>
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
                  {{
                    Math.round(
                      (Math.round(
                        (line.unit_price ?? 0) * (1 + Number(profitPct || 0) / 100) * 10000,
                      ) /
                        10000) *
                        effectiveRate *
                        line.ar_bill_qty,
                    )
                  }}
                </td>
              </tr>
            </tbody>
          </q-markup-table>
        </div>
      </q-card>
    </div>
  </template>
</template>

<script setup lang="ts">
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import PpArStoreExtrasCard from '../PpArStoreExtrasCard.vue';
import type {
  PpApExtrasSummaryRow,
  PpArApFeeAllocation,
  PpArBillBundle,
  PpArBillListRow,
} from '../../repositories/ppBillsRepository';
import type { PpArBillWorkingLine } from '../../utils/ppBillQuantities';
import {
  lineLocalWarehouseQty,
  lineQtyStatusForBill,
  type ArBillsBundleOption,
  type ArBillsOrderContext,
} from './arBillsTypes';

defineProps<{
  loading: boolean;
  workspaceTab: string | number;
  selectedBundleId: number | null;
  orderContext: ArBillsOrderContext | null;
  billHeader: PpArBillBundle['bill'] | null;
  isCargoBill: boolean;
  listRow: PpArBillListRow | null;
  actionRow: PpArBillListRow | null;
  workingLines: PpArBillWorkingLine[];
  sourceCurrency: string;
  profitPct: number;
  rate: number;
  effectiveRate: number;
  cargoWeightKg: number;
  cargoRatePerKg: number;
  shippingFee: number;
  taxFee: number;
  otherFee: number;
  applyProfitOnFees: boolean;
  apExtrasSummary: PpApExtrasSummaryRow[];
  note: string;
  sourceSubtotal: number;
  afterProfitSubtotal: number;
  bdtTotal: number;
  cargoBdtTotal: number;
  openBundleOptions: ArBillsBundleOption[];
  inlineBundleTarget: number | null | undefined;
  deletingDraft: boolean;
  voiding: boolean;
  savingDraft: boolean;
  canSave: boolean;
  issuingBills: boolean;
  staplingBill: boolean;
  maxQtyForLine: (line: PpArBillWorkingLine) => number;
}>();

defineEmits<{
  (e: 'select-order', orderKey: string): void;
  (e: 'select-bundle', bundleId: number): void;
  (e: 'delete-draft', billId: number): void;
  (e: 'void-bill', bill: PpArBillListRow): void;
  (e: 'credit-note', bill: PpArBillListRow): void;
  (e: 'print-bill', billId: number): void;
  (e: 'open-bill', billId: number): void;
  (e: 'save-draft'): void;
  (e: 'issue-bill', billIds: number[], label: string): void;
  (e: 'staple-bill', billId: number): void;
  (e: 'update:inlineBundleTarget', value: number | null): void;
  (e: 'update:cargoWeightKg', value: number): void;
  (e: 'update:cargoRatePerKg', value: number): void;
  (e: 'update:profitPct', value: number): void;
  (e: 'update:rate', value: number): void;
  (e: 'update:shippingFee', value: number): void;
  (e: 'update:taxFee', value: number): void;
  (e: 'update:otherFee', value: number): void;
  (e: 'update:applyProfitOnFees', value: boolean): void;
  (e: 'update:apFeeAllocations', value: PpArApFeeAllocation[]): void;
  (e: 'update:note', value: string): void;
  (e: 'set-line-qty', lineId: number, raw: string | number | null, max: number): void;
}>();
</script>
