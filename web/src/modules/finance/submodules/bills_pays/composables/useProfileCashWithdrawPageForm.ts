import { computed, ref, toRef, watch, type Ref } from 'vue';
import { formatAmountBdt } from 'src/utils/currency';
import {
  isProfileCashMovementMethod,
  sortProfileCashMovementMethods,
  PROFILE_CASH_DEFAULT_METHOD,
} from 'src/modules/people/constants/profileCashMovementMethods';
import { useProfileCashMovementLegData } from 'src/modules/people/composables/useProfileCashMovementLegData';
import { useMoneyPayDialogForm } from './useMoneyPayDialogForm';
import { useWholesalePaymentMethodMeta } from './useWholesalePaymentMethodMeta';
import type { MoneyPaySubmitPayload } from '../types/moneyPayDialog';

export function useProfileCashWithdrawPageForm(options: {
  pageReady: Ref<boolean>;
  profileId: Ref<number | null>;
  booksTenantId: Ref<number>;
}) {
  const kindRef = ref<'withdrawal'>('withdrawal');
  const fieldFlagsRef = ref({
    showAllocations: false,
    showFromLeg: false,
    showToLeg: false,
    showInstrument: true,
    showDate: true,
    showReferenceNote: true,
  });

  const profileLegCurrency = ref('BDT');
  const profileLegLocationPointId = ref<number | null>(null);
  const profileLegBundleId = ref<number | null>(null);
  const profileLegBooksRate = ref<number | null>(1);
  const profileLegDepositRequiresBundlePick = ref(false);

  const pageOpen = toRef(options, 'pageReady');

  const { loadingPaymentMeta, methodOptions } = useWholesalePaymentMethodMeta(
    PROFILE_CASH_DEFAULT_METHOD,
    pageOpen,
  );

  const resolvedMethodOptions = computed(() => {
    const filtered = methodOptions.value.filter(isProfileCashMovementMethod);
    return sortProfileCashMovementMethods(filtered.length ? filtered : methodOptions.value);
  });

  const {
    amount,
    paymentDate,
    methodCode,
    reference,
    note,
    bdBankId,
    chequeNumber,
    instrumentDate,
    instrumentReference,
    buildPayload,
    methodFieldFlags,
  } = useMoneyPayDialogForm({
    kind: kindRef,
    dialogOpen: pageOpen,
    fieldFlags: fieldFlagsRef,
    prefill: ref(null),
    initialAllocationRows: ref([]),
    methodOptions: resolvedMethodOptions,
    defaultMethodCode: PROFILE_CASH_DEFAULT_METHOD,
    lockBillId: ref(null),
  });

  const booksTenantIdRef = computed(() => options.booksTenantId.value);
  const profileIdRef = computed(() => options.profileId.value);
  const legData = useProfileCashMovementLegData(booksTenantIdRef, profileIdRef, pageOpen);

  const withdrawableBundles = computed(() =>
    legData.bundles.value
      .filter((b) => b.amount > 0.009)
      .sort((a, b) => {
        const locA = a.locationName || a.locationCode || '';
        const locB = b.locationName || b.locationCode || '';
        const locCmp = locA.localeCompare(locB);
        if (locCmp !== 0) return locCmp;
        return a.currencyCode.localeCompare(b.currencyCode);
      }),
  );

  const hasWithdrawableBalance = computed(() => withdrawableBundles.value.length > 0);

  const selectedBundle = computed(() => {
    const id = profileLegBundleId.value;
    if (id == null || id <= 0) return null;
    return withdrawableBundles.value.find((b) => b.bundleId === id) ?? null;
  });

  const currencyAutoPicked = ref(false);
  watch(profileIdRef, () => {
    currencyAutoPicked.value = false;
  });
  watch(
    [pageOpen, withdrawableBundles],
    ([ready, list]) => {
      if (!ready || currencyAutoPicked.value || !list.length) return;
      const current = profileLegCurrency.value.trim().toUpperCase();
      if (!list.some((b) => b.currencyCode === current)) {
        profileLegCurrency.value = list[0].currencyCode;
      }
      currencyAutoPicked.value = true;
    },
    { immediate: true },
  );

  const profileLegDisabledReason = computed((): string | null => {
    if (legData.bundlesPending.value) {
      return 'Loading account balance…';
    }
    if (!hasWithdrawableBalance.value) {
      return 'This account has no available balance to withdraw.';
    }
    if (profileLegLocationPointId.value == null) {
      return 'Choose a withdraw location.';
    }
    const bundle = selectedBundle.value;
    if (profileLegBundleId.value == null || profileLegBundleId.value <= 0 || !bundle) {
      return 'No available balance at this location.';
    }
    const pay = Number(amount.value);
    if (!Number.isFinite(pay) || pay <= 0) {
      return 'Enter an amount greater than zero.';
    }
    if (pay > bundle.amount + 0.009) {
      return `Exceeds available balance (${formatAmountBdt(bundle.amount)} ${bundle.currencyCode}).`;
    }
    const flags = methodFieldFlags.value;
    if (flags.showChequeNumber && flags.chequeNumberRequired && !chequeNumber.value.trim()) {
      return 'Enter cheque number.';
    }
    if (flags.showInstrumentDate && flags.instrumentDateRequired && !instrumentDate.value.trim()) {
      return 'Enter instrument date.';
    }
    return null;
  });

  const buildSubmitPayload = (): MoneyPaySubmitPayload => {
    const base = buildPayload();
    const legCurrency = profileLegCurrency.value?.trim().toUpperCase() || null;
    return {
      ...base,
      sourceCurrencyCode: legCurrency,
      legCurrencyCode: legCurrency,
      legLocationPointId: profileLegLocationPointId.value,
      fromPotId: profileLegBundleId.value,
    };
  };

  const submitAttempted = ref(false);

  return {
    loadingPaymentMeta,
    bundlesLoading: legData.bundlesPending,
    bundlesLoadError: legData.loadError,
    withdrawableBundles,
    hasWithdrawableBalance,
    selectedBundle,
    resolvedMethodOptions,
    profileLegCurrency,
    profileLegLocationPointId,
    profileLegBundleId,
    profileLegBooksRate,
    profileLegDepositRequiresBundlePick,
    amount,
    paymentDate,
    methodCode,
    reference,
    note,
    bdBankId,
    chequeNumber,
    instrumentDate,
    instrumentReference,
    methodFieldFlags,
    submitDisabledReason: profileLegDisabledReason,
    buildSubmitPayload,
    submitAttempted,
  };
}