import { defineComponent, nextTick, reactive } from 'vue';
import { mount } from '@vue/test-utils';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { SCOPE_THEME_CANVAS_DARK, SCOPE_THEME_CANVAS_LIGHT } from 'src/constants/brandAssets';

const mockRoute = reactive<{ path: string; query: Record<string, unknown> }>({
  path: '/app/dashboard',
  query: {},
});

const buildScopeFavicon = vi.hoisted(() => vi.fn());

vi.mock('vue-router', () => ({
  useRoute: () => mockRoute,
}));

vi.mock('src/utils/scopeFavicon', () => ({
  buildScopeFavicon,
}));

import { syncFaviconWithAppearance, useDynamicFavicon } from '../useDynamicFavicon';

async function flushPromises() {
  await Promise.resolve();
  await Promise.resolve();
}

function createMemoryStorage(): Storage {
  const store = new Map<string, string>();
  return {
    get length() {
      return store.size;
    },
    clear: () => store.clear(),
    getItem: (key: string) => store.get(key) ?? null,
    key: (index: number) => Array.from(store.keys())[index] ?? null,
    removeItem: (key: string) => {
      store.delete(key);
    },
    setItem: (key: string, value: string) => {
      store.set(key, String(value));
    },
  };
}

describe('useDynamicFavicon & syncFaviconWithAppearance', () => {
  beforeEach(() => {
    document.head.innerHTML = '';
    document.body.className = '';
    Object.defineProperty(window, 'localStorage', {
      configurable: true,
      writable: true,
      value: createMemoryStorage(),
    });
    mockRoute.path = '/app/dashboard';
    mockRoute.query = {};
    buildScopeFavicon.mockReset();
    buildScopeFavicon.mockResolvedValue('data:image/png;base64,MOCK');
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('creates theme-color meta and replaces existing icon links with #dynamic-favicon', async () => {
    const legacy = document.createElement('link');
    legacy.rel = 'icon';
    legacy.href = '/old.ico';
    document.head.appendChild(legacy);

    syncFaviconWithAppearance('/shop/acme/catalog');
    await flushPromises();

    const meta = document.querySelector('meta[name="theme-color"]') as HTMLMetaElement | null;
    expect(meta?.content).toBe(SCOPE_THEME_CANVAS_LIGHT);
    expect(buildScopeFavicon).toHaveBeenCalledWith('shop', false);

    const icons = document.querySelectorAll('link[rel="icon"]');
    expect(icons).toHaveLength(1);
    const dynamicLink = document.getElementById('dynamic-favicon') as HTMLLinkElement | null;
    expect(dynamicLink?.href).toContain('data:image/png;base64,MOCK');
    expect(dynamicLink?.type).toBe('image/png');
  });

  it('detects dark appearance from body--dark class or localStorage', async () => {
    document.body.classList.add('body--dark');
    syncFaviconWithAppearance('/platform/tenants');
    await flushPromises();

    expect(buildScopeFavicon).toHaveBeenLastCalledWith('platform', true);
    expect(
      (document.querySelector('meta[name="theme-color"]') as HTMLMetaElement | null)?.content,
    ).toBe(SCOPE_THEME_CANVAS_DARK);

    document.body.classList.remove('body--dark');
    window.localStorage.setItem('brandwala.appearance.darkMode', 'true');
    syncFaviconWithAppearance('/investor/home');
    await flushPromises();

    expect(buildScopeFavicon).toHaveBeenLastCalledWith('investor', true);
  });

  it('updates existing #dynamic-favicon and theme-color meta in place without duplicating elements', async () => {
    buildScopeFavicon.mockResolvedValueOnce('data:image/png;base64,FIRST');
    syncFaviconWithAppearance('/app/orders');
    await flushPromises();

    buildScopeFavicon.mockResolvedValueOnce('data:image/png;base64,SECOND');
    syncFaviconWithAppearance('/shop/demo');
    await flushPromises();

    expect(document.querySelectorAll('meta[name="theme-color"]')).toHaveLength(1);
    expect(document.querySelectorAll('#dynamic-favicon')).toHaveLength(1);
    expect((document.getElementById('dynamic-favicon') as HTMLLinkElement).href).toContain('SECOND');
  });

  it('falls back to light appearance if localStorage.getItem throws', async () => {
    vi.spyOn(window.localStorage, 'getItem').mockImplementation(() => {
      throw new Error('storage disabled');
    });

    syncFaviconWithAppearance('/app/orders');
    await flushPromises();

    expect(buildScopeFavicon).toHaveBeenCalledWith('app', false);
  });

  it('swallows buildScopeFavicon rejections silently', async () => {
    buildScopeFavicon.mockRejectedValueOnce(new Error('canvas unavailable'));

    expect(() => syncFaviconWithAppearance('/app/orders')).not.toThrow();
    await flushPromises();
    expect(document.getElementById('dynamic-favicon')).toBeNull();
  });

  it('watches route.path and route.query.scope reactively in useDynamicFavicon', async () => {
    const Host = defineComponent({
      setup() {
        useDynamicFavicon();
        return () => null;
      },
    });

    const wrapper = mount(Host);
    await flushPromises();
    expect(buildScopeFavicon).toHaveBeenLastCalledWith('app', false);

    mockRoute.query = { scope: 'platform' };
    await nextTick();
    await flushPromises();
    expect(buildScopeFavicon).toHaveBeenLastCalledWith('platform', false);

    // Non-string query scope falls back to path-based scope
    mockRoute.path = '/shop/acme';
    mockRoute.query = { scope: ['invalid'] };
    await nextTick();
    await flushPromises();
    expect(buildScopeFavicon).toHaveBeenLastCalledWith('shop', false);

    wrapper.unmount();
  });
});
