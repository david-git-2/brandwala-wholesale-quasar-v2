<template>
  <q-page class="tf-page people-page page-fixed-layout q-pa-md column no-wrap overflow-hidden">
    <app-page-header title="People" subtitle="Parties and operating accounts." eyebrow="PEOPLE" />

    <TfDrawerSectionTabs v-model="activeTab" :tabs="sectionTabs" aria-label="People category" />

    <q-card flat bordered class="col column no-wrap overflow-hidden">
      <q-card-section v-if="activeTab === 'tenant'" class="col overflow-auto">
        <ProfileOperatingAccountPanel
          v-if="booksTenantId"
          :tenant-id="tenantId"
          :books-tenant-id="booksTenantId"
          entity-type="tenant"
          :entity-id="booksTenantId"
          :party-name="tenantName"
          :tenant-name="tenantName"
          :tenant-slug="tenantSlug"
          active
        />
      </q-card-section>

      <q-card-section
        v-else-if="activeTab === 'customer'"
        class="col column no-wrap q-pa-sm overflow-hidden"
      >
        <CustomerGroupListPanel :fill-height="false" />
      </q-card-section>

      <q-card-section v-else-if="activeTab === 'vendor'" class="col overflow-hidden column">
        <PeoplePartyListPanel
          ref="vendorPartyPanelRef"
          entity-type="vendor"
          entity-label="vendors"
          :editable="canAdministerCustomerGroup"
          @edit-party="onEditVendor"
        >
          <template #toolbar-end>
            <q-btn
              v-if="canAdministerCustomerGroup"
              unelevated
              no-caps
              color="primary"
              icon="ph ph-plus"
              label="Add Vendor"
              class="col-auto text-weight-medium"
              :ripple="false"
              @click="onClickAddVendor"
            />
          </template>
          <template #empty-action>
            <q-btn
              v-if="canAdministerCustomerGroup"
              unelevated
              no-caps
              color="primary"
              icon="ph ph-plus"
              label="Add Vendor"
              class="q-mt-md text-weight-medium"
              :ripple="false"
              @click="onClickAddVendor"
            />
          </template>
        </PeoplePartyListPanel>

        <AddVendorDialog
          v-model="openEditDialog"
          :initial-data="selectedVendor"
          :tenant-id="resolvedTenantId"
          :markets="markets"
          :check-code-availability="checkVendorCodeAvailability"
          @save="handleSaveVendor"
        />
      </q-card-section>

      <q-card-section v-else-if="activeTab === 'cargo'" class="col overflow-hidden column">
        <PeoplePartyListPanel
          ref="cargoPartyPanelRef"
          entity-type="cargo_company"
          entity-label="cargo companies"
          :editable="canEditCargoCompany"
          :deletable="canDeleteCargoCompany"
          @edit-party="onEditCargoCompany"
          @delete-party="onDeleteCargoCompany"
        >
          <template #toolbar-end>
            <q-btn
              v-if="canCreateCargoCompany"
              unelevated
              no-caps
              color="primary"
              icon="ph ph-plus"
              label="Add cargo company"
              class="col-auto text-weight-medium"
              :ripple="false"
              @click="onClickAddCargoCompany"
            />
          </template>
          <template #empty-action>
            <q-btn
              v-if="canCreateCargoCompany"
              unelevated
              no-caps
              color="primary"
              icon="ph ph-plus"
              label="Add cargo company"
              class="q-mt-md text-weight-medium"
              :ripple="false"
              @click="onClickAddCargoCompany"
            />
          </template>
        </PeoplePartyListPanel>

        <CargoCompanyFormDialog
          v-if="cargoTenantId"
          v-model="cargoDialogOpen"
          :initial-data="editingCargoCompany"
          :tenant-id="cargoTenantId"
          :saving="cargoCompanyStore.saving"
          :check-code-availability="checkCargoCodeAvailability"
          @save="handleSaveCargoCompany"
        />
      </q-card-section>

      <q-card-section v-else-if="activeTab === 'curia'" class="col overflow-hidden column">
        <PeoplePartyListPanel
          ref="curiaPartyPanelRef"
          entity-type="courier"
          entity-label="courier / curia"
          :editable="canAdministerCustomerGroup"
          :deletable="canAdministerCustomerGroup"
          @edit-party="onEditCourier"
          @delete-party="onDeleteCourier"
        >
          <template #toolbar-end>
            <q-btn
              v-if="canAdministerCustomerGroup"
              unelevated
              no-caps
              color="primary"
              icon="ph ph-plus"
              label="Add courier"
              class="col-auto text-weight-medium"
              :ripple="false"
              @click="onClickAddCourier"
            />
          </template>
          <template #empty-action>
            <q-btn
              v-if="canAdministerCustomerGroup"
              unelevated
              no-caps
              color="primary"
              icon="ph ph-plus"
              label="Add courier"
              class="q-mt-md text-weight-medium"
              :ripple="false"
              @click="onClickAddCourier"
            />
          </template>
        </PeoplePartyListPanel>

        <q-dialog v-model="courierDialogOpen" persistent>
          <q-card style="width: 420px; max-width: 90vw; border-radius: 12px">
            <q-card-section class="row items-center justify-between q-pb-sm">
              <div class="text-h6 text-weight-bold text-grey-9">
                {{ editingCourierId ? 'Edit courier' : 'Add courier' }}
              </div>
              <q-btn v-close-popup flat round dense icon="ph ph-x" color="grey-7" />
            </q-card-section>
            <q-separator />
            <q-card-section class="q-gutter-y-sm">
              <q-input v-model="courierForm.name" label="Name *" outlined dense hide-bottom-space />
              <q-input v-model="courierForm.code" label="Code *" outlined dense hide-bottom-space />
            </q-card-section>
            <q-separator />
            <q-card-actions align="right" class="q-pa-md">
              <q-btn v-close-popup flat label="Cancel" color="grey-7" no-caps />
              <q-btn
                color="primary"
                label="Save"
                :loading="courierSaving"
                no-caps
                unelevated
                @click="handleSaveCourier"
              />
            </q-card-actions>
          </q-card>
        </q-dialog>
      </q-card-section>

      <q-card-section v-else-if="activeTab === 'investor'" class="col overflow-hidden column">
        <PeoplePartyListPanel entity-type="investor" entity-label="investors" />
      </q-card-section>

      <q-card-section
        v-else-if="activeTab === 'end_customer'"
        class="col column no-wrap q-pa-sm overflow-hidden"
      >
        <RecipientListPanel :fill-height="false" />
      </q-card-section>
    </q-card>
  </q-page>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { storeToRefs } from 'pinia';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import AddVendorDialog from 'src/modules/people/submodules/vendor/components/AddVendorDialog.vue';
import { useVendorStore } from 'src/modules/people/submodules/vendor/stores/vendorStore';
import type { Vendor, VendorCreateInput, VendorUpdateInput } from 'src/modules/people/submodules/vendor/types';
import { useCanAdministerCustomerGroup } from 'src/modules/people/submodules/customer/composables/useCanAdministerCustomerGroup';
import CargoCompanyFormDialog from 'src/modules/procurement_stock/components/CargoCompanyFormDialog.vue';
import { cargoCompanyRepository } from 'src/modules/procurement_stock/repositories/cargoCompanyRepository';
import { useCargoCompanyStore } from 'src/modules/procurement_stock/stores/cargoCompanyStore';
import type { CargoCompany } from 'src/modules/procurement_stock/types/cargoCompany';
import { useModulePermissions } from 'src/modules/workspace/submodules/navigation/modulePermissions';
import { dropshipCourierService } from 'src/modules/shop_order/services/dropshipCourierService';
import {
  requestConfirmation,
  showErrorNotification,
  showSuccessNotification,
} from 'src/utils/appFeedback';
import type { PeoplePartyRow } from '../components/PeoplePartyListPanel.vue';
import AppPageHeader from 'src/components/ui/AppPageHeader.vue';
import TfDrawerSectionTabs, {
  type TfDrawerSectionTab,
} from 'src/components/ui/TfDrawerSectionTabs.vue';
import CustomerGroupListPanel from 'src/modules/people/submodules/customer/components/CustomerGroupListPanel.vue';
import ProfileOperatingAccountPanel from 'src/modules/finance/submodules/bills_pays/components/ProfileOperatingAccountPanel.vue';
import PeoplePartyListPanel from '../components/PeoplePartyListPanel.vue';
import RecipientListPanel from 'src/modules/people/submodules/customer/components/RecipientListPanel.vue';

const PEOPLE_TABS = ['tenant', 'customer', 'curia', 'cargo', 'vendor', 'investor', 'end_customer'] as const;
type PeopleTab = (typeof PEOPLE_TABS)[number];

const isPeopleTab = (value: unknown): value is PeopleTab =>
  typeof value === 'string' && (PEOPLE_TABS as readonly string[]).includes(value);

const authStore = useAuthStore();
const vendorStore = useVendorStore();
const cargoCompanyStore = useCargoCompanyStore();
const { markets } = storeToRefs(vendorStore);
const { hasModuleAccess } = useModulePermissions();
const canAdministerCustomerGroup = useCanAdministerCustomerGroup();
const canCreateCargoCompany = computed(() => hasModuleAccess('cargo_company', 'create'));
const canEditCargoCompany = computed(() => hasModuleAccess('cargo_company', 'edit'));
const canDeleteCargoCompany = computed(() => hasModuleAccess('cargo_company', 'delete'));
const route = useRoute();
const router = useRouter();
const activeTab = ref<PeopleTab>('tenant');
const vendorPartyPanelRef = ref<InstanceType<typeof PeoplePartyListPanel> | null>(null);
const cargoPartyPanelRef = ref<InstanceType<typeof PeoplePartyListPanel> | null>(null);
const curiaPartyPanelRef = ref<InstanceType<typeof PeoplePartyListPanel> | null>(null);
const openEditDialog = ref(false);
const selectedVendor = ref<Vendor | null>(null);
const cargoDialogOpen = ref(false);
const editingCargoCompany = ref<CargoCompany | null>(null);
const courierDialogOpen = ref(false);
const courierSaving = ref(false);
const editingCourierId = ref<string | null>(null);
const courierForm = reactive({ name: '', code: '' });

const resolvedTenantId = computed(() =>
  authStore.scope === 'platform' ? null : authStore.tenantId,
);
const cargoTenantId = computed(() => authStore.selectedTenant?.parent_id ?? authStore.tenantId);

const tenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const booksTenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const tenantName = computed(() => authStore.selectedTenant?.name ?? 'Company');
const tenantSlug = computed(() =>
  typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined,
);

const tabQueryValue = (tab: PeopleTab): string | undefined => (tab === 'tenant' ? undefined : tab);

const syncTabFromQuery = () => {
  const raw = route.query.tab;
  const next = typeof raw === 'string' && isPeopleTab(raw) ? raw : 'tenant';
  if (activeTab.value !== next) {
    activeTab.value = next;
  }
};

watch(() => route.query.tab, () => syncTabFromQuery());

watch(activeTab, (tab) => {
  const desired = tabQueryValue(tab);
  const current = typeof route.query.tab === 'string' ? route.query.tab : undefined;
  if (current === desired || (desired === undefined && !current)) {
    return;
  }
  void router.replace({
    query: {
      ...route.query,
      tab: desired,
    },
  });
});

onMounted(() => {
  syncTabFromQuery();
});

watch(
  activeTab,
  (tab) => {
    if (tab === 'vendor') {
      void vendorStore.fetchMarkets();
    }
  },
  { immediate: true },
);

const onClickAddVendor = () => {
  selectedVendor.value = null;
  openEditDialog.value = true;
};

const onEditVendor = async (row: { id: number }) => {
  const result = await vendorStore.getVendorById(row.id, resolvedTenantId.value);
  if (!result.success || !result.data) {
    return;
  }
  selectedVendor.value = result.data;
  openEditDialog.value = true;
};

const checkVendorCodeAvailability = async (code: string, excludeId?: number | null) => {
  const result = await vendorStore.checkCodeAvailability(code, resolvedTenantId.value, excludeId);
  return Boolean(result.success && result.data);
};

const handleSaveVendor = async (payload: VendorCreateInput & { id?: number }) => {
  if (typeof payload.id === 'number') {
    const updatePayload: VendorUpdateInput = {
      id: payload.id,
      ...payload,
    };
    await vendorStore.updateVendor(updatePayload);
    await vendorPartyPanelRef.value?.load();
    return;
  }

  const createPayload: VendorCreateInput = {
    ...payload,
  };
  await vendorStore.createVendor(createPayload);
  await vendorPartyPanelRef.value?.load();
};

const onClickAddCargoCompany = () => {
  editingCargoCompany.value = null;
  cargoDialogOpen.value = true;
};

const checkCargoCodeAvailability = (code: string, excludeId?: number | null) => {
  if (!cargoTenantId.value) return Promise.resolve(false);
  return cargoCompanyRepository.isCodeAvailable(code, cargoTenantId.value, excludeId);
};

const handleSaveCargoCompany = async (payload: {
  id?: number;
  name: string;
  code: string;
  email: string | null;
  phone: string | null;
  address: string | null;
  notes: string | null;
  is_active?: boolean;
}) => {
  if (!cargoTenantId.value) return;
  try {
    if (payload.id != null) {
      await cargoCompanyStore.updateCompany({
        id: payload.id,
        tenant_id: cargoTenantId.value,
        name: payload.name,
        code: payload.code,
        email: payload.email,
        phone: payload.phone,
        address: payload.address,
        notes: payload.notes,
        ...(payload.is_active !== undefined ? { is_active: payload.is_active } : {}),
      });
      showSuccessNotification('Cargo company updated');
    } else {
      await cargoCompanyStore.createCompany({
        tenant_id: cargoTenantId.value,
        name: payload.name,
        code: payload.code,
        email: payload.email,
        phone: payload.phone,
        address: payload.address,
        notes: payload.notes,
      });
      showSuccessNotification('Cargo company created');
    }
    cargoDialogOpen.value = false;
    await cargoPartyPanelRef.value?.load();
  } catch (err: unknown) {
    showErrorNotification(
      (err as Error).message || cargoCompanyStore.error || 'Failed to save cargo company',
    );
  }
};

const onEditCargoCompany = async (row: PeoplePartyRow) => {
  if (!cargoTenantId.value) return;
  try {
    const list = await cargoCompanyRepository.listCargoCompanies(cargoTenantId.value, true);
    const company = list.find((c) => c.id === row.id) ?? null;
    if (!company) {
      showErrorNotification('Cargo company not found.');
      return;
    }
    editingCargoCompany.value = company;
    cargoDialogOpen.value = true;
  } catch (err: unknown) {
    showErrorNotification((err as Error).message || 'Could not load cargo company.');
  }
};

const onDeleteCargoCompany = async (row: PeoplePartyRow) => {
  if (!cargoTenantId.value) return;
  try {
    const list = await cargoCompanyRepository.listCargoCompanies(cargoTenantId.value, true);
    const company = list.find((c) => c.id === row.id);
    if (!company) {
      showErrorNotification('Cargo company not found.');
      return;
    }
    if (company.is_default) {
      showErrorNotification('Cannot delete the default cargo company.');
      return;
    }
    const ok = await requestConfirmation(
      `Delete “${company.name}”? This cannot be undone if wallet balance is zero.`,
      'Delete cargo company',
      'Delete',
    );
    if (!ok) return;
    await cargoCompanyStore.deleteCompany(company.id, cargoTenantId.value);
    showSuccessNotification('Cargo company deleted');
    await cargoPartyPanelRef.value?.load();
  } catch (err: unknown) {
    showErrorNotification(
      (err as Error).message || cargoCompanyStore.error || 'Failed to delete cargo company',
    );
  }
};

const resolveCourierServiceId = async (row: PeoplePartyRow): Promise<string | null> => {
  if (row.sourceUuid) return row.sourceUuid;
  const res = await dropshipCourierService.fetchCouriers({ forceRefresh: true });
  if (!res.success || !res.data) return null;
  const code = row.code?.trim().toUpperCase();
  const match = res.data.find(
    (c) => (code && c.code.toUpperCase() === code) || c.name === row.name,
  );
  return match?.id ?? null;
};

const onClickAddCourier = () => {
  editingCourierId.value = null;
  courierForm.name = '';
  courierForm.code = '';
  courierDialogOpen.value = true;
};

const onEditCourier = async (row: PeoplePartyRow) => {
  const id = await resolveCourierServiceId(row);
  if (!id) {
    showErrorNotification('Courier not found.');
    return;
  }
  editingCourierId.value = id;
  courierForm.name = row.name;
  courierForm.code = row.code?.trim() ?? '';
  courierDialogOpen.value = true;
};

const onDeleteCourier = async (row: PeoplePartyRow) => {
  const id = await resolveCourierServiceId(row);
  if (!id) {
    showErrorNotification('Courier not found.');
    return;
  }
  const ok = await requestConfirmation(
    `Delete “${row.name}”? This cannot be undone.`,
    'Delete courier',
    'Delete',
  );
  if (!ok) return;

  const res = await dropshipCourierService.deleteCourier(id);
  if (!res.success) {
    showErrorNotification(res.error || 'Failed to delete courier.');
    return;
  }
  showSuccessNotification('Courier deleted.');
  await curiaPartyPanelRef.value?.load();
};

const handleSaveCourier = async () => {
  const name = courierForm.name.trim();
  const code = courierForm.code.trim();
  if (!name || !code) {
    showErrorNotification('Name and code are required.');
    return;
  }

  courierSaving.value = true;
  const res = editingCourierId.value
    ? await dropshipCourierService.updateCourier(editingCourierId.value, { name, code })
    : await dropshipCourierService.createCourier({ name, code });
  courierSaving.value = false;

  if (!res.success) {
    showErrorNotification(res.error || 'Failed to save courier.');
    return;
  }
  showSuccessNotification(editingCourierId.value ? 'Courier updated.' : 'Courier saved.');
  editingCourierId.value = null;
  courierDialogOpen.value = false;
  await curiaPartyPanelRef.value?.load();
};

const sectionTabs: readonly TfDrawerSectionTab[] = [
  { name: 'tenant', label: 'Tenant' },
  { name: 'customer', label: 'Customer' },
  { name: 'curia', label: 'Curia' },
  { name: 'cargo', label: 'Cargo' },
  { name: 'vendor', label: 'Vendor' },
  { name: 'investor', label: 'Investor' },
  { name: 'end_customer', label: 'End customer' },
];
</script>

