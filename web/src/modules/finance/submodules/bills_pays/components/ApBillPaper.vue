<template>
  <div class="ap-bill-paper">
    <template v-if="displayLinePaper">
      <div
        v-if="displayLinePaper.weight_kg != null && displayLinePaper.weight_kg > 0"
        class="ap-bill-row q-mb-sm"
      >
        <span class="text-grey-7">Total weight</span>
        <span class="font-mono">{{ formatWeight(displayLinePaper.weight_kg) }}</span>
      </div>

      <div
        v-for="(group, gIdx) in displayCurrencyGroups"
        :key="`${group.currency_code}-${gIdx}`"
        class="ap-bill-currency-group"
        :class="{ 'q-mt-md': gIdx > 0 }"
      >
        <div
          v-if="displayCurrencyGroups.length > 1"
          class="text-caption text-weight-bold text-grey-8 q-mb-xs text-uppercase"
          style="letter-spacing: 0.04em"
        >
          {{ currencyGroupLabel(group) }}
        </div>

        <q-markup-table v-if="group.lines.length" flat dense class="ap-bill-lines">
          <thead>
            <tr>
              <th class="text-left">Description</th>
              <th v-if="showQtyUnitCols(group)" class="text-right">Qty</th>
              <th v-if="showQtyUnitCols(group)" class="text-right">Unit price</th>
              <th class="text-right">Amount</th>
              <th v-if="noteEditMode" class="text-right note-qty-col">Qty</th>
              <th v-if="noteEditMode" class="text-right note-unit-col">Unit</th>
              <th v-if="noteEditMode" class="text-right note-amount-col">
                Note ({{ currencyGroupLabel(group) }})
              </th>
              <th v-if="noteEditMode" class="text-left note-reason-col">Line reason</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="(line, lineIdx) in group.lines" :key="lineIdx">
              <td>{{ line.description }}</td>
              <td v-if="showQtyUnitCols(group)" class="text-right font-mono">
                {{ line.quantity != null ? formatQty(line.quantity) : '—' }}
              </td>
              <td v-if="showQtyUnitCols(group)" class="text-right font-mono">
                {{
                  line.unit_price != null
                    ? formatForeignAmount(
                        line.unit_price,
                        (line.currency_code ?? group.currency_code ?? 'BDT').toUpperCase(),
                        line.currency_symbol ?? group.currency_symbol,
                      )
                    : '—'
                }}
              </td>
              <td class="text-right font-mono">
                {{ formatDraftOrLineAmount(gIdx, lineIdx, line, group) }}
              </td>
              <template v-if="noteEditMode && draftForApLine(gIdx, lineIdx)">
                <td class="text-right text-grey-7">—</td>
                <td class="text-right text-grey-7">—</td>
                <td class="text-right note-amount-col">
                  <q-input
                    :model-value="draftForApLine(gIdx, lineIdx)!.revisedAmount"
                    dense
                    outlined
                    type="number"
                    step="0.01"
                    min="0"
                    class="note-amount-input"
                    :placeholder="formatForeign(draftForApLine(gIdx, lineIdx)?.maxAmount ?? line.amount)"
                    @update:model-value="
                      (v) => onNoteAmount(draftForApLine(gIdx, lineIdx)!, v as number | null)
                    "
                  />
                </td>
                <td class="note-reason-col">
                  <q-input
                    v-if="draftForApLine(gIdx, lineIdx)!.selected"
                    v-model="draftForApLine(gIdx, lineIdx)!.reason"
                    dense
                    outlined
                    placeholder="Why"
                  />
                </td>
              </template>
            </tr>
            <tr v-for="row in extraRowsForGroup(group.currency_code)" :key="row.key">
              <td>
                <q-input v-model="row.name" dense outlined placeholder="Description" />
              </td>
              <td />
              <template v-if="noteEditMode">
                <td class="text-right note-qty-col">
                  <q-input
                    :model-value="row.quantity"
                    dense
                    outlined
                    type="number"
                    step="1"
                    min="0.001"
                    class="note-amount-input"
                    @update:model-value="(v) => onExtraQuantity(row, v as number | null)"
                  />
                </td>
                <td class="text-right note-unit-col">
                  <q-input
                    :model-value="row.unitPrice"
                    dense
                    outlined
                    type="number"
                    step="0.01"
                    min="0"
                    class="note-amount-input"
                    placeholder="0"
                    @update:model-value="(v) => onExtraUnitPrice(row, v as number | null)"
                  />
                </td>
                <td class="text-right note-amount-col">
                  <span
                    v-if="extraAmountDisplay(row) != null"
                    class="font-mono text-body2"
                  >{{ formatForeign(extraAmountDisplay(row)!) }}</span>
                  <q-input
                    v-else
                    :model-value="row.amount"
                    dense
                    outlined
                    type="number"
                    step="0.01"
                    min="0"
                    class="note-amount-input"
                    placeholder="0"
                    @update:model-value="(v) => onNoteAmount(row, v as number | null)"
                  />
                </td>
                <td class="note-reason-col">
                  <q-input v-model="row.reason" dense outlined placeholder="Why" />
                </td>
              </template>
            </tr>
          </tbody>
          <tfoot v-if="noteEditMode">
            <tr class="text-weight-bold">
              <td>Total</td>
              <td class="text-right font-mono">{{ formatGroupTotal(group) }}</td>
              <td />
              <td />
              <td class="text-right font-mono">{{ formatNoteGroupTotal(group, gIdx) }}</td>
              <td />
            </tr>
          </tfoot>
        </q-markup-table>

        <div v-if="noteEditMode" class="q-mt-xs">
          <q-btn
            flat
            dense
            no-caps
            color="primary"
            icon="ph ph-plus"
            label="Add line"
            @click="emit('add-extra-line', (group.currency_code || 'BDT').toUpperCase())"
          />
        </div>

        <div v-if="!noteEditMode" class="ap-bill-row text-weight-bold q-mt-sm">
          <span>Total ({{ currencyGroupLabel(group) }})</span>
          <span class="font-mono">{{ formatGroupTotal(group) }}</span>
        </div>
      </div>

      <div v-if="displayCurrencyGroups.length === 0" class="text-caption text-grey-6 q-py-sm">
        No line detail on file. Re-sync from shipment to refresh.
      </div>

      <div
        v-if="noteEditMode && apTotalDraft"
        class="row items-center q-gutter-sm q-mt-sm flex-wrap"
      >
        <span class="text-body2">{{ apTotalDraft.name }}</span>
        <q-input
          :model-value="apTotalDraft.revisedAmount"
          dense
          outlined
          type="number"
          step="0.01"
          :label="`Revised (${apTotalDraft.currencyCode})`"
          :placeholder="
            apTotalDraft.maxAmount != null ? formatForeign(apTotalDraft.maxAmount) : '0'
          "
          class="note-amount-input"
          @update:model-value="(v) => onNoteAmount(apTotalDraft!, v as number | null)"
        />
        <q-input
          v-if="apTotalDraft.selected"
          v-model="apTotalDraft.reason"
          dense
          outlined
          label="Line reason"
          class="note-reason-col"
        />
      </div>

      <div v-if="showLegacyConversion(displayLinePaper)" class="ap-bill-row q-mt-sm">
        <span class="text-grey-7">Conversion rate</span>
        <span class="font-mono">{{ formatRate(displayLinePaper!.conversion_rate!) }}</span>
      </div>
      <div v-if="showLegacyBdtDue(displayLinePaper)" class="ap-bill-row text-weight-bold">
        <span>Amount (BDT)</span>
        <span class="font-mono">{{ formatAmountBdt(displayLinePaper!.bdt_amount) }}</span>
      </div>
    </template>

    <div v-else-if="legacyForeignPaper" class="column q-gutter-y-sm">
      <div class="ap-bill-row">
        <span class="text-grey-7">Product invoice total</span>
        <span class="font-mono text-weight-medium">{{ formatForeign(legacyForeignPaper.foreign_amount) }}</span>
      </div>
      <div class="ap-bill-row">
        <span class="text-grey-7">Conversion rate</span>
        <span class="font-mono">{{ formatRate(legacyForeignPaper.conversion_rate) }}</span>
      </div>
      <div class="ap-bill-row text-weight-bold">
        <span>Amount (BDT)</span>
        <span class="font-mono">{{ formatAmountBdt(legacyForeignPaper.bdt_amount) }}</span>
      </div>
    </div>

    <div v-else-if="legacyFreightPaper" class="column q-gutter-y-sm">
      <div class="ap-bill-row">
        <span class="text-grey-7">Total weight</span>
        <span class="font-mono">{{ formatWeight(legacyFreightPaper.weight_kg) }}</span>
      </div>
      <div class="ap-bill-row">
        <span class="text-grey-7">Cargo invoice price</span>
        <span class="font-mono text-weight-medium">{{ formatForeign(legacyFreightPaper.price) }}</span>
      </div>
      <div class="ap-bill-row">
        <span class="text-grey-7">Conversion rate</span>
        <span class="font-mono">{{ formatRate(legacyFreightPaper.conversion_rate) }}</span>
      </div>
      <div class="ap-bill-row text-weight-bold">
        <span>Amount (BDT)</span>
        <span class="font-mono">{{ formatAmountBdt(legacyFreightPaper.bdt_amount) }}</span>
      </div>
    </div>

    <div v-else class="text-caption text-grey-7 q-py-sm">
      Paper detail not saved yet. Update the bill from the shipment AP sync.
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import {
  formatAmountBdt,
  formatSettlementCurrencyAmount,
  settlementCurrencyDisplayLabel,
} from 'src/utils/currency';
import type {
  ApBillPaperCurrencyGroup,
  ApBillPaperLine,
  ApBillPaperSnapshot,
  ApBillPaperBucketLines,
  ApBillPaperForeignTotal,
  ApBillPaperFreight,
} from '../types/apBillPaper';
import { apBillCurrencyGroups, parseApBillPaper } from '../utils/parseApBillPaper';
import type { BillAdjustmentDraftRow } from '../utils/billAdjustmentParentLines';
import { apLineDraftKey, extraLineTotalFromDraftRow } from '../utils/billAdjustmentParentLines';

export type ApBillDeskLineRow = {
  name_snapshot: string;
  line_total_amount: number;
  quantity?: number | null;
  sell_price_amount?: number | null;
  currency_code?: string;
};

const props = defineProps<{
  channelMeta?: Record<string, unknown> | null;
  apKind?: string | null;
  totalAmount?: number | null;
  noteEditMode?: boolean;
  draftRows?: BillAdjustmentDraftRow[];
  /** Kernel bill detail bundle lines when channel_meta has no ap_paper. */
  deskBillLines?: ApBillDeskLineRow[];
  /** Effective BDT conversion rate for kernel foreign-currency bills. */
  conversionRate?: number | null;
  /** Total in BDT for kernel foreign-currency bills. */
  booksTotalAmount?: number | null;
}>();

const emit = defineEmits<{
  'add-extra-line': [currencyCode: string];
  'note-amount': [row: BillAdjustmentDraftRow, value: number | null];
  'extra-quantity': [row: BillAdjustmentDraftRow, value: number | null];
  'extra-unit-price': [row: BillAdjustmentDraftRow, value: number | null];
}>();

const paper = computed((): ApBillPaperSnapshot | null =>
  parseApBillPaper(props.channelMeta, props.apKind),
);

const linePaper = computed((): ApBillPaperBucketLines | null => {
  const p = paper.value;
  if (!p || !('lines' in p) || !Array.isArray(p.lines)) return null;
  return p as ApBillPaperBucketLines;
});

const kernelDeskPaper = computed((): ApBillPaperBucketLines | null => {
  const rows = props.deskBillLines?.filter((l) => Number(l.line_total_amount) > 0) ?? [];
  if (rows.length === 0) return null;
  const ccy = (rows[0]?.currency_code ?? 'BDT').toUpperCase();
  const foreignTotal = rows.reduce((s, l) => s + Number(l.line_total_amount), 0);
  const rate =
    ccy !== 'BDT' && props.conversionRate != null && Number(props.conversionRate) > 0
      ? Number(props.conversionRate)
      : undefined;
  const bdtTotal =
    ccy !== 'BDT' && props.booksTotalAmount != null && Number(props.booksTotalAmount) > 0
      ? Number(props.booksTotalAmount)
      : rate != null
        ? Math.round(foreignTotal * rate * 100) / 100
        : Number(props.totalAmount ?? foreignTotal);
  return {
    paper: props.apKind ?? 'material',
    lines: rows.map((l) => ({
      description: l.name_snapshot?.trim() || 'Line',
      amount: Number(l.line_total_amount),
      quantity: l.quantity ?? null,
      unit_price: l.sell_price_amount ?? null,
      currency_code: ccy,
    })),
    currency_code: ccy,
    foreign_total: foreignTotal,
    conversion_rate: rate,
    bdt_amount: bdtTotal,
    mixed_currencies: false,
  };
});

const displayLinePaper = computed(
  (): ApBillPaperBucketLines | null => linePaper.value ?? kernelDeskPaper.value,
);

const legacyForeignPaper = computed((): ApBillPaperForeignTotal | null => {
  const p = paper.value;
  if (p && 'foreign_amount' in p && typeof (p as { foreign_amount?: unknown }).foreign_amount === 'number') {
    return p as ApBillPaperForeignTotal;
  }
  return null;
});

const legacyFreightPaper = computed((): ApBillPaperFreight | null => {
  const p = paper.value;
  if (p && 'price' in p && typeof (p as { price?: unknown }).price === 'number') {
    return p as ApBillPaperFreight;
  }
  return null;
});

const currencyGroups = computed(() => apBillCurrencyGroups(props.channelMeta));

const displayCurrencyGroups = computed((): ApBillPaperCurrencyGroup[] => {
  const fromMeta = currencyGroups.value;
  if (fromMeta.length > 0) return fromMeta;
  const p = kernelDeskPaper.value;
  if (!p?.lines?.length) return [];
  const code = (p.currency_code ?? p.lines[0]?.currency_code ?? 'BDT').toUpperCase();
  return [
    {
      currency_code: code,
      currency_symbol: p.currency_symbol,
      foreign_total: p.foreign_total ?? p.bdt_amount ?? 0,
      lines: p.lines,
    },
  ];
});

const apTotalDraft = computed(() => props.draftRows?.find((r) => r.key === 'ap-total'));

function draftForApLine(groupIdx: number, lineIdx: number) {
  const key = apLineDraftKey(groupIdx, lineIdx);
  return props.draftRows?.find((r) => r.key === key);
}

function extraRowsForGroup(currencyCode: string) {
  const code = (currencyCode || 'BDT').toUpperCase();
  return (props.draftRows ?? []).filter(
    (r) => r.isExtra && r.currencyCode.toUpperCase() === code,
  );
}

function onNoteAmount(row: BillAdjustmentDraftRow, value: number | null) {
  emit('note-amount', row, value);
}

function onExtraQuantity(row: BillAdjustmentDraftRow, value: number | null) {
  emit('extra-quantity', row, value);
}

function onExtraUnitPrice(row: BillAdjustmentDraftRow, value: number | null) {
  emit('extra-unit-price', row, value);
}

function extraAmountDisplay(row: BillAdjustmentDraftRow): number | null {
  if (row.unitPrice != null && row.unitPrice > 0 && row.quantity > 0) {
    return extraLineTotalFromDraftRow(row);
  }
  return null;
}

const formatForeign = (n: number) =>
  Number(n).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });

const currencyGroupLabel = (group: ApBillPaperCurrencyGroup) =>
  settlementCurrencyDisplayLabel(group.currency_code || 'BDT', group.currency_symbol);

const formatForeignAmount = (
  amount: number,
  currencyCode: string,
  currencySymbol?: string | null,
) => formatSettlementCurrencyAmount(amount, currencyCode, currencySymbol);

const formatRate = (n: number) =>
  Number(n).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 4 });

const formatWeight = (n: number) => `${Number(n).toLocaleString(undefined, { maximumFractionDigits: 3 })} kg`;

const formatQty = (n: number) =>
  Number(n).toLocaleString(undefined, { maximumFractionDigits: 4 });

const showQtyUnitCols = (group: ApBillPaperCurrencyGroup) =>
  !props.noteEditMode && group.lines.some((l) => l.quantity != null || l.unit_price != null);

const formatLineAmount = (line: ApBillPaperLine, group: ApBillPaperCurrencyGroup) => {
  const code = (line.currency_code ?? group.currency_code ?? 'BDT').toUpperCase();
  return formatForeignAmount(line.amount, code, line.currency_symbol ?? group.currency_symbol);
};

function formatDraftOrLineAmount(
  gIdx: number,
  lineIdx: number,
  line: ApBillPaperLine,
  group: ApBillPaperCurrencyGroup,
) {
  const d = draftForApLine(gIdx, lineIdx);
  if (props.noteEditMode && d?.maxAmount != null) {
    const rem = d.maxAmount;
    const orig = Number(d.originalAmount ?? line.amount);
    const prefix = orig > rem + 0.001 ? 'left ' : '';
    const code = (line.currency_code ?? group.currency_code ?? 'BDT').toUpperCase();
    return prefix + formatForeignAmount(rem, code, line.currency_symbol ?? group.currency_symbol);
  }
  return formatLineAmount(line, group);
}

function groupInvoiceTotal(group: ApBillPaperCurrencyGroup): number {
  const ft = Number(group.foreign_total);
  if (Number.isFinite(ft) && ft > 0) return ft;
  return (group.lines ?? []).reduce((sum, line) => sum + (Number(line.amount) || 0), 0);
}

const formatGroupTotal = (group: ApBillPaperCurrencyGroup) => {
  const code = (group.currency_code ?? 'BDT').toUpperCase();
  return formatForeignAmount(groupInvoiceTotal(group), code, group.currency_symbol);
};

function noteSumForGroup(gIdx: number, group: ApBillPaperCurrencyGroup): number {
  let sum = 0;
  const groupLines = group.lines ?? [];
  for (let lineIdx = 0; lineIdx < groupLines.length; lineIdx++) {
    const line = groupLines[lineIdx];
    const d = draftForApLine(gIdx, lineIdx);
    const revised = d?.revisedAmount;
    if (revised != null && Number.isFinite(revised)) sum += revised;
    else sum += Number(d?.maxAmount ?? line.amount) || 0;
  }
  for (const row of extraRowsForGroup(group.currency_code)) {
    const amt = extraLineTotalFromDraftRow(row);
    if (amt != null) sum += amt;
  }
  return sum;
}

const formatNoteGroupTotal = (group: ApBillPaperCurrencyGroup, gIdx: number) => {
  const code = (group.currency_code ?? 'BDT').toUpperCase();
  return formatForeignAmount(noteSumForGroup(gIdx, group), code, group.currency_symbol);
};

const showLegacyConversion = (p: ApBillPaperBucketLines | null) => {
  if (!p) return false;
  const rate = p.conversion_rate;
  if (rate == null || rate <= 0) return false;
  if (Math.abs(rate - 1) < 0.0001 && (p.currency_code === 'BDT' || !p.currency_code)) return false;
  const foreign = p.foreign_total ?? 0;
  const bdt = p.bdt_amount ?? 0;
  return foreign > 0 && bdt > 0 && Math.abs(foreign - bdt) > 0.01;
};

const showLegacyBdtDue = (p: ApBillPaperBucketLines | null) => showLegacyConversion(p);
</script>

<style scoped lang="scss">
.ap-bill-row {
  display: flex;
  justify-content: space-between;
  gap: 1rem;
  font-size: 13px;
}

.ap-bill-currency-group + .ap-bill-currency-group {
  padding-top: 0.5rem;
  border-top: 1px solid var(--tf-neutral-border, #e2e8f0);
}

.ap-bill-lines th {
  font-size: 11px;
  color: var(--tf-neutral-chrome, #64748b);
  font-weight: 600;
}

.note-amount-col,
.note-qty-col,
.note-unit-col {
  min-width: 88px;
}

.note-reason-col {
  min-width: 140px;
}

.note-amount-input {
  max-width: 120px;
  margin-left: auto;
}
</style>
