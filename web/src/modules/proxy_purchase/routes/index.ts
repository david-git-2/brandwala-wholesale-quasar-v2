import type { RouteRecordRaw } from 'vue-router';
import { createAccessGuard } from 'src/modules/workspace/submodules/auth/guards/accessGuard';
import proxyPortalRoutes from './portalRoutes';

const proxyPurchaseGuard = createAccessGuard({
  loginRoute: 'admin-login-page',
  requiredScope: 'app',
  requireTenantContext: true,
  requiredModule: 'proxy_purchase',
});

const proxyPurchaseRoutes: RouteRecordRaw[] = [
  {
    path: '/app/proxy-purchase',
    component: () => import('layouts/AppLayout.vue'),
    beforeEnter: proxyPurchaseGuard,
    children: [
      {
        path: '',
        name: 'proxy-purchase-home-page',
        component: () => import('../pages/ProxyPurchaseHomePage.vue'),
        meta: {
          title: 'Proxy Purchase',
          headerTitle: 'Proxy Purchase',
        },
      },
      {
        path: 'config',
        name: 'proxy-purchase-config-page',
        component: () => import('../pages/ProxyPurchaseConfigPage.vue'),
        meta: {
          title: 'Proxy Purchase Settings',
          headerTitle: 'Proxy Purchase Settings',
        },
      },
      {
        path: 'create-ap-bill',
        name: 'proxy-purchase-create-ap-bill-page',
        component: () => import('../pages/ProxyPurchaseCreateApBillPage.vue'),
        meta: {
          title: 'Create AP bill',
          headerTitle: 'Create AP bill',
        },
      },
      {
        path: 'create-ar-bill',
        name: 'proxy-purchase-create-ar-bill-page',
        component: () => import('../pages/ProxyPurchaseCreateArBillPage.vue'),
        meta: {
          title: 'Create AR bill',
          headerTitle: 'Create AR bill',
        },
      },
      {
        path: 'edit-ap-bill/:billId',
        name: 'proxy-purchase-edit-ap-bill-page',
        component: () => import('../pages/ProxyPurchaseEditApBillPage.vue'),
        meta: {
          title: 'Edit AP bill',
          headerTitle: 'Edit AP bill',
        },
      },
      {
        path: 'edit-ar-bill/:billId',
        name: 'proxy-purchase-edit-ar-bill-page',
        component: () => import('../pages/ProxyPurchaseEditArBillPage.vue'),
        meta: {
          title: 'Edit AR bill',
          headerTitle: 'Edit AR bill',
        },
      },
      {
        path: 'store-ap-bill',
        name: 'proxy-purchase-store-ap-bill-page',
        component: () => import('../pages/ProxyPurchaseStoreApBillPage.vue'),
        meta: {
          title: 'Store AP bill',
          headerTitle: 'Store AP bill',
        },
      },
      {
        path: 'store-ap-bill/create',
        name: 'proxy-purchase-store-ap-bill-create-page',
        component: () => import('../pages/ProxyPurchaseStoreApBillCreatePage.vue'),
        meta: {
          title: 'Create store AP bill',
          headerTitle: 'Create store AP bill',
        },
      },
      {
        path: 'store-ap-bill/edit/:billId',
        name: 'proxy-purchase-store-ap-bill-edit-page',
        component: () => import('../pages/ProxyPurchaseStoreApBillCreatePage.vue'),
        meta: {
          title: 'Edit store AP bill',
          headerTitle: 'Edit store AP bill',
        },
      },
      {
        path: 'shipments',
        name: 'proxy-purchase-shipments-page',
        component: () => import('../pages/ProxyPurchaseShipmentsPage.vue'),
        meta: {
          title: 'Shipments',
          headerTitle: 'Shipments',
        },
      },
      {
        path: 'ar-bills',
        name: 'proxy-purchase-ar-bills-page',
        component: () => import('../pages/ProxyPurchaseArBillsPage.vue'),
        meta: {
          title: 'AR Product Bills',
          headerTitle: 'AR Product Bills',
        },
      },
      {
        path: 'ar-cargo-bills',
        name: 'proxy-purchase-ar-cargo-bills-page',
        component: () => import('../pages/ProxyPurchaseArCargoBillsPage.vue'),
        meta: {
          title: 'AR Cargo Bills',
          headerTitle: 'AR Cargo Bills',
        },
      },
      {
        path: 'billing-report',
        name: 'proxy-purchase-billing-report-page',
        component: () => import('../pages/ProxyPurchaseBillingReportPage.vue'),
        meta: {
          title: 'Billing & Profit Report',
          headerTitle: 'Billing & Profit Report',
        },
      },
    ],
  },
];

const proxyPurchaseModuleRoutes: RouteRecordRaw[] = [
  ...proxyPortalRoutes,
  ...proxyPurchaseRoutes,
];

export default proxyPurchaseModuleRoutes;