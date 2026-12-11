import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  processLoginResultMock,
  useOAuthLoginMock,
  mockRoute,
} = vi.hoisted(() => {
  const processLoginResultMock = vi.fn().mockResolvedValue(true);
  const useOAuthLoginMock = vi.fn(() => ({
    processLoginResult: processLoginResultMock,
    handleGoogleLogin: vi.fn(),
    isLoading: { value: false },
  }));
  return {
    processLoginResultMock,
    useOAuthLoginMock,
    mockRoute: {
      path: '/auth/callback',
      fullPath: '/auth/callback',
      params: {} as Record<string, unknown>,
      query: {} as Record<string, unknown>,
      meta: {} as Record<string, unknown>,
    },
  };
});

vi.mock('vue-router', async (importOriginal) => {
  const actual = await importOriginal<typeof import('vue-router')>();
  return {
    ...actual,
    useRoute: () => mockRoute,
  };
});

vi.mock('../../composables/useOAuthLogin', () => ({
  useOAuthLogin: useOAuthLoginMock,
}));

import OAuthCallback from '../OAuthCallback.vue';

describe('OAuthCallback.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    mockRoute.query = {};
    document.body.innerHTML = '<div id="app-splash"></div>';
  });

  it('removes #app-splash, passes scope/tenant_slug/shop_type to useOAuthLogin, and calls processLoginResult', async () => {
    mockRoute.query = {
      scope: 'shop',
      tenant_slug: ' acme ',
      shop_type: ' catalog ',
    };

    mount(OAuthCallback, {
      global: {
        plugins: [Quasar],
        stubs: {
          AppTradeFlowLoadingScreen: {
            props: ['scope', 'tagline', 'ariaLabel'],
            template: '<div data-test="loading-screen" :data-tagline="tagline"><slot /></div>',
          },
        },
      },
    });
    await flushPromises();

    expect(document.getElementById('app-splash')).toBeNull();
    expect(useOAuthLoginMock).toHaveBeenCalledWith('shop', {
      tenantSlug: 'acme',
      shopTypePath: 'catalog',
    });
    expect(processLoginResultMock).toHaveBeenCalledTimes(1);
  });

  it('defaults scope to app when query.scope is omitted', async () => {
    mount(OAuthCallback, {
      global: {
        plugins: [Quasar],
        stubs: {
          AppTradeFlowLoadingScreen: {
            props: ['scope', 'tagline'],
            template: '<div data-test="loading-screen" :data-scope="scope" :data-tagline="tagline"><slot /></div>',
          },
        },
      },
    });
    await flushPromises();

    expect(useOAuthLoginMock).toHaveBeenCalledWith('app', {
      tenantSlug: null,
      shopTypePath: null,
    });
    expect(processLoginResultMock).toHaveBeenCalledTimes(1);
  });

  it('redirects to Thrift deep link when app_redirect=thrift and code is present without calling processLoginResult', async () => {
    mockRoute.query = {
      app_redirect: 'thrift',
      code: 'auth-code-123',
      tenant_slug: 'thrift-co',
    };
    const originalLocation = window.location;
    Object.defineProperty(window, 'location', {
      configurable: true,
      value: { ...originalLocation, href: 'http://localhost/auth/callback' },
    });

    const wrapper = mount(OAuthCallback, {
      global: {
        plugins: [Quasar],
        stubs: {
          AppTradeFlowLoadingScreen: {
            props: ['tagline'],
            template: '<div data-test="loading-screen" :data-tagline="tagline"><slot /></div>',
          },
        },
      },
    });
    await flushPromises();

    expect(processLoginResultMock).not.toHaveBeenCalled();
    expect(window.location.href).toContain('auth-callback?code=auth-code-123');
    expect(window.location.href).toContain('tenant_slug=thrift-co');
    expect(wrapper.find('[data-test="loading-screen"]').attributes('data-tagline')).toBe(
      'Opening Thrift App…',
    );

    Object.defineProperty(window, 'location', {
      configurable: true,
      value: originalLocation,
    });
  });

  // BUG-HUNT: when app_redirect=thrift has no code, isRedirectingToApp is set true before checking code,
  // so it falls through to processLoginResult while displaying "Opening Thrift App…"
  it('BUG-HUNT: when app_redirect=thrift is missing code, UI should not claim "Opening Thrift App…"', async () => {
    mockRoute.query = {
      app_redirect: 'thrift',
    };

    const wrapper = mount(OAuthCallback, {
      global: {
        plugins: [Quasar],
        stubs: {
          AppTradeFlowLoadingScreen: {
            props: ['tagline'],
            template: '<div data-test="loading-screen" :data-tagline="tagline"><slot /></div>',
          },
        },
      },
    });
    await flushPromises();

    expect(processLoginResultMock).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-test="loading-screen"]').attributes('data-tagline')).toBe(
      'Finishing sign-in',
    );
  });
});
