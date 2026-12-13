import type { RouteRecordRaw } from 'vue-router';
import { createAccessGuard } from 'src/modules/workspace/submodules/auth/guards/accessGuard';

const accessControlGuard = createAccessGuard({
  loginRoute: 'admin-login-page',
  requiredScope: 'app',
  allowedRoles: ['admin'],
  requireTenantContext: true,
});

const tenantSlugFromRoute = (to: { params: Record<string, unknown> }) =>
  Array.isArray(to.params.tenantSlug) ? to.params.tenantSlug[0] : to.params.tenantSlug;

const accessControlRolesPath = (to: { params: Record<string, unknown> }) => {
  const tenantSlug = tenantSlugFromRoute(to);
  return tenantSlug
    ? `/${tenantSlug}/app/access-control/roles`
    : '/app/access-control/roles';
};

const settingsModuleFeaturesPath = (to: { params: Record<string, unknown> }) => {
  const tenantSlug = tenantSlugFromRoute(to);
  return tenantSlug
    ? `/${tenantSlug}/app/settings/module-features`
    : '/app/settings/module-features';
};

const accessControlRoutes: RouteRecordRaw[] = [
  {
    path: '/app/access-control',
    component: () => import('layouts/AppLayout.vue'),
    children: [
      {
        path: '',
        redirect: accessControlRolesPath,
      },
      {
        path: 'overview',
        redirect: accessControlRolesPath,
      },
      {
        path: 'roles/:id/grants',
        name: 'admin-access-control-role-grants',
        component: () => import('../pages/AccessControlRoleGrantsPage.vue'),
        props: (route) => ({ id: Number(route.params.id) }),
        beforeEnter: accessControlGuard,
      },
      {
        path: 'modules',
        redirect: settingsModuleFeaturesPath,
      },
      {
        path: 'team',
        redirect: (to) => {
          const tenantSlug = tenantSlugFromRoute(to);
          return tenantSlug ? `/${tenantSlug}/app/people` : '/app/people';
        },
      },
      {
        path: 'customer-groups',
        redirect: (to) => {
          const tenantSlug = tenantSlugFromRoute(to);
          const path = tenantSlug ? `/${tenantSlug}/app/people` : '/app/people';
          return { path, query: { tab: 'customer' } };
        },
      },
      {
        path: 'roles',
        name: 'admin-access-control',
        component: () => import('../pages/AccessControlPage.vue'),
        beforeEnter: accessControlGuard,
      },
      {
        path: ':tab',
        redirect: accessControlRolesPath,
      },
    ],
  },
];

export default accessControlRoutes;