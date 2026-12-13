import type { RouteRecordRaw } from 'vue-router';
import { createAccessGuard } from 'src/modules/workspace/submodules/auth/guards/accessGuard';
import {
  getAppRouteLocation,
  getTenantSlugFromRoute,
  validateAppRouteTenantSlug,
} from 'src/modules/tenant/utils/tenantRouteContext';
const appLoginLinksGuard = createAccessGuard({
  loginRoute: 'admin-login-page',
  requiredScope: 'app',
  allowedRoles: ['admin', 'staff', 'viewer'],
  validateAccess: ({ authStore, to }) => validateAppRouteTenantSlug({ authStore, to }),
});

const tenantRoutes: RouteRecordRaw[] = [
  // SUPERADMIN ROUTES
  {
    path: '/platform/tenants',
    component: () => import('layouts/PlatformLayout.vue'),
    name: 'platform-tenants',
    beforeEnter: createAccessGuard({
      loginRoute: 'superadmin-login-page',
      requiredScope: 'platform',
      allowedRoles: ['superadmin'],
    }),
    children: [
      {
        path: '',
        name: 'tenant-list',
        component: () => import('../pages/TenantPage.vue'),
      },
      {
        path: ':id',
        name: 'tenant-details',
        component: () => import('../pages/TenantDetailsPage.vue'),
        props: true,
      },
    ],
  },

  // ADMIN ROUTES
  {
    path: '/app/login-links',
    component: () => import('layouts/AppLayout.vue'),
    name: 'admin-login-links',
    children: [
      {
        path: '',
        name: 'login-links-page',
        component: () => import('../pages/LoginLinksPage.vue'),
        beforeEnter: appLoginLinksGuard,
        meta: {
          title: 'Login links',
          headerTitle: 'Login links',
        },
      },
    ],
  },
  {
    path: '/app/tenants',
    component: () => import('layouts/AppLayout.vue'),
    name: 'admin-tenants',
    children: [
      {
        path: '',
        name: 'admin-tenant-list',
        redirect: { name: 'login-links-page' },
      },
      {
        path: ':id',
        name: 'admin-tenant-details',
        component: () => import('../pages/AdminTenantDetailsPage.vue'),
        props: true,
        beforeEnter: createAccessGuard({
          loginRoute: 'admin-login-page',
          requiredScope: 'app',
          allowedRoles: ['admin'],
          requireTenantContext: true,
          validateAccess: ({ authStore, to }) => {
            const selectedTenantId = authStore.selectedTenant?.id;
            const routeTenantId = Number(to.params?.id);
            const routeTenantSlug = getTenantSlugFromRoute(to);
            const selectedTenantSlug = authStore.selectedTenant?.slug ?? null;

            if (!selectedTenantId) {
              return { name: 'admin-tenant-list' };
            }

            if (
              Number.isFinite(routeTenantId) &&
              routeTenantSlug === selectedTenantSlug &&
              routeTenantId === selectedTenantId
            ) {
              return true;
            }

            return getAppRouteLocation(
              {
                ...to,
                name: 'admin-tenant-details',
                params: {
                  ...(to.params ?? {}),
                  id: selectedTenantId,
                },
              },
              selectedTenantSlug,
            );
          },
        }),
      },
      {
        path: ':id/customer-groups',
        name: 'admin-tenant-customer-groups',
        redirect: (to) => {
          const tenantSlug = getTenantSlugFromRoute(to);
          const path = tenantSlug ? `/${tenantSlug}/app/people` : '/app/people';
          return { path, query: { tab: 'customer' } };
        },
      },
      {
        path: ':id/staff',
        name: 'admin-tenant-staff',
        redirect: (to) => {
          const tenantSlug = getTenantSlugFromRoute(to);
          return tenantSlug ? `/${tenantSlug}/app/people` : '/app/people';
        },
      },
      {
        path: ':id/investors',
        name: 'admin-tenant-investors',
        redirect: (to) => {
          const tenantSlug = getTenantSlugFromRoute(to);
          return tenantSlug
            ? `/${tenantSlug}/app/access-control/investors`
            : '/app/access-control/investors';
        },
      },
      {
        path: ':id/modules',
        name: 'admin-tenant-modules',
        redirect: (to) => {
          const tenantSlug = getTenantSlugFromRoute(to);
          return tenantSlug
            ? `/${tenantSlug}/app/settings/module-features`
            : '/app/settings/module-features';
        },
      },
      {
        path: ':id/preferences',
        name: 'admin-tenant-preferences',
        component: () => import('../pages/AdminTenantPreferencesPage.vue'),
        props: true,
        beforeEnter: createAccessGuard({
          loginRoute: 'admin-login-page',
          requiredScope: 'app',
          allowedRoles: ['admin'],
          requireTenantContext: true,
          validateAccess: ({ authStore, to }) => {
            const selectedTenantId = authStore.selectedTenant?.id;
            const routeTenantId = Number(to.params?.id);
            const routeTenantSlug = getTenantSlugFromRoute(to);
            const selectedTenantSlug = authStore.selectedTenant?.slug ?? null;

            if (!selectedTenantId) {
              return { name: 'admin-tenant-list' };
            }

            if (
              Number.isFinite(routeTenantId) &&
              routeTenantId === selectedTenantId &&
              routeTenantSlug === selectedTenantSlug
            ) {
              return true;
            }

            return getAppRouteLocation(
              {
                ...to,
                name: 'admin-tenant-preferences',
                params: {
                  ...(to.params ?? {}),
                  id: selectedTenantId,
                },
              },
              selectedTenantSlug,
            );
          },
        }),
      },
    ],
  },
  // ROLE & SETTINGS ROUTES
  {
    path: '/app/settings',
    component: () => import('layouts/AppLayout.vue'),
    name: 'admin-settings',
    children: [
      {
        path: '',
        name: 'app-settings-overview',
        component: () => import('src/modules/tenant/submodules/settings/pages/AppSettingsOverviewPage.vue'),
        beforeEnter: createAccessGuard({
          loginRoute: 'admin-login-page',
          requiredScope: 'app',
          allowedRoles: ['admin', 'staff'],
          requireTenantContext: true,
        }),
        meta: { title: 'Settings', headerTitle: 'Settings' },
      },
      {
        path: 'module-features',
        name: 'app-settings-module-features',
        component: () =>
          import('src/modules/tenant/submodules/settings/pages/TenantModuleFeaturesPage.vue'),
        beforeEnter: createAccessGuard({
          loginRoute: 'admin-login-page',
          requiredScope: 'app',
          allowedRoles: ['admin'],
          requireTenantContext: true,
        }),
        meta: { title: 'Module Features', headerTitle: 'Module Features' },
      },
      {
        path: 'roles',
        name: 'admin-settings-roles',
        redirect: (to) => {
          const tenantSlug = getTenantSlugFromRoute(to);
          return tenantSlug
            ? `/${tenantSlug}/app/access-control/roles`
            : '/app/access-control/roles';
        },
      },
      {
        path: 'roles/:id/grants',
        name: 'admin-settings-role-grants',
        redirect: (to) => {
          const tenantSlug = getTenantSlugFromRoute(to);
          const id = String(to.params.id);
          return tenantSlug
            ? `/${tenantSlug}/app/access-control/roles/${id}/grants`
            : `/app/access-control/roles/${id}/grants`;
        },
      },
    ],
  },
];

export default tenantRoutes;
