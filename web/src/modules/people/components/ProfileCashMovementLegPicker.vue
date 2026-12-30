<template>
  <div
    class="profile-cash-leg-picker"
    :class="compactToolbar ? 'profile-cash-leg-picker--toolbar' : 'column q-gutter-y-md'"
  >
    <div
      v-if="compactToolbar"
      class="profile-cash-leg-picker__toolbar"
    >
      <div class="profile-cash-leg-picker__toolbar-col profile-cash-leg-picker__toolbar-col--location">
        <BillDialogField :label="locationLabel">
          <q-select
            v-model="locationPointIdModel"
            outlined
            dense
            emit-value
            map-options
            :clearable="kind !== 'deposit'"
            :options="locationSelectOptions"
            :display-value="locationPointDisplayValue"
            :loading="legData.loading.value"
            hide-bottom-space
            data-test="profile-cash-location"
          />
        </BillDialogField>
      </div>
      <div class="profile-cash-leg-picker__toolbar-col profile-cash-leg-picker__toolbar-col--currency">
        <BillDialogField label="Currency">
          <q-select
            v-model="currencyModel"
            outlined
            dense
            emit-value
            map-options
            :options="legData.currencyOptions.value"
            :loading="legData.loading.value"
            :disable="lockCurrency"
            hide-bottom-space
            data-test="profile-cash-currency"
          />
        </BillDialogField>
      </div>
      <div class="profile-cash-leg-picker__toolbar-col profile-cash-leg-picker__toolbar-col--date">
        <slot name="toolbar-trailing" />
      </div>
    </div>

    <template v-else>
      <BillDialogField label="Currency">
        <q-select
          v-model="currencyModel"
          outlined
          dense
          emit-value
          map-options
          :options="legData.currencyOptions.value"
          :loading="legData.loading.value"
          :disable="lockCurrency"
          hide-bottom-space
          data-test="profile-cash-currency"
        />
      </BillDialogField>

      <MoneyPayDialogAmountBlock
        v-if="!hideAmount"
        :amount="amountModel"
        :currency-code="currencyModel"
        :max-amount="withdrawAmountMax"
        :max-error-message="withdrawAmountMaxError"
        :show-error="amountShowError"
        @update:amount="(v) => (amountModel = v)"
        @blur="amountTouched = true"
      />

      <BillDialogField :label="locationLabel">
        <q-select
          v-model="locationPointIdModel"
          outlined
          dense
          emit-value
          map-options
          :clearable="kind !== 'deposit'"
          :options="locationSelectOptions"
          :display-value="locationPointDisplayValue"
          :loading="legData.loading.value"
          hide-bottom-space
          data-test="profile-cash-location"
        />
      </BillDialogField>
    </template>

    <BillDialogField
      v-if="showFxBooksRateField"
      label="Books rate (BDT per 1 unit)"
    >
      <q-input
        v-model.number="booksRateModel"
        outlined
        dense
        type="number"
        step="0.000001"
        :min="0"
        hide-bottom-space
        hint="A new bundle opens at this rate when you post."
        data-test="profile-cash-books-rate"
      />
    </BillDialogField>

    <div
      v-if="depositBdtAutoHint"
      class="text-caption text-grey-7"
    >
      A BDT bundle will be created when you post.
    </div>

    <div
      v-if="depositFxAutoHint"
      class="text-caption text-grey-7"
    >
      A new {{ currencyModel }} bundle opens at your books rate when you post.
    </div>

    <div
      v-if="showWithdrawNoBundleHint"
      class="text-caption text-negative"
      data-test="profile-cash-withdraw-no-balance"
    >
      No available {{ currencyModel }} balance at this location.
    </div>

    <div
      v-if="showBundleSection && locationPointIdModel != null"
      class="profile-cash-leg-picker__bundles"
      :class="{ 'q-mt-sm': compactToolbar }"
    >
      <div
        v-if="showBundlePickerHeader"
        class="row items-center justify-between q-mb-sm"
      >
        <span class="text-caption text-weight-bold text-uppercase text-grey-7">Bundle</span>
        <TfBtn
          v-if="showBdtCreateBundle"
          variant="link"
          size="sm"
          icon="ph ph-plus"
          label="Create bundle"
          :disable="legData.loading.value"
          @click="openBundleDialog"
        />
      </div>

      <div v-if="legData.loading.value" class="row justify-center q-py-md">
        <q-spinner color="primary" size="24px" />
      </div>
      <div
        v-else-if="!filteredBundles.length && kind === 'deposit'"
        class="text-caption text-grey-7 q-py-sm"
      >
        No {{ currencyModel }} bundle at this location yet.
      </div>
      <div v-else class="row q-gutter-sm flex-wrap">
        <button
          v-for="bundle in filteredBundles"
          :key="bundle.bundleId"
          type="button"
          class="profile-cash-leg-picker__bundle"
          :class="{ 'profile-cash-leg-picker__bundle--selected': bundleIdModel === bundle.bundleId }"
          @click="bundleIdModel = bundle.bundleId"
        >
          <span class="text-caption text-weight-bold text-grey-8">
            {{ bundle.locationName || bundle.locationCode }} · {{ bundle.currencyCode }}
          </span>
          <span class="text-body2 text-weight-medium text-grey-9 q-mt-xs">
            Balance: {{ formatAmountBdt(bundle.amount) }}
          </span>
          <span
            v-if="showBooksRate(bundle)"
            class="text-caption text-grey-7 q-mt-xs"
          >
            @ {{ bundle.booksRate }}
          </span>
        </button>
      </div>
    </div>

    <div v-if="legData.loadError.value" class="text-negative text-caption">
      {{ legData.loadError.value }}
    </div>

    <ProfileCashbookBundleCreateDialog
      v-if="kind === 'deposit' && allowCreateBundle"
      v-model="bundleDialogOpen"
      :books-tenant-id="booksTenantId"
      :operating-tenant-id="operatingTenantId"
      :profile-id="profileId"
      :point="legData.pointById(locationPointIdModel)"
      :initial-currency="currencyModel"
      :lock-currency="true"
      :bundles-at-point="bundlesAtSelectedPoint"
      @created="onBundleCreated"
    />
  </div>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import BillDialogField from 'src/modules/finance/submodules/bills_pays/components/BillDialogField.vue';
import MoneyPayDialogAmountBlock from 'src/modules/finance/submodules/bills_pays/components/MoneyPayDialogAmountBlock.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { formatAmountBdt } from 'src/utils/currency';
import { useBooksExchangeRateQuery } from 'src/modules/finance/submodules/bills_pays/composables/useBooksExchangeRateQuery';
import { useProfileCashMovementLegData } from '../composables/useProfileCashMovementLegData';
import ProfileCashbookBundleCreateDialog from './ProfileCashbookBundleCreateDialog.vue';
import type { MoneyPayKind } from 'src/modules/finance/submodules/bills_pays/types/moneyPayDialog';
import type { ProfileCashbookBundleRow } from '../types/profileCashbookBundle';

const props = withDefaults(
  defineProps<{
    booksTenantId: number;
    operatingTenantId: number;
    profileId: number | null;
    kind: MoneyPayKind;
    enabled: boolean;
    amountShowError?: boolean;
    lockCurrency?: boolean;
    /** Label for pre-selected location before profile points load. */
    prefillLocationLabel?: string | null;
    /** Multi-line profile deposit: amount lives on each line, not the leg picker. */
    hideAmount?: boolean;
    /** Location, currency, and trailing slot on one row (multi-line deposit). */
    compactToolbar?: boolean;
    /** Hide the bundle picker when 0 or 1 BDT bundle exists at the location. */
    hideSingleBundle?: boolean;
    /** Show "+ Create bundle" and bundle creation dialog for deposits. */
    allowCreateBundle?: boolean;
  }>(),
  {
    hideSingleBundle: false,
    allowCreateBundle: true,
  },
);

const currencyModel = defineModel<string>('currencyCode', { default: 'BDT' });
const amountModel = defineModel<number | null>('amount', { default: null });
const locationPointIdModel = defineModel<number | null>('locationPointId', { default: null });
const bundleIdModel = defineModel<number | null>('bundleId', { default: null });
const booksRateModel = defineModel<number | null>('booksRate', { default: null });
const depositRequiresBundlePickModel = defineModel<boolean>('depositRequiresBundlePick', {
  default: false,
});

const amountTouched = ref(false);
const bundleDialogOpen = ref(false);

const enabledRef = computed(() => props.enabled && props.profileId != null);
const profileIdRef = computed(() => props.profileId);
const booksTenantIdRef = computed(() => props.booksTenantId);

const legData = useProfileCashMovementLegData(booksTenantIdRef, profileIdRef, enabledRef);

const isBdt = computed(() => currencyModel.value.trim().toUpperCase() === 'BDT');

const mainLocationPointId = computed(() => {
  const list = legData.points.value;
  const byCode = list.find((p) => p.code?.trim().toLowerCase() === 'main');
  if (byCode) return byCode.id;
  const byName = list.find((p) => p.name?.trim().toLowerCase() === 'main');
  return byName?.id ?? null;
});

const defaultLocationPointId = computed(() => {
  const ccy = currencyModel.value.trim().toUpperCase() || 'BDT';
  const list = legData.points.value;
  const matching = list.filter(
    (p) =>
      p.default_currency_code?.trim().toUpperCase() === ccy
      && p.code?.trim().toLowerCase() !== 'courier_bdt',
  );
  if (matching.length) {
    const mainMatch = matching.find((p) => p.code?.trim().toLowerCase() === 'main');
    return (mainMatch ?? matching[0]).id;
  }
  return mainLocationPointId.value;
});

const locationLabel = computed(() =>
  props.kind === 'deposit' ? 'Deposit to location' : 'Withdraw from location',
);

function resolveLocationPointLabel(pointId: number): string | null {
  const fromOptions = legData.locationOptions.value.find((o) => o.value === pointId);
  if (fromOptions?.label) return fromOptions.label;
  const point = legData.pointById(pointId);
  if (point) {
    return point.name?.trim() || point.code?.trim() || null;
  }
  const prefill = props.prefillLocationLabel?.trim();
  if (prefill && locationPointIdModel.value === pointId) return prefill;
  return null;
}

const locationSelectOptions = computed(() => {
  const opts = [...legData.locationOptions.value];
  const id = locationPointIdModel.value;
  if (id == null) return opts;
  if (opts.some((o) => o.value === id)) return opts;
  const label = resolveLocationPointLabel(id);
  if (!label) return opts;
  return [...opts, { label, value: id }].sort((a, b) => a.label.localeCompare(b.label));
});

const locationPointDisplayValue = computed(() => {
  const id = locationPointIdModel.value;
  if (id == null) return undefined;
  const label = resolveLocationPointLabel(id);
  if (label) return label;
  return legData.loading.value ? '' : undefined;
});

const filteredBundles = computed(() => {
  const list = legData.bundlesForPointAndCurrency(locationPointIdModel.value, currencyModel.value);
  if (props.kind === 'withdrawal') {
    return list.filter((b) => b.amount > 0.009);
  }
  return list;
});

const selectedWithdrawBundle = computed(() => {
  if (props.kind !== 'withdrawal') return null;
  const id = bundleIdModel.value;
  if (id == null) return null;
  return filteredBundles.value.find((b) => b.bundleId === id) ?? null;
});

const withdrawAmountMax = computed(() =>
  selectedWithdrawBundle.value ? selectedWithdrawBundle.value.amount : null,
);

const withdrawAmountMaxError = computed(() => {
  const b = selectedWithdrawBundle.value;
  if (!b) return null;
  return `Cannot withdraw more than available balance (${formatAmountBdt(b.amount)} ${b.currencyCode}).`;
});

const showBundleSection = computed(() => {
  if (props.kind === 'withdrawal') {
    return filteredBundles.value.length >= 1;
  }
  if (props.kind === 'deposit') {
    const minCount = props.hideSingleBundle ? 2 : 1;
    return isBdt.value && filteredBundles.value.length >= minCount;
  }
  return false;
});

const showWithdrawNoBundleHint = computed(
  () =>
    props.kind === 'withdrawal'
    && locationPointIdModel.value != null
    && !legData.loading.value
    && filteredBundles.value.length === 0,
);

const showBundlePickerHeader = computed(() => {
  if (props.kind !== 'deposit' || locationPointIdModel.value == null) return false;
  if (props.hideSingleBundle && isBdt.value && filteredBundles.value.length <= 1) return false;
  return props.allowCreateBundle || filteredBundles.value.length > 1;
});

const showBdtCreateBundle = computed(
  () =>
    props.kind === 'deposit'
    && props.allowCreateBundle
    && isBdt.value
    && locationPointIdModel.value != null
    && filteredBundles.value.length > 0,
);

const showFxBooksRateField = computed(
  () =>
    props.kind === 'deposit'
    && !isBdt.value
    && locationPointIdModel.value != null,
);

const depositFxAutoHint = computed(
  () =>
    props.kind === 'deposit'
    && !isBdt.value
    && locationPointIdModel.value != null,
);

const depositBdtAutoHint = computed(
  () =>
    props.kind === 'deposit'
    && isBdt.value
    && locationPointIdModel.value != null
    && filteredBundles.value.length === 0,
);

const booksRateQueryEnabled = computed(
  () => props.enabled && !isBdt.value && props.kind === 'deposit',
);
const booksRateQuery = useBooksExchangeRateQuery(
  booksTenantIdRef,
  currencyModel,
  booksRateQueryEnabled,
);

const bundlesAtSelectedPoint = computed(() => {
  const pointId = locationPointIdModel.value;
  if (pointId == null) return [];
  const point = legData.pointById(pointId);
  if (!point) return [];
  const codes = new Set<string>();
  for (const b of legData.bundles.value) {
    if (
      (b.deskPointId != null && b.deskPointId === point.id)
      || (point.code?.trim() && b.locationCode.toLowerCase() === point.code.trim().toLowerCase())
    ) {
      codes.add(b.currencyCode);
    }
  }
  return [...codes].map((currencyCode) => ({ currencyCode }));
});

const showBooksRate = (bundle: ProfileCashbookBundleRow) =>
  bundle.currencyCode !== 'BDT' || Math.abs(bundle.booksRate - 1) > 0.000001;

watch(
  [() => props.kind, currencyModel, filteredBundles],
  () => {
    depositRequiresBundlePickModel.value =
      props.kind === 'deposit'
      && isBdt.value
      && filteredBundles.value.length > 0;
  },
  { immediate: true },
);

watch(currencyModel, (ccy) => {
  locationPointIdModel.value =
    props.kind === 'deposit' ? defaultLocationPointId.value : null;
  bundleIdModel.value = null;
  if (ccy.trim().toUpperCase() === 'BDT') {
    booksRateModel.value = 1;
  } else {
    booksRateModel.value = null;
  }
});

watch(
  [() => props.enabled, () => props.kind, defaultLocationPointId],
  ([open, kind, defaultId]) => {
    if (open && kind === 'deposit' && locationPointIdModel.value == null && defaultId != null) {
      locationPointIdModel.value = defaultId;
    }
  },
  { immediate: true },
);

watch(
  [() => props.kind, isBdt, filteredBundles],
  ([kind, bdt, list]) => {
    if (bundleIdModel.value != null && !list.some((b) => b.bundleId === bundleIdModel.value)) {
      bundleIdModel.value = null;
    }
    if (kind === 'deposit' && bdt && list.length >= 1 && bundleIdModel.value == null) {
      bundleIdModel.value = list[0].bundleId;
    } else if (kind === 'withdrawal') {
      if (list.length === 1) {
        bundleIdModel.value = list[0].bundleId;
      } else if (
        bundleIdModel.value != null
        && !list.some((b) => b.bundleId === bundleIdModel.value)
      ) {
        bundleIdModel.value = null;
      }
    }
  },
  { immediate: true },
);

watch(
  () => props.enabled,
  (open) => {
    if (open) {
      amountTouched.value = false;
      if (!currencyModel.value) currencyModel.value = 'BDT';
    }
  },
);

watch(
  () => booksRateQuery.data.value,
  (rate) => {
    if (
      !isBdt.value
      && rate != null
      && rate > 0
      && props.kind === 'deposit'
    ) {
      booksRateModel.value = rate;
    }
  },
);

watch(bundleIdModel, (id) => {
  if (id == null) return;
  const bundle = filteredBundles.value.find((b) => b.bundleId === id);
  if (bundle != null && bundle.booksRate > 0) {
    booksRateModel.value = bundle.booksRate;
  }
});



const openBundleDialog = () => {
  if (locationPointIdModel.value == null) return;
  bundleDialogOpen.value = true;
};

const onBundleCreated = async (payload: { bundleId: number | null }) => {
  await legData.refetch();
  if (payload.bundleId != null) {
    bundleIdModel.value = payload.bundleId;
  }
};

defineExpose({ refetch: legData.refetch });
</script>

<style scoped lang="scss">
.profile-cash-leg-picker--toolbar {
  width: 100%;
}

.profile-cash-leg-picker__toolbar {
  display: grid;
  grid-template-columns: minmax(12rem, 18rem) minmax(7.5rem, 9.5rem) minmax(10.5rem, 13rem);
  gap: 12px;
  align-items: end;
  width: 100%;
}

@media (max-width: 599px) {
  .profile-cash-leg-picker__toolbar {
    grid-template-columns: 1fr;
  }
}

.profile-cash-leg-picker__toolbar-col--date :deep(.q-field) {
  min-width: 0;
}

.profile-cash-leg-picker__toolbar-col--date :deep(.q-field__native) {
  min-width: 6.5rem;
}

.profile-cash-leg-picker__bundle {
  display: flex;
  flex-direction: column;
  min-width: 9rem;
  padding: 8px 12px;
  text-align: left;
  border: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.1));
  border-radius: 8px;
  background: #fff;
  cursor: pointer;

  &--selected {
    border-color: var(--tf-primary, #1976d2);
    box-shadow: 0 0 0 1px var(--tf-primary, #1976d2);
  }
}
</style>
