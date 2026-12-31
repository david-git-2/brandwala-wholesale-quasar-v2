// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';

import StandardEmblem from '../../components/StandardEmblem.vue';
import SystemStandardsPage from '../SystemStandardsPage.vue';
import { SYSTEM_STANDARDS, type StandardSvgKey } from '../../standardsCatalog';

const ALL_SVG_KEYS: StandardSvgKey[] = [
  'owasp',
  'fx',
  'currency',
  'calendar',
  'phone',
  'barcode',
  'wcag',
  'units',
  'globe',
  'warehouse',
  'privacy',
  'locale',
  'semver',
];

describe('StandardEmblem.vue', () => {
  it('renders an SVG emblem for every StandardSvgKey with size and tone classes', () => {
    for (const svgKey of ALL_SVG_KEYS) {
      const wrapper = mount(StandardEmblem, {
        props: { svgKey, size: 'lg', tone: 'done' },
      });
      expect(wrapper.attributes('aria-hidden')).toBe('true');
      expect(wrapper.classes()).toContain('standard-emblem--lg');
      expect(wrapper.classes()).toContain('standard-emblem--done');
      expect(wrapper.find('svg.standard-emblem__svg').exists()).toBe(true);
    }
  });

  it('defaults to md size and progress tone', () => {
    const wrapper = mount(StandardEmblem, {
      props: { svgKey: 'owasp' },
    });
    expect(wrapper.classes()).toContain('standard-emblem--md');
    expect(wrapper.classes()).toContain('standard-emblem--progress');
  });
});

describe('SystemStandardsPage.vue (smoke)', () => {
  const mountPage = () =>
    mount(SystemStandardsPage, {
      global: {
        plugins: [Quasar],
        stubs: {
          'q-page': { template: '<div class="q-page-stub"><slot /></div>' },
          AppResizableOverlayPanel: {
            props: ['modelValue'],
            emits: ['update:modelValue'],
            template: '<div v-if="modelValue" class="overlay-panel-stub"><slot /></div>',
          },
        },
      },
    });

  it('renders all catalog standards and compliant count subtitle', () => {
    const wrapper = mountPage();
    const completedCount = SYSTEM_STANDARDS.filter((s) => s.status === 'completed').length;

    expect(wrapper.text()).toContain('System Standards');
    expect(wrapper.text()).toContain(`${completedCount} of ${SYSTEM_STANDARDS.length} compliant`);
    expect(wrapper.findAll('button.standard-card')).toHaveLength(SYSTEM_STANDARDS.length);
  });

  it('filters standards by search query and shows empty state when nothing matches', async () => {
    const wrapper = mountPage();
    const input = wrapper.find('input');

    await input.setValue('OWASP');
    const owaspCards = wrapper.findAll('button.standard-card');
    expect(owaspCards).toHaveLength(1);
    expect(owaspCards[0]?.text()).toContain('OWASP ASVS Level 2');

    await input.setValue('nonexistent-xyz-999');
    expect(wrapper.findAll('button.standard-card')).toHaveLength(0);
    expect(wrapper.text()).toContain('No matching standards');
  });

  it('opens and closes the side details panel when selecting a standard card', async () => {
    const wrapper = mountPage();
    expect(wrapper.find('.overlay-panel-stub').exists()).toBe(false);

    await wrapper.findAll('button.standard-card')[0]!.trigger('click');
    const panel = wrapper.find('.overlay-panel-stub');
    expect(panel.exists()).toBe(true);
    expect(panel.text()).toContain(SYSTEM_STANDARDS[0]!.id);
    expect(panel.text()).toContain(SYSTEM_STANDARDS[0]!.summary);

    await panel.find('button[aria-label="Close details"]').trigger('click');
    expect(wrapper.find('.overlay-panel-stub').exists()).toBe(false);
  });
});
