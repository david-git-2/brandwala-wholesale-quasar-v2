<template>
  <div class="access-control-detail column col min-width-0 full-height">
    <div class="row items-center justify-between q-px-sm q-py-sm q-col-gutter-sm">
      <div class="col min-width-0">
        <div class="text-subtitle2 text-weight-bold">Roles &amp; access</div>
        <div class="text-caption text-grey-7">
          Switch roles to edit module × action rights for this scope.
        </div>
      </div>
      <div class="col-auto">
        <TfBtn
          color="primary"
          unelevated
          icon="ph ph-plus"
          label="Create Role"
          data-test="access-control-create-role"
          @click="emit('create-role')"
        />
      </div>
    </div>

    <q-separator />

    <div v-if="isLoading" class="q-pa-sm text-grey-7">Loading roles...</div>

    <div v-else-if="!roles.length" class="q-pa-md text-grey-7 text-center">
      No roles defined for this scope. Create a role to configure access.
    </div>

    <template v-else>
      <div class="q-px-sm q-pt-sm">
        <div class="row items-center justify-between q-col-gutter-sm">
          <div class="col min-width-0">
            <TfDrawerSectionTabs
              v-model="selectedRoleTab"
              :tabs="roleTabs"
              aria-label="Roles in scope"
            />
          </div>
          <div
            v-if="selectedRole && !selectedRole.is_system"
            class="col-auto row items-center q-gutter-xs"
          >
            <q-btn
              flat
              dense
              round
              icon="ph ph-pencil-simple"
              color="grey-7"
              aria-label="Edit role"
              :ripple="false"
              @click="emit('edit-role', selectedRole)"
            />
            <q-btn
              flat
              dense
              round
              icon="ph ph-trash"
              color="negative"
              aria-label="Delete role"
              :ripple="false"
              @click="emit('delete-role', selectedRole)"
            />
          </div>
        </div>
        <div v-if="selectedRole" class="text-caption text-grey-6 font-mono q-mt-xs q-mb-sm">
          {{ selectedRole.slug }}
          <q-badge
            v-if="selectedRole.is_admin"
            dense
            color="purple"
            class="q-ml-xs"
            label="Admin"
          />
        </div>
      </div>

      <div class="col scroll q-px-sm">
        <RoleGrantAccessMatrix
          :loading="grantLoading"
          :page-error="grantError"
          :grouped-actions="groupedActions"
          :saving-map="savingMap"
          :is-allowed="isAllowed"
          :is-section-busy="isSectionBusy"
          :is-section-fully-allowed="isSectionFullyAllowed"
          :is-section-fully-denied="isSectionFullyDenied"
          @toggle-grant="toggleGrant"
          @set-section-grants="setSectionGrants"
        />
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import { useRoleGrantAccess } from '../composables/useRoleGrantAccess';
import RoleGrantAccessMatrix from './RoleGrantAccessMatrix.vue';

export interface AccessControlRole {
  id: number;
  name: string;
  slug: string;
  is_admin: boolean;
  is_system?: boolean;
  scope?: string;
}

const props = defineProps<{
  roles: AccessControlRole[];
  isLoading: boolean;
}>();

const selectedRoleId = defineModel<number | null>('selectedRoleId', { required: true });

const emit = defineEmits<{
  (e: 'create-role'): void;
  (e: 'edit-role', role: AccessControlRole): void;
  (e: 'delete-role', role: AccessControlRole): void;
}>();

const roleTabs = computed(() =>
  props.roles.map((role) => ({
    name: role.id,
    label: role.name,
  })),
);

const selectedRoleTab = computed({
  get: () => selectedRoleId.value ?? props.roles[0]?.id ?? '',
  set: (val: string | number) => {
    selectedRoleId.value = typeof val === 'number' ? val : Number(val);
  },
});

const selectedRole = computed(
  () => props.roles.find((r) => r.id === selectedRoleId.value) ?? null,
);

const grantRoleId = computed(() => selectedRoleId.value);

const {
  loading: grantLoading,
  pageError: grantError,
  groupedActions,
  savingMap,
  isAllowed,
  isSectionBusy,
  isSectionFullyAllowed,
  isSectionFullyDenied,
  toggleGrant,
  setSectionGrants,
} = useRoleGrantAccess(grantRoleId);
</script>