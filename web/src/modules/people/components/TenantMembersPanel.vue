<template>
  <div class="tenant-members-panel column no-wrap col overflow-hidden">
    <div class="row items-center justify-between q-gutter-sm q-pb-sm">
      <q-input
        v-model="search"
        dense
        outlined
        clearable
        placeholder="Search members by name or email"
        class="col-grow"
        style="max-width: 320px"
      >
        <template #prepend>
          <q-icon name="ph ph-magnifying-glass" size="18px" />
        </template>
      </q-input>

      <q-btn
        v-if="isAdmin"
        color="primary"
        unelevated
        no-caps
        icon="ph ph-plus"
        label="Add Member"
        @click="openAddDialog"
      />
    </div>

    <div v-if="membersQuery.isLoading.value" class="q-pa-md text-grey-7">
      Loading tenant members...
    </div>

    <div v-else class="col overflow-auto">
      <q-table
        flat
        bordered
        dense
        :rows="filteredMembers"
        :columns="columns"
        row-key="id"
        :pagination="{ rowsPerPage: 50 }"
      >
        <template #body-cell-member="cellProps">
          <q-td :props="cellProps">
            <div class="text-weight-medium">
              {{ cellProps.row.name || cellProps.row.email }}
            </div>
            <div v-if="cellProps.row.name" class="text-caption text-grey-6">
              {{ cellProps.row.email }}
            </div>
          </q-td>
        </template>

        <template #body-cell-role="cellProps">
          <q-td :props="cellProps">
            <q-select
              v-if="isAdmin"
              :model-value="cellProps.row.tenant_role_id || cellProps.row.role"
              dense
              outlined
              options-dense
              emit-value
              map-options
              style="min-width: 150px"
              :options="appRoleSelectOptions"
              @update:model-value="(val) => onChangeMemberRole(cellProps.row, val)"
            />
            <q-badge v-else color="grey-3" text-color="grey-9">
              {{ roleLabel(cellProps.row) }}
            </q-badge>
          </q-td>
        </template>

        <template #body-cell-active="cellProps">
          <q-td :props="cellProps" align="center">
            <q-toggle
              v-if="isAdmin"
              :model-value="cellProps.row.is_active"
              color="positive"
              dense
              @update:model-value="(val) => onToggleActive(cellProps.row, val)"
            />
            <q-badge
              v-else
              :color="cellProps.row.is_active ? 'positive' : 'grey-5'"
              :label="cellProps.row.is_active ? 'Active' : 'Inactive'"
            />
          </q-td>
        </template>

        <template #body-cell-actions="cellProps">
          <q-td v-if="isAdmin" :props="cellProps" align="center">
            <q-btn
              flat
              dense
              round
              icon="ph ph-pencil-simple"
              color="primary"
              @click="openEditDialog(cellProps.row)"
            />
            <q-btn
              flat
              dense
              round
              icon="ph ph-trash"
              color="negative"
              :disable="cellProps.row.role === 'owner'"
              @click="openDeleteDialog(cellProps.row)"
            />
          </q-td>
          <q-td v-else :props="cellProps" />
        </template>
      </q-table>
    </div>

    <AddMemberDialog
      v-model="memberDialogOpen"
      selected-member-role="staff"
      :app-roles="appRoles"
      :initial-member="editingMember"
      @save="handleSaveMember"
    />

    <DeleteMemberDialog
      v-model="deleteDialogOpen"
      :member-email="deletingMember?.name || deletingMember?.email"
      @confirm="confirmDeleteMember"
    />
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { supabase } from 'src/boot/supabase';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useMembershipStore } from 'src/modules/tenant/submodules/membership/stores/membershipStore';
import type { Membership, TenantMembershipRole } from 'src/modules/tenant/submodules/membership/types';
import {
  useTenantMembersQuery,
  useTenantRolesQuery,
} from 'src/modules/tenant/submodules/access_control/composables/useAccessControlQueries';
import AddMemberDialog from 'src/modules/tenant/submodules/access_control/components/dialogs/AddMemberDialog.vue';
import DeleteMemberDialog from 'src/modules/tenant/submodules/access_control/components/dialogs/DeleteMemberDialog.vue';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

const authStore = useAuthStore();
const membershipStore = useMembershipStore();

const tenantId = computed(() => authStore.selectedTenant?.id ?? null);
const isAdmin = computed(() => authStore.isAdmin);
const queriesEnabled = computed(() => Boolean(tenantId.value));
const appScope = ref<'app' | 'shop'>('app');

const membersQuery = useTenantMembersQuery(tenantId, queriesEnabled);
const rolesQuery = useTenantRolesQuery(tenantId, appScope, queriesEnabled);

const search = ref('');
const memberDialogOpen = ref(false);
const editingMember = ref<Membership | null>(null);
const deleteDialogOpen = ref(false);
const deletingMember = ref<Membership | null>(null);

const appRoles = computed(() =>
  ((rolesQuery.data.value ?? []) as Array<{
    id: number;
    name: string;
    source_app_role?: string | null;
  }>),
);

const appRoleSelectOptions = computed(() =>
  appRoles.value.map((r) => ({ label: r.name, value: r.id })),
);

const members = computed(() => (membersQuery.data.value ?? []) as Membership[]);

const filteredMembers = computed(() => {
  const term = search.value.trim().toLowerCase();
  if (!term) return members.value;
  return members.value.filter(
    (m) =>
      (m.name ?? '').toLowerCase().includes(term) ||
      m.email.toLowerCase().includes(term),
  );
});

const roleLabel = (member: Membership) => {
  const found = appRoles.value.find((r) => r.id === member.tenant_role_id);
  return found?.name || member.role;
};

const columns = computed(() => {
  const base = [
    { name: 'member', label: 'Member', field: 'name', align: 'left' as const },
    { name: 'role', label: 'Role', field: 'role', align: 'left' as const },
    { name: 'active', label: 'Status', field: 'is_active', align: 'center' as const },
  ];
  if (isAdmin.value) {
    base.push({ name: 'actions', label: 'Actions', field: 'id', align: 'center' as const });
  }
  return base;
});

const openAddDialog = () => {
  editingMember.value = null;
  memberDialogOpen.value = true;
};

const openEditDialog = (member: Membership) => {
  editingMember.value = member;
  memberDialogOpen.value = true;
};

const openDeleteDialog = (member: Membership) => {
  deletingMember.value = member;
  deleteDialogOpen.value = true;
};

const handleSaveMember = async (payload: {
  name: string;
  email: string;
  role: TenantMembershipRole;
  isActive: boolean;
  investorId: number | null;
  tenantRoleId: number | null;
}) => {
  if (!tenantId.value || !payload.email.trim()) return;

  if (editingMember.value) {
    const result = await membershipStore.updateMembership({
      id: editingMember.value.id,
      name: payload.name || null,
      role: payload.role,
      is_active: payload.isActive,
      tenant_role_id: payload.tenantRoleId,
    });
    if (result.success) {
      showSuccessNotification('Member updated.');
      memberDialogOpen.value = false;
      await membersQuery.refetch();
    } else {
      showErrorNotification(result.error || 'Failed to update member.');
    }
    return;
  }

  const result = await membershipStore.createMembership({
    tenant_id: tenantId.value,
    name: payload.name || null,
    email: payload.email,
    role: payload.role,
    is_active: payload.isActive,
    investor_id: payload.investorId || null,
    tenant_role_id: payload.tenantRoleId,
  });
  if (result.success) {
    showSuccessNotification('Member added.');
    memberDialogOpen.value = false;
    await membersQuery.refetch();
  } else {
    showErrorNotification(result.error || 'Failed to add member.');
  }
};

const onChangeMemberRole = async (member: Membership, roleId: number) => {
  const { error } = await supabase.rpc('assign_membership_role', {
    p_membership_id: member.id,
    p_tenant_role_id: roleId,
  });
  if (error) {
    showErrorNotification(error.message || 'Failed to update role.');
  } else {
    showSuccessNotification('Member role updated.');
  }
  await membersQuery.refetch();
};

const onToggleActive = async (member: Membership, isActive: boolean) => {
  const result = await membershipStore.updateMembership({
    id: member.id,
    is_active: isActive,
  });
  if (result.success) {
    showSuccessNotification('Member status updated.');
  } else {
    showErrorNotification(result.error || 'Failed to update status.');
  }
  await membersQuery.refetch();
};

const confirmDeleteMember = async () => {
  if (!deletingMember.value) return;
  const result = await membershipStore.deleteMembership({ id: deletingMember.value.id });
  if (result.success) {
    showSuccessNotification('Member removed.');
    deleteDialogOpen.value = false;
    deletingMember.value = null;
    await membersQuery.refetch();
  } else {
    showErrorNotification(result.error || 'Failed to remove member.');
  }
};
</script>
