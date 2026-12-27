import { computed, ref, watch, type ComputedRef } from 'vue';
import {
  isProfileCashMovementMethod,
  PROFILE_CASH_DEFAULT_METHOD,
  sortProfileCashMovementMethods,
} from 'src/modules/people/constants/profileCashMovementMethods';
import { useProfileCashMovementLegData } from 'src/modules/people/composables/useProfileCashMovementLegData';
import type { WholesaleMethodOption } from './useWholesalePaymentMethodMeta';
import {
  paymentInstrumentExtrasBlockReason,
  paymentMethodFieldFlags,
} from '../utils/paymentInstrumentFields';

export function useBillPayAddMoney(options: {
  booksTenantId: ComputedRef<number>;
  payerProfileId: ComputedRef<number | null>;
  billDue: ComputedRef<number>;
  billCurrency: ComputedRef<string>;
  methodOptions: ComputedRef<WholesaleMethodOption[]>;
}) {
  const active = ref(false);
  const locationPointId = ref<number | null>(null);
  const bundleId = ref<number | null>(null);
  const isBdt = computed(
    () => options.billCurrency.value.trim().toUpperCase() === 'BDT',
  );

  const booksRate = ref<number | null>(isBdt.value ? 1 : null);
  const depositRequiresBundlePick = ref(false);
  const depositAmount = ref<number | null>(null);
  const depositAmountTouched = ref(false);
  const methodCode = ref(PROFILE_CASH_DEFAULT_METHOD);
  const bdBankId = ref<number | null>(null);
  const chequeNumber = ref('');
  const instrumentDate = ref('');
  const instrumentReference = ref('');

  const legData = useProfileCashMovementLegData(
    options.booksTenantId,
    options.payerProfileId,
    active,
  );

  const resolvedMethodOptions = computed(() => {
    const filtered = options.methodOptions.value.filter(isProfileCashMovementMethod);
    return sortProfileCashMovementMethods(
      filtered.length ? filtered : options.methodOptions.value,
    );
  });

  watch(resolvedMethodOptions, (opts) => {
    if (!opts.length) return;
    if (!opts.some((o) => o.value === methodCode.value)) {
      methodCode.value = opts[0].value;
    }
  });

  watch(methodCode, () => {
    bdBankId.value = null;
    chequeNumber.value = '';
    instrumentDate.value = '';
    instrumentReference.value = '';
  });

  const selectedMethodMeta = computed(
    () =>
      resolvedMethodOptions.value.find((o) => o.value === methodCode.value) ?? null,
  );

  const methodFlags = computed(() => paymentMethodFieldFlags(selectedMethodMeta.value));

  const showRequiredExtras = computed(() => {
    const f = methodFlags.value;
    return (
      f.chequeNumberRequired
      || f.instrumentDateRequired
      || f.bankOrReferenceRequired
      || f.bankRequired
      || f.showInstrumentReference
    );
  });

  const selectedLocationCode = computed(() => {
    if (locationPointId.value == null) return null;
    return legData.pointById(locationPointId.value)?.code?.trim() || null;
  });

  const selectedBundleBalance = computed(() => {
    if (bundleId.value == null) return 0;
    const b = legData.bundles.value.find((row) => row.bundleId === bundleId.value);
    return b ? Math.max(0, Number(b.amount) || 0) : 0;
  });

  const effectivePayAmount = computed(() => {
    const dep = Number(depositAmount.value);
    const validDep = Number.isFinite(dep) && dep > 0 ? dep : 0;
    if (validDep <= 0) return 0;
    const available = selectedBundleBalance.value + validDep;
    const due = Math.max(0, options.billDue.value);
    return Math.round(Math.min(due, available) * 100) / 100;
  });

  const submitDisabledReason = computed((): string | null => {
    if (!active.value) return null;
    if (locationPointId.value == null) return 'Choose a deposit location.';
    if (depositRequiresBundlePick.value && bundleId.value == null) {
      return 'Choose a bundle.';
    }
    if (!isBdt.value && (booksRate.value == null || booksRate.value <= 0)) {
      return 'Enter a valid books rate.';
    }
    const amt = Number(depositAmount.value);
    if (!Number.isFinite(amt) || amt <= 0) {
      return 'Enter a deposit amount greater than zero.';
    }
    const extrasReason = paymentInstrumentExtrasBlockReason(methodFlags.value, {
      bdBankId: bdBankId.value,
      chequeNumber: chequeNumber.value,
      instrumentDate: instrumentDate.value,
      instrumentReference: instrumentReference.value,
    });
    if (extrasReason) return extrasReason;
    return null;
  });

  const open = (prefillAmount?: number | null) => {
    active.value = true;
    depositAmountTouched.value = false;
    if (!isBdt.value && booksRate.value === 1) {
      booksRate.value = null;
    }
    const fallback = options.billDue.value > 0 ? options.billDue.value : null;
    depositAmount.value =
      prefillAmount != null && prefillAmount > 0 ? prefillAmount : fallback;
  };

  const close = () => {
    active.value = false;
  };

  const buildDepositInput = (shared: {
    paidOn: string;
    reference: string | null;
    note: string | null;
  }) => {
    const depAmt = Math.round((Number(depositAmount.value) || 0) * 100) / 100;
    const instrRef = instrumentReference.value.trim() || null;
    return {
      depositAmount: depAmt,
      fromPotId: bundleId.value ?? null,
      locationCode: bundleId.value ? null : selectedLocationCode.value,
      booksRate: bundleId.value ? null : booksRate.value,
      paidOn: shared.paidOn,
      methodCode: methodCode.value,
      reference: instrRef ?? shared.reference,
      note: shared.note,
      instrumentFields: {
        bdBankId: bdBankId.value,
        chequeNumber: chequeNumber.value.trim(),
        instrumentDate: instrumentDate.value.trim(),
        instrumentReference: instrRef ?? '',
      },
    };
  };

  return {
    active,
    locationPointId,
    bundleId,
    booksRate,
    depositRequiresBundlePick,
    depositAmount,
    depositAmountTouched,
    methodCode,
    bdBankId,
    chequeNumber,
    instrumentDate,
    instrumentReference,
    resolvedMethodOptions,
    methodFlags,
    showRequiredExtras,
    selectedBundleBalance,
    effectivePayAmount,
    submitDisabledReason,
    open,
    close,
    buildDepositInput,
  };
}
