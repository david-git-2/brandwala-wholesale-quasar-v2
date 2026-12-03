<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <div class="row items-center justify-between q-pb-sm shrink-0">
      <q-btn flat dense no-caps icon="ph ph-arrow-left" label="Bills" @click="goBack" />
      <q-btn unelevated dense no-caps color="primary" icon="ph ph-plus" label="Add brand" @click="openCreate" />
    </div>

    <div v-if="brandsQuery.isPending.value" class="col flex flex-center">
      <q-spinner color="primary" size="32px" />
    </div>

    <div v-else class="col overflow-auto">
      <q-markup-table flat bordered class="brands-table">
        <thead>
          <tr>
            <th class="text-left">Name</th>
            <th class="text-left">Address</th>
            <th class="text-left">Phone</th>
            <th class="text-left">WhatsApp</th>
            <th class="text-left">Email</th>
            <th class="text-right">Actions</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="brand in brands" :key="brand.id">
            <td>{{ brand.name }}</td>
            <td class="text-grey-8">{{ brand.address }}</td>
            <td class="text-grey-8">{{ brand.phone || '—' }}</td>
            <td class="text-grey-8">{{ brand.whatsapp || '—' }}</td>
            <td class="text-grey-8 contact-cell">{{ brand.email || '—' }}</td>
            <td class="text-right">
              <q-btn flat dense round icon="ph ph-pencil-simple" @click="openEdit(brand)" />
              <q-btn flat dense round icon="ph ph-trash" color="negative" @click="confirmDelete(brand)" />
            </td>
          </tr>
          <tr v-if="!brands.length">
            <td colspan="6" class="text-center text-grey-6 q-pa-lg">No brands yet. Add one for print letterhead.</td>
          </tr>
        </tbody>
      </q-markup-table>
    </div>

    <q-dialog v-model="dialogOpen" persistent>
      <q-card style="min-width: 400px; max-width: 96vw">
        <q-card-section>
          <div class="text-h6">{{ editingId ? 'Edit brand' : 'New brand' }}</div>
        </q-card-section>
        <q-card-section class="q-gutter-y-md">
          <q-input v-model="formName" outlined dense label="Name *" />
          <q-input v-model="formAddress" outlined dense label="Address" type="textarea" autogrow />
          <q-input v-model="formBranch" outlined dense label="Branch" />
          <q-input v-model="formStore" outlined dense label="Store" />
          <q-input v-model="formPhone" outlined dense label="Phone" />
          <q-input v-model="formWhatsapp" outlined dense label="WhatsApp" />
          <q-input v-model="formEmail" outlined dense label="Email" type="email" />
        </q-card-section>
        <q-card-actions align="right">
          <q-btn flat no-caps label="Cancel" v-close-popup />
          <q-btn
            unelevated
            color="primary"
            no-caps
            label="Save"
            :loading="saving"
            :disable="!formName.trim().length"
            @click="saveBrand"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuery, useQueryClient } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  billsRepository,
  type InvoiceBrand,
} from '../repositories/billsRepository';
import { billsQueryKeys } from '../services/billsQueryKeys';
import { requestConfirmation, showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

const authStore = useAuthStore();
const route = useRoute();
const router = useRouter();
const queryClient = useQueryClient();

const tenantId = computed(() => {
  const t = authStore.selectedTenant;
  if (!t) return null;
  return t.parent_id ?? t.id;
});

const brandsQuery = useQuery({
  queryKey: computed(() => billsQueryKeys.brands(tenantId.value)),
  queryFn: () =>
    billsRepository.listBillBrands({ tenant_id: tenantId.value! }),
  enabled: computed(() => tenantId.value != null),
  staleTime: 60_000,
});

const brands = computed(() => brandsQuery.data.value ?? []);

const dialogOpen = ref(false);
const editingId = ref<number | null>(null);
const formName = ref('');
const formAddress = ref('');
const formBranch = ref('');
const formStore = ref('');
const formPhone = ref('');
const formWhatsapp = ref('');
const formEmail = ref('');
const saving = ref(false);

const nullIfEmpty = (value: string): string | null => {
  const trimmed = value.trim();
  return trimmed.length ? trimmed : null;
};

const contactPatch = () => ({
  branch: nullIfEmpty(formBranch.value),
  store: nullIfEmpty(formStore.value),
  phone: nullIfEmpty(formPhone.value),
  whatsapp: nullIfEmpty(formWhatsapp.value),
  email: nullIfEmpty(formEmail.value),
});

const resetForm = () => {
  formName.value = '';
  formAddress.value = '';
  formBranch.value = '';
  formStore.value = '';
  formPhone.value = '';
  formWhatsapp.value = '';
  formEmail.value = '';
};

const openCreate = () => {
  editingId.value = null;
  resetForm();
  dialogOpen.value = true;
};

const openEdit = (brand: InvoiceBrand) => {
  editingId.value = brand.id;
  formName.value = brand.name;
  formAddress.value = brand.address;
  formBranch.value = brand.branch ?? '';
  formStore.value = brand.store ?? '';
  formPhone.value = brand.phone ?? '';
  formWhatsapp.value = brand.whatsapp ?? '';
  formEmail.value = brand.email ?? '';
  dialogOpen.value = true;
};

const invalidate = () => {
  void queryClient.invalidateQueries({ queryKey: billsQueryKeys.root });
};

const saveBrand = async () => {
  if (!tenantId.value || !formName.value.trim()) return;
  saving.value = true;
  try {
    if (editingId.value) {
      await billsRepository.updateBillBrand({
        id: editingId.value,
        patch: {
          name: formName.value.trim(),
          address: formAddress.value.trim(),
          ...contactPatch(),
        },
      });
      showSuccessNotification('Brand updated.');
    } else {
      await billsRepository.createBillBrand({
        tenant_id: tenantId.value,
        name: formName.value.trim(),
        address: formAddress.value.trim(),
        ...contactPatch(),
      });
      showSuccessNotification('Brand created.');
    }
    dialogOpen.value = false;
    invalidate();
  } catch (err) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not save brand.');
  } finally {
    saving.value = false;
  }
};

const confirmDelete = async (brand: InvoiceBrand) => {
  const ok = await requestConfirmation(`Delete “${brand.name}”?`, 'Delete brand');
  if (!ok) return;
  try {
    await billsRepository.deleteBillBrand({ id: brand.id });
    showSuccessNotification('Brand deleted.');
    invalidate();
  } catch (err) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not delete brand.');
  }
};

const goBack = () => {
  const tenantSlug = typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  router.push({ name: 'app-bills-page', params: tenantSlug ? { tenantSlug } : {} });
};
</script>

<style scoped>
.page-fixed-layout {
  height: calc(100vh - 55px);
}
.brands-table {
  max-width: 1100px;
  margin: 0 auto;
  background: var(--tf-neutral-surface, #fff);
}
.contact-cell {
  max-width: 200px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
</style>
