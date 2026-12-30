<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <div v-if="profileLoading || (pageReady && bundlesLoading)" class="col flex flex-center">
      <q-spinner color="primary" size="32px" />
    </div>

    <div v-else-if="profileLoadError || bundlesLoadError" class="col flex flex-center column q-gutter-sm">
      <span class="text-negative">{{ profileLoadError || bundlesLoadError }}</span>
      <TfBtn variant="secondary" label="Go back" @click="goBack" />
    </div>

    <template v-else>
      <div class="profile-cash-page__toolbar row items-center justify-between q-mb-sm shrink-0">
        <div class="text-h6 text-weight-bold">Withdraw</div>
        <div class="row items-center q-gutter-sm">
          <TfBtn variant="secondary" label="Cancel" @click="goBack" />
          <TfBtn
            v-if="hasWithdrawableBalance"
            variant="primary"
            icon="ph ph-arrow-up-right"
            label="Withdraw"
            :loading="movementMutation.isPending.value"
            :disable="Boolean(submitDisabledReason)"
            data-test="profile-cash-withdraw-submit"
            @click="onSubmit"
          />
        </div>
      </div>

      <div class="col overflow-auto profile-cash-page__body">
        <div class="profile-cash-page__single column q-gutter-y-md">
          <q-card flat bordered class="q-pa-md profile-cash-page__target">
            <div class="text-caption text-weight-bold text-uppercase text-grey-7">
              Withdraw from profile
            </div>
            <div class="text-subtitle1 text-weight-bold q-mt-xs">{{ partyName }}</div>
            <div
              v-if="withdrawableBundles.length"
              class="row q-gutter-sm flex-wrap q-mt-sm"
              data-test="profile-cash-withdraw-balances"
            >
              <div
                v-for="bundle in withdrawableBundles"
                :key="bundle.bundleId"
                class="profile-cash-page__balance-chip column q-px-sm q-py-xs"
              >
                <span class="text-caption text-grey-7">
                  {{ bundle.locationName || bundle.locationCode || 'Location' }}
                </span>
                <span class="text-body2 text-weight-medium tf-num">
                  {{ bundle.currencyCode }} {{ formatAmountBdt(bundle.amount) }}
                </span>
              </div>
            </div>
          </q-card>

          <q-card
            v-if="!hasWithdrawableBalance"
            flat
            bordered
            class="q-pa-md profile-cash-page__details"
            data-test="profile-cash-withdraw-empty"
          >
            <TfEmptyState
              icon="ph ph-wallet"
              title="No money available to withdraw"
              :message="`${partyName} does not have any available balance in this account yet.`"
            >
              <div class="row items-center justify-center q-gutter-sm q-mt-sm">
                <TfBtn
                  variant="primary"
                  size="md"
                  icon="ph ph-arrow-down"
                  label="Deposit money"
                  data-test="profile-cash-withdraw-empty-deposit"
                  @click="onGoToDeposit"
                />
                <TfBtn
                  variant="secondary"
                  size="md"
                  label="Go back"
                  @click="goBack"
                />
              </div>
            </TfEmptyState>
          </q-card>

          <template v-else>
            <ProfileCashMovementLegPicker
              v-model:currency-code="profileLegCurrency"
              v-model:amount="amount"
              v-model:location-point-id="profileLegLocationPointId"
              v-model:bundle-id="profileLegBundleId"
              v-model:books-rate="profileLegBooksRate"
              v-model:deposit-requires-bundle-pick="profileLegDepositRequiresBundlePick"
              :books-tenant-id="booksTenantId"
              :operating-tenant-id="operatingTenantId"
              :profile-id="profileId"
              kind="withdrawal"
              :enabled="pageReady"
            />

            <q-card flat bordered class="q-pa-md column q-gutter-y-md profile-cash-page__details">
              <div class="row q-col-gutter-md">
                <div class="col-12 col-sm-6">
                  <BillDialogField label="Payment date">
                    <q-input
                      v-model="paymentDate"
                      outlined
                      dense
                      mask="####-##-##"
                      placeholder="YYYY-MM-DD"
                      hide-bottom-space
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
                <div class="col-12 col-sm-6">
                  <BillDialogField label="Method">
                    <q-select
                      v-model="methodCode"
                      :options="resolvedMethodOptions"
                      emit-value
                      map-options
                      outlined
                      dense
                      hide-bottom-space
                    />
                  </BillDialogField>
                </div>
              </div>
              <div v-if="submitDisabledReason && submitAttempted" class="text-caption text-negative">
                {{ submitDisabledReason }}
              </div>
            </q-card>
          </template>
        </div>
      </div>
    </template>
  </q-page>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import { formatAmountBdt } from 'src/utils/currency';
import BillDialogField from '../components/BillDialogField.vue';
import ProfileCashMovementLegPicker from 'src/modules/people/components/ProfileCashMovementLegPicker.vue';
import { useProfileCashMovementNav } from 'src/modules/people/composables/useProfileCashMovementNav';
import { useProfileCashMovementPage } from 'src/modules/people/composables/useProfileCashMovementPage';
import { useProfileCashWithdrawPageForm } from '../composables/useProfileCashWithdrawPageForm';

const { goToCashMovement } = useProfileCashMovementNav();

const {
  operatingTenantId,
  booksTenantId,
  routeEntityType,
  entityId,
  profileId,
  profileLoading,
  profileLoadError,
  partyName,
  pageReady,
  returnPath,
  goBack,
  movementMutation,
  submitMovement,
} = useProfileCashMovementPage('withdrawal');

const profileIdRef = computed(() => profileId.value);
const booksTenantIdRef = computed(() => booksTenantId.value);

const {
  bundlesLoading,
  bundlesLoadError,
  withdrawableBundles,
  hasWithdrawableBalance,
  resolvedMethodOptions,
  profileLegCurrency,
  profileLegLocationPointId,
  profileLegBundleId,
  profileLegBooksRate,
  profileLegDepositRequiresBundlePick,
  amount,
  paymentDate,
  methodCode,
  submitDisabledReason,
  buildSubmitPayload,
  submitAttempted,
} = useProfileCashWithdrawPageForm({
  pageReady,
  profileId: profileIdRef,
  booksTenantId: booksTenantIdRef,
});

const onGoToDeposit = () => {
  goToCashMovement({
    kind: 'deposit',
    entityType: routeEntityType.value,
    entityId: entityId.value,
    partyName: partyName.value,
    returnTo: returnPath.value,
  });
};

const onSubmit = () => {
  submitAttempted.value = true;
  if (submitDisabledReason.value) return;
  submitMovement(buildSubmitPayload());
};

</script>

<style scoped>
.page-fixed-layout {
  height: calc(100vh - 55px);
}
.profile-cash-page__single {
  max-width: 720px;
  margin: 0 auto;
}
.profile-cash-page__target,
.profile-cash-page__details {
  background: var(--tf-neutral-surface, #fff);
  border-color: var(--tf-neutral-border, #e7e1d8);
}
.profile-cash-page__balance-chip {
  min-width: 6.5rem;
  border: 1px solid var(--tf-neutral-border, #e7e1d8);
  border-radius: 8px;
  background: var(--tf-neutral-canvas, #f7f4ef);
}
</style>