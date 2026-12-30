<template>
  <q-page class="q-pa-md">
    <section class="row items-center justify-between q-col-gutter-md q-mb-md">
      <div class="col">
        <app-page-header
          title="Module Features"
          subtitle="Manage which modules are active for this workspace."
          eyebrow="SETTINGS"
        />
      </div>
      <div v-if="tenant" class="col-auto">
        <q-chip
          dense
          square
          class="status-chip"
          :style="tenant.is_active ? activeStatusStyle : inactiveStatusStyle"
        >
          <span
            class="status-dot"
            :style="{ backgroundColor: tenant.is_active ? '#2f8b5d' : '#66758c' }"
          />
          {{ tenant.is_active ? 'Active' : 'Inactive' }}
        </q-chip>
      </div>
    </section>

    <q-banner v-if="pageError" class="bg-negative text-white q-mb-md" rounded role="alert">
      {{ pageError }}
    </q-banner>

    <PageInitialLoader v-if="pageLoading" />

    <template v-else>
      <div v-if="!tenant" class="text-grey-7 q-pa-lg text-center">Tenant not found.</div>

      <ModuleFeaturesTab
        v-else
        :tenant-id="tenantId"
        :can-manage-modules="canManageModules"
        :is-loading="tenantModulesQuery.isLoading.value"
        :available-modules="availableModules"
        :modules="modules"
        @add-feature="addTenantFeature"
        @remove-feature="removeTenantFeature"
      />
    </template>
  </q-page>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue';
import AppPageHeader from 'src/components/ui/AppPageHeader.vue';
import PageInitialLoader from 'src/components/PageInitialLoader.vue';
import ModuleFeaturesTab from 'src/modules/tenant/submodules/access_control/components/tabs/ModuleFeaturesTab.vue';
import {
  useCatalogModulesQuery,
  useTenantModulesQuery,
} from 'src/modules/tenant/submodules/access_control/composables/useAccessControlQueries';
import { useModuleStore } from 'src/modules/tenant/submodules/feature_catalog/stores/moduleStore';
import { useTenantModuleStore } from 'src/modules/tenant/stores/tenantModuleStore';
import { useTenantStore } from 'src/modules/tenant/stores/tenantStore';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import type { Tenant } from 'src/modules/tenant/types';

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
const tenantModuleStore = useTenantModuleStore();
const moduleStore = useModuleStore();

const tenantId = computed(() => authStore.tenantId);
const tenant = computed<Tenant | null>(
  () => tenantStore.items.find((t) => t.id === tenantId.value) || null,
);

const pageLoading = ref(false);
const pageError = ref<string | null>(null);

const queriesEnabled = computed(() => true);

const canManageModules = computed(
  () => authStore.matchedRole === 'superadmin' && authStore.scope === 'platform',
);

const tenantModulesQuery = useTenantModulesQuery(tenantId, queriesEnabled);
const catalogModulesQuery = useCatalogModulesQuery(queriesEnabled);

const modules = computed(() => tenantModulesQuery.data.value || []);

const availableModules = computed(() => {
  const catalog = catalogModulesQuery.data.value || [];
  const activeKeys = (tenantModulesQuery.data.value || []).map((m) => m.module_key);
  return catalog.filter((m) => !m.parent_module_key && !activeKeys.includes(m.key));
});

const addTenantFeature = async (moduleKey: string) => {
  if (!tenantId.value) return;
  const childSubmodules = moduleStore.submodulesOf(moduleKey).map((sub) => sub.key);
  const result = await tenantModuleStore.createTenantModuleWithSubmodules(
    tenantId.value,
    moduleKey,
    childSubmodules,
  );
  if (!result.success) {
    pageError.value = result.error ?? 'Failed to add feature and submodules';
  } else {
    void tenantModulesQuery.refetch();
  }
};

const removeTenantFeature = async (id: number) => {
  if (!tenantId.value) return;
  const targetModule = (tenantModulesQuery.data.value || []).find((m) => m.id === id);
  if (!targetModule) return;

  const parentKey = targetModule.module_key;
  const childSubmodules = moduleStore.submodulesOf(parentKey).map((sub) => sub.key);
  const keysToDelete = [parentKey, ...childSubmodules];

  const result = await tenantModuleStore.deleteTenantModuleWithSubmodules(
    tenantId.value,
    keysToDelete,
  );
  if (!result.success) {
    pageError.value = result.error ?? 'Failed to remove feature and submodules';
  } else {
    void tenantModulesQuery.refetch();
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
    pageError.value = 'Failed to load workspace details.';
  } finally {
    pageLoading.value = false;
  }
};

onMounted(() => {
  void loadPageData();
});
</script>

<style scoped>
.status-chip {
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