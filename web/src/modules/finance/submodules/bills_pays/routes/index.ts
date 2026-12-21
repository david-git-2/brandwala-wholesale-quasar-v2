import type { RouteRecordRaw } from 'vue-router';
import { createAccessGuard } from 'src/modules/workspace/submodules/auth/guards/accessGuard';
import type { ModuleKey } from 'src/modules/workspace/submodules/navigation/moduleRegistry';

const guard = (requiredModule: ModuleKey) =>
  createAccessGuard({
    loginRoute: 'admin-login-page',
    requiredScope: 'app',
    requireTenantContext: true,
    requiredModule,
  });

const billsPaysRoutes: RouteRecordRaw[] = [
  {
    path: '/app/bills',
    component: () => import('layouts/AppLayout.vue'),
    children: [
      {
        path: '',
        name: 'app-bills-page',
        component: () => import('../pages/BillsPage.vue'),
        meta: { hasPageToolbar: true, title: 'Bills', headerTitle: 'Bills' },
        beforeEnter: guard('global_invoice'),
      },
      {
        path: 'brands',
        name: 'app-bill-brands-page',
        component: () => import('../pages/BillBrandsPage.vue'),
        meta: { hasPageToolbar: true, title: 'Bill brands', headerTitle: 'Bill brands' },
        beforeEnter: guard('global_invoice'),
      },
      {
        path: 'compose/warehouse',
        name: 'app-bill-compose-warehouse-page',
        component: () => import('../pages/WarehouseBillComposePage.vue'),
        meta: {
          hasPageToolbar: true,
          title: 'New warehouse bill',
          headerTitle: 'New warehouse bill',
        },
        beforeEnter: guard('global_invoice'),
      },
      {
        path: 'compose/descriptive',
        name: 'app-bill-compose-descriptive-page',
        component: () => import('../pages/DescriptiveBillComposePage.vue'),
        meta: {
          hasPageToolbar: true,
          title: 'New descriptive bill',
          headerTitle: 'New descriptive bill',
        },
        beforeEnter: guard('global_invoice'),
      },
      {
        path: ':billId/preview',
        name: 'app-bill-preview-page',
        component: () => import('../pages/BillPreviewPage.vue'),
        meta: { hasPageToolbar: true, title: 'Print bill', headerTitle: 'Print bill' },
        beforeEnter: guard('global_invoice'),
      },
      {
        path: ':billId/pay',
        name: 'app-bill-pay-page',
        component: () => import('../pages/BillPayPage.vue'),
        meta: { hasPageToolbar: true, title: 'Pay bill', headerTitle: 'Pay bill' },
        beforeEnter: guard('global_invoice'),
      },
      {
        path: ':billId/vendor-refund',
        name: 'app-bill-vendor-refund-page',
        component: () => import('../pages/BillVendorRefundPage.vue'),
        meta: {
          hasPageToolbar: true,
          title: 'Vendor refund',
          headerTitle: 'Vendor refund',
        },
        beforeEnter: guard('global_invoice'),
      },
      {
        path: ':billId/adjustment',
        name: 'app-bill-adjustment-page',
        component: () => import('../pages/BillAdjustmentComposePage.vue'),
        meta: { hasPageToolbar: true, title: 'Credit or debit note', headerTitle: 'Credit or debit note' },
        beforeEnter: guard('global_invoice'),
      },
      {
        path: ':billId/delivery-paper',
        name: 'app-bill-delivery-paper-page',
        component: () => import('../pages/BillDeliveryPaperPreviewPage.vue'),
        meta: { hasPageToolbar: true, title: 'Delivery Paper', headerTitle: 'Delivery Paper' },
        beforeEnter: guard('global_invoice'),
      },
      {
        path: ':billId',
        name: 'app-bill-detail-page',
        component: () => import('../pages/BillDetailPage.vue'),
        meta: { hasPageToolbar: true, title: 'Bill', headerTitle: 'Bill' },
        beforeEnter: guard('global_invoice'),
      },
    ],
  },
  {
    path: '/app/payments',
    component: () => import('layouts/AppLayout.vue'),
    children: [
      {
        path: '',
        name: 'app-payments-page',
        component: () => import('../pages/PaymentsPage.vue'),
        meta: { hasPageToolbar: true, title: 'Payments', headerTitle: 'Payments' },
        beforeEnter: guard('payments'),
      },
      {
        path: 'collect',
        redirect: (to) => ({
          name: 'app-payments-page',
          params: to.params,
          query: { ...to.query },
        }),
      },
      {
        path: 'remit',
        redirect: (to) => ({
          name: 'app-courier-remit-page',
          params: to.params,
          query: to.query,
        }),
      },
      {
        path: 'courier-remit',
        name: 'app-courier-remit-page',
        component: () => import('../pages/CollectPayPage.vue'),
        meta: { hasPageToolbar: true, title: 'Courier remittance', headerTitle: 'Courier remittance' },
        beforeEnter: guard('payments'),
      },
      {
        path: 'payout',
        redirect: (to) => ({
          name: 'app-payments-page',
          params: to.params,
          query: { ...to.query, desk: 'payout' },
        }),
      },
      {
        path: 'party/:entityType/:entityId',
        name: 'app-payment-profile-page',
        component: () => import('../pages/PaymentProfilePage.vue'),
        meta: { hasPageToolbar: true, title: 'Profile', headerTitle: 'Profile' },
        beforeEnter: guard('payments'),
      },
      {
        path: ':payId',
        name: 'app-pay-detail-page',
        component: () => import('../pages/PayDetailPage.vue'),
        meta: { hasPageToolbar: true, title: 'Payment', headerTitle: 'Payment' },
        beforeEnter: guard('payments'),
      },
    ],
  },
  {
    path: '/app/collections',
    component: () => import('layouts/AppLayout.vue'),
    children: [
      {
        path: '',
        name: 'app-collections-page',
        component: () => import('../pages/CollectionLogsPage.vue'),
        meta: { hasPageToolbar: true, title: 'Collection Log', headerTitle: 'Collection Log' },
        beforeEnter: guard('payments'),
      },
    ],
  },
  {
    path: '/app/cashbook',
    component: () => import('layouts/AppLayout.vue'),
    children: [
      {
        path: '',
        name: 'app-cashbook-page',
        component: () => import('../pages/CashbookPage.vue'),
        meta: { hasPageToolbar: true, title: 'Cashbook', headerTitle: 'Cashbook' },
        beforeEnter: guard('cashbook'),
      },
      {
        path: ':entityType/:entityId/points',
        name: 'app-cashbook-points-page',
        component: () => import('../pages/CashbookPointsPage.vue'),
        meta: { hasPageToolbar: true, title: 'Locations', headerTitle: 'Locations' },
        beforeEnter: guard('cashbook'),
      },
      {
        path: ':entityType/:entityId/deposit',
        name: 'app-cashbook-deposit-page',
        component: () => import('../pages/ProfileCashDepositPage.vue'),
        meta: { hasPageToolbar: true, title: 'Deposit', headerTitle: 'Deposit' },
        beforeEnter: guard('cashbook'),
      },
      {
        path: ':entityType/:entityId/withdraw',
        name: 'app-cashbook-withdraw-page',
        component: () => import('../pages/ProfileCashWithdrawPage.vue'),
        meta: { hasPageToolbar: true, title: 'Withdraw', headerTitle: 'Withdraw' },
        beforeEnter: guard('cashbook'),
      },
      {
        path: ':entityType/:entityId',
        name: 'app-cashbook-party-page',
        component: () => import('../pages/CashbookPartyPage.vue'),
        meta: { hasPageToolbar: true, title: 'Cashbook', headerTitle: 'Cashbook' },
        beforeEnter: guard('cashbook'),
      },
    ],
  },
];

export default billsPaysRoutes;
