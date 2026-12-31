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

const { fromMock, handleApiFailureMock, showSuccessNotificationMock, showWarningDialogMock } =
  vi.hoisted(() => ({
    fromMock: vi.fn(),
    handleApiFailureMock: vi.fn(),
    showSuccessNotificationMock: vi.fn(),
    showWarningDialogMock: vi.fn(),
  }));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    from: fromMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  handleApiFailure: handleApiFailureMock,
  showSuccessNotification: showSuccessNotificationMock,
  showWarningDialog: showWarningDialogMock,
}));

import ModulesPage from '../ModulesPage.vue';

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
const addModuleDialogStub = {
  template: '<div class="add-module-dialog-stub" />',
  props: ['modelValue', 'initialData', 'existingModules'],
  emits: ['update:modelValue', 'save'],
};

describe('ModulesPage UI', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('renders parent modules, nested submodules, and disables delete for seeded modules', async () => {
    fromMock.mockReturnValue(
      createChain({
        data: [
          {
            id: 1,
            key: 'people',
            name: 'People',
            description: 'People parent module',
            is_active: true,
            parent_module_key: null,
          },
          {
            id: 2,
            key: 'customer',
            name: 'Customers',
            description: 'Customer submodule',
            is_active: true,
            parent_module_key: 'people',
          },
          {
            id: 3,
            key: 'custom_feature_x',
            name: 'Custom Feature X',
            description: 'Custom non-seeded module',
            is_active: true,
            parent_module_key: null,
          },
        ],
        error: null,
      }),
    );

    const wrapper = mount(ModulesPage, {
      global: {
        plugins: [Quasar],
        stubs: {
          QPage: qPageStub,
          AddModuleDialog: addModuleDialogStub,
        },
      },
    });

    await flushPromises();

    expect(wrapper.text()).toContain('People');
    expect(wrapper.text()).toContain('Submodule of People');
    expect(wrapper.text()).toContain('Customers');
    expect(wrapper.text()).toContain('Custom Feature X');
    expect(wrapper.text()).toContain('Custom module | Module #3');

    const deleteButtons = wrapper.findAll('button[aria-label="Delete"]');
    expect(deleteButtons).toHaveLength(3);
    // Seeded 'people' and 'customer' have delete disabled; custom module does not
    expect(deleteButtons[0]?.attributes('disabled')).toBeDefined();
    expect(deleteButtons[1]?.attributes('disabled')).toBeDefined();
    expect(deleteButtons[2]?.attributes('disabled')).toBeUndefined();
  });

  it('shows empty state when no modules exist and error banner on fetch failure', async () => {
    fromMock.mockReturnValueOnce(createChain({ data: [], error: null }));

    const emptyWrapper = mount(ModulesPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub, AddModuleDialog: addModuleDialogStub },
      },
    });
    await flushPromises();
    expect(emptyWrapper.text()).toContain('No modules found');

    fromMock.mockReturnValueOnce(createChain({ data: null, error: new Error('catalog offline') }));
    const errWrapper = mount(ModulesPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub, AddModuleDialog: addModuleDialogStub },
      },
    });
    await flushPromises();
    expect(errWrapper.text()).toContain('catalog offline');
  });
});
