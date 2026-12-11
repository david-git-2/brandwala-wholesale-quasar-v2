import type { RouteRecordRaw } from 'vue-router';

import {
  createProxyAccessGuard,
  createProxySelectGroupGuard,
} from 'src/modules/proxy_purchase/guards/createProxyAccessGuard';

const proxyPortalGuard = createProxyAccessGuard();
const proxySelectGroupGuard = createProxySelectGroupGuard();

const proxyPortalRoutes: RouteRecordRaw[] = [
  {
    path: '/:tenantSlug/proxy/login',
    component: () => import('src/layouts/AuthLayout.vue'),
    children: [
      {
        path: '',
        name: 'proxy-login-page',
        component: () => import('../pages/portal/ProxyLoginPage.vue'),
        meta: {
          authScope: 'proxy',
          requiredScope: 'proxy',
        },
      },
    ],
  },
  {
    path: '/:tenantSlug/proxy/select-group',
    component: () => import('src/layouts/AuthLayout.vue'),
    beforeEnter: proxySelectGroupGuard,
    children: [
      {
        path: '',
        name: 'proxy-select-group-page',
        component: () => import('../pages/portal/ProxySelectGroupPage.vue'),
        meta: {
          authScope: 'proxy',
          requiredScope: 'proxy',
        },
      },
    ],
  },
  {
    path: '/:tenantSlug/proxy',
    component: () => import('src/layouts/ProxyLayout.vue'),
    beforeEnter: proxyPortalGuard,
    children: [
      {
        path: '',
        name: 'proxy-dashboard-page',
        component: () => import('../pages/portal/ProxyDashboardPage.vue'),
        meta: { authScope: 'proxy' },
      },
      {
        path: 'requests/:requestId',
        name: 'proxy-purchase-request-page',
        component: () => import('../pages/portal/ProxyPurchaseRequestCreatePage.vue'),
        meta: { authScope: 'proxy' },
      },
      {
        path: 'report',
        name: 'proxy-report-page',
        component: () => import('../pages/portal/ProxyReportPage.vue'),
        meta: { authScope: 'proxy' },
      },
      {
        path: 'ar-bill/:billId/print',
        name: 'proxy-portal-ar-bill-print-page',
        component: () => import('../pages/ProxyPurchaseArBillPrintPage.vue'),
        meta: { authScope: 'proxy' },
      },
    ],
  },
];

export default proxyPortalRoutes;