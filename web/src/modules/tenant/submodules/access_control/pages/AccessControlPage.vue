<template>
  <q-page class="access-control-page column no-wrap">
    <section class="row items-center justify-between q-px-sm q-pt-sm q-pb-xs q-col-gutter-md">
      <div class="col">
        <div class="text-overline text-primary">Administration</div>
        <h1 class="text-h5 text-weight-bold q-my-none">Role Based Access Control</h1>
      </div>
      <div class="col-auto" v-if="tenant">
        <q-chip
          dense
          square
          class="costing-status-chip"
          :style="tenant?.is_active ? activeStatusStyle : inactiveStatusStyle"
        >
          <span
            class="status-dot"
            :style="{ backgroundColor: tenant?.is_active ? '#2f8b5d' : '#66758c' }"
          />
          {{ tenant?.is_active ? 'Active' : 'Inactive' }}
        </q-chip>
      </div>
    </section>

    <q-banner v-if="pageError" class="bg-negative text-white q-mx-sm q-mb-sm" rounded role="alert">
      {{ pageError }}
    </q-banner>

    <div v-if="pageLoading" class="q-pa-sm">
      <PageInitialLoader />
    </div>

    <template v-else>
      <div v-if="!tenant" class="text-grey-7 q-pa-lg text-center">Tenant not found.</div>

      <div
        v-else
        class="access-control-page__body col row items-stretch min-height-0"
        :class="$q.screen.lt.md ? 'column' : 'no-wrap'"
      >
        <AccessControlScopeList v-model="rolesScopeFilter" />
        <q-separator :vertical="!$q.screen.lt.md" class="self-stretch" />
        <RoleAccessPanel
          v-model:selected-role-id="selectedRoleId"
          :roles="filteredRoles"
          :is-loading="tenantRolesQuery.isLoading.value"
          @create-role="openCreateRoleDialog"
          @edit-role="openEditRoleDialog"
          @delete-role="openDeleteRoleDialog"
        />
      </div>
    </template>

    <RoleFormDialog
        v-model="roleDialogOpen"
        :is-edit="isRoleEdit"
        :selected-role="selectedRole"
        :submitting="roleSubmitting"
        @save="saveRole"
      />

      <DeleteRoleDialog
        v-model="roleDeleteDialogOpen"
        :role-name="selectedRole?.name"
        :deleting="roleDeleting"
        @confirm="confirmDeleteRole"
      />
  </q-page>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue';
import { supabase } from 'src/boot/supabase';
import { showSuccessNotification } from 'src/utils/appFeedback';

import PageInitialLoader from 'src/components/PageInitialLoader.vue';
import { useTenantStore } from 'src/modules/tenant/stores/tenantStore';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import type { Tenant } from 'src/modules/tenant/types';

import AccessControlScopeList from '../components/AccessControlScopeList.vue';
import RoleAccessPanel from '../components/RoleAccessPanel.vue';

import { useTenantRolesQuery } from '../composables/useAccessControlQueries';

import RoleFormDialog from '../components/dialogs/RoleFormDialog.vue';
import DeleteRoleDialog from '../components/dialogs/DeleteRoleDialog.vue';

const activeStatusStyle = {
  backgroundColor: '#c3e8d2',
  color: '#1f5d3c',
  border: '1px solid #9fd4b7',
  boxShadow: '0 1px 2px rgba(31, 93, 60, 0.18)',
};

const inactiveStatusStyle = {
  backgroundColor: '#dbe5f3',
  color: '#3b4b66',
  border: '1px solid #b9c8dd',
  boxShadow: '0 1px 2px rgba(59, 75, 102, 0.18)',
};

const authStore = useAuthStore();

const tenantStore = useTenantStore();

const tenantId = computed(() => authStore.tenantId);
const tenant = computed<Tenant | null>(
  () => tenantStore.items.find((t) => t.id === tenantId.value) || null,
);

const pageLoading = ref(false);
const pageError = ref<string | null>(null);

const rolesQueryEnabled = computed(() => true);

const rolesScopeFilter = ref<'app' | 'shop'>('app');
const selectedRoleId = ref<number | null>(null);

const appRolesQuery = useTenantRolesQuery(tenantId, ref('app'), rolesQueryEnabled);
const shopRolesQuery = useTenantRolesQuery(tenantId, ref('shop'), rolesQueryEnabled);

const appRoles = computed(() => appRolesQuery.data.value || []);
const shopRoles = computed(() => shopRolesQuery.data.value || []);
const filteredRoles = computed(() =>
  rolesScopeFilter.value === 'app' ? appRoles.value : shopRoles.value,
);

const tenantRolesQuery = computed(() =>
  rolesScopeFilter.value === 'app' ? appRolesQuery : shopRolesQuery,
);

const syncSelectedRole = () => {
  const roles = filteredRoles.value;
  if (!roles.length) {
    selectedRoleId.value = null;
    return;
  }
  const stillValid = roles.some((r) => r.id === selectedRoleId.value);
  if (!stillValid) {
    selectedRoleId.value = roles[0].id;
  }
};

watch([filteredRoles, rolesScopeFilter], () => {
  syncSelectedRole();
}, { immediate: true });

const roleDialogOpen = ref(false);
const roleDeleteDialogOpen = ref(false);
const isRoleEdit = ref(false);
const selectedRole = ref<any>(null);
const roleSubmitting = ref(false);
const roleDeleting = ref(false);

const openCreateRoleDialog = () => {
  isRoleEdit.value = false;
  selectedRole.value = null;
  roleDialogOpen.value = true;
};

const openEditRoleDialog = (role: any) => {
  isRoleEdit.value = true;
  selectedRole.value = role;
  roleDialogOpen.value = true;
};

const openDeleteRoleDialog = (role: any) => {
  selectedRole.value = role;
  roleDeleteDialogOpen.value = true;
};

const saveRole = async (form: { name: string; slug: string; is_admin: boolean }) => {
  if (!tenantId.value || !form.name.trim() || !form.slug.trim()) return;
  roleSubmitting.value = true;
  try {
    if (isRoleEdit.value && selectedRole.value) {
      const { error } = await supabase.rpc('update_tenant_role', {
        p_role_id: selectedRole.value.id,
        p_name: form.name,
        p_is_admin: form.is_admin,
      });
      if (error) throw error;
      showSuccessNotification('Role updated successfully.');
    } else {
      const { error } = await supabase.rpc('create_tenant_role', {
        p_tenant_id: tenantId.value,
        p_scope: rolesScopeFilter.value,
        p_name: form.name,
        p_slug: form.slug,
        p_is_admin: form.is_admin,
      });
      if (error) throw error;
      showSuccessNotification('Role created successfully.');
    }
    roleDialogOpen.value = false;
    await tenantRolesQuery.value.refetch();
    syncSelectedRole();
  } catch (err: any) {
    pageError.value = err.message || 'Failed to save role';
  } finally {
    roleSubmitting.value = false;
  }
};

const confirmDeleteRole = async () => {
  if (!selectedRole.value) return;
  roleDeleting.value = true;
  try {
    const { error } = await supabase.rpc('delete_tenant_role', {
      p_role_id: selectedRole.value.id,
    });
    if (error) throw error;
    showSuccessNotification('Role deleted successfully.');
    roleDeleteDialogOpen.value = false;
    await tenantRolesQuery.value.refetch();
    syncSelectedRole();
  } catch (err: any) {
    pageError.value = err.message || 'Failed to delete role';
  } finally {
    roleDeleting.value = false;
  }
};

const loadPageData = async () => {
  pageLoading.value = true;
  pageError.value = null;
  try {
    if (!tenantId.value) return;
    await tenantStore.fetchTenantDetailsByMembership({ tenantId: tenantId.value });
  } catch (err) {
    console.error(err);
    pageError.value = 'Failed to load access control details.';
  } finally {
    pageLoading.value = false;
  }
};

onMounted(() => {
  void loadPageData();
});
</script>

<style scoped>
.access-control-page {
  width: 100%;
  min-height: calc(100vh - 55px);
  padding: 0;
}

.access-control-page__body {
  border-top: 1px solid var(--tf-neutral-border);
  overflow: hidden;
}

@media (max-width: 1023px) {
  .access-control-page__body {
    overflow: auto;
  }

  .access-control-page__body :deep(.access-control-scopes) {
    max-width: none;
    min-width: 0;
  }
}

.costing-status-chip {
  border-radius: 6px !important;
  font-weight: 600;
  letter-spacing: 0.01em;
  padding: 0 8px;
}

.status-dot {
  display: inline-block;
  width: 8px;
  height: 8px;
  border-radius: 999px;
  margin-right: 6px;
}
</style>