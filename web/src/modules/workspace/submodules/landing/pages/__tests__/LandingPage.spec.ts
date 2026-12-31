// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';

import LandingPage from '../LandingPage.vue';
import LandingHeader from '../../components/LandingHeader.vue';
import LandingFlow from '../../components/LandingFlow.vue';
import LandingFooter from '../../components/LandingFooter.vue';
import { HELP_PATH, landingCopy, landingSeo, SIGN_IN_PATH } from '../../content';

const RouterLinkStub = {
  props: ['to'],
  template: '<a :href="typeof to === \'string\' ? to : \'\'" v-bind="$attrs"><slot /></a>',
};

describe('LandingPage.vue & landing components (smoke)', () => {
  it('mounts LandingPage, renders hero/flow/who/cta/footer, and manages document.title & SEO meta tags', () => {
    document.title = 'Initial Title';

    const wrapper = mount(LandingPage, {
      global: {
        plugins: [Quasar],
        stubs: {
          'q-page': { template: '<div class="q-page-stub"><slot /></div>' },
          'router-link': RouterLinkStub,
        },
      },
    });

    expect(wrapper.find('h1').text()).toBe(landingCopy.hero.h1);
    expect(wrapper.findAll('.flow__step')).toHaveLength(landingCopy.flow.steps.length);
    expect(wrapper.findAll('.who li')).toHaveLength(landingCopy.who.items.length);
    expect(wrapper.text()).toContain(landingCopy.cta.h2);
    expect(wrapper.text()).toContain(landingCopy.footer.copyright);

    expect(document.title).toBe(landingSeo.title);
    expect(
      document.head.querySelector('meta[name="description"]')?.getAttribute('content'),
    ).toBe(landingSeo.description);
    expect(
      document.head.querySelector('meta[property="og:title"]')?.getAttribute('content'),
    ).toBe(landingSeo.title);

    wrapper.unmount();
    expect(document.title).toBe('Initial Title');
  });

  it('renders LandingHeader with brand, anchor, Help, and Sign in links', () => {
    const wrapper = mount(LandingHeader, {
      global: {
        plugins: [Quasar],
        stubs: {
          'router-link': RouterLinkStub,
        },
      },
    });

    expect(wrapper.find('a[href="#flow"]').text()).toBe(landingCopy.header.howItWorks);
    expect(wrapper.find(`a[href="${HELP_PATH}"]`).text()).toBe(landingCopy.header.help);
    expect(wrapper.find(`a[href="${SIGN_IN_PATH}"]`).text()).toBe(landingCopy.header.signIn);
  });

  it('renders LandingFlow with numbered steps and Help link', () => {
    const wrapper = mount(LandingFlow, {
      global: {
        stubs: {
          'router-link': RouterLinkStub,
        },
      },
    });

    const indices = wrapper.findAll('.flow__index').map((el) => el.text());
    expect(indices).toEqual(['1', '2', '3', '4', '5']);
    expect(wrapper.find(`a[href="${HELP_PATH}"]`).exists()).toBe(true);
  });

  it('renders LandingFooter with Help and Sign in links', () => {
    const wrapper = mount(LandingFooter, {
      global: {
        stubs: {
          'router-link': RouterLinkStub,
        },
      },
    });

    expect(wrapper.find(`a[href="${HELP_PATH}"]`).text()).toBe(landingCopy.footer.help);
    expect(wrapper.find(`a[href="${SIGN_IN_PATH}"]`).text()).toBe(landingCopy.footer.signIn);
  });
});
