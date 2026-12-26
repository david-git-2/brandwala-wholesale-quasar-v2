<template>
  <AppResizableOverlayPanel
    v-if="!embedded"
    v-model="open"
    storage-key="people.cash-locations-drawer-width"
    :default-width="520"
    :min-width="400"
    :max-width="720"
    aria-label="Cash locations"
  >
    <div class="cash-locations-drawer column no-wrap full-height">
      <div class="cash-locations-drawer__header row items-center no-wrap q-pa-md shrink-0">
        <div class="col min-width-0">
          <div class="text-overline text-primary">Locations</div>
          <div v-if="partyName" class="text-subtitle1 text-weight-bold text-grey-9 ellipsis">
            {{ partyName }}
          </div>
        </div>
        <q-btn
          flat
          round
          dense
          icon="ph ph-x"
          color="grey-7"
          aria-label="Close"
          class="shrink-0"
          @click="open = false"
        />
      </div>

      <q-separator />

      <ProfileCashLocationsPanelBody
        :loading="loading"
        :load-error="loadError"
        :points="points"
        :deleting-point-id="deletingPointId"
        :deleting-bundle-id="deletingBundleId"
        :bundles-for-point="bundlesForPoint"
        :can-delete-point="canDeletePoint"
        @add-location="openAddDialog"
        @add-bundle="openBundleDialog"
        @edit-point="openEditDialog"
        @delete-point="confirmDeletePoint"
        @delete-bundle="confirmDeleteBundle"
      />
    </div>
  </AppResizableOverlayPanel>

  <ProfileCashLocationsPanelBody
    v-else
    embedded
    class="profile-cash-locations-embedded"
    :loading="loading"
    :load-error="loadError"
    :points="points"
    :deleting-point-id="deletingPointId"
    :deleting-bundle-id="deletingBundleId"
    :bundles-for-point="bundlesForPoint"
    :can-delete-point="canDeletePoint"
    @add-location="openAddDialog"
    @add-bundle="openBundleDialog"
    @edit-point="openEditDialog"
    @delete-point="confirmDeletePoint"
    @delete-bundle="confirmDeleteBundle"
  />

  <q-dialog v-model="formDialogOpen" persistent>
    <q-card class="profile-cash-location-form-dialog">
      <q-card-section class="row items-center q-pb-none">
        <div class="text-subtitle1 text-weight-bold">
          {{ formMode === 'add' ? 'Add location' : 'Edit location' }}
        </div>
        <q-space />
        <q-btn
          flat
          round
          dense
          icon="ph ph-x"
          aria-label="Close"
          :disable="formSaving"
          @click="() => closeFormDialog()"
        />
      </q-card-section>
      <q-card-section class="column q-gutter-y-sm">
        <q-input
          ref="nameInputRef"
          v-model="formName"
          outlined
          dense
          label="Location name"
          autofocus
          :disable="formSaving"
          @keyup.enter="submitForm"
        />
        <q-select
          v-model="formDefaultCurrency"
          :options="legData.currencyOptions.value"
          emit-value
          map-options
          outlined
          dense
          clearable
          hide-bottom-space
          label="Default bill currency (optional)"
          :disable="formSaving"
          data-test="cash-location-default-currency"
        />
      </q-card-section>
      <q-card-actions align="right" class="q-px-md q-pb-md">
        <TfBtn variant="tertiary" label="Cancel" :disable="formSaving" @click="closeFormDialog" />
        <TfBtn
          variant="primary"
          :label="formMode === 'add' ? 'Add' : 'Save'"
          :loading="formSaving"
          :disable="!formName.trim()"
          @click="submitForm"
        />
      </q-card-actions>
    </q-card>
  </q-dialog>

  <ProfileCashbookBundleCreateDialog
    v-model="bundleDialogOpen"
    :books-tenant-id="booksTenantId"
    :operating-tenant-id="operatingTenantId"
    :profile-id="profileId"
    :point="bundlePoint"
    :bundles-at-point="bundlePoint ? bundlesForPoint(bundlePoint).map((b) => ({ currencyCode: b.currencyCode })) : []"
    @created="onBundleCreated"
  />
</template>

<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue';
import type { QInput } from 'quasar';
import { useMutation, useQueryClient } from '@tanstack/vue-query';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import ProfileCashLocationsPanelBody from './ProfileCashLocationsPanelBody.vue';
import ProfileCashbookBundleCreateDialog from './ProfileCashbookBundleCreateDialog.vue';
import type { CashbookPointRow } from 'src/modules/finance/submodules/bills_pays/repositories/cashbookRepository';
import { moneyKernelRepository } from 'src/modules/finance/submodules/bills_pays/repositories/moneyKernelRepository';
import { createPayIdempotencyKey } from 'src/modules/finance/submodules/bills_pays/repositories/paysRepository';
import { cashbookQueryKeys } from 'src/modules/finance/submodules/bills_pays/services/cashbookQueryKeys';
import {
  requestConfirmation,
  showErrorNotification,
  showSuccessNotification,
} from 'src/utils/appFeedback';
import { useProfileCashMovementLegData } from '../composables/useProfileCashMovementLegData';
import type { ProfileCashbookBundleRow } from '../types/profileCashbookBundle';

const props = withDefaults(
  defineProps<{
    booksTenantId: number;
    operatingTenantId: number;
    profileId: number | null;
    partyName?: string;
    embedded?: boolean;
    active?: boolean;
  }>(),
  { embedded: false, active: false },
);

const open = defineModel<boolean>({ default: false });

const queryClient = useQueryClient();
const formName = ref('');
const formDefaultCurrency = ref<string | null>(null);
const formDialogOpen = ref(false);
const formMode = ref<'add' | 'edit'>('add');
const editingPoint = ref<CashbookPointRow | null>(null);
const nameInputRef = ref<QInput | null>(null);
const deletingPointId = ref<number | null>(null);
const deletingBundleId = ref<number | null>(null);
const bundleDialogOpen = ref(false);
const bundlePoint = ref<CashbookPointRow | null>(null);

const panelActive = computed(() => (props.embedded ? props.active : open.value));
const enabled = computed(() => panelActive.value && props.profileId != null);
const profileIdRef = computed(() => props.profileId);
const booksTenantIdRef = computed(() => props.booksTenantId);

const legData = useProfileCashMovementLegData(booksTenantIdRef, profileIdRef, enabled);

const points = computed(() => {
  const list = legData.points.value;
  return [...list].sort((a, b) => a.name.localeCompare(b.name));
});

const bundlesForPoint = (point: CashbookPointRow) => {
  const code = point.code?.trim().toLowerCase() ?? '';
  return legData.bundles.value.filter((bundle) => {
    if (bundle.cashLocationId === point.id) return true;
    return code.length > 0 && bundle.locationCode.toLowerCase() === code;
  });
};

const canDeletePoint = (point: CashbookPointRow) =>
  point.code?.trim().toLowerCase() !== 'main' && bundlesForPoint(point).length === 0;

const loading = computed(() => legData.loading.value);

const loadError = computed(() => legData.loadError.value);

const invalidateAll = async () => {
  await legData.refetch();
  await queryClient.invalidateQueries({ queryKey: cashbookQueryKeys.root });
};

const addMutation = useMutation({
  mutationFn: async ({
    name,
    defaultCurrencyCode,
  }: {
    name: string;
    defaultCurrencyCode: string | null;
  }) => {
    const profileId = props.profileId;
    if (profileId == null || props.booksTenantId <= 0) {
      throw new Error('Cashbook not ready.');
    }
    await moneyKernelRepository.createCashLocation({
      tenantId: props.booksTenantId,
      profileId,
      name: name.trim(),
      defaultCurrencyCode,
    });
  },
  onSuccess: async () => {
    showSuccessNotification('Location added.');
    closeFormDialog(true);
    await invalidateAll();
  },
  onError: (error: unknown) => {
    showErrorNotification(error instanceof Error ? error.message : 'Could not add location.');
  },
});

const editMutation = useMutation({
  mutationFn: async ({
    pointId,
    name,
    defaultCurrencyCode,
  }: {
    pointId: number;
    name: string;
    defaultCurrencyCode: string | null;
  }) => {
    if (props.booksTenantId <= 0) throw new Error('Cashbook not ready.');
    await moneyKernelRepository.updateCashLocation({
      tenantId: props.booksTenantId,
      locationId: pointId,
      name: name.trim(),
      defaultCurrencyCode,
    });
  },
  onSuccess: async () => {
    showSuccessNotification('Location updated.');
    closeFormDialog(true);
    await invalidateAll();
  },
  onError: (error: unknown) => {
    showErrorNotification(error instanceof Error ? error.message : 'Could not update location.');
  },
});

const formSaving = computed(
  () => addMutation.isPending.value || editMutation.isPending.value,
);

const openAddDialog = () => {
  formMode.value = 'add';
  editingPoint.value = null;
  formName.value = '';
  formDefaultCurrency.value = null;
  formDialogOpen.value = true;
  void nextTick(() => nameInputRef.value?.focus());
};

const openEditDialog = (point: CashbookPointRow) => {
  formMode.value = 'edit';
  editingPoint.value = point;
  formName.value = point.name;
  formDefaultCurrency.value = point.default_currency_code ?? null;
  formDialogOpen.value = true;
  void nextTick(() => nameInputRef.value?.focus());
};

const closeFormDialog = (force?: boolean) => {
  if (force !== true && formSaving.value) return;
  formDialogOpen.value = false;
  formName.value = '';
  formDefaultCurrency.value = null;
  editingPoint.value = null;
};

const submitForm = () => {
  const name = formName.value.trim();
  if (!name || formSaving.value) return;
  const defaultCurrencyCode = formDefaultCurrency.value?.trim().toUpperCase() || null;
  if (formMode.value === 'add') {
    void addMutation.mutateAsync({ name, defaultCurrencyCode });
    return;
  }
  const point = editingPoint.value;
  if (!point) return;
  void editMutation.mutateAsync({ pointId: point.id, name, defaultCurrencyCode });
};

const confirmDeleteBundle = async (bundle: ProfileCashbookBundleRow) => {
  const profileId = props.profileId;
  if (profileId == null) return;
  const balanceLabel = bundle.amount > 0 ? ' Remaining cash will be withdrawn.' : '';
  const ok = await requestConfirmation(
    `This closes the bundle and removes it from this location.${balanceLabel}`,
    `Remove ${bundle.currencyCode} bundle?`,
    'Remove',
  );
  if (!ok) return;
  deletingBundleId.value = bundle.bundleId;
  try {
    await moneyKernelRepository.closeCashBundle({
      tenantId: props.booksTenantId,
      profileId,
      bundleId: bundle.bundleId,
      meta: { source: 'people_close_bundle' },
      idempotencyKey: createPayIdempotencyKey(),
    });
    showSuccessNotification(
      bundle.amount > 0 ? 'Bundle withdrawn and removed.' : 'Bundle removed.',
    );
    await invalidateAll();
  } catch (error: unknown) {
    showErrorNotification(error instanceof Error ? error.message : 'Could not remove bundle.');
  } finally {
    deletingBundleId.value = null;
  }
};

const confirmDeletePoint = async (point: CashbookPointRow) => {
  if (!canDeletePoint(point)) {
    showErrorNotification('Remove all bundles before deleting this location.');
    return;
  }
  const ok = await requestConfirmation(
    'This cannot be undone.',
    `Delete “${point.name}”?`,
    'Delete',
  );
  if (!ok) return;
  deletingPointId.value = point.id;
  try {
    await moneyKernelRepository.deleteCashLocation({
      tenantId: props.booksTenantId,
      locationId: point.id,
    });
    showSuccessNotification('Location deleted.');
    await invalidateAll();
  } catch (error: unknown) {
    showErrorNotification(error instanceof Error ? error.message : 'Could not delete location.');
  } finally {
    deletingPointId.value = null;
  }
};

const openBundleDialog = (point: CashbookPointRow) => {
  bundlePoint.value = point;
  bundleDialogOpen.value = true;
};

const onBundleCreated = async () => {
  bundlePoint.value = null;
  await invalidateAll();
};

watch(open, (isOpen) => {
  if (!isOpen) {
    closeFormDialog();
    bundleDialogOpen.value = false;
    bundlePoint.value = null;
  }
});
</script>

<style scoped>
.cash-locations-drawer {
  background: #fff;
  min-height: 0;
}

.cash-locations-drawer__header {
  border-bottom: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.08));
}

.min-width-0 {
  min-width: 0;
}

.cash-location-card {
  border-radius: var(--tf-radius-md, 12px);
}

.cash-location-card--inactive {
  opacity: 0.72;
}

.profile-cash-location-form-dialog {
  width: min(400px, 92vw);
}
</style>
