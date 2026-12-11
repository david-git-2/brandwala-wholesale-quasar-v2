<template>
  <q-page class="pp-ar-print-page q-pa-md">
    <div class="pp-ar-print-toolbar row items-center justify-between q-mb-md no-print">
      <div class="row items-center q-gutter-sm">
        <TfBtn
          variant="tertiary"
          size="sm"
          icon="ph ph-arrow-left"
          label="Back"
          @click="onBack"
        />
        <span v-if="billHeader?.invoice_no" class="text-subtitle2 font-mono">
          {{ billHeader.invoice_no }}
        </span>
      </div>
      <TfBtn
        v-if="billHeader"
        variant="primary"
        size="md"
        icon="ph ph-printer"
        label="Print"
        @click="onPrint"
      />
    </div>

    <div v-if="bundleQuery.isPending.value" class="column flex-center q-pa-xl no-print">
      <q-spinner color="primary" size="36px" />
    </div>

    <TfEmptyState
      v-else-if="bundleQuery.isError.value"
      class="no-print"
      icon="ph ph-warning-circle"
      title="Could not load AR bill"
      :message="bundleQuery.error.value?.message ?? 'Try again later.'"
    />

    <div v-else-if="billHeader" class="pp-ar-print-sheet shadow-2">
      <!-- Header -->
      <div class="row justify-between items-start q-mb-md pp-ar-print-header">
        <div class="col-7">
          <div class="text-h6 text-weight-bold pp-ar-print-brand">
            {{ tenantName }}
          </div>
          <div v-if="billHeader.pp_store_host || billHeader.pp_origin_order_number" class="text-caption pp-ar-print-muted q-mt-xs">
            <span v-if="billHeader.pp_store_host">Store: {{ billHeader.pp_store_host }}</span>
            <span v-if="billHeader.pp_store_host && billHeader.pp_origin_order_number"> · </span>
            <span v-if="billHeader.pp_origin_order_number">
              Order: {{ billHeader.pp_origin_order_number }}
            </span>
          </div>
        </div>
        <div class="col-5 text-right pp-ar-print-meta">
          <div class="text-subtitle1 text-weight-bold pp-ar-print-doc-title">
            PROXY PURCHASE AR BILL
          </div>
          <div>
            <strong>Bill No:</strong>
            <span class="font-mono">{{ billHeader.invoice_no || `#${billHeader.bill_id}` }}</span>
          </div>
          <div>
            <strong>Date:</strong>
            <span class="font-mono">{{ formattedInvoiceDate }}</span>
          </div>
          <div>
            <strong>Status:</strong>
            <span class="text-capitalize">{{ billHeader.status }}</span>
          </div>
          <div>
            <strong>Currency:</strong>
            <span class="font-mono">{{ sourceCurrency }} → BDT</span>
          </div>
        </div>
      </div>

      <!-- Bill Items Table -->
      <table class="pp-ar-print-table q-mb-md">
        <thead>
          <tr>
            <th class="text-center pp-col-sl">SL</th>
            <th class="text-left pp-col-name">Name</th>
            <th class="text-right pp-col-qty">Quantity</th>
            <th class="text-right pp-col-num">
              Web Price
              <div class="pp-th-sub">Per Unit ({{ sourceCurrency }})</div>
            </th>
            <th class="text-right pp-col-num">
              After Profit Price
              <div class="pp-th-sub">Per Unit ({{ sourceCurrency }})</div>
            </th>
            <th class="text-right pp-col-num">
              Unit BDT
              <div class="pp-th-sub">(BDT)</div>
            </th>
            <th class="text-right pp-col-total">
              Total
              <div class="pp-th-sub">(BDT)</div>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="(row, idx) in computedRows" :key="row.id">
            <td class="text-center font-mono">{{ idx + 1 }}</td>
            <td class="pp-cell-name">{{ row.name }}</td>
            <td class="text-right font-mono">{{ formatQty(row.qty) }}</td>
            <td class="text-right font-mono">{{ formatSrc(row.webUnitPrice) }}</td>
            <td class="text-right font-mono">{{ formatSrc(row.afterProfitUnitPrice) }}</td>
            <td class="text-right font-mono">{{ formatBdt(row.unitBdt) }}</td>
            <td class="text-right font-mono text-weight-medium">{{ formatBdt(row.lineTotalBdt) }}</td>
          </tr>
          <tr v-if="computedRows.length === 0">
            <td colspan="7" class="text-center pp-ar-print-muted q-py-md">
              No line items on this bill.
            </td>
          </tr>
        </tbody>
        <tfoot>
          <tr class="pp-ar-print-tfoot">
            <td class="text-center font-mono">—</td>
            <td class="text-left text-weight-bold">
              Total ({{ computedRows.length }} {{ computedRows.length === 1 ? 'item' : 'items' }})
            </td>
            <td class="text-right font-mono text-weight-bold">{{ formatQty(columnTotals.qty) }}</td>
            <td class="text-right font-mono text-weight-bold">
              {{ formatSrc(columnTotals.webTotal) }} {{ sourceCurrency }}
            </td>
            <td class="text-right font-mono text-weight-bold">
              {{ formatSrc(columnTotals.afterProfitTotal) }} {{ sourceCurrency }}
            </td>
            <td class="text-right font-mono text-weight-bold">
              {{ formatBdt(columnTotals.unitBdtTotal) }}
            </td>
            <td class="text-right font-mono text-weight-bold">
              {{ formatBdt(columnTotals.lineTotalBdt) }}
            </td>
          </tr>
        </tfoot>
      </table>

      <!-- Bottom Section: Notes / Rate / Profit + Store Fees & Grand Total -->
      <div class="row q-col-gutter-md items-start pp-ar-print-bottom">
        <!-- Left: Notes, Conversion Rate, Profit -->
        <div class="col-12 col-sm-6 column q-gutter-sm">
          <div class="pp-ar-print-box">
            <div class="pp-ar-print-box-title">Notes</div>
            <div class="pp-ar-print-notes">
              {{ billHeader.note?.trim() ? billHeader.note : '—' }}
            </div>
          </div>

          <div class="pp-ar-print-box">
            <div class="pp-ar-print-box-title">Rate &amp; Profit</div>
            <div class="pp-ar-print-kv">
              <span>Conversion Rate</span>
              <strong class="font-mono">
                1 {{ sourceCurrency }} = {{ effectiveRate.toFixed(2) }} BDT
              </strong>
            </div>
            <div class="pp-ar-print-kv">
              <span>Profit (%)</span>
              <strong class="font-mono">{{ profitPct.toFixed(2) }}%</strong>
            </div>
            <div class="pp-ar-print-kv">
              <span>Profit Amount ({{ sourceCurrency }})</span>
              <strong class="font-mono">
                {{ formatSrc(itemsProfitSource) }} {{ sourceCurrency }}
              </strong>
            </div>
            <div class="pp-ar-print-kv">
              <span>Profit Amount (BDT)</span>
              <strong class="font-mono">{{ formatBdt(itemsProfitBdt) }} BDT</strong>
            </div>
          </div>
        </div>

        <!-- Right: Store Fees (Original + Converted, always shown) & Grand Total -->
        <div class="col-12 col-sm-6">
          <div class="pp-ar-print-box">
            <div class="pp-ar-print-box-title">
              Store Fees &amp; Summary
              <span v-if="applyProfitOnFees && profitPct > 0" class="pp-ar-print-fee-badge">
                (+{{ profitPct }}% profit on fees)
              </span>
            </div>

            <table class="pp-ar-print-fees-table">
              <thead>
                <tr>
                  <th class="text-left">Charge</th>
                  <th class="text-right">Original ({{ sourceCurrency }})</th>
                  <th class="text-right">Converted (BDT)</th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="fee in feeRows" :key="fee.key">
                  <td>{{ fee.label }}</td>
                  <td class="text-right font-mono">{{ formatSrc(fee.original) }}</td>
                  <td class="text-right font-mono">{{ formatBdt(fee.convertedBdt) }}</td>
                </tr>
              </tbody>
            </table>

            <div class="pp-ar-print-divider" />

            <div class="pp-ar-print-kv">
              <span>Items Subtotal (BDT)</span>
              <strong class="font-mono">{{ formatBdt(columnTotals.lineTotalBdt) }} BDT</strong>
            </div>
            <div class="pp-ar-print-kv">
              <span>Total Store Fees (BDT)</span>
              <strong class="font-mono">{{ formatBdt(extrasBdtTotal) }} BDT</strong>
            </div>
            <div class="pp-ar-print-grand-total">
              <span>Grand Total (BDT)</span>
              <span class="font-mono">{{ formatBdt(grandTotalBdt) }} BDT</span>
            </div>
          </div>
        </div>
      </div>

      <!-- Footer -->
      <div class="pp-ar-print-footer row justify-between items-center q-mt-lg">
        <span>Printed: {{ printedAt }}</span>
        <span>{{ billHeader.invoice_no || `Bill #${billHeader.bill_id}` }}</span>
      </div>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuery } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import {
  ppArAfterProfitSubtotal,
  ppArBilledUnitSource,
  ppArExtrasBdtTotal,
  ppArFeeTotalBdt,
  ppArLineTotalBdt,
  ppArProfitAmount,
  ppArSourceSubtotal,
} from '../utils/ppArBillMath';
import { ppArThisBillLineQty } from '../utils/ppBillQuantities';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();

const tenantId = computed(() => authStore.tenantId ?? null);
const tenantName = computed(() => authStore.tenant?.name || 'Proxy Purchase');

const isCustomerPortalPrint = computed(() => {
  if (route.name === 'proxy-portal-ar-bill-print-page') return true;
  const role = authStore.matchedRole;
  return role === 'proxy_customer_admin' || role === 'proxy_customer_staff';
});

const billId = computed<number | null>(() => {
  const n = Number(route.params.billId);
  return Number.isFinite(n) && n > 0 ? n : null;
});

const bundleQuery = useQuery({
  queryKey: computed(() =>
    isCustomerPortalPrint.value
      ? ppPurchaseQueryKeys.customerArBillPrint(tenantId.value, billId.value)
      : ppPurchaseQueryKeys.editArBill(tenantId.value, billId.value),
  ),
  queryFn: async () => {
    const tId = tenantId.value;
    const bId = billId.value;
    if (tId == null || bId == null) throw new Error('Missing bill ID');
    return isCustomerPortalPrint.value
      ? ppBillsRepository.getArBillForCustomerPrint(tId, bId)
      : ppBillsRepository.getArBill(tId, bId);
  },
  enabled: computed(() => tenantId.value != null && billId.value != null),
});

const billHeader = computed(() => bundleQuery.data.value?.bill ?? null);
const lines = computed(() => bundleQuery.data.value?.lines ?? []);

const sourceCurrency = computed(() => {
  const fromBill = billHeader.value?.txn_currency_code?.trim().toUpperCase();
  if (fromBill) return fromBill;
  return lines.value[0]?.currency_code?.trim().toUpperCase() || 'BDT';
});

const profitPct = computed(() => Number(billHeader.value?.profit_pct ?? 0));

const effectiveRate = computed(() =>
  sourceCurrency.value === 'BDT' ? 1 : Math.max(0, Number(billHeader.value?.books_exchange_rate ?? 1) || 0),
);

const applyProfitOnFees = computed(() => Boolean(billHeader.value?.apply_profit_on_fees ?? false));

const shippingFee = computed(() => Math.max(0, Number(billHeader.value?.shipping_fee ?? 0)));
const taxFee = computed(() => Math.max(0, Number(billHeader.value?.tax_fee ?? 0)));
const otherFee = computed(() => Math.max(0, Number(billHeader.value?.other_fee ?? 0)));

const formattedInvoiceDate = computed(() => {
  const raw = billHeader.value?.invoice_date;
  if (!raw) return '—';
  return raw.slice(0, 10);
});

const printedAt = computed(() => {
  const now = new Date();
  return now.toLocaleString();
});

const computedRows = computed(() =>
  lines.value.map((line) => {
    const qty = ppArThisBillLineQty(line);
    const webUnitPrice = Number(line.unit_price ?? 0);
    const afterProfitUnitPrice = ppArBilledUnitSource(webUnitPrice, profitPct.value);
    const unitBdt = afterProfitUnitPrice * effectiveRate.value;
    const lineTotalBdt = ppArLineTotalBdt(line, profitPct.value, effectiveRate.value, qty);
    return {
      id: line.id,
      name: line.product_name || line.description || '—',
      qty,
      webUnitPrice,
      afterProfitUnitPrice,
      unitBdt,
      lineTotalBdt,
    };
  }),
);

const columnTotals = computed(() => {
  let qty = 0;
  let webTotal = 0;
  let afterProfitTotal = 0;
  let unitBdtTotal = 0;
  let lineTotalBdt = 0;
  for (const r of computedRows.value) {
    qty += r.qty;
    webTotal += r.qty * r.webUnitPrice;
    afterProfitTotal += r.qty * r.afterProfitUnitPrice;
    unitBdtTotal += r.qty * r.unitBdt;
    lineTotalBdt += r.lineTotalBdt;
  }
  return {
    qty,
    webTotal,
    afterProfitTotal,
    unitBdtTotal: Math.round(unitBdtTotal),
    lineTotalBdt: Math.round(lineTotalBdt),
  };
});

const itemsSourceSubtotal = computed(() =>
  ppArSourceSubtotal(lines.value, ppArThisBillLineQty),
);
const itemsProfitSource = computed(() =>
  ppArProfitAmount(itemsSourceSubtotal.value, profitPct.value),
);
const itemsAfterProfitSource = computed(() =>
  ppArAfterProfitSubtotal(itemsSourceSubtotal.value, profitPct.value),
);
const itemsProfitBdt = computed(() => {
  const _after = itemsAfterProfitSource.value;
  void _after;
  return Math.round(itemsProfitSource.value * effectiveRate.value);
});

const feeRows = computed(() => [
  {
    key: 'shipping',
    label: 'Shipping',
    original: shippingFee.value,
    convertedBdt: ppArFeeTotalBdt(
      shippingFee.value,
      profitPct.value,
      applyProfitOnFees.value,
      effectiveRate.value,
    ),
  },
  {
    key: 'tax',
    label: 'Tax / VAT',
    original: taxFee.value,
    convertedBdt: ppArFeeTotalBdt(
      taxFee.value,
      profitPct.value,
      applyProfitOnFees.value,
      effectiveRate.value,
    ),
  },
  {
    key: 'other',
    label: 'Other Fee',
    original: otherFee.value,
    convertedBdt: ppArFeeTotalBdt(
      otherFee.value,
      profitPct.value,
      applyProfitOnFees.value,
      effectiveRate.value,
    ),
  },
]);

const extrasBdtTotal = computed(() =>
  ppArExtrasBdtTotal(
    shippingFee.value,
    taxFee.value,
    otherFee.value,
    profitPct.value,
    applyProfitOnFees.value,
    effectiveRate.value,
  ),
);

const grandTotalBdt = computed(() => columnTotals.value.lineTotalBdt + extrasBdtTotal.value);

function formatQty(val: number): string {
  return Number.isInteger(val) ? String(val) : val.toFixed(2);
}

function formatSrc(val: number): string {
  return val.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}

function formatBdt(val: number): string {
  return Math.round(val).toLocaleString('en-US');
}

function onPrint() {
  window.print();
}

function onBack() {
  if (window.history.length > 1) {
    router.back();
  } else if (isCustomerPortalPrint.value) {
    const tenantSlug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : '';
    void router.push({
      name: 'proxy-dashboard-page',
      params: tenantSlug ? { tenantSlug } : undefined,
    });
  } else {
    void router.push({ name: 'proxy-purchase-ar-bills-page' });
  }
}
</script>

<style scoped>
.pp-ar-print-page {
  min-height: 100vh;
  background: var(--q-color-grey-2, #f1f5f9);
}

.pp-ar-print-toolbar {
  max-width: 210mm;
  margin-left: auto;
  margin-right: auto;
}

.pp-ar-print-sheet {
  max-width: 210mm;
  margin: 0 auto;
  background: #ffffff;
  color: #111827;
  padding: 16mm 14mm;
  border-radius: 6px;
  font-size: 12px;
  line-height: 1.4;
}

.pp-ar-print-brand {
  color: #111827;
  line-height: 1.2;
}

.pp-ar-print-doc-title {
  color: #0f766e;
  letter-spacing: 0.04em;
  margin-bottom: 4px;
}

.pp-ar-print-meta {
  font-size: 11px;
  line-height: 1.5;
}

.pp-ar-print-muted {
  color: #4b5563;
}

.pp-ar-print-table {
  width: 100%;
  border-collapse: collapse;
  font-size: 11px;
}

.pp-ar-print-table th,
.pp-ar-print-table td {
  border: 1px solid #d1d5db;
  padding: 6px 8px;
  vertical-align: middle;
}

.pp-ar-print-table thead th {
  background: #f3f4f6;
  color: #111827;
  font-weight: 700;
  font-size: 11px;
}

.pp-th-sub {
  font-weight: 400;
  font-size: 9.5px;
  color: #4b5563;
}

.pp-col-sl {
  width: 36px;
}

.pp-col-qty {
  width: 64px;
}

.pp-col-num {
  width: 96px;
}

.pp-col-total {
  width: 100px;
}

.pp-cell-name {
  white-space: normal;
  word-break: break-word;
  overflow-wrap: anywhere;
}

.pp-ar-print-tfoot td {
  background: #f9fafb;
  border-top: 2px solid #9ca3af;
  color: #111827;
}

.pp-ar-print-box {
  border: 1px solid #d1d5db;
  border-radius: 4px;
  padding: 10px 12px;
  background: #ffffff;
}

.pp-ar-print-box-title {
  font-weight: 700;
  font-size: 11px;
  text-transform: uppercase;
  letter-spacing: 0.04em;
  color: #374151;
  margin-bottom: 6px;
  border-bottom: 1px solid #e5e7eb;
  padding-bottom: 4px;
}

.pp-ar-print-fee-badge {
  font-weight: 500;
  text-transform: none;
  letter-spacing: 0;
  color: #0f766e;
  margin-left: 4px;
}

.pp-ar-print-notes {
  white-space: pre-wrap;
  word-break: break-word;
  font-size: 11px;
  color: #1f2937;
  min-height: 24px;
}

.pp-ar-print-kv {
  display: flex;
  justify-content: space-between;
  align-items: center;
  font-size: 11px;
  padding: 2px 0;
}

.pp-ar-print-fees-table {
  width: 100%;
  border-collapse: collapse;
  font-size: 11px;
  margin-bottom: 6px;
}

.pp-ar-print-fees-table th,
.pp-ar-print-fees-table td {
  padding: 3px 4px;
  border-bottom: 1px solid #f3f4f6;
}

.pp-ar-print-fees-table thead th {
  font-size: 10px;
  color: #4b5563;
  font-weight: 600;
  border-bottom: 1px solid #e5e7eb;
}

.pp-ar-print-divider {
  border-top: 1px solid #d1d5db;
  margin: 6px 0;
}

.pp-ar-print-grand-total {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-top: 6px;
  padding-top: 6px;
  border-top: 2px solid #111827;
  font-size: 13px;
  font-weight: 700;
  color: #111827;
}

.pp-ar-print-footer {
  font-size: 10px;
  color: #6b7280;
  border-top: 1px dashed #d1d5db;
  padding-top: 8px;
}

@page {
  size: A4 portrait;
  margin: 10mm;
}

@media print {
  .pp-ar-print-page {
    background: #ffffff !important;
    padding: 0 !important;
    min-height: auto !important;
  }

  .pp-ar-print-sheet {
    max-width: 100% !important;
    width: 100% !important;
    box-shadow: none !important;
    border: none !important;
    border-radius: 0 !important;
    padding: 0 !important;
  }
}
</style>
