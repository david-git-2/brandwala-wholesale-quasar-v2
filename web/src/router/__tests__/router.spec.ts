import type { RouteLocationNormalized, RouteRecordRaw } from 'vue-router';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const routerMocks = vi.hoisted(() => ({
  createMemoryHistory: vi.fn((base?: string) => ({ type: 'memory', base })),
  createWebHistory: vi.fn((base?: string) => ({ type: 'web', base })),
  createWebHashHistory: vi.fn((base?: string) => ({ type: 'hash', base })),
  createRouter: vi.fn((opts: Record<string, unknown>) => ({ __router: true, ...opts })),
  setAuthSessionRouter: vi.fn(),
}));

vi.mock('#q-app', () => ({
  defineRouter: <T>(callback: T) => callback,
  defineBoot: <T>(callback: T) => callback,
  defineStore: <T>(callback: T) => callback,
}));

vi.mock('vue-router', async (importOriginal) => {
  const actual = await importOriginal<typeof import('vue-router')>();
  return {
    ...actual,
    createMemoryHistory: routerMocks.createMemoryHistory,
    createWebHistory: routerMocks.createWebHistory,
    createWebHashHistory: routerMocks.createWebHashHistory,
    createRouter: routerMocks.createRouter,
  };
});

vi.mock('src/modules/workspace/submodules/auth/utils/forceAuthLogout', () => ({
  setAuthSessionRouter: routerMocks.setAuthSessionRouter,
}));

import routes from '../routes';

function findRoute(path: string): RouteRecordRaw {
  const match = routes.find((r) => r.path === path);
  if (!match) {
    throw new Error(`Route not found: ${path}`);
  }
  return match;
}

function invokeRedirect(
  route: RouteRecordRaw,
  params: Record<string, string | string[] | undefined>,
  query: Record<string, unknown> = {},
) {
  expect(typeof route.redirect).toBe('function');
  const fn = route.redirect as (to: RouteLocationNormalized) => unknown;
  return fn({ params, query } as unknown as RouteLocationNormalized);
}

describe('src/router/routes', () => {
  it('places the catch-all 404 route last so it never shadows module routes', () => {
    const last = routes[routes.length - 1];
    expect(last?.path).toBe('/:catchAll(.*)*');
    expect(typeof last?.component).toBe('function');
  });

  it('redirects /app/home, /platform/home, and /shop/home to their dashboards', () => {
    expect(findRoute('/app/home').redirect).toBe('/app/dashboard');
    expect(findRoute('/platform/home').redirect).toBe('/platform/dashboard');
    expect(findRoute('/shop/home').redirect).toBe('/shop/dashboard');
  });

  it('redirects legacy /:tenantSlug/app/:rest(.*)* preserving nested path and query string', () => {
    const route = findRoute('/:tenantSlug/app/:rest(.*)*');

    expect(
      invokeRedirect(route, { tenantSlug: 'acme', rest: ['finance', 'reports'] }, { tab: 'cash' }),
    ).toBe('/app/finance/reports?tab=cash');

    expect(invokeRedirect(route, { tenantSlug: 'acme', rest: 'orders' })).toBe('/app/orders');
    expect(invokeRedirect(route, { tenantSlug: 'acme', rest: '' })).toBe('/app');
    expect(invokeRedirect(route, { tenantSlug: 'acme', rest: undefined })).toBe('/app');
  });

  it('redirects legacy /:tenantSlug/investor routes preserving rest and query string', () => {
    const nestedRoute = findRoute('/:tenantSlug/investor/:rest(.*)*');
    expect(
      invokeRedirect(nestedRoute, { tenantSlug: 'acme', rest: ['portfolio', '12'] }, { view: 'summary' }),
    ).toBe('/investor/portfolio/12?view=summary');
    expect(invokeRedirect(nestedRoute, { tenantSlug: 'acme', rest: '' })).toBe('/investor');

    expect(findRoute('/:tenantSlug/investor').redirect).toBe('/investor');
  });

  it('redirects legacy /:tenantSlug/shop/:rest(.*)* keeping tenantSlug in /shop/<slug>', () => {
    const route = findRoute('/:tenantSlug/shop/:rest(.*)*');

    expect(
      invokeRedirect(route, { tenantSlug: 'acme', rest: ['catalog', 'items'] }, { page: '2' }),
    ).toBe('/shop/acme/catalog/items?page=2');

    expect(invokeRedirect(route, { tenantSlug: 'acme', rest: '' })).toBe('/shop/acme');
    expect(invokeRedirect(route, { tenantSlug: undefined, rest: 'cart' })).toBe('/shop/cart');
  });

  it('redirects malformed /app/:tenantSlug/:after/... URLs to /app/:after/... or /app/dashboard', () => {
    const route = findRoute(
      '/app/:tenantSlug/:after(app|tenants|costing|products|product-based-costing)/:rest(.*)*',
    );

    expect(
      invokeRedirect(route, { tenantSlug: 'acme', after: 'products', rest: ['42', 'edit'] }),
    ).toBe('/app/products/42/edit');

    expect(
      invokeRedirect(route, { tenantSlug: 'acme', after: 'costing', rest: '' }),
    ).toBe('/app/costing');

    expect(
      invokeRedirect(route, { tenantSlug: 'acme', after: undefined, rest: 'ignored' }),
    ).toBe('/app/dashboard');
  });

  it('includes dev documentation routes in DEV mode', () => {
    if (!import.meta.env.DEV) return;
    expect(findRoute('/dev/documents').redirect).toBe('/dev/document');
    expect(findRoute('/dev/doc').redirect).toBe('/dev/document');
    expect(findRoute('/dev/document').meta?.public).toBe(true);
  });
});

describe('src/router/index', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.unstubAllEnvs();
  });

  afterEach(() => {
    vi.unstubAllEnvs();
  });

  it('uses memory history on QUASAR_SERVER, sets scrollBehavior to origin, and registers auth router', async () => {
    vi.stubEnv('QUASAR_SERVER', 'true');
    vi.stubEnv('QUASAR_VUE_ROUTER_BASE', '/base');

    const { default: routerFactory } = await import('../index');
    const router = routerFactory({} as never);

    expect(routerMocks.createMemoryHistory).toHaveBeenCalledWith('/base');
    expect(routerMocks.createRouter).toHaveBeenCalledTimes(1);
    const config = routerMocks.createRouter.mock.calls[0]?.[0] as {
      scrollBehavior: () => { left: number; top: number };
      routes: RouteRecordRaw[];
    };
    expect(config.scrollBehavior()).toEqual({ left: 0, top: 0 });
    expect(config.routes).toBe(routes);
    expect(routerMocks.setAuthSessionRouter).toHaveBeenCalledWith(router);
  });

  it('uses web history when QUASAR_VUE_ROUTER_MODE is history and not server', async () => {
    vi.stubEnv('QUASAR_SERVER', '');
    vi.stubEnv('QUASAR_VUE_ROUTER_MODE', 'history');
    vi.stubEnv('QUASAR_VUE_ROUTER_BASE', '/');

    const { default: routerFactory } = await import('../index');
    routerFactory({} as never);

    expect(routerMocks.createWebHistory).toHaveBeenCalledWith('/');
    expect(routerMocks.createWebHashHistory).not.toHaveBeenCalled();
  });

  it('falls back to hash history when QUASAR_VUE_ROUTER_MODE is not history', async () => {
    vi.stubEnv('QUASAR_SERVER', '');
    vi.stubEnv('QUASAR_VUE_ROUTER_MODE', 'hash');
    vi.stubEnv('QUASAR_VUE_ROUTER_BASE', '');

    const { default: routerFactory } = await import('../index');
    routerFactory({} as never);

    expect(routerMocks.createWebHashHistory).toHaveBeenCalledWith('');
    expect(routerMocks.createWebHistory).not.toHaveBeenCalled();
  });
});
