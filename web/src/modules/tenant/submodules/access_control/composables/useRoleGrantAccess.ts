import { computed, ref, watch, type Ref } from 'vue';
import { supabase } from 'src/boot/supabase';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showSuccessNotification } from 'src/utils/appFeedback';
import {
  formatModuleKey,
  groupActionsForGrantMatrix,
  type GrantDisplayGroup,
} from '../utils/grantDisplayGroups';

export interface TenantRoleDetail {
  id: number;
  name: string;
  slug?: string;
  scope: 'app' | 'shop';
  is_admin?: boolean;
  is_system?: boolean;
}

export function useRoleGrantAccess(roleId: Ref<number | null | undefined>) {
  const authStore = useAuthStore();

  const role = ref<TenantRoleDetail | null>(null);
  const grants = ref<any[]>([]);
  const moduleActions = ref<any[]>([]);
  const tenantActiveModuleKeys = ref<string[]>([]);
  const loading = ref(false);
  const pageError = ref<string | null>(null);
  const savingMap = ref<Record<string, boolean>>({});
  const sectionSavingMap = ref<Record<string, boolean>>({});

  const groupedActions = computed(() => {
    const allowed = new Set(tenantActiveModuleKeys.value);
    const activeActions = moduleActions.value.filter((action) => allowed.has(action.module_key));
    return groupActionsForGrantMatrix(activeActions);
  });

  const isAllowed = (moduleKey: string, action: string): boolean => {
    const grant = grants.value.find((g) => g.module_key === moduleKey && g.action === action);
    return grant ? Boolean(grant.allowed) : false;
  };

  const isSectionBusy = (displayKey: string): boolean => Boolean(sectionSavingMap.value[displayKey]);

  const isSectionFullyAllowed = (mod: GrantDisplayGroup): boolean =>
    mod.actions.every((act) => isAllowed(act.module_key, act.action));

  const isSectionFullyDenied = (mod: GrantDisplayGroup): boolean =>
    mod.actions.every((act) => !isAllowed(act.module_key, act.action));

  const resetState = () => {
    role.value = null;
    grants.value = [];
    moduleActions.value = [];
    tenantActiveModuleKeys.value = [];
    savingMap.value = {};
    sectionSavingMap.value = {};
  };

  const loadData = async () => {
    const id = roleId.value;
    if (id == null) {
      resetState();
      loading.value = false;
      pageError.value = null;
      return;
    }

    if (!Number.isFinite(id) || id <= 0) {
      pageError.value = 'Invalid role ID.';
      loading.value = false;
      resetState();
      return;
    }

    loading.value = true;
    pageError.value = null;

    try {
      const { data: roleData, error: roleError } = await supabase.rpc('get_tenant_role_detail', {
        p_role_id: id,
      });

      if (roleError) {
        pageError.value = roleError.message;
        return;
      }

      if (!roleData) {
        pageError.value = 'Role not found.';
        resetState();
        return;
      }

      role.value = roleData as TenantRoleDetail;

      const tenantId = authStore.tenantId;
      if (!tenantId) {
        pageError.value = 'Tenant context is required.';
        return;
      }

      const [actionsResult, keysResult, grantsResult] = await Promise.all([
        supabase.rpc('list_configurable_module_actions', {
          p_scope: roleData.scope,
          p_tenant_id: tenantId,
        }),
        supabase.rpc('get_active_module_keys_for_tenant', {
          p_tenant_id: tenantId,
        }),
        supabase.rpc('list_tenant_role_grants', {
          p_tenant_role_id: id,
        }),
      ]);

      if (actionsResult.error) {
        pageError.value = actionsResult.error.message;
        return;
      }
      if (keysResult.error) {
        pageError.value = keysResult.error.message;
        return;
      }
      if (grantsResult.error) {
        pageError.value = grantsResult.error.message;
        return;
      }

      moduleActions.value = actionsResult.data || [];
      tenantActiveModuleKeys.value = keysResult.data || [];
      grants.value = grantsResult.data || [];
    } catch (err: any) {
      pageError.value = err.message || 'Failed to load grants data';
    } finally {
      loading.value = false;
    }
  };

  const applyLocalGrant = (moduleKey: string, action: string, allowed: boolean) => {
    const id = roleId.value;
    const existingIndex = grants.value.findIndex(
      (g) => g.module_key === moduleKey && g.action === action,
    );

    if (existingIndex >= 0) {
      grants.value[existingIndex] = {
        ...grants.value[existingIndex],
        allowed,
      };
      return;
    }

    grants.value.push({
      tenant_role_id: id,
      module_key: moduleKey,
      action,
      allowed,
    });
  };

  const upsertGrant = async (moduleKey: string, action: string, allowed: boolean) => {
    const id = roleId.value;
    if (id == null) return;

    const { error } = await supabase.rpc('upsert_tenant_role_grant', {
      p_tenant_role_id: id,
      p_module_key: moduleKey,
      p_action: action,
      p_allowed: allowed,
    });

    if (error) {
      throw new Error(error.message);
    }

    applyLocalGrant(moduleKey, action, allowed);
  };

  const toggleGrant = async (moduleKey: string, action: string, allowed: boolean) => {
    const key = `${moduleKey}:${action}`;
    savingMap.value[key] = true;
    pageError.value = null;

    try {
      await upsertGrant(moduleKey, action, allowed);
      showSuccessNotification(`Grant rules updated for ${formatModuleKey(moduleKey)}: ${action}`);
    } catch (err: any) {
      pageError.value = err.message || 'Failed to update grant rule';
    } finally {
      savingMap.value[key] = false;
    }
  };

  const setSectionGrants = async (mod: GrantDisplayGroup, allowed: boolean) => {
    const targets = mod.actions.filter((act) => isAllowed(act.module_key, act.action) !== allowed);
    if (targets.length === 0) return;

    sectionSavingMap.value[mod.displayKey] = true;
    pageError.value = null;

    for (const act of targets) {
      savingMap.value[`${act.module_key}:${act.action}`] = true;
    }

    try {
      await Promise.all(targets.map((act) => upsertGrant(act.module_key, act.action, allowed)));
      showSuccessNotification(
        `${allowed ? 'Enabled' : 'Disabled'} all actions for ${mod.displayTitle}`,
      );
    } catch (err: any) {
      pageError.value = err.message || 'Failed to update section grants';
    } finally {
      for (const act of targets) {
        savingMap.value[`${act.module_key}:${act.action}`] = false;
      }
      sectionSavingMap.value[mod.displayKey] = false;
    }
  };

  watch(
    roleId,
    () => {
      void loadData();
    },
    { immediate: true },
  );

  return {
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
    loadData,
  };
}