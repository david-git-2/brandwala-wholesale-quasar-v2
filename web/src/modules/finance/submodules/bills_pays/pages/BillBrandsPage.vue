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
              <q-btn flat dense round icon="ph ph-list-bullets" @click="openTerms(brand)" aria-label="Terms &amp;amp; conditions">
                <q-tooltip>Terms &amp; conditions</q-tooltip>
              </q-btn>
              <q-btn flat dense round icon="ph ph-pencil-simple" @click="openEdit(brand)" aria-label="Edit" />
              <q-btn flat dense round icon="ph ph-trash" color="negative" @click="confirmDelete(brand)" aria-label="Delete" />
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

    <q-drawer
      v-model="termsDrawerOpen"
      side="right"
      overlay
      bordered
      :width="480"
      class="terms-drawer column no-wrap"
    >
      <div class="row items-center justify-between q-pa-md shrink-0">
        <div>
          <div class="text-h6">
            {{ termFormActive ? (termEditingId ? 'Edit term group' : 'New term group') : 'Terms & conditions' }}
          </div>
          <div v-if="termsBrand && !termFormActive" class="text-caption text-grey-7">
            {{ termsBrand.name }}
          </div>
        </div>
        <q-btn flat dense round icon="ph ph-x" @click="closeTermsDrawer" aria-label="Close" />
      </div>
      <q-separator />

      <form
        v-if="termFormActive"
        class="column col overflow-auto q-pa-md q-gutter-y-md"
        @submit.prevent="saveTerm"
      >
        <q-select
          v-model="termFormKind"
          :options="BILL_BRAND_TERM_KIND_OPTIONS"
          option-value="value"
          option-label="label"
          emit-value
          map-options
          outlined
          dense
          label="Type"
        />
        <q-input v-model="termFormTitle" outlined dense label="Title *" />
        <div class="col-grow">
          <div class="text-caption text-grey-7 q-mb-xs">Body</div>
          <q-editor
            v-model="termFormBody"
            min-height="12rem"
            flat
            bordered
            :toolbar="[['bold', 'italic', 'underline'], ['unordered', 'ordered']]"
          />
        </div>
        <div class="row justify-end q-gutter-sm q-pt-sm">
          <q-btn flat no-caps label="Back" @click="cancelTermForm" />
          <q-btn
            unelevated
            color="primary"
            no-caps
            label="Save"
            type="submit"
            :loading="termSaving"
            :disable="!termFormTitle.trim().length"
          />
        </div>
      </form>

      <div v-else class="column col overflow-hidden">
        <div v-if="brandTermsQuery.isPending.value" class="col flex flex-center">
          <q-spinner color="primary" size="32px" />
        </div>
        <div v-else class="col overflow-auto q-pa-md">
          <div class="row justify-end q-mb-sm">
            <q-btn unelevated dense no-caps color="primary" icon="ph ph-plus" label="Add group" @click="openTermCreate" />
          </div>
          <q-list bordered separator>
            <q-item v-for="term in brandTerms" :key="term.id">
              <q-item-section>
                <q-item-label>{{ term.title }}</q-item-label>
                <q-item-label caption>{{ billBrandTermKindLabel(term.kind) }}</q-item-label>
              </q-item-section>
              <q-item-section side>
                <q-btn flat dense round icon="ph ph-pencil-simple" @click="openTermEdit(term)" aria-label="Edit" />
                <q-btn flat dense round icon="ph ph-trash" color="negative" @click="confirmDeleteTerm(term)" aria-label="Delete" />
              </q-item-section>
            </q-item>
            <q-item v-if="!brandTerms.length">
              <q-item-section class="text-grey-6">No term groups yet.</q-item-section>
            </q-item>
          </q-list>
        </div>
      </div>
    </q-drawer>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuery, useQueryClient } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  billsRepository,
  type BillBrandTerm,
  type InvoiceBrand,
} from '../repositories/billsRepository';
import { billsQueryKeys } from '../services/billsQueryKeys';
import {
  BILL_BRAND_TERM_KIND_OPTIONS,
  billBrandTermKindLabel,
  type BillBrandTermKind,
} from '../utils/billBrandTermKinds';
import { requestConfirmation, showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

const authStore = useAuthStore();
const route = useRoute();
const router = useRouter();
const queryClient = useQueryClient();

const workspaceTenantId = computed(() => authStore.selectedTenant?.id ?? null);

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

const termsDrawerOpen = ref(false);
const termsBrand = ref<InvoiceBrand | null>(null);
const termFormActive = ref(false);
const termEditingId = ref<number | null>(null);
const termFormKind = ref<BillBrandTermKind>('other');
const termFormTitle = ref('');
const termFormBody = ref('');
const termSaving = ref(false);

const brandTermsQuery = useQuery({
  queryKey: computed(() => billsQueryKeys.brandTerms(termsBrand.value?.id ?? null)),
  queryFn: () =>
    billsRepository.listBillBrandTerms({ invoice_brand_id: termsBrand.value!.id }),
  enabled: computed(() => termsBrand.value != null && termsDrawerOpen.value),
  staleTime: 30_000,
});

const brandTerms = computed(() => brandTermsQuery.data.value ?? []);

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
  if (!workspaceTenantId.value || !tenantId.value || !formName.value.trim()) return;
  saving.value = true;
  try {
    if (editingId.value) {
      await billsRepository.updateBillBrand({
        workspaceTenantId: workspaceTenantId.value,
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
        workspaceTenantId: workspaceTenantId.value,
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

const openTerms = (brand: InvoiceBrand) => {
  termsBrand.value = brand;
  termFormActive.value = false;
  termsDrawerOpen.value = true;
};

const closeTermsDrawer = () => {
  termsDrawerOpen.value = false;
  termFormActive.value = false;
  termsBrand.value = null;
};

const cancelTermForm = () => {
  termFormActive.value = false;
  termEditingId.value = null;
  resetTermForm();
};

const resetTermForm = () => {
  termFormKind.value = 'other';
  termFormTitle.value = '';
  termFormBody.value = '';
};

const openTermCreate = () => {
  termEditingId.value = null;
  resetTermForm();
  termFormActive.value = true;
};

const openTermEdit = (term: BillBrandTerm) => {
  termEditingId.value = term.id;
  termFormKind.value = term.kind;
  termFormTitle.value = term.title;
  termFormBody.value = term.body_html ?? '';
  termFormActive.value = true;
};

const saveTerm = async () => {
  if (!workspaceTenantId.value || !tenantId.value || !termsBrand.value || !termFormTitle.value.trim()) return;
  termSaving.value = true;
  try {
    const body = termFormBody.value.trim();
    if (termEditingId.value) {
      await billsRepository.updateBillBrandTerm({
        workspaceTenantId: workspaceTenantId.value,
        invoiceBrandId: termsBrand.value.id,
        id: termEditingId.value,
        patch: {
          kind: termFormKind.value,
          title: termFormTitle.value.trim(),
          body_html: body,
        },
      });
      showSuccessNotification('Term group updated.');
    } else {
      await billsRepository.createBillBrandTerm({
        workspaceTenantId: workspaceTenantId.value,
        tenant_id: tenantId.value,
        invoice_brand_id: termsBrand.value.id,
        kind: termFormKind.value,
        title: termFormTitle.value.trim(),
        body_html: body,
        sort_order: brandTerms.value.length,
      });
      showSuccessNotification('Term group created.');
    }
    cancelTermForm();
    void queryClient.invalidateQueries({ queryKey: billsQueryKeys.brandTerms(termsBrand.value.id) });
  } catch (err) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not save term group.');
  } finally {
    termSaving.value = false;
  }
};

const confirmDeleteTerm = async (term: BillBrandTerm) => {
  const ok = await requestConfirmation(`Delete “${term.title}”?`, 'Delete term group');
  if (!ok || !termsBrand.value || !workspaceTenantId.value) return;
  try {
    await billsRepository.deleteBillBrandTerm({
      workspaceTenantId: workspaceTenantId.value,
      id: term.id,
    });
    showSuccessNotification('Term group deleted.');
    void queryClient.invalidateQueries({ queryKey: billsQueryKeys.brandTerms(termsBrand.value.id) });
  } catch (err) {
    showErrorNotification(err instanceof Error ? err.message : 'Could not delete term group.');
  }
};

const confirmDelete = async (brand: InvoiceBrand) => {
  const ok = await requestConfirmation(`Delete “${brand.name}”?`, 'Delete brand');
  if (!ok || !workspaceTenantId.value) return;
  try {
    await billsRepository.deleteBillBrand({
      workspaceTenantId: workspaceTenantId.value,
      id: brand.id,
    });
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
.terms-drawer {
  background: var(--tf-neutral-surface, #fff);
}
</style>
