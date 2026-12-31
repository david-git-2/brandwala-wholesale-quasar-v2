// @vitest-environment jsdom
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { computed, defineComponent, reactive } from 'vue';

const mockRoute = reactive<{
  name: string;
  meta: Record<string, unknown>;
}>({
  name: 'docs-overview',
  meta: {},
});

vi.mock('vue-router', async (importOriginal) => {
  const actual = await importOriginal<typeof import('vue-router')>();
  return {
    ...actual,
    useRoute: () => mockRoute,
  };
});

// Avoid loading heavy mermaid runtime during jsdom smoke tests
vi.mock('../../composables/useDocsMermaid', () => ({
  stripMermaidFences: (raw: string) => ({ markdown: raw, blocks: [] }),
  injectMermaidPlaceholders: (html: string) => html,
  useDocsMermaidPaint: () => undefined,
}));

import DocsOverviewPage from '../DocsOverviewPage.vue';
import DocsTopicPage from '../DocsTopicPage.vue';
import { provideDocsToc, useDocsTocOwner } from '../../composables/useDocsToc';
import { platformDocsSite } from '../../site/platformSite';
import { DOCS_SITE_KEY } from '../../site/useDocsSite';
import type { DocsSiteDefinition } from '../../site/types';

const RouterLinkStub = {
  props: ['to'],
  template: '<a :href="typeof to === \'string\' ? to : \'\'" v-bind="$attrs"><slot /></a>',
};

function mountWithDocsContext(
  Component: unknown,
  siteOverride: DocsSiteDefinition = platformDocsSite,
) {
  const siteRef = computed(() => siteOverride);
  let tocApi: ReturnType<typeof provideDocsToc> | null = null;

  const Host = defineComponent({
    components: { Target: Component as object },
    setup() {
      tocApi = provideDocsToc();
      return {};
    },
    template: '<Target />',
  });

  const wrapper = mount(Host, {
    global: {
      plugins: [Quasar],
      provide: {
        [DOCS_SITE_KEY as symbol]: siteRef,
      },
      stubs: {
        'q-page': { template: '<div class="q-page-stub"><slot /></div>' },
        'router-link': RouterLinkStub,
        DocsVpcChart: { template: '<div class="docs-vpc-chart-stub" />' },
      },
    },
  });

  return { wrapper, tocApi: tocApi! };
}

describe('Docs pages (jsdom smoke)', () => {
  beforeEach(() => {
    mockRoute.name = 'docs-overview';
    mockRoute.meta = {};
  });

  it('mounts DocsOverviewPage, renders overview markdown, VPC chart, and populates TOC', () => {
    const { wrapper, tocApi } = mountWithDocsContext(DocsOverviewPage);

    expect(wrapper.find('.docs-markdown').exists()).toBe(true);
    expect(wrapper.find('.docs-vpc-chart-stub').exists()).toBe(true);
    expect(wrapper.text()).toContain('TradeFlow');
    expect(tocApi.items.value.length).toBeGreaterThan(0);
  });

  it('mounts DocsTopicPage for a valid docsMd route and renders markdown + pager', () => {
    mockRoute.name = 'docs-kernels';
    mockRoute.meta = { docsMd: 'kernels.md' };

    const { wrapper, tocApi } = mountWithDocsContext(DocsTopicPage);

    expect(wrapper.find('.docs-markdown').exists()).toBe(true);
    expect(wrapper.find('.docs-topic-missing').exists()).toBe(false);
    expect(wrapper.find('.docs-pager').exists()).toBe(true);
    expect(tocApi.items.value.length).toBeGreaterThan(0);
  });

  it('renders missing markdown fallback and meta title/lead when docsMd is missing', () => {
    mockRoute.name = 'docs-missing';
    mockRoute.meta = {
      docsMd: 'non-existent.md',
      docsTitle: 'Custom Fallback Title',
      docsLead: 'Custom fallback lead copy.',
    };

    const { wrapper } = mountWithDocsContext(DocsTopicPage);

    expect(wrapper.find('.docs-topic-missing').text()).toContain('non-existent.md');
    expect(wrapper.find('.docs-page-shell__title').text()).toBe('Custom Fallback Title');
    expect(wrapper.find('.docs-page-shell__lead').text()).toBe('Custom fallback lead copy.');
  });

  it('merges and clears multi-owner TOC state via provideDocsToc / useDocsTocOwner', () => {
    const closeSpy = vi.fn();
    let api!: ReturnType<typeof provideDocsToc>;
    let ownerA!: ReturnType<typeof useDocsTocOwner>;
    let ownerB!: ReturnType<typeof useDocsTocOwner>;

    const Child = defineComponent({
      setup() {
        ownerA = useDocsTocOwner('a');
        ownerB = useDocsTocOwner('b');
        return () => null;
      },
    });

    const Parent = defineComponent({
      components: { Child },
      setup() {
        api = provideDocsToc();
        api.registerCloseMobileOutline(closeSpy);
        return {};
      },
      template: '<Child />',
    });

    mount(Parent);

    ownerA.setItems([{ id: 'intro', text: 'Intro', level: 2 }]);
    ownerB.setItems([{ id: 'api', text: 'API', level: 2 }]);
    expect(api.items.value.map((i) => i.id)).toEqual(['intro', 'api']);

    ownerA.setItems([]);
    expect(api.items.value.map((i) => i.id)).toEqual(['api']);

    api.clearAllOwners();
    expect(api.items.value).toEqual([]);

    api.closeMobileOutline();
    expect(closeSpy).toHaveBeenCalledTimes(1);
  });
});
