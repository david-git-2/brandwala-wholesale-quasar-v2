import type { RouteRecordRaw } from 'vue-router';
import { createAccessGuard } from 'src/modules/workspace/submodules/auth/guards/accessGuard';

const tasksGuard = createAccessGuard({
  loginRoute: 'admin-login-page',
  requiredScope: 'app',
  requireTenantContext: true,
});

const tasksRoutes: RouteRecordRaw[] = [
  {
    path: '/app/tasks',
    component: () => import('layouts/AppLayout.vue'),
    beforeEnter: tasksGuard,
    children: [
      {
        path: '',
        name: 'app-tasks',
        component: () => import('../pages/TasksPage.vue'),
        meta: {
          title: 'Tasks',
          headerTitle: 'Tasks',
        },
      },
    ],
  },
];

export default tasksRoutes;
