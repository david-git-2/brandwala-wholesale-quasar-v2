import type { RouteRecordRaw } from 'vue-router';

import { createAccessGuard } from 'src/modules/workspace/submodules/auth/guards/accessGuard';

const standardsRoutes: RouteRecordRaw[] = [
  {
    path: '/platform/standards',
    component: () => import('layouts/PlatformLayout.vue'),
    beforeEnter: createAccessGuard({
      loginRoute: 'superadmin-login-page',
      requiredScope: 'platform',
      allowedRoles: ['superadmin'],
    }),
    children: [
      {
        path: '',
        name: 'platform-system-standards',
        component: () => import('../pages/SystemStandardsPage.vue'),
        meta: {
          title: 'System Standards',
          headerTitle: 'System Standards',
        },
      },
    ],
  },
  {
    path: '/app/standards',
    component: () => import('layouts/AppLayout.vue'),
    beforeEnter: createAccessGuard({
      loginRoute: 'admin-login-page',
      requiredScope: 'app',
      allowedRoles: ['admin', 'staff', 'viewer'],
      requireTenantContext: true,
    }),
    children: [
      {
        path: '',
        name: 'app-system-standards',
        component: () => import('../pages/SystemStandardsPage.vue'),
        meta: {
          title: 'System Standards',
          headerTitle: 'System Standards',
        },
      },
    ],
  },
];

export default standardsRoutes;
