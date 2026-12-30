<template>
  <q-dialog :model-value="modelValue" persistent @update:model-value="$emit('update:modelValue', $event)">
    <q-card style="min-width: 420px; border-radius: 12px">
      <q-card-section class="row items-center q-pb-none">
        <div class="text-h6 text-weight-bold">
          {{ dialogTitle }}
        </div>
        <q-space />
        <q-btn v-close-popup icon="ph ph-x" flat round dense aria-label="Close" />
      </q-card-section>

      <q-card-section class="q-py-md q-gutter-md">
        <q-input
          v-model="name"
          label="Name"
          placeholder="Full name (optional)"
          outlined
          dense
          hide-bottom-space
          class="soft-input"
        />
        <q-input
          v-model="email"
          label="Email"
          type="email"
          outlined
          dense
          hide-bottom-space
          :disable="isEdit"
          class="soft-input"
        />

        <q-select
          v-if="hasAppRoles"
          v-model="tenantRoleId"
          outlined
          dense
          hide-bottom-space
          label="Role"
          :disable="isOwnerMember"
          :options="appRoleOptions"
          emit-value
          map-options
          class="soft-input"
        />
        <q-select
          v-else
          v-model="role"
          outlined
          dense
          hide-bottom-space
          label="Role"
          :disable="isOwnerMember"
          :options="memberRoleOptions"
          emit-value
          map-options
          class="soft-input"
        />

        <q-select
          v-if="resolvedRole === 'investor' && investorOptions.length > 0"
          v-model="investorId"
          outlined
          dense
          hide-bottom-space
          clearable
          label="Link Investor Profile"
          emit-value
          map-options
          :options="investorOptions"
          class="soft-input"
        />

        <div class="row items-center justify-between">
          <div class="text-subtitle2 text-grey-8">Status</div>
          <q-toggle
            v-model="isActive"
            :label="isActive ? 'Active' : 'Inactive'"
            :disable="isOwnerMember"
            color="positive"
            keep-color
          />
        </div>
      </q-card-section>

      <q-card-actions align="right" class="q-pa-md">
        <q-btn v-close-popup flat no-caps label="Cancel" />
        <q-btn
          color="primary"
          unelevated
          class="pill-btn"
          no-caps
          label="Save"
          :disable="!email.trim()"
          @click="handleSave"
        />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import type { Membership, TenantMembershipRole } from 'src/modules/tenant/submodules/membership/types';

type AppRoleOption = {
  id: number;
  name: string;
  source_app_role?: string | null;
};

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    selectedMemberRole?: TenantMembershipRole;
    investorOptions?: { label: string; value: number }[];
    appRoles?: AppRoleOption[];
    initialMember?: Membership | null;
  }>(),
  {
    selectedMemberRole: 'staff',
    investorOptions: () => [],
    appRoles: () => [],
    initialMember: null,
  },
);

const emit = defineEmits<{
  (e: 'update:modelValue', value: boolean): void;
  (
    e: 'save',
    payload: {
      name: string;
      email: string;
      role: TenantMembershipRole;
      isActive: boolean;
      investorId: number | null;
      tenantRoleId: number | null;
    },
  ): void;
}>();

const name = ref('');
const email = ref('');
const role = ref<TenantMembershipRole>('staff');
const tenantRoleId = ref<number | null>(null);
const isActive = ref(true);
const investorId = ref<number | null>(null);

const isEdit = computed(() => Boolean(props.initialMember));
const isOwnerMember = computed(() => props.initialMember?.role === 'owner');
const hasAppRoles = computed(() => props.appRoles.length > 0);
const appRoleOptions = computed(() =>
  props.appRoles.map((r) => ({ label: r.name, value: r.id })),
);
const resolvedRole = computed<TenantMembershipRole>(() => {
  if (isOwnerMember.value) return 'owner';
  const selectedAppRole = props.appRoles.find((r) => r.id === tenantRoleId.value);
  return (selectedAppRole?.source_app_role as TenantMembershipRole | undefined) || role.value;
});

const dialogTitle = computed(() => {
  if (isEdit.value) return 'Edit Member';
  if (props.selectedMemberRole === 'viewer') return 'Add Viewer';
  if (props.selectedMemberRole === 'investor') return 'Add Investor';
  if (props.selectedMemberRole === 'manager') return 'Add Manager';
  return 'Add Member';
});

const memberRoleOptions = [
  { label: 'Admin', value: 'admin' },
  { label: 'Staff', value: 'staff' },
  { label: 'Viewer', value: 'viewer' },
  { label: 'Investor', value: 'investor' },
];

watch(
  () => props.modelValue,
  (val) => {
    if (!val) return;
    if (props.initialMember) {
      name.value = props.initialMember.name ?? '';
      email.value = props.initialMember.email;
      role.value = (props.initialMember.role as TenantMembershipRole) || 'staff';
      tenantRoleId.value = props.initialMember.tenant_role_id ?? null;
      isActive.value = props.initialMember.is_active;
      investorId.value = props.initialMember.investor_id ?? null;
      return;
    }
    name.value = '';
    email.value = '';
    role.value = props.selectedMemberRole;
    isActive.value = true;
    investorId.value = null;
    if (props.appRoles.length > 0) {
      const matched =
        props.appRoles.find((r) => r.source_app_role === props.selectedMemberRole) ??
        props.appRoles.find((r) => r.source_app_role === 'staff') ??
        props.appRoles[0];
      tenantRoleId.value = matched?.id ?? null;
    } else {
      tenantRoleId.value = null;
    }
  },
);

const handleSave = () => {
  emit('save', {
    name: name.value.trim(),
    email: email.value.trim(),
    role: resolvedRole.value,
    isActive: isActive.value,
    investorId: resolvedRole.value === 'investor' ? investorId.value : null,
    tenantRoleId: tenantRoleId.value,
  });
};
</script>

<style scoped>
.pill-btn {
  border-radius: 8px;
}

.soft-input {
  border-radius: 8px;
}
</style>
