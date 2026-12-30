<template>
  <q-page class="q-pa-md admin-access-control-role-grants-page">
    <q-card flat class="q-mb-md floating-surface hero-surface shadow-1">
      <q-card-section class="q-py-sm">
        <div class="row items-center q-col-gutter-sm">
          <div class="col-auto">
            <q-btn flat round dense icon="ph ph-arrow-left" color="primary" @click="goBack" aria-label="Go back" />
          </div>
          <div class="col">
            <div class="text-h6 text-weight-bold">
              Grants Matrix: {{ role?.name || 'Loading...' }}
            </div>
            <div class="text-caption text-grey-8">
              Configure fine-grained module × action access rights. Platform-scoped controls are
              hidden.
            </div>
          </div>
        </div>
      </q-card-section>
    </q-card>

    <RoleGrantAccessMatrix
      :loading="loading"
      :page-error="pageError"
      :grouped-actions="groupedActions"
      :saving-map="savingMap"
      :is-allowed="isAllowed"
      :is-section-busy="isSectionBusy"
      :is-section-fully-allowed="isSectionFullyAllowed"
      :is-section-fully-denied="isSectionFullyDenied"
      @toggle-grant="toggleGrant"
      @set-section-grants="setSectionGrants"
    />
  </q-page>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { usePageBreadcrumbs } from 'src/composables/useBreadcrumbs';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useRoleGrantAccess } from '../composables/useRoleGrantAccess';
import RoleGrantAccessMatrix from '../components/RoleGrantAccessMatrix.vue';

const props = defineProps<{
  id: number;
}>();

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();

const roleId = computed(() => props.id);

const {
  role,
  loading,
  pageError,
  groupedActions,
  savingMap,
  isAllowed,
  isSectionBusy,
  isSectionFullyAllowed,
  isSectionFullyDenied,
  toggleGrant,
  setSectionGrants,
} = useRoleGrantAccess(roleId);

usePageBreadcrumbs(() => {
  const tenantSlug =
    authStore.tenantSlug || (route.params.tenantSlug as string | undefined) || null;
  const settingsPath = tenantSlug ? `/${tenantSlug}/app/settings` : '/app/settings';
  const rolesPath = tenantSlug ? `/${tenantSlug}/app/access-control/roles` : '/app/access-control/roles';

  return [
    {
      label: authStore.selectedTenant?.name || 'Workspace',
      icon: 'ph ph-buildings',
    },
    { label: 'Settings', to: settingsPath },
    { label: 'Role Based Access Control', to: rolesPath },
    { label: role.value?.name || 'Role' },
    { label: 'Grants' },
  ];
});

const goBack = () => {
  const tenantSlug = authStore.tenantSlug;
  const backRoute = tenantSlug
    ? `/${tenantSlug}/app/access-control/roles`
    : '/app/access-control/roles';
  void router.push(backRoute);
};
</script>

<style scoped>
.hero-surface {
  background: linear-gradient(135deg, #f8f9fa 0%, #e9ecef 100%);
}
</style>