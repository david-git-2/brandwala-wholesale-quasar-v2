<template>
  <div>
    <p v-if="pricingCaption" class="text-caption text-grey-8 q-mb-sm">
      {{ pricingCaption }}
    </p>
    <q-markup-table flat dense class="bill-lines-table">
      <thead>
        <tr>
          <th class="text-left">Item</th>
          <th class="text-right">Qty</th>
          <th class="text-right">Order unit</th>
          <th class="text-right">After profit</th>
          <th class="text-right">Rate</th>
          <th class="text-right">Unit BDT</th>
          <th class="text-right">Line total</th>
        </tr>
      </thead>
      <tbody>
        <tr v-for="line in lines" :key="line.id">
          <td class="bill-line-item-cell">{{ line.name_snapshot }}</td>
          <td class="text-right">{{ line.quantity }}</td>
          <td class="text-right font-mono">{{ formatOrderUnit(line) }}</td>
          <td class="text-right font-mono">{{ formatAfterProfit(line) }}</td>
          <td class="text-right font-mono">{{ formatLineRate(line) }}</td>
          <td class="text-right font-mono">{{ formatAmountBdt(line.sell_price_amount) }}</td>
          <td class="text-right text-weight-medium font-mono">
            {{ formatAmountBdt(line.line_total_amount) }}
          </td>
        </tr>
      </tbody>
    </q-markup-table>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import type { BillDetailBundleLine } from '../repositories/billsRepository';
import {
  ppArPricingForDeskLine,
  ppArPricingFromBillChannelMeta,
} from '../utils/billLineMeta';
import { formatAmountBdt, formatSettlementCurrencyAmount } from 'src/utils/currency';

const props = defineProps<{
  lines: BillDetailBundleLine[];
  channelMeta?: Record<string, unknown> | null;
}>();

const headerPricing = computed(() => ppArPricingFromBillChannelMeta(props.channelMeta ?? null));

const pricingCaption = computed(() => {
  const header = headerPricing.value;
  const profit = header.profitPct;
  const rate = header.booksExchangeRate;
  const ccy = header.txnCurrencyCode;
  const parts: string[] = [];
  if (profit != null) parts.push(`${profit}% profit`);
  if (rate != null && ccy) {
    parts.push(`1 ${ccy} = ${rate} BDT`);
  } else if (rate != null) {
    parts.push(`Books rate: ${rate}`);
  }
  return parts.length ? parts.join(' · ') : null;
});

function txnCcy(line: BillDetailBundleLine): string {
  const fromLine = ppArPricingForDeskLine(line).sourceCurrency;
  return (fromLine ?? headerPricing.value.txnCurrencyCode ?? 'BDT').toUpperCase();
}

function lineRate(line: BillDetailBundleLine): number | null {
  const fromLine = ppArPricingForDeskLine(line).booksExchangeRate;
  return fromLine ?? headerPricing.value.booksExchangeRate;
}

function formatOrderUnit(line: BillDetailBundleLine): string {
  const p = ppArPricingForDeskLine(line);
  if (p.sourceUnitPrice == null) return '—';
  return formatSettlementCurrencyAmount(p.sourceUnitPrice, txnCcy(line));
}

function formatAfterProfit(line: BillDetailBundleLine): string {
  const p = ppArPricingForDeskLine(line);
  if (p.billedUnitSource == null) return '—';
  return formatSettlementCurrencyAmount(p.billedUnitSource, txnCcy(line));
}

function formatLineRate(line: BillDetailBundleLine): string {
  const rate = lineRate(line);
  if (rate == null) return '—';
  return String(rate);
}
</script>