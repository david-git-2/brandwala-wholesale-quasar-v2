<template>
  <div class="tenant-members-panel column q-gutter-y-md">
    <div class="row items-center justify-between q-gutter-sm">
      <div class="text-caption text-weight-bold tenant-members-panel__heading">
        Tenant &amp; Access Members
      </div>
      <TfBtn
        v-if="isAdmin"
        variant="primary"
        size="sm"
        icon="ph ph-user-plus"
        label="Add Member"
        @click="openAddDialog"
      />
    </div>

    <div v-if="membersQuery.isLoading.value" class="q-py-sm">
      <TfSkeletonRows :rows="5" :cols="4" />
    </div>

    <q-card v-else flat bordered class="tenant-members-panel__card">
      <q-markup-table flat dense wrap-cells>
        <thead>
          <tr>
            <th class="text-left">Name / Email</th>
            <th class="text-center">Role</th>
            <th class="text-center">Active</th>
            <th v-if="isAdmin" class="text-right">Actions</th>
          </tr>
        </thead>
        <tbody>
          <tr v-if="members.length === 0">
            <td
              :colspan="isAdmin ? 4 : 3"
              class="text-center q-pa-lg text-caption tenant-members-panel__meta"
            >
              No members added to this tenant yet.
            </td>
          </tr>
          <tr v-for="member in members" :key="member.id">
            <td>
              <div class="text-weight-bold tenant-members-panel__name">
                {{ member.name || member.email }}
              </div>
              <div v-if="member.name" class="text-caption tenant-members-panel__meta">
                {{ member.email }}
              </div>
              <div v-if="member.investor_id" class="text-caption tenant-members-panel__meta">
                Linked Investor: {{ investorNameById(member.investor_id) }}
              </div>
            </td>
            <td class="text-center">
              <TfStatusBadge status="info" :label="roleLabel(member)" />
            </td>
            <td class="text-center">
              <q-icon
                :name="member.is_active ? 'ph ph-check-circle' : 'ph ph-x-circle'"
                :color="member.is_active ? 'positive' : undefined"
                :class="{ 'tenant-members-panel__inactive-icon': !member.is_active }"
                size="18px"
              />
            </td>
            <td v-if="isAdmin" class="text-right">
              <div class="row items-center justify-end no-wrap q-gutter-xs">
                <TfBtn
                  variant="icon"
                  icon="ph ph-pencil-simple"
                  aria-label="Edit member"
                  @click="openEditDialog(member)"
                >
                  <q-tooltip>Edit member</q-tooltip>
                </TfBtn>
                <TfBtn
                  variant="icon"
                  icon="ph ph-trash"
                  color="negative"
                  aria-label="Remove member"
                  :disable="!canManageMember(member)"
                  @click="openDeleteDialog(member)"
                >
                  <q-tooltip>
                    {{
                      canManageMember(member)
                        ? 'Remove member'
                        : 'Owner or manager can only be removed by a superadmin'
                    }}
                  </q-tooltip>
                </TfBtn>
              </div>
            </td>
          </tr>
        </tbody>
      </q-markup-table>
    </q-card>

    <AddMemberDialog
      v-model="memberDialogOpen"
      selected-member-role="staff"
      :app-roles="appRoles"
      :investor-options="investorOptions"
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
import { useQueryClient } from '@tanstack/vue-query';
import { supabase } from 'src/boot/supabase';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useMembershipStore } from 'src/modules/tenant/submodules/membership/stores/membershipStore';
import type { Membership, TenantMembershipRole } from 'src/modules/tenant/submodules/membership/types';
import { accessControlQueryKeys } from 'src/modules/tenant/submodules/access_control/shared/queryKeys/accessControlQueryKeys';
import {
  useInvestorsQuery,
  useTenantMembersQuery,
  useTenantRolesQuery,
} from 'src/modules/tenant/submodules/access_control/composables/useAccessControlQueries';
import AddMemberDialog from 'src/modules/tenant/submodules/access_control/components/dialogs/AddMemberDialog.vue';
import DeleteMemberDialog from 'src/modules/tenant/submodules/access_control/components/dialogs/DeleteMemberDialog.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

const authStore = useAuthStore();
const membershipStore = useMembershipStore();
const queryClient = useQueryClient();

const tenantId = computed(() => authStore.selectedTenant?.id ?? null);
const isAdmin = computed(() => authStore.isAdmin);
const isSuperadmin = computed(() => authStore.access?.matchedRole === 'superadmin');
const queriesEnabled = computed(() => Boolean(tenantId.value));
const appScope = ref<'app' | 'shop'>('app');

const membersQuery = useTenantMembersQuery(tenantId, queriesEnabled);
const rolesQuery = useTenantRolesQuery(tenantId, appScope, queriesEnabled);
const investorsQuery = useInvestorsQuery(queriesEnabled);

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

const investors = computed(() =>
  ((investorsQuery.data.value ?? []) as Array<{ id: number; name: string }>),
);

const investorOptions = computed(() =>
  investors.value.map((inv) => ({ label: inv.name, value: inv.id })),
);

const investorNameById = (id: number) =>
  investors.value.find((inv) => inv.id === id)?.name ?? `#${id}`;

const members = computed(() => (membersQuery.data.value ?? []) as Membership[]);

const canManageMember = (member: Membership) => {
  if (isSuperadmin.value) return true;
  if (!isAdmin.value) return false;
  return ['staff', 'viewer', 'investor'].includes(member.role);
};

const roleLabel = (member: Membership) => {
  const found = appRoles.value.find((r) => r.id === member.tenant_role_id);
  return found?.name || member.role;
};

const invalidateMembers = async () => {
  if (!tenantId.value) return;
  await queryClient.invalidateQueries({
    queryKey: accessControlQueryKeys.tenantMembers(tenantId.value),
  });
};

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
    if (!canManageMember(editingMember.value)) {
      const { error } = await supabase.rpc('update_membership_name', {
        p_membership_id: editingMember.value.id,
        p_name: payload.name || '',
      });
      if (error) {
        showErrorNotification(error.message || 'Failed to update member name.');
        return;
      }
      if (
        editingMember.value.role !== 'owner' &&
        payload.tenantRoleId &&
        payload.tenantRoleId !== editingMember.value.tenant_role_id
      ) {
        const { error: roleError } = await supabase.rpc('assign_membership_role', {
          p_membership_id: editingMember.value.id,
          p_tenant_role_id: payload.tenantRoleId,
        });
        if (roleError) {
          showErrorNotification(roleError.message || 'Name updated, but failed to update role.');
          await invalidateMembers();
          return;
        }
      }
      showSuccessNotification('Member updated.');
      memberDialogOpen.value = false;
      editingMember.value = null;
      await invalidateMembers();
      return;
    }

    const result = await membershipStore.updateMembership({
      id: editingMember.value.id,
      name: payload.name || null,
      role: payload.role,
      is_active: payload.isActive,
      investor_id: payload.investorId || null,
      tenant_role_id: payload.tenantRoleId,
    });
    if (result.success) {
      showSuccessNotification('Member updated.');
      memberDialogOpen.value = false;
      editingMember.value = null;
      await invalidateMembers();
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
    await invalidateMembers();
  } else {
    showErrorNotification(result.error || 'Failed to add member.');
  }
};

const confirmDeleteMember = async () => {
  if (!deletingMember.value) return;
  const result = await membershipStore.deleteMembership({ id: deletingMember.value.id });
  if (result.success) {
    showSuccessNotification('Member removed.');
    deleteDialogOpen.value = false;
    deletingMember.value = null;
    await invalidateMembers();
  } else {
    showErrorNotification(result.error || 'Failed to remove member.');
  }
};
</script>

<style scoped>
.tenant-members-panel__heading {
  color: var(--tf-neutral-ink);
}

.tenant-members-panel__card {
  border-radius: var(--tf-radius-sm);
}

.tenant-members-panel__name {
  color: var(--tf-neutral-ink);
}

.tenant-members-panel__meta {
  color: var(--tf-neutral-muted);
}

.tenant-members-panel__inactive-icon {
  color: var(--tf-neutral-chrome);
}
</style>
