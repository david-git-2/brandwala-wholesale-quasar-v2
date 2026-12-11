import {
  createAccessGuard,
  type AccessRole,
} from 'src/modules/workspace/submodules/auth/guards/accessGuard';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  getProxyLoginRouteLocation,
  getProxySelectGroupRouteLocation,
  getTenantSlugFromRoute,
} from 'src/modules/tenant/utils/tenantRouteContext';
import type { LocationQueryRaw } from 'vue-router';

const PROXY_PORTAL_ROLES: AccessRole[] = [
  'proxy_customer_admin',
  'proxy_customer_staff',
  'proxy_supplier_admin',
  'proxy_supplier_staff',
];

export const createProxyAccessGuard = () =>
  createAccessGuard({
    loginRoute: (to) => getProxyLoginRouteLocation(to, { redirect: to.fullPath }),
    requiredScope: 'proxy',
    requireTenantContext: true,
    requireCustomerGroup: true,
    missingCustomerGroupRoute: (to) =>
      getProxySelectGroupRouteLocation(to, { redirect: to.fullPath }),
    allowedRoles: PROXY_PORTAL_ROLES,
  });

export const createProxySelectGroupGuard = () => {
  return (to: {
    fullPath: string;
    params?: Record<string, unknown>;
    query?: LocationQueryRaw;
  }) => {
    const authStore = useAuthStore();
    if (!authStore.isAuthenticated || authStore.scope !== 'proxy' || !authStore.tenantId) {
      return getProxyLoginRouteLocation(to, { redirect: to.fullPath });
    }
    const routeTenantSlug = getTenantSlugFromRoute(to);
    if (routeTenantSlug && authStore.tenantSlug && routeTenantSlug !== authStore.tenantSlug) {
      return getProxyLoginRouteLocation(to, { redirect: to.fullPath });
    }
    return true;
  };
};