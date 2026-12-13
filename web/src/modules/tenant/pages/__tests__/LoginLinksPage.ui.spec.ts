// @vitest-environment jsdom
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { listShopsMock, copyToClipboardMock, authState } = vi.hoisted(() => {
  const createMemStorage = (): Storage => {
    const store = new Map<string, string>();
    return {
      get length() {
        return store.size;
      },
      clear() {
        store.clear();
      },
      getItem(key: string) {
        return store.has(key) ? store.get(key)! : null;
      },
      key(index: number) {
        return Array.from(store.keys())[index] ?? null;
      },
      removeItem(key: string) {
        store.delete(key);
      },
      setItem(key: string, value: string) {
        store.set(key, String(value));
      },
    };
  };
  const ls = createMemStorage();
  vi.stubGlobal('localStorage', ls);
  if (typeof window !== 'undefined') {
    Object.defineProperty(window, 'localStorage', { configurable: true, value: ls });
  }
  return {
    listShopsMock: vi.fn(),
    copyToClipboardMock: vi.fn(),
    authState: {
      selectedTenant: { id: 1, slug: 'acme', name: 'Acme', isActive: true },
      activeModuleKeys: [] as string[],
    },
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('src/modules/shop_order/repositories/shopOrderRepository', () => ({
  shopOrderRepository: {
    listShops: listShopsMock,
  },
}));

vi.mock('quasar', async (importOriginal) => {
  const actual = await importOriginal<typeof import('quasar')>();
  return {
    ...actual,
    copyToClipboard: copyToClipboardMock,
  };
});

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: vi.fn(),
  showErrorNotification: vi.fn(),
}));

import LoginLinksPage from '../LoginLinksPage.vue';

const mountPage = () =>
  mount(LoginLinksPage, {
    global: {
      plugins: [Quasar],
      stubs: {
        QPage: { template: '<div class="q-page"><slot /></div>' },
        AppPageHeader: true,
        TfSkeletonRows: true,
      },
    },
  });

describe('LoginLinksPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    authState.selectedTenant = { id: 1, slug: 'acme', name: 'Acme', isActive: true };
    authState.activeModuleKeys = [];
    listShopsMock.mockResolvedValue([
      { name: 'Wholesale', shop_type: 'vendor_catalog' },
      { name: 'Dropship UK', shop_type: 'dropship' },
    ]);
    copyToClipboardMock.mockResolvedValue(undefined);
  });

  it('renders app and shop login URLs including dropship path', async () => {
    const wrapper = mountPage();
    await flushPromises();

    const text = wrapper.text();
    expect(text).toContain('App staff');
    expect(text).toContain('/acme/app/login');
    expect(text).toContain('/shop/acme/dropship/login');
    expect(text).not.toContain('Investor portal');
  });

  it('copies dropship shop URL when Copy is clicked on that row', async () => {
    const wrapper = mountPage();
    await flushPromises();

    const dropshipCopy = wrapper.find('[aria-label*="Dropship UK"]');
    expect(dropshipCopy.exists()).toBe(true);
    await dropshipCopy.trigger('click');

    expect(copyToClipboardMock).toHaveBeenCalledWith(
      expect.stringContaining('/shop/acme/dropship/login'),
    );
  });
});