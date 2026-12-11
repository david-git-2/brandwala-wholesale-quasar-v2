import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  loadingRef,
  tenantRef,
  resolvedTenantSlugRef,
  errorRef,
  mockRoute,
} = vi.hoisted(() => {
  const createMemStorage = (): Storage => {
    const store = new Map<string, string>();
    return {
      get length() { return store.size; },
      clear() { store.clear(); },
      getItem(key: string) { return store.has(key) ? store.get(key)! : null; },
      key(index: number) { return Array.from(store.keys())[index] ?? null; },
      removeItem(key: string) { store.delete(key); },
      setItem(key: string, value: string) { store.set(key, String(value)); },
    };
  };
  const ls = createMemStorage();
  const ss = createMemStorage();
  vi.stubGlobal('localStorage', ls);
  vi.stubGlobal('sessionStorage', ss);
  if (typeof window !== 'undefined') {
    Object.defineProperty(window, 'localStorage', { configurable: true, value: ls });
    Object.defineProperty(window, 'sessionStorage', { configurable: true, value: ss });
  }
  return {
    loadingRef: { value: false },
  tenantRef: { value: null as { id: number; name: string; slug: string } | null },
  resolvedTenantSlugRef: { value: null as string | null },
  errorRef: { value: null as string | null },
  mockRoute: {
    path: '/acme/proxy/login',
    fullPath: '/acme/proxy/login',
    params: { tenantSlug: 'acme' } as Record<string, unknown>,
    query: {} as Record<string, unknown>,
    meta: {} as Record<string, unknown>,
  },
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

vi.mock('vue-router', async (importOriginal) => {
  const actual = await importOriginal<typeof import('vue-router')>();
  return {
    ...actual,
    useRoute: () => mockRoute,
  };
});

vi.mock('src/modules/tenant/composables/useTenantEntryContext', () => ({
  useTenantEntryContext: () => ({
    loading: ref(loadingRef.value),
    tenant: ref(tenantRef.value),
    resolvedTenantSlug: ref(resolvedTenantSlugRef.value),
    error: ref(errorRef.value),
  }),
}));

import ProxyLoginPage from '../portal/ProxyLoginPage.vue';

function mountPage() {
  return mount(ProxyLoginPage, {
    global: {
      plugins: [Quasar],
      stubs: {
        AppTradeFlowLoadingScreen: {
          props: ['scope', 'tagline'],
          template: '<div data-test="loading-screen" :data-scope="scope">{{ tagline }}</div>',
        },
        AuthLoginPanel: {
          props: ['scope', 'title', 'ctaLabel', 'disabled', 'tenantSlug'],
          template:
            '<div data-test="auth-login-panel" :data-scope="scope" :data-title="title" :data-cta="ctaLabel" :data-disabled="String(disabled)" :data-tenant-slug="tenantSlug ?? \'\'" />',
        },
      },
    },
  });
}

describe('ProxyLoginPage.vue', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    loadingRef.value = false;
    tenantRef.value = { id: 10, name: 'Acme', slug: 'acme' };
    resolvedTenantSlugRef.value = 'acme';
    errorRef.value = null;
    mockRoute.params = { tenantSlug: 'acme' };
  });

  it('renders AuthLoginPanel with tenant title, proxy scope, and enabled state when tenant is resolved', () => {
    const wrapper = mountPage();

    expect(wrapper.find('[data-test="loading-screen"]').exists()).toBe(false);
    const panel = wrapper.find('[data-test="auth-login-panel"]');
    expect(panel.exists()).toBe(true);
    expect(panel.attributes('data-scope')).toBe('proxy');
    expect(panel.attributes('data-title')).toBe('Acme — Proxy Portal');
    expect(panel.attributes('data-cta')).toBe('Sign in to proxy portal');
    expect(panel.attributes('data-disabled')).toBe('false');
    expect(panel.attributes('data-tenant-slug')).toBe('acme');
  });

  it('shows loading screen when loading without a route tenantSlug', () => {
    loadingRef.value = true;
    tenantRef.value = null;
    resolvedTenantSlugRef.value = null;
    mockRoute.params = {};

    const wrapper = mountPage();

    expect(wrapper.find('[data-test="loading-screen"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="auth-login-panel"]').attributes('data-disabled')).toBe('true');
  });

  it('shows entry error banner and disables login when tenant resolution fails without route slug', () => {
    loadingRef.value = false;
    tenantRef.value = null;
    resolvedTenantSlugRef.value = null;
    errorRef.value = 'Tenant not found';
    mockRoute.params = {};

    const wrapper = mountPage();

    expect(wrapper.text()).toContain('Tenant not found');
    const panel = wrapper.find('[data-test="auth-login-panel"]');
    expect(panel.attributes('data-title')).toBe('Proxy Portal');
    expect(panel.attributes('data-disabled')).toBe('true');
  });

  it('falls back to route tenantSlug when resolvedTenantSlug is null', () => {
    tenantRef.value = null;
    resolvedTenantSlugRef.value = null;
    mockRoute.params = { tenantSlug: 'fallback-slug' };

    const wrapper = mountPage();
    const panel = wrapper.find('[data-test="auth-login-panel"]');
    expect(panel.attributes('data-tenant-slug')).toBe('fallback-slug');
    expect(panel.attributes('data-disabled')).toBe('false');
  });
});
