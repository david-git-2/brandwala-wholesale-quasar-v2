<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <div v-if="bundleQuery.isLoading.value" class="col flex flex-center">
      <q-spinner color="primary" size="32px" />
    </div>

    <div v-else-if="bundleQuery.isError.value || !bill" class="col flex flex-center column q-gutter-sm">
      <span class="text-negative">{{ loadErrorMessage }}</span>
      <TfBtn variant="secondary" label="Go back" @click="goBack" />
    </div>

    <div v-else-if="!canRecordPayment" class="col flex flex-center column q-gutter-sm">
      <span class="text-grey-7">This bill cannot take a payment right now.</span>
      <TfBtn variant="secondary" label="Back to bill" @click="goBack" />
    </div>

    <template v-else>
      <div class="bill-pay-page__toolbar row items-center justify-between q-mb-sm shrink-0">
        <div class="row items-baseline q-gutter-sm">
          <div class="text-h6 text-weight-bold">Pay bill</div>
          <div class="text-subtitle2 text-grey-7">· {{ billLeafLabel }}</div>
        </div>
        <TfBtn variant="secondary" label="Cancel" @click="goBack" />
      </div>

      <div class="col overflow-auto bill-pay-page__body">
        <div class="bill-pay-page__stack column q-gutter-y-md">
          <q-card flat bordered class="q-pa-md bill-pay-page__summary">
            <div class="row items-center justify-between q-gutter-md wrap">
              <div>
                <div class="text-caption text-weight-bold text-uppercase text-grey-7">
                  Due on bill
                </div>
                <div class="row items-baseline q-gutter-md wrap q-mt-xs">
                  <span class="text-h5 text-weight-bold tf-num">
                    {{ formatAmountBdt(paymentDueAmount) }} {{ paymentDueCurrencyCode }}
                  </span>
                  <span class="text-body2 text-grey-7">
                    {{ payFromPartyName }} → {{ payToPartyName }}
                  </span>
                </div>
              </div>
              <span
                v-if="moneyPaySummary?.modeCaption"
                class="bill-pay-page__badge text-caption text-weight-medium text-grey-8"
              >
                {{ moneyPaySummary.modeCaption }}
              </span>
            </div>
          </q-card>

          <q-card
            v-if="!showPayerBundleLines && showToLeg"
            flat
            bordered
            class="q-pa-md"
          >
            <MoneyPayDialogAmountBlock
              :amount="amount"
              :currency-code="paymentDueCurrencyCode"
              :max-amount="paymentDueAmount"
              :show-error="amountTouched"
              data-test="bill-pay-amount"
              @update:amount="(v) => (amount = v)"
              @blur="amountTouched = true"
            />
            <p class="text-caption text-grey-7 q-mb-none q-mt-sm">
              Can be less than bill due, but not more.
            </p>
          </q-card>

          <q-card v-if="showPayerBundleLines" flat bordered class="q-pa-md">
            <div class="row items-center justify-between q-mb-sm wrap q-gutter-sm">
              <div class="row items-baseline q-gutter-xs">
                <span class="text-caption text-weight-bold text-uppercase text-grey-7">
                  {{ isApBill ? 'Pay from' : 'Customer pays from' }}
                </span>
                <span class="text-body2 text-weight-medium text-grey-9">· {{ payFromPartyName }}</span>
              </div>
              <div class="row items-center q-gutter-xs">
                <template v-if="!addMoney.active.value">
                  <TfBtn
                    variant="secondary"
                    size="sm"
                    icon="ph ph-plus"
                    label="Add money"
                    data-test="bill-pay-add-money"
                    @click="openPayerDeposit"
                  />
                  <TfBtn
                    variant="secondary"
                    size="sm"
                    icon="ph ph-plus"
                    label="Add bundle"
                    :disable="!canAddBundleLine"
                    data-test="bill-pay-add-bundle-line"
                    @click="addBundleLine"
                  />
                </template>
                <TfBtn
                  v-else
                  variant="secondary"
                  size="sm"
                  icon="ph ph-arrow-left"
                  label="Use existing bundles"
                  data-test="bill-pay-use-existing-bundles"
                  @click="addMoney.close()"
                />
              </div>
            </div>
            <BillPayBundleLinesEditor
              v-if="!addMoney.active.value"
              :lines="bundlePayLines"
              :bundle-options="fromPotOptions"
              :currency-code="paymentDueCurrencyCode"
              :total-amount="bundlePayTotal"
              :can-add-line="canAddBundleLine"
              :used-bundle-ids="usedBundleIds"
              :line-available="lineAvailable"
              :show-amount-error="showBundleAmountError"
              :show-bundle-error="showBundleSelectError"
              :parse-amount="parseBundleAmount"
              hide-header
              @add-line="addBundleLine"
              @remove-line="removeBundleLine"
              @update-line="updateBundleLine"
            />
            <div v-else class="column q-gutter-y-md" data-test="bill-pay-add-money-panel">
              <div class="text-caption text-grey-7">
                Deposit money and pay this bill in one step.
              </div>
              <ProfileCashMovementLegPicker
                v-model:currency-code="addMoneyCurrency"
                v-model:amount="addMoneyDummyAmount"
                v-model:location-point-id="addMoney.locationPointId.value"
                v-model:bundle-id="addMoney.bundleId.value"
                v-model:books-rate="addMoney.booksRate.value"
                v-model:deposit-requires-bundle-pick="addMoney.depositRequiresBundlePick.value"
                :books-tenant-id="booksTenantId"
                :operating-tenant-id="operatingTenantId"
                :profile-id="payerTopUpProfileId"
                kind="deposit"
                :enabled="addMoney.active.value"
                lock-currency
                hide-amount
                compact-toolbar
                :allow-create-bundle="false"
              />
              <div class="row q-col-gutter-md">
                <div class="col-12 col-sm-6">
                  <MoneyPayDialogAmountBlock
                    :amount="addMoney.depositAmount.value"
                    :currency-code="paymentDueCurrencyCode"
                    :show-error="addMoney.depositAmountTouched.value"
                    data-test="bill-pay-add-money-amount"
                    @update:amount="(v) => (addMoney.depositAmount.value = v)"
                    @blur="addMoney.depositAmountTouched.value = true"
                  />
                </div>
                <div class="col-12 col-sm-6">
                  <BillDialogField label="Deposit method">
                    <q-select
                      v-model="addMoney.methodCode.value"
                      :options="addMoney.resolvedMethodOptions.value"
                      emit-value
                      map-options
                      outlined
                      dense
                      hide-bottom-space
                      :loading="loadingPaymentMeta"
                      data-test="bill-pay-add-money-method"
                    />
                  </BillDialogField>
                </div>
              </div>
              <BillDialogField
                v-if="addMoney.methodFlags.value.showBank"
                :label="addMoney.methodFlags.value.bankLabel"
              >
                <BdBankSelect
                  v-model="addMoney.bdBankId.value"
                  :options="bdBankOptions"
                  :clearable="!addMoney.methodFlags.value.bankRequired"
                  :loading="loadingPaymentMeta"
                />
              </BillDialogField>
              <PaymentInstrumentExtrasFields
                v-if="addMoney.showRequiredExtras.value"
                external-labels
                omit-bank
                :method-code="addMoney.methodCode.value"
                :method-options="addMoney.resolvedMethodOptions.value"
                :bd-bank-options="bdBankOptions"
                :loading="loadingPaymentMeta"
                :bd-bank-id="addMoney.bdBankId.value"
                :cheque-number="addMoney.chequeNumber.value"
                :instrument-date="addMoney.instrumentDate.value"
                :instrument-reference="addMoney.instrumentReference.value"
                @update:bd-bank-id="(v) => (addMoney.bdBankId.value = v)"
                @update:cheque-number="(v) => (addMoney.chequeNumber.value = v)"
                @update:instrument-date="(v) => (addMoney.instrumentDate.value = v)"
                @update:instrument-reference="(v) => (addMoney.instrumentReference.value = v)"
              />
              <div
                v-if="addMoney.selectedBundleBalance.value > 0"
                class="text-caption text-grey-7"
              >
                Bundle has {{ formatAmountBdt(addMoney.selectedBundleBalance.value) }}
                {{ paymentDueCurrencyCode }} + {{ formatAmountBdt(Number(addMoney.depositAmount.value) || 0) }}
                {{ paymentDueCurrencyCode }} new deposit.
              </div>
            </div>
          </q-card>

          <q-card v-if="showToLeg && !showPayerBundleLines" flat bordered class="q-pa-md" data-test="bill-pay-to-pot">
            <div class="row items-baseline q-gutter-xs q-mb-sm">
              <span class="text-caption text-weight-bold text-uppercase text-grey-7">Receive at</span>
              <span class="text-body2 text-weight-medium text-grey-9">· {{ payToPartyName }}</span>
            </div>
            <PaymentLegPotChips
              v-model="toPotId"
              leg-label="Receive at"
              :party-name="payToPartyName"
              :options="toPotOptions"
              :sections="toPotSections"
              :loading="toPotLoading"
              hide-header
              hide-single-bundle
            />
          </q-card>

          <q-card v-if="showToLeg && arDualCashbook" flat bordered class="q-pa-md" data-test="bill-pay-to-pot">
            <div class="row items-center justify-between q-mb-sm">
              <div class="row items-baseline q-gutter-xs">
                <span class="text-caption text-weight-bold text-uppercase text-grey-7">Receive at</span>
                <span class="text-body2 text-weight-medium text-grey-9">· {{ payToPartyName }}</span>
              </div>
              <TfBtn
                variant="secondary"
                size="sm"
                icon="ph ph-plus"
                label="New bundle"
                data-test="bill-pay-new-receive-bundle"
                @click="openReceiveDeposit"
              />
            </div>
            <PaymentLegPotChips
              v-model="toPotId"
              leg-label="Tenant location"
              :party-name="payToPartyName"
              :options="toPotOptions"
              :sections="toPotSections"
              :loading="toPotLoading"
              hide-header
              hide-single-bundle
            />
          </q-card>

          <q-card v-if="showPayerBundleLines" flat bordered class="q-pa-md">
            <div class="row q-col-gutter-md">
              <div v-if="showDate" class="col-12 col-sm-3">
                <BillDialogField label="Settlement date">
                  <q-input
                    v-model="paymentDate"
                    outlined
                    dense
                    mask="####-##-##"
                    placeholder="YYYY-MM-DD"
                    hide-bottom-space
                    data-test="bill-pay-date"
                  >
                    <template #append>
                      <q-icon name="ph ph-calendar" class="cursor-pointer">
                        <q-popup-proxy transition-show="scale" transition-hide="scale">
                          <q-date v-model="paymentDate" mask="YYYY-MM-DD" />
                        </q-popup-proxy>
                      </q-icon>
                    </template>
                  </q-input>
                </BillDialogField>
              </div>
              <div class="col-12 col-sm-4">
                <BillDialogField label="Reference (Optional)">
                  <q-input v-model="reference" outlined dense clearable hide-bottom-space placeholder="Optional" />
                </BillDialogField>
              </div>
              <div class="col-12 col-sm">
                <BillDialogField label="Note (Optional)">
                  <q-input v-model="note" outlined dense clearable hide-bottom-space placeholder="Optional" />
                </BillDialogField>
              </div>
            </div>
          </q-card>

          <q-card v-else flat bordered class="q-pa-md">
            <div class="text-caption text-weight-bold text-uppercase text-grey-7 q-mb-md">
              Payment details
            </div>
            <div class="column q-gutter-y-md">
              <BillDialogField v-if="showDate" label="Payment date">
                <q-input
                  v-model="paymentDate"
                  outlined
                  dense
                  mask="####-##-##"
                  placeholder="YYYY-MM-DD"
                  hide-bottom-space
                  data-test="bill-pay-date"
                >
                  <template #append>
                    <q-icon name="ph ph-calendar" class="cursor-pointer">
                      <q-popup-proxy transition-show="scale" transition-hide="scale">
                        <q-date v-model="paymentDate" mask="YYYY-MM-DD" />
                      </q-popup-proxy>
                    </q-icon>
                  </template>
                </q-input>
              </BillDialogField>

              <BillDialogField v-if="showInstrument" label="Method">
                <q-select
                  v-model="methodCode"
                  :options="methodOptions"
                  emit-value
                  map-options
                  outlined
                  dense
                  hide-bottom-space
                  :loading="loadingPaymentMeta"
                  data-test="bill-pay-method"
                />
              </BillDialogField>

              <BillDialogField v-if="showInstrument && methodFieldFlags.showBank" :label="methodFieldFlags.bankLabel">
                <BdBankSelect
                  v-model="bdBankId"
                  :options="bdBankOptions"
                  :clearable="!methodFieldFlags.bankRequired"
                  :loading="loadingPaymentMeta"
                />
              </BillDialogField>

              <PaymentInstrumentExtrasFields
                v-if="showInstrument && showRequiredInstrumentExtras"
                external-labels
                omit-bank
                :method-code="methodCode"
                :method-options="methodOptions"
                :bd-bank-options="bdBankOptions"
                :loading="loadingPaymentMeta"
                :bd-bank-id="bdBankId"
                :cheque-number="chequeNumber"
                :instrument-date="instrumentDate"
                :instrument-reference="instrumentReference"
                @update:bd-bank-id="(v) => (bdBankId = v)"
                @update:cheque-number="(v) => (chequeNumber = v)"
                @update:instrument-date="(v) => (instrumentDate = v)"
                @update:instrument-reference="(v) => (instrumentReference = v)"
              />

              <BillDialogField label="Reference" hint="Optional">
                <q-input v-model="reference" outlined dense clearable hide-bottom-space />
              </BillDialogField>
              <BillDialogField label="Note" hint="Optional">
                <q-input v-model="note" outlined dense autogrow hide-bottom-space />
              </BillDialogField>
            </div>
          </q-card>

          <q-card flat bordered class="bill-pay-page__footer">
            <q-card-section class="row items-center justify-between q-col-gutter-md wrap">
              <div class="row items-center q-gutter-lg wrap">
                <div>
                  <div class="text-caption text-uppercase text-grey-7">Paying</div>
                  <div class="text-h6 text-weight-bold tf-num">
                    {{ formatAmountBdt(effectivePayAmount) }} {{ paymentDueCurrencyCode }}
                  </div>
                </div>
                <div>
                  <div class="text-caption text-uppercase text-grey-7">Remaining due</div>
                  <div class="text-subtitle1 text-weight-medium tf-num text-grey-8">
                    {{ formatAmountBdt(remainingDueAmount) }} {{ paymentDueCurrencyCode }}
                  </div>
                </div>
              </div>
              <div class="row items-center q-gutter-sm">
                <span v-if="finalSubmitDisabled" class="text-caption text-grey-7">
                  {{ finalSubmitDisabled }}
                </span>
                <TfBtn
                  variant="primary"
                  size="md"
                  icon="ph ph-check"
                  :label="addMoney.active.value ? 'Add money & pay' : 'Confirm payment'"
                  :loading="recordPaymentMutation.isPending.value"
                  :disable="Boolean(finalSubmitDisabled)"
                  data-test="bill-pay-submit"
                  @click="onSubmit"
                />
              </div>
            </q-card-section>
          </q-card>
        </div>
      </div>
    </template>
  </q-page>
</template>

<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useBreadcrumbs } from 'src/composables/useBreadcrumbs';
import TfBtn from 'src/components/ui/TfBtn.vue';
import BillDialogField from '../components/BillDialogField.vue';
import BdBankSelect from '../components/BdBankSelect.vue';
import PaymentInstrumentExtrasFields from '../components/PaymentInstrumentExtrasFields.vue';
import PaymentLegPotChips from '../components/PaymentLegPotChips.vue';
import MoneyPayDialogAmountBlock from '../components/MoneyPayDialogAmountBlock.vue';
import BillPayBundleLinesEditor from '../components/BillPayBundleLinesEditor.vue';
import ProfileCashMovementLegPicker from 'src/modules/people/components/ProfileCashMovementLegPicker.vue';
import { formatAmountBdt } from 'src/utils/currency';
import { PROFILE_CASH_DEFAULT_METHOD } from 'src/modules/people/constants/profileCashMovementMethods';
import { useBillDetailBundleQuery } from '../composables/useBillDetailBundleQuery';
import { useBillPayCashbookLegsStore } from '../stores/billPayCashbookLegsStore';
import { useBillPayBillContext } from '../composables/useBillPayBillContext';
import { useBillPayPage } from '../composables/useBillPayPage';
import { useBillPayBundleLines } from '../composables/useBillPayBundleLines';
import { useBillPayAddMoney } from '../composables/useBillPayAddMoney';
import { useMoneyPayDialogForm } from '../composables/useMoneyPayDialogForm';
import { useWholesalePaymentMethodMeta } from '../composables/useWholesalePaymentMethodMeta';
import { billDetailRoute } from '../utils/billRoutes';
import { useProfileCashMovementNav } from 'src/modules/people/composables/useProfileCashMovementNav';
import { cashbookNavAxesForBillDeposit } from '../utils/cashbookNavFromProfile';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const { setCustomBreadcrumbs, clearCustomBreadcrumbs } = useBreadcrumbs();
const payCashbookLegsStore = useBillPayCashbookLegsStore();
const { goToCashMovement } = useProfileCashMovementNav();

const pageActive = ref(true);
const amountTouched = ref(false);

const billId = computed(() => {
  const raw = route.params.billId;
  const id = Number(typeof raw === 'string' ? raw : '');
  return Number.isFinite(id) && id > 0 ? id : null;
});

const staffOperatingTenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const operatingTenantId = computed(() => {
  const t = authStore.selectedTenant;
  if (!t?.id) return 0;
  return t.parent_id ?? t.id;
});
const booksTenantId = operatingTenantId;

const bundleQuery = useBillDetailBundleQuery(billId, operatingTenantId);
const bill = computed(() => bundleQuery.data.value?.bill);

watch(
  () => bundleQuery.data.value?.payCashbookLegs,
  (legs) => {
    payCashbookLegsStore.syncFromBundleQuery(billId.value, legs);
  },
  { immediate: true },
);

watch(billId, (id) => {
  if (id == null) payCashbookLegsStore.clear();
});

onMounted(() => {
  if (billId.value != null) {
    void bundleQuery.refetch();
  }
});

const {
  isApBill,
  billShipmentId,
  billProfileId,
  paymentDueAmount,
  paymentDueCurrencyCode,
  canRecordPayment,
  billLeafLabel,
} = useBillPayBillContext(bill, computed(() => bundleQuery.data.value), billId);

const {
  recordPaymentMutation,
  moneyPayFieldFlags,
  moneyPaySummary,
  moneyPayAllocationRows,
  moneyPayPrefill,
  fromPotOptions,
  toPotOptions,
  toPotSections,
  toPotLoading,
  payFromPartyName,
  payToPartyName,
  arDualCashbook,
  showPayerBundleLines,
  payerTopUpProfileId,
  receiveBundleProfileId,
  buildRecordPayload,
  refetchPayLegs,
} = useBillPayPage({
  billId,
  bill,
  operatingTenantId,
  staffOperatingTenantId,
  isApBill,
  billProfileId,
  paymentDueAmount,
  paymentDueCurrencyCode,
  billShipmentId,
  booksTenantId,
  pageActive,
});

const fieldFlagsRef = computed(() => moneyPayFieldFlags.value);
const prefillRef = computed(() => moneyPayPrefill.value);
const dialogOpenRef = ref(true);

const { methodOptions, bdBankOptions, loadingPaymentMeta } =
  useWholesalePaymentMethodMeta();

const {
  amount,
  paymentDate,
  methodCode,
  toPotId,
  reference,
  note,
  bdBankId,
  chequeNumber,
  instrumentDate,
  instrumentReference,
  showToLeg,
  showInstrument,
  showDate,
  methodFieldFlags,
  submitDisabledReason,
  buildPayload,
} = useMoneyPayDialogForm({
  kind: ref('payment'),
  dialogOpen: dialogOpenRef,
  fieldFlags: fieldFlagsRef,
  prefill: prefillRef,
  initialAllocationRows: moneyPayAllocationRows,
  methodOptions,
  defaultMethodCode: PROFILE_CASH_DEFAULT_METHOD,
  lockBillId: billId,
});

const showRequiredInstrumentExtras = computed(() => {
  const f = methodFieldFlags.value;
  return (
    f.chequeNumberRequired
    || f.instrumentDateRequired
    || f.bankOrReferenceRequired
    || f.bankRequired
  );
});

const {
  lines: bundlePayLines,
  totalAmount: bundlePayTotal,
  canAddLine: canAddBundleLine,
  usedBundleIds,
  addLine: addBundleLine,
  removeLine: removeBundleLine,
  updateLine: updateBundleLine,
  lineAvailable,
  showAmountError: showBundleAmountError,
  showBundleError: showBundleSelectError,
  buildBundleDebits,
  submitDisabledReason: bundleSubmitReason,
  submitAttempted: bundleSubmitAttempted,
  parseAmount: parseBundleAmount,
} = useBillPayBundleLines({
  enabled: showPayerBundleLines,
  bundleOptions: fromPotOptions,
  billDue: paymentDueAmount,
  billCurrency: paymentDueCurrencyCode,
  seedBundleId: computed(() => moneyPayPrefill.value.fromPotId ?? null),
  seedAmount: computed(() => moneyPayPrefill.value.amount ?? null),
});

const addMoney = useBillPayAddMoney({
  booksTenantId,
  payerProfileId: payerTopUpProfileId,
  billDue: paymentDueAmount,
  billCurrency: paymentDueCurrencyCode,
  methodOptions,
});

const addMoneyDummyAmount = ref(0);
const addMoneyCurrency = computed({
  get: () => paymentDueCurrencyCode.value,
  set: () => {},
});

watch(
  [bundlePayTotal, () => addMoney.active.value, () => addMoney.effectivePayAmount.value],
  ([total, addActive, addPay]) => {
    if (!showPayerBundleLines.value) return;
    const next = addActive ? addPay : total;
    amount.value = next > 0 ? next : null;
  },
  { immediate: true },
);

const effectivePayAmount = computed(() => {
  if (showPayerBundleLines.value) {
    return addMoney.active.value ? addMoney.effectivePayAmount.value : bundlePayTotal.value;
  }
  return Number(amount.value) || 0;
});

const finalSubmitDisabled = computed(() => {
  if (showPayerBundleLines.value) {
    if (addMoney.active.value) {
      return addMoney.submitDisabledReason.value || submitDisabledReason.value;
    }
    return bundleSubmitReason.value || submitDisabledReason.value;
  }
  return submitDisabledReason.value;
});

const loadErrorMessage = computed(() => {
  const err = bundleQuery.error.value;
  return err instanceof Error ? err.message : 'Could not load bill.';
});

const tenantSlug = computed(() =>
  typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined,
);

const goBack = () => {
  const id = billId.value;
  if (id != null) {
    void router.push(billDetailRoute(id, tenantSlug.value));
    return;
  }
  void router.back();
};

const payPageReturnPath = computed(() => route.fullPath);

const depositPrefillAmount = computed((): number | null => {
  const due = paymentDueAmount.value;
  if (showPayerBundleLines.value) {
    const paying = bundlePayTotal.value;
    if (paying > 0) {
      let covered = 0;
      for (const line of bundlePayLines.value) {
        const id = line.bundleId;
        const want = Number(line.amount) || 0;
        if (id == null || want <= 0) continue;
        const avail = lineAvailable(id);
        if (avail != null) covered += Math.min(want, avail);
      }
      const shortfall = paying - covered;
      if (shortfall > 0.009) return Math.round(shortfall * 100) / 100;
    }
  }
  return due > 0 ? due : null;
});

const depositPrefillCurrency = computed(() => paymentDueCurrencyCode.value);

const openPayerDeposit = () => {
  if (payerTopUpProfileId.value == null) return;
  addMoney.open(depositPrefillAmount.value);
};

const openReceiveDeposit = () => {
  const profileId = receiveBundleProfileId.value;
  const axes = cashbookNavAxesForBillDeposit({
    profileId: profileId ?? 0,
    isApBill: false,
    isPayerLeg: false,
    operatingTenantId: operatingTenantId.value,
    arDualCashbook: arDualCashbook.value,
  });
  goToCashMovement({
    kind: 'deposit',
    entityType: axes.entityType,
    entityId: axes.entityId,
    partyName: payToPartyName.value,
    returnTo: payPageReturnPath.value,
    prefillCurrency: depositPrefillCurrency.value,
    prefillAmount: depositPrefillAmount.value ?? undefined,
  });
};

const onSubmit = async () => {
  if (showPayerBundleLines.value && addMoney.active.value) {
    addMoney.depositAmountTouched.value = true;
    amountTouched.value = true;
    if (finalSubmitDisabled.value) return;

    const payload = buildPayload();
    payload.amount = addMoney.effectivePayAmount.value;
    const depositInput = addMoney.buildDepositInput({
      paidOn: payload.paymentDate,
      reference: payload.reference,
      note: payload.note,
    });
    const input = buildRecordPayload(payload, null, depositInput);
    try {
      await recordPaymentMutation.mutateAsync(input);
      goBack();
    } catch {
      // toast from mutation
    }
    return;
  }

  bundleSubmitAttempted.value = true;
  amountTouched.value = true;
  if (finalSubmitDisabled.value) return;

  const debits = showPayerBundleLines.value ? buildBundleDebits() : null;
  const payload = buildPayload();
  if (showPayerBundleLines.value && debits != null) {
    payload.amount = debits.reduce((s, d) => s + d.amount, 0);
    payload.fromPotId = debits[0]?.cash_bundle_id ?? null;
  }

  const input = buildRecordPayload(payload, debits);
  try {
    await recordPaymentMutation.mutateAsync(input);
    goBack();
  } catch {
    // toast from mutation
  }
};

watch(
  () => billLeafLabel.value,
  (label) => {
    const slug = tenantSlug.value;
    const prefix = slug ? `/${slug}` : '';
    setCustomBreadcrumbs([
      { label: 'Bills', to: `${prefix}/app/bills` },
      { label, to: billId.value != null ? billDetailRoute(billId.value, slug) : undefined },
      { label: 'Pay' },
    ]);
  },
  { immediate: true },
);

onMounted(() => {
  void refetchPayLegs();
});

const remainingDueAmount = computed(() =>
  Math.max(0, Math.round((paymentDueAmount.value - effectivePayAmount.value) * 100) / 100),
);

onUnmounted(clearCustomBreadcrumbs);
</script>

<style scoped>
.page-fixed-layout {
  height: calc(100vh - 55px);
  max-height: calc(100vh - 55px);
}

.bill-pay-page__body {
  min-height: 0;
}

.bill-pay-page__stack {
  padding-bottom: 16px;
}

.bill-pay-page__badge {
  padding: 4px 10px;
  border: 1px solid var(--tf-neutral-border, #e2e8f0);
  border-radius: 999px;
  background: var(--tf-neutral-canvas, #f8fafc);
}

.bill-pay-page__footer {
  position: sticky;
  bottom: 0;
  z-index: 2;
  background: var(--tf-neutral-surface, #fff);
  box-shadow: 0 -4px 12px rgba(15, 23, 42, 0.06);
}
</style>