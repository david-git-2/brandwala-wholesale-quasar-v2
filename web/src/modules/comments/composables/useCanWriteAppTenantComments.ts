import { computed } from 'vue';
import type { AccessRole } from 'src/modules/workspace/submodules/auth/guards/accessGuard';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';

const APP_COMMENT_WRITE_ROLES = new Set<AccessRole>([
  'superadmin',
  'admin',
  'owner',
  'manager',
  'staff',
]);

/** Mirrors `can_write_app_tenant_tasks` for app-scoped comment UI. */
export function useCanWriteAppTenantComments() {
  const authStore = useAuthStore();

  return computed(() => {
    if (authStore.scope !== 'app') return false;
    const role = authStore.matchedRole;
    return role != null && APP_COMMENT_WRITE_ROLES.has(role);
  });
}