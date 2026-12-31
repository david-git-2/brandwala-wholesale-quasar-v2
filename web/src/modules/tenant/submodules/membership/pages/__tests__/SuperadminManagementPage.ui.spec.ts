// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

if (typeof globalThis.ResizeObserver === 'undefined') {
  globalThis.ResizeObserver = class ResizeObserver {
    observe() {}
    unobserve() {}
    disconnect() {}
  };
}

const { fromMock, handleApiFailureMock, showSuccessNotificationMock, authState } = vi.hoisted(
  () => ({
    fromMock: vi.fn(),
    handleApiFailureMock: vi.fn(),
    showSuccessNotificationMock: vi.fn(),
    authState: {
      user: { email: 'self-admin@example.com' },
    },
  }),
);

vi.mock('src/boot/supabase', () => ({
  supabase: {
    from: fromMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  handleApiFailure: handleApiFailureMock,
  showSuccessNotification: showSuccessNotificationMock,
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

import SuperadminManagementPage from '../SuperadminManagementPage.vue';

function createChain(result: { data?: unknown; error?: unknown }) {
  const chain: Record<string, any> = {};
  const resolve = () => Promise.resolve(result);
  for (const method of ['select', 'eq', 'order', 'insert', 'update', 'delete']) {
    chain[method] = vi.fn(() => chain);
  }
  chain.then = (onFulfilled: any, onRejected: any) => resolve().then(onFulfilled, onRejected);
  return chain;
}

const qPageStub = { template: '<div class="q-page"><slot /></div>' };

describe('SuperadminManagementPage UI', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('fetches superadmins on mount, renders rows, and disables delete for current user', async () => {
    fromMock.mockReturnValue(
      createChain({
        data: [
          {
            id: 1,
            email: 'self-admin@example.com',
            role: 'superadmin',
            is_active: true,
            tenant_id: null,
            created_at: '2026-01-01T00:00:00Z',
          },
          {
            id: 2,
            email: 'other-admin@example.com',
            role: 'superadmin',
            is_active: false,
            tenant_id: null,
            created_at: '2026-01-02T00:00:00Z',
          },
        ],
        error: null,
      }),
    );

    const wrapper = mount(SuperadminManagementPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });

    await flushPromises();

    expect(wrapper.text()).toContain('Super Admin Panel');
    expect(wrapper.text()).toContain('self-admin@example.com');
    expect(wrapper.text()).toContain('other-admin@example.com');

    const deleteButtons = wrapper.findAll('button[aria-label="Delete"]');
    expect(deleteButtons).toHaveLength(2);
    // Current user's delete button must be disabled
    expect(deleteButtons[0]?.attributes('disabled')).toBeDefined();
    expect(deleteButtons[1]?.attributes('disabled')).toBeUndefined();
  });

  it('shows empty state when no superadmins exist and error banner on fetch failure', async () => {
    fromMock.mockReturnValueOnce(createChain({ data: [], error: null }));

    const emptyWrapper = mount(SuperadminManagementPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();
    expect(emptyWrapper.text()).toContain('No super admins found');

    fromMock.mockReturnValueOnce(createChain({ data: null, error: new Error('network error') }));
    const errWrapper = mount(SuperadminManagementPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();
    expect(errWrapper.text()).toContain('network error');
  });
});
