<template>
  <AppResizableOverlayPanel
    :model-value="modelValue"
    side="right"
    :default-width="520"
    :min-width="380"
    :max-width="760"
    storage-key="tf_pay_detail_panel_w"
    aria-label="Transaction details"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <div
      class="row items-center justify-between q-px-md q-py-sm"
      style="border-bottom: 1px solid var(--tf-neutral-border)"
    >
      <div>
        <div class="text-subtitle1 text-weight-bold">Transaction details</div>
        <div v-if="row" class="text-caption text-grey-7">Pay #{{ row.id }}</div>
      </div>
      <TfBtn variant="icon" icon="ph ph-x" aria-label="Close" @click="close" />
    </div>

    <div class="col scroll q-pa-md">
      <div v-if="!row" class="text-caption text-grey-7">
        No transaction selected.
      </div>

      <div v-else-if="detailQuery.isPending.value" class="flex flex-center q-py-xl">
        <q-spinner color="primary" size="32px" />
      </div>

      <div
        v-else-if="detailQuery.isError.value"
        class="text-caption text-negative"
      >
        {{ detailErrorMessage }}
      </div>

      <div v-else class="q-gutter-y-md">
        <header class="profile-pay-detail-dialog__summary">
          <div class="row items-center wrap q-gutter-xs q-mb-xs">
            <span class="profile-pay-detail-dialog__pay-id">Pay #{{ row.id }}</span>
            <span class="profile-pay-detail-dialog__kind-chip">{{ kindLabel }}</span>
            <TfStatusBadge v-if="row.reverted_at" status="cancelled" label="Reverted" />
            <TfStatusBadge v-else-if="row.is_reversal" status="cancelled" label="Reversal" />
          </div>
          <div class="text-body2 text-weight-medium">{{ fromToLine }}</div>
          <div class="text-caption text-grey-7 q-mt-xs">{{ summarySubtitle }}</div>
          <div
            class="profile-pay-detail-dialog__amount tf-num q-mt-sm"
            :class="amountToneClass"
          >
            {{ amountLine }}
          </div>
          <div v-if="booksAmountLine" class="text-caption text-grey-7 q-mt-xs tf-num">
            {{ booksAmountLine }}
          </div>
        </header>

        <ProfilePayDetailSection
          v-if="howTheyPaidRows.length"
          title="How they paid"
          caption="Bank, cheque, or wallet details entered when posting"
          :rows="howTheyPaidRows"
        />

        <ProfilePayDetailSection
          v-if="noteRows.length"
          title="Reference & notes"
          caption="Your reference and internal note on this pay"
          :rows="noteRows"
        />

        <section v-if="pairedDeposit">
          <ProfilePayDetailSectionTitle
            title="Transactions"
            caption="Two-step flow: BDT deposit into BW pot, then GBP payment to supplier"
          />
          <q-list dense bordered separator class="rounded-borders profile-pay-detail-dialog__card">
            <q-item v-for="(tx, i) in twoStepTransactions" :key="`tx-${i}`" dense class="q-py-xs">
              <q-item-section>
                <q-item-label class="text-weight-medium">{{ tx.title }}</q-item-label>
                <q-item-label caption>{{ tx.subtitle }}</q-item-label>
                <q-item-label v-if="tx.balanceLine" caption class="tf-num text-grey-7">
                  {{ tx.balanceLine }}
                </q-item-label>
              </q-item-section>
              <q-item-section side class="text-right">
                <q-item-label class="tf-num text-weight-bold text-grey-9">{{ tx.amount }}</q-item-label>
                <q-item-label v-if="tx.fxLine" caption class="tf-num text-grey-7">
                  {{ tx.fxLine }}
                </q-item-label>
              </q-item-section>
            </q-item>
          </q-list>
        </section>

        <section v-else-if="bundleRows.length">
          <ProfilePayDetailSectionTitle
            title="Cash bundles"
            caption="Which location / currency pot changed, and balance after this pay"
          />
          <q-list dense bordered separator class="rounded-borders profile-pay-detail-dialog__card">
            <q-item v-for="(b, i) in bundleRows" :key="`b-${i}`" dense>
              <q-item-section>
                <q-item-label class="text-weight-medium">{{ b.title }}</q-item-label>
                <q-item-label caption>{{ b.location }}</q-item-label>
              </q-item-section>
              <q-item-section side class="text-right">
                <q-item-label class="tf-num text-caption text-grey-8">{{ b.balanceHint }}</q-item-label>
              </q-item-section>
            </q-item>
          </q-list>
        </section>

        <section v-if="allocationRows.length">
          <ProfilePayDetailSectionTitle title="Applied to bills" />
          <q-list dense bordered separator class="rounded-borders profile-pay-detail-dialog__card">
            <q-item v-for="alloc in allocationRows" :key="alloc.id" dense>
              <q-item-section>{{ alloc.label }}</q-item-section>
              <q-item-section side class="tf-num text-weight-medium">{{ alloc.amount }}</q-item-section>
            </q-item>
          </q-list>
        </section>

        <ProfilePayDetailSection
          v-if="recordRows.length"
          title="Record"
          caption="System fields"
          :rows="recordRows"
          muted
        />

        <ProfilePayDetailSection
          v-if="extraMetaRows.length"
          title="Other data"
          :rows="extraMetaRows"
          mono
        />
      </div>
    </div>

    <div
      class="row items-center justify-between q-gutter-sm q-px-md q-py-sm"
      style="border-top: 1px solid var(--tf-neutral-border)"
    >
      <div>
        <TfBtn
          v-if="canVoidPayment"
          variant="danger"
          size="md"
          icon="ph ph-arrow-counter-clockwise"
          :label="pairedDeposit ? 'Void & revert both' : 'Void payment'"
          :loading="voidPayMutation.isPending.value"
          @click="voidConfirmOpen = true"
        />
      </div>
      <TfBtn variant="tertiary" size="md" label="Close" @click="close" />
    </div>
  </AppResizableOverlayPanel>

  <ProfilePayRevertDialog
    v-model="voidConfirmOpen"
    :loading="voidPayMutation.isPending.value"
    :title="pairedDeposit ? 'Void payment & revert deposit?' : 'Void payment?'"
    :description="voidConfirmDescription"
    :confirm-label="pairedDeposit ? 'Void & revert both' : 'Void payment'"
    @confirm="onConfirmVoidPayment"
  />
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import ProfilePayDetailSection from './ProfilePayDetailSection.vue';
import ProfilePayDetailSectionTitle from './ProfilePayDetailSectionTitle.vue';
import ProfilePayRevertDialog from './ProfilePayRevertDialog.vue';
import { formatBdtTaka, formatSettlementCurrencyAmount } from 'src/utils/currency';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { cashbookRepository, type ProfileKernelPayDetail } from '../repositories/cashbookRepository';
import { moneyKernelRepository } from '../repositories/moneyKernelRepository';
import { createPayIdempotencyKey, type PayListRow } from '../repositories/paysRepository';
import { billsQueryKeys } from '../services/billsQueryKeys';
import { cashbookQueryKeys } from '../services/cashbookQueryKeys';
import { usePaymentsVoidAccess } from '../composables/usePaymentsVoidAccess';
import {
  payFromToLine,
  payIsInflowForProfile,
  paySignedAmountParts,
  type PayAmountDisplayMode,
} from '../utils/payListDisplay';

type DetailRow = { label: string; value: string };

const props = defineProps<{
  modelValue: boolean;
  operatingTenantId: number;
  row: PayListRow | null;
  viewedProfileId: number | null;
  viewedProfileDisplayName: string;
  amountMode?: PayAmountDisplayMode;
}>();

const emit = defineEmits<{ 'update:modelValue': [value: boolean] }>();

const row = computed(() => props.row);
const amountMode = computed(() => props.amountMode ?? 'original');
const queryClient = useQueryClient();
const paymentsVoidAccess = usePaymentsVoidAccess();
const voidConfirmOpen = ref(false);

const detailQuery = useQuery({
  queryKey: computed(() =>
    cashbookQueryKeys.profilePayDetail(props.operatingTenantId, props.row?.id ?? null),
  ),
  queryFn: async () => {
    const id = props.row?.id;
    if (id == null) throw new Error('Missing pay id.');
    return cashbookRepository.getProfileKernelPayDetail(props.operatingTenantId, id);
  },
  enabled: computed(() => props.modelValue && props.row != null),
});

const kernelPay = computed(() => detailQuery.data.value as ProfileKernelPayDetail | undefined);

const meta = computed(() => (kernelPay.value?.meta ?? {}) as Record<string, unknown>);

const detailErrorMessage = computed(() => {
  const err = detailQuery.error.value;
  return err instanceof Error ? err.message : 'Could not load details.';
});

const mergedPayRow = computed((): PayListRow | null => {
  const r = props.row;
  if (!r) return null;
  const k = kernelPay.value;
  if (!k) return r;
  return {
    ...r,
    from_profile_id: k.from_profile_id ?? r.from_profile_id,
    to_profile_id: k.to_profile_id ?? r.to_profile_id,
    from_profile_name: k.from_profile_name ?? r.from_profile_name,
    to_profile_name: k.to_profile_name ?? r.to_profile_name,
  };
});

const fromToLine = computed(() =>
  mergedPayRow.value
    ? payFromToLine(mergedPayRow.value, props.viewedProfileId, props.viewedProfileDisplayName)
    : '',
);

const kindLabel = computed(() => {
  const k = kernelPay.value?.kind ?? props.row?.kernel_kind ?? props.row?.description;
  if (!k) return 'Payment';
  const s = String(k).replace(/_/g, ' ');
  return s.charAt(0).toUpperCase() + s.slice(1);
});

const summarySubtitle = computed(() => {
  const parts: string[] = [];
  if (props.row?.payment_date) parts.push(props.row.payment_date);
  if (kernelPay.value?.status) {
    parts.push(titleCase(String(kernelPay.value.status)));
  }
  return parts.join(' · ') || '—';
});

const amountLine = computed(() => {
  const r = mergedPayRow.value;
  if (!r) return '';
  const parts = paySignedAmountParts(r, props.viewedProfileId, amountMode.value);
  return `${parts.sign}${parts.symbol} ${parts.amount}`;
});

const amountToneClass = computed(() => {
  const r = mergedPayRow.value;
  if (!r) return '';
  return payIsInflowForProfile(r, props.viewedProfileId) ? 'text-positive' : 'text-negative';
});

const booksAmountLine = computed(() => {
  const k = kernelPay.value;
  if (!k) return null;
  if (k.currency_code.toUpperCase() === 'BDT') return null;
  return `Books total ${formatBdtTaka(k.books_amount)} @ ${k.books_rate} BDT/${k.currency_code}`;
});

const howTheyPaidRows = computed((): DetailRow[] => {
  const rows: DetailRow[] = [];
  const method = metaText(
    props.row?.method ?? meta.value.method_code ?? meta.value.collection_method,
  );
  if (method) rows.push({ label: 'Method', value: titleCase(method) });

  const bankName = metaText(kernelPay.value?.bank_name ?? meta.value.bank_name);
  if (bankName) {
    rows.push({ label: 'Bank', value: bankName });
  }

  const chequeNumber = metaText(meta.value.cheque_number);
  if (chequeNumber) rows.push({ label: 'Cheque number', value: chequeNumber });

  const chequeDate = metaText(meta.value.cheque_date ?? meta.value.instrument_date);
  if (chequeDate) rows.push({ label: 'Cheque / transfer date', value: chequeDate });

  const instrumentRef = metaText(meta.value.instrument_reference);
  if (instrumentRef) rows.push({ label: 'Cheque memo or trx ID', value: instrumentRef });

  return rows;
});

const noteRows = computed((): DetailRow[] => {
  const rows: DetailRow[] = [];
  const paymentRef = metaText(props.row?.reference ?? meta.value.reference);
  if (paymentRef) rows.push({ label: 'Payment reference', value: paymentRef });

  const note = metaText(props.row?.note ?? meta.value.note ?? meta.value.notes);
  if (note) rows.push({ label: 'Staff note', value: note });

  if (props.row?.related_invoice_no) {
    rows.push({ label: 'Linked bill', value: props.row.related_invoice_no });
  }
  if (props.row?.cashbook_point_name) {
    rows.push({ label: 'Desk location', value: props.row.cashbook_point_name });
  }
  return rows;
});

const recordRows = computed((): DetailRow[] => {
  const rows: DetailRow[] = [];
  if (kernelPay.value?.created_at) {
    rows.push({
      label: 'Recorded at',
      value: String(kernelPay.value.created_at).slice(0, 19).replace('T', ' '),
    });
  }
  if (props.row?.revert_reason) {
    rows.push({ label: 'Revert reason', value: props.row.revert_reason });
  }
  if (props.row?.reverses_pays_id) {
    rows.push({ label: 'Reverses pay', value: `#${props.row.reverses_pays_id}` });
  }
  return rows;
});

const pairedDeposit = computed(() => kernelPay.value?.paired_deposit ?? null);

const canVoidPayment = computed(() => {
  const k = kernelPay.value;
  if (!k || !paymentsVoidAccess.value) return false;
  if (k.kind !== 'payment' || k.status !== 'posted') return false;
  if (k.reverted_at || props.row?.reverted_at || k.is_reversal) return false;
  return true;
});

const voidConfirmDescription = computed(() => {
  const k = kernelPay.value;
  const dep = pairedDeposit.value;
  if (!k) return '';
  if (dep) {
    return `This will void Pay #${k.id} (restoring the bill due amount) and revert the paired deposit Pay #${dep.id}.`;
  }
  return `This will void Pay #${k.id}, reverse the cash bundle transfer, and restore the due amount on the bill.`;
});

const voidPayMutation = useMutation({
  mutationFn: async (reason: string) => {
    const k = kernelPay.value;
    if (!k) throw new Error('Payment details not loaded.');
    await moneyKernelRepository.voidPays({
      tenantId: props.operatingTenantId,
      paysId: k.id,
      reason,
    });
    const dep = pairedDeposit.value;
    if (dep?.id) {
      await moneyKernelRepository.revertPays({
        tenantId: props.operatingTenantId,
        paysId: dep.id,
        reason,
        idempotencyKey: createPayIdempotencyKey(),
      });
    }
    return { hadPairedDeposit: Boolean(dep?.id) };
  },
  onSuccess: ({ hadPairedDeposit }) => {
    voidConfirmOpen.value = false;
    showSuccessNotification(
      hadPairedDeposit ? 'Payment voided and paired deposit reverted.' : 'Payment voided.',
    );
    // bandwidth-ok: voiding a payment updates active cashbook view
    void queryClient.invalidateQueries({ queryKey: cashbookQueryKeys.root });
    // bandwidth-ok: voiding a payment updates active bills view
    void queryClient.invalidateQueries({ queryKey: billsQueryKeys.root });
    close();
  },
  onError: (error: unknown) => {
    showErrorNotification(error instanceof Error ? error.message : 'Could not void payment.');
  },
});

const onConfirmVoidPayment = (reason: string) => {
  void voidPayMutation.mutateAsync(reason);
};

const twoStepTransactions = computed(() => {
  const k = kernelPay.value;
  const dep = pairedDeposit.value;
  if (!k || !dep) return [];

  const depCcy = dep.to_bundle?.currency_code ?? dep.currency_code ?? 'BDT';
  const depOwner = dep.to_profile_name?.trim() || 'Tenant';
  const depLoc = dep.to_bundle?.location_name || dep.to_bundle?.location_code || 'Pot';
  const depBalance =
    dep.to_balance_after != null
      ? formatSettlementCurrencyAmount(dep.to_balance_after, depCcy)
      : null;

  const payCcy = k.currency_code ?? 'BDT';
  const fromOwner = k.from_profile_name?.trim() || 'Tenant';
  const toOwner = k.to_profile_name?.trim() || 'Supplier';
  const fromLoc = k.from_bundle?.location_name || k.from_bundle?.location_code || 'Pot';
  const toLoc = k.to_bundle?.location_name || k.to_bundle?.location_code || 'Pot';

  const payBalances = [
    k.from_balance_after != null
      ? `${fromOwner}: ${formatSettlementCurrencyAmount(k.from_balance_after, k.from_bundle?.currency_code ?? payCcy)}`
      : null,
    k.to_balance_after != null
      ? `${toOwner}: ${formatSettlementCurrencyAmount(k.to_balance_after, k.to_bundle?.currency_code ?? payCcy)}`
      : null,
  ]
    .filter(Boolean)
    .join(' · ');

  return [
    {
      title: `1. External → ${depOwner}`,
      subtitle: `Pay #${dep.id} · Deposit · ${depLoc} (${depCcy})`,
      amount: formatSettlementCurrencyAmount(dep.amount, depCcy),
      fxLine:
        depCcy.toUpperCase() !== 'BDT'
          ? `${formatBdtTaka(dep.books_amount)} @ ${dep.books_rate} BDT/${depCcy}`
          : undefined,
      balanceLine: depBalance ? `Balance after · ${depBalance}` : undefined,
    },
    {
      title: `2. ${fromOwner} → ${toOwner}`,
      subtitle: `Pay #${k.id} · Payment · ${fromLoc} → ${toLoc} (${payCcy})`,
      amount: formatSettlementCurrencyAmount(k.amount, payCcy),
      fxLine: undefined,
      balanceLine: payBalances ? `Balance after · ${payBalances}` : undefined,
    },
  ];
});

const bundleRows = computed(() => {
  const k = kernelPay.value;
  if (!k) return [];
  type BundleRow = {
    title: string;
    location: string;
    balanceHint: string;
  };
  const out: BundleRow[] = [];
  const pushBundle = (
    direction: 'From' | 'To',
    b: typeof k.from_bundle,
    balanceAfter: number | null,
    ownerName: string | null | undefined,
  ) => {
    if (!b?.bundle_id) return;
    const location = [b.location_name || b.location_code, b.currency_code].filter(Boolean).join(' · ');
    const currency = b.currency_code ?? 'BDT';
    const balance =
      balanceAfter != null
        ? formatSettlementCurrencyAmount(balanceAfter, currency)
        : b.amount != null
          ? formatSettlementCurrencyAmount(b.amount, currency)
          : '—';
    const baseTitle = direction === 'From' ? 'Money out of' : 'Money into';
    const owner = ownerName?.trim();
    out.push({
      title: owner ? `${baseTitle} · ${owner}` : baseTitle,
      location: location || 'Bundle',
      balanceHint: `Balance after · ${balance}`,
    });
  };
  pushBundle('From', k.from_bundle, k.from_balance_after, k.from_profile_name);
  pushBundle('To', k.to_bundle, k.to_balance_after, k.to_profile_name);
  return out;
});

const allocationRows = computed(() => {
  const currency =
    kernelPay.value?.currency_code ?? props.row?.settlement_currency_code ?? 'BDT';
  return (kernelPay.value?.allocations ?? []).map((a) => ({
    id: `k-${a.bill_id}`,
    label: a.invoice_no || `Bill #${a.bill_id}`,
    amount: formatSettlementCurrencyAmount(a.amount, currency),
  }));
});

const META_SHOW_KEYS = new Set([
  'source',
  'method_code',
  'reference',
  'note',
  'paid_on',
  'bd_bank_id',
  'cheque_number',
  'cheque_date',
  'instrument_date',
  'instrument_reference',
  'revert_reason',
  'reverted_at',
]);

const extraMetaRows = computed((): DetailRow[] => {
  const k = kernelPay.value;
  if (!k?.meta || typeof k.meta !== 'object') return [];
  return Object.entries(k.meta)
    .filter(([key, val]) => !META_SHOW_KEYS.has(key) && formatMetaValue(val) !== '')
    .map(([key, val]) => ({
      label: titleCase(key.replace(/_/g, ' ')),
      value: formatMetaValue(val),
    }));
});

function metaText(val: unknown): string {
  if (typeof val === 'string' || typeof val === 'number' || typeof val === 'boolean') {
    return String(val).trim();
  }
  return '';
}

function formatMetaValue(val: unknown): string {
  if (val == null) return '';
  if (typeof val === 'object') return JSON.stringify(val);
  return metaText(val);
}

function titleCase(raw: string): string {
  return raw
    .split(/\s+/)
    .map((w) => (w ? w.charAt(0).toUpperCase() + w.slice(1).toLowerCase() : ''))
    .join(' ');
}

const close = () => emit('update:modelValue', false);
</script>

<style scoped lang="scss">
.profile-pay-detail-dialog__summary {
  padding: 12px 14px;
  border: 1px solid var(--tf-neutral-border, #e7e1d8);
  border-radius: 8px;
  background: var(--tf-neutral-canvas, #faf8f5);
}

.profile-pay-detail-dialog__pay-id {
  font-size: 15px;
  font-weight: 600;
}

.profile-pay-detail-dialog__kind-chip {
  display: inline-flex;
  padding: 2px 8px;
  font-size: 11px;
  font-weight: 600;
  text-transform: uppercase;
  letter-spacing: 0.04em;
  border: 1px solid var(--tf-neutral-border, #e7e1d8);
  border-radius: 6px;
  background: var(--tf-neutral-surface, #fff);
  color: var(--tf-neutral-chrome-text, #5c564e);
}

.profile-pay-detail-dialog__amount {
  font-size: 1.35rem;
  font-weight: 700;
  font-variant-numeric: tabular-nums;
}

.profile-pay-detail-dialog__card {
  background: var(--tf-neutral-surface, #fff);
}
</style>