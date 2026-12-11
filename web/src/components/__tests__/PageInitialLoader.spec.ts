// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import { mount } from '@vue/test-utils';
import { createPinia, defineStore } from 'pinia';
import { Quasar } from 'quasar';
import { defineComponent, ref } from 'vue';
import PageInitialLoader from 'components/PageInitialLoader.vue';

describe('PageInitialLoader (jsdom component smoke)', () => {
  it('renders Quasar spinner and optional message with variant classes', () => {
    const wrapper = mount(PageInitialLoader, {
      props: {
        message: 'Loading workspace...',
        compact: true,
        embedded: true,
      },
      global: {
        plugins: [Quasar],
      },
    });

    expect(wrapper.find('.page-initial-loader--compact').exists()).toBe(true);
    expect(wrapper.find('.page-initial-loader--embedded').exists()).toBe(true);
    expect(wrapper.find('.page-initial-loader--overlay').exists()).toBe(false);
    expect(wrapper.find('.page-initial-loader__message').text()).toBe('Loading workspace...');
    expect(wrapper.find('svg.q-spinner').exists()).toBe(true);
  });

  it('supports mounting a component with Pinia and composables', async () => {
    const useSmokeStore = defineStore('smokeTest', () => {
      const count = ref(1);
      const increment = () => {
        count.value += 1;
      };
      return { count, increment };
    });

    const SmokeHost = defineComponent({
      setup() {
        const store = useSmokeStore();
        return { store };
      },
      template: '<button type="button" @click="store.increment">{{ store.count }}</button>',
    });

    const pinia = createPinia();
    const wrapper = mount(SmokeHost, {
      global: {
        plugins: [pinia, Quasar],
      },
    });

    expect(wrapper.text()).toBe('1');
    await wrapper.find('button').trigger('click');
    expect(wrapper.text()).toBe('2');
  });
});
