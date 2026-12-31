// @vitest-environment jsdom
import { mount } from '@vue/test-utils';
import { Quasar, type QTableColumn } from 'quasar';
import { describe, expect, it } from 'vitest';

if (typeof globalThis.ResizeObserver === 'undefined') {
  globalThis.ResizeObserver = class ResizeObserver {
    observe() {}
    unobserve() {}
    disconnect() {}
  };
}

import AppReferenceReadOnlyPage from '../AppReferenceReadOnlyPage.vue';

const qPageStub = { template: '<div class="q-page"><slot /></div>' };

const columns: QTableColumn[] = [
  { name: 'code', label: 'Code', field: 'code', align: 'left' },
  { name: 'name', label: 'Name', field: 'name', align: 'left' },
];

describe('AppReferenceReadOnlyPage UI', () => {
  it('renders title, caption, rows, and filters rows via search input', async () => {
    const wrapper = mount(AppReferenceReadOnlyPage, {
      props: {
        title: 'Currencies',
        caption: 'ISO 4217 reference currencies',
        columns,
        rows: [
          { id: 1, code: 'BDT', name: 'Bangladeshi Taka' },
          { id: 2, code: 'USD', name: 'US Dollar' },
        ],
        loading: false,
      },
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });

    expect(wrapper.text()).toContain('Currencies');
    expect(wrapper.text()).toContain('ISO 4217 reference currencies');
    expect(wrapper.text()).toContain('Bangladeshi Taka');
    expect(wrapper.text()).toContain('US Dollar');

    const searchInput = wrapper.find('input');
    await searchInput.setValue('Taka');
    expect(wrapper.text()).toContain('Bangladeshi Taka');
    expect(wrapper.text()).not.toContain('US Dollar');
  });
});
