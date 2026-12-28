import { beforeEach, describe, expect, it, vi } from 'vitest';
import { reactive } from 'vue';
import { useBreadcrumbs } from '../useBreadcrumbs';

const mockRoute = reactive({
  path: '/acme/app/finance/reports/cash-in',
  params: { tenantSlug: 'acme' } as Record<string, string>,
});

const routeMetaByPath: Record<string, { breadcrumb?: string; headerTitle?: string; title?: string; recordPath?: string }> = {
  '/acme/app/finance/reports': { breadcrumb: 'Reports', recordPath: '/:tenantSlug/app/finance/reports' },
  '/acme/app/finance/reports/cash-in': { breadcrumb: 'Cash in', recordPath: '/:tenantSlug/app/finance/reports/cash-in' },
  '/acme/app/finance/reports/customers': { breadcrumb: 'Customers', recordPath: '/:tenantSlug/app/finance/reports/customers' },
  '/acme/app/finance/reports/customers/42': {
    breadcrumb: 'Detail',
    recordPath: '/:tenantSlug/app/finance/reports/customers/:customerGroupId',
  },
  '/app/proxy-purchase': {
    breadcrumb: undefined,
    headerTitle: 'Proxy Purchase',
    title: 'Proxy Purchase',
    recordPath: '/app/proxy-purchase',
  },
  '/app/proxy-purchase/config': {
    breadcrumb: 'People',
    headerTitle: 'People',
    title: 'People',
    recordPath: '/app/proxy-purchase/config',
  },
};

const mockRouter = {
  resolve: vi.fn((path: string) => {
    const entry = routeMetaByPath[path];
    if (!entry) {
      return { matched: [], meta: {} };
    }
    return {
      matched: [{ path: entry.recordPath ?? path }],
      meta: {
        breadcrumb: entry.breadcrumb,
        headerTitle: entry.headerTitle,
        title: entry.title,
      },
    };
  }),
};

vi.mock('vue-router', () => ({
  useRoute: () => mockRoute,
  useRouter: () => mockRouter,
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => ({
    selectedTenant: { name: 'Acme Corp', slug: 'acme' },
    tenant: null,
  }),
}));

describe('useBreadcrumbs', () => {
  beforeEach(() => {
    mockRoute.path = '/acme/app/finance/reports/cash-in';
    mockRoute.params = { tenantSlug: 'acme' };
  });

  it('links Reports crumb to /app/finance/reports on report sub-pages', () => {
    const { breadcrumbs } = useBreadcrumbs();

    expect(breadcrumbs.value).toEqual([
      { label: 'Acme Corp', icon: 'ph ph-buildings', to: undefined },
      { label: 'Reports', to: '/acme/app/finance/reports' },
      { label: 'Cash in', to: undefined },
    ]);
  });

  it('builds full finance/reports trail for nested customer report detail', () => {
    mockRoute.path = '/acme/app/finance/reports/customers/42';
    const { breadcrumbs } = useBreadcrumbs();

    expect(breadcrumbs.value).toEqual([
      { label: 'Acme Corp', icon: 'ph ph-buildings', to: undefined },
      { label: 'Reports', to: '/acme/app/finance/reports' },
      { label: 'Customers', to: '/acme/app/finance/reports/customers' },
      { label: 'Detail', to: undefined },
    ]);
  });

  it('renders Reports as unlinked leaf on /app/finance/reports', () => {
    mockRoute.path = '/acme/app/finance/reports';
    const { breadcrumbs } = useBreadcrumbs();

    expect(breadcrumbs.value).toEqual([
      { label: 'Acme Corp', icon: 'ph ph-buildings', to: undefined },
      { label: 'Reports', to: undefined },
    ]);
  });

  it('links Proxy Purchase crumb to /app/proxy-purchase on /app/proxy-purchase/config', () => {
    mockRoute.path = '/app/proxy-purchase/config';
    mockRoute.params = {};
    const { breadcrumbs } = useBreadcrumbs();

    expect(breadcrumbs.value).toEqual([
      { label: 'Acme Corp', icon: 'ph ph-buildings', to: undefined },
      { label: 'Proxy Purchase', to: '/app/proxy-purchase' },
      { label: 'People', to: undefined },
    ]);
  });
});
