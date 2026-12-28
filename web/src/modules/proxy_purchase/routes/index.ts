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
    meta: {
      fullWidth: true,
    },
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
          title: 'People',
          headerTitle: 'People',
          breadcrumb: 'People',
        },
      },
      {
        path: 'manual',
        name: 'proxy-purchase-manual-page',
        component: () => import('../pages/ProxyPurchaseManualPage.vue'),
        meta: {
          title: 'Proxy Purchase Manual',
          headerTitle: 'Proxy Purchase Manual',
        },
      },
      {
        path: 'create-ap-bill',
        name: 'proxy-purchase-create-ap-bill-page',
        redirect: (to) => ({
          name: 'proxy-purchase-store-ap-bill-create-page',
          query: to.query,
        }),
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
          title: 'AR Bills',
          headerTitle: 'AR Bills',
        },
      },
      {
        path: 'billing-report',
        name: 'proxy-purchase-billing-report-page',
        component: () => import('../pages/ProxyPurchaseBillingReportPage.vue'),
        meta: {
          title: 'Reports',
          headerTitle: 'Reports',
          breadcrumb: 'Reports',
        },
      },
      {
        path: 'billing-report/shipment/:shipmentId',
        name: 'proxy-purchase-shipment-pnl-report-page',
        component: () => import('../pages/ProxyPurchaseShipmentPnlReportPage.vue'),
        meta: {
          title: 'Shipment P&L Report',
          headerTitle: 'Shipment P&L Report',
          breadcrumb: 'Shipment P&L',
        },
      },
      {
        path: 'billing-report/store/:storeHost',
        name: 'proxy-purchase-store-report-detail-page',
        component: () => import('../pages/ProxyPurchaseStoreReportDetailPage.vue'),
        meta: {
          title: 'Store Report',
          headerTitle: 'Store Report',
          breadcrumb: 'Store Report',
        },
      },
      {
        path: 'orders/:orderNumber',
        name: 'proxy-purchase-order-details-page',
        component: () => import('../pages/ProxyPurchaseOrderDetailsPage.vue'),
        meta: {
          title: 'Order Details',
          headerTitle: 'Order Details',
        },
      },
      {
        path: 'order-excel-export',
        name: 'proxy-purchase-order-excel-export-page',
        component: () => import('../pages/ProxyPurchaseOrderExcelExportPage.vue'),
        meta: {
          title: 'Export Orders (Excel)',
          headerTitle: 'Export Orders (Excel)',
        },
      },
    ],
  },
  {
    path: '/app/proxy-purchase/ar-bill/:billId/print',
    component: () => import('layouts/ExternalLayout.vue'),
    beforeEnter: proxyPurchaseGuard,
    children: [
      {
        path: '',
        name: 'proxy-purchase-ar-bill-print-page',
        component: () => import('../pages/ProxyPurchaseArBillPrintPage.vue'),
        meta: {
          title: 'Print AR Bill',
          headerTitle: 'Print AR Bill',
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