import { describe, expect, it } from 'vitest';
import { mount } from '@vue/test-utils';
import { Quasar, QBtn } from 'quasar';
import { nextTick } from 'vue';

import TfBtn, { type TfBtnVariant } from 'src/components/ui/TfBtn.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfQueryState from 'src/components/ui/TfQueryState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfSegmented from 'src/components/ui/TfSegmented.vue';
import TfTabs from 'src/components/ui/TfTabs.vue';

const globalOpts = { plugins: [Quasar] };

describe('TfBtn', () => {
  it.each<{
    variant: TfBtnVariant;
    color: string;
    outline: boolean;
    flat: boolean;
    dense: boolean;
  }>([
    { variant: 'primary', color: 'primary', outline: false, flat: false, dense: true },
    { variant: 'secondary', color: 'primary', outline: true, flat: false, dense: true },
    { variant: 'tertiary', color: 'neutral', outline: false, flat: true, dense: true },
    { variant: 'danger', color: 'negative', outline: false, flat: false, dense: true },
    { variant: 'danger-trigger', color: 'negative', outline: true, flat: true, dense: true },
    { variant: 'success', color: 'positive', outline: false, flat: false, dense: true },
    { variant: 'icon', color: 'neutral', outline: false, flat: true, dense: true },
    { variant: 'link', color: 'primary', outline: false, flat: true, dense: true },
    { variant: 'fab', color: 'primary', outline: false, flat: false, dense: true },
  ])(
    'maps variant="$variant" to expected QBtn props',
    ({ variant, color, outline, flat, dense }) => {
      const wrapper = mount(TfBtn, {
        props: { variant, label: 'Go' },
        global: globalOpts,
      });

      const qBtn = wrapper.findComponent(QBtn);
      expect(qBtn.props('color')).toBe(color);
      expect(qBtn.props('outline')).toBe(outline);
      expect(qBtn.props('flat')).toBe(flat);
      expect(qBtn.props('dense')).toBe(dense);
      expect(qBtn.props('noCaps')).toBe(true);
      expect(qBtn.props('unelevated')).toBe(true);
      expect(qBtn.props('ripple')).toBe(false);
      expect(wrapper.classes()).toContain(`tf-btn--${variant}`);
    },
  );

  it('respects explicit color override, icon size lock, link padding, and shopCta pill class', () => {
    const iconBtn = mount(TfBtn, {
      props: { variant: 'icon', color: 'negative', size: 'lg', icon: 'ph ph-trash' },
      global: globalOpts,
    });
    expect(iconBtn.findComponent(QBtn).props('color')).toBe('negative');
    expect(iconBtn.findComponent(QBtn).props('size')).toBe('sm');

    const linkBtn = mount(TfBtn, {
      props: { variant: 'link', size: 'md', label: 'Details' },
      global: globalOpts,
    });
    expect(linkBtn.findComponent(QBtn).props('padding')).toBe('none');
    expect(linkBtn.findComponent(QBtn).props('dense')).toBe(true);

    const shopPrimary = mount(TfBtn, {
      props: { variant: 'primary', shopCta: true, label: 'Buy' },
      global: globalOpts,
    });
    expect(shopPrimary.classes()).toContain('tf-btn--shop-pill');

    const shopTertiary = mount(TfBtn, {
      props: { variant: 'tertiary', shopCta: true, label: 'Skip' },
      global: globalOpts,
    });
    expect(shopTertiary.classes()).not.toContain('tf-btn--shop-pill');
  });

  it('forwards non-style attributes, renders default slot, and supports loading/disable', () => {
    const wrapper = mount(TfBtn, {
      props: { loading: true, disable: true },
      attrs: { 'aria-label': 'Submit order', 'data-testid': 'submit-btn' },
      slots: { default: '<span>Custom</span>' },
      global: globalOpts,
    });

    const qBtn = wrapper.findComponent(QBtn);
    expect(qBtn.props('loading')).toBe(true);
    expect(qBtn.props('disable')).toBe(true);
    expect(wrapper.attributes('aria-label')).toBe('Submit order');
    expect(wrapper.attributes('data-testid')).toBe('submit-btn');
    expect(wrapper.text()).toContain('Custom');
  });
});

describe('TfStatusBadge', () => {
  it('maps raw statuses to semantic group class and icon', () => {
    const delivered = mount(TfStatusBadge, { props: { status: 'delivered' } });
    expect(delivered.classes()).toContain('tf-status-badge--done');
    expect(delivered.find('i').classes()).toContain('ph-check-circle');
    expect(delivered.text()).toBe('delivered');

    const pending = mount(TfStatusBadge, { props: { status: 'PENDING', label: 'Pending Review' } });
    expect(pending.classes()).toContain('tf-status-badge--attention');
    expect(pending.find('i').classes()).toContain('ph-clock');
    expect(pending.text()).toBe('Pending Review');
  });

  it('applies strike class only when group is bad and strike prop is true', () => {
    const badStriked = mount(TfStatusBadge, { props: { status: 'cancelled', strike: true } });
    expect(badStriked.find('.tf-status-badge__strike').exists()).toBe(true);

    const doneStriked = mount(TfStatusBadge, { props: { status: 'delivered', strike: true } });
    expect(doneStriked.find('.tf-status-badge__strike').exists()).toBe(false);
  });

  it('uses unique pbc class when unique="pbc" and handles null/undefined status gracefully', () => {
    const pbc = mount(TfStatusBadge, { props: { status: 'In Progress', unique: 'pbc' } });
    expect(pbc.classes()).toContain('tf-status-badge--pbc-in_progress');
    expect(pbc.classes()).not.toContain('tf-status-badge--progress');

    const empty = mount(TfStatusBadge, { props: { status: null } });
    expect(empty.classes()).toContain('tf-status-badge--wait');
    expect(empty.text()).toBe('');
  });
});

describe('TfEmptyState', () => {
  it('renders title, default icon, optional message, and optional slot', () => {
    const minimal = mount(TfEmptyState, {
      props: { title: 'No items' },
      global: globalOpts,
    });
    expect(minimal.find('.tf-empty__title').text()).toBe('No items');
    expect(minimal.find('.tf-empty__msg').exists()).toBe(false);
    expect(minimal.find('.q-mt-sm').exists()).toBe(false);

    const full = mount(TfEmptyState, {
      props: { title: 'Empty', message: 'Add one below', icon: 'ph ph-package' },
      slots: { default: '<button class="cta">Create</button>' },
      global: globalOpts,
    });
    expect(full.find('.tf-empty__msg').text()).toBe('Add one below');
    expect(full.find('button.cta').text()).toBe('Create');
  });
});

describe('TfSkeletonRows', () => {
  it('renders aria-busy and default 8x4 or custom row/col skeleton grid', () => {
    const defaults = mount(TfSkeletonRows, { global: globalOpts });
    expect(defaults.attributes('aria-busy')).toBe('true');
    expect(defaults.findAll('.row')).toHaveLength(8);
    expect(defaults.findAll('.q-skeleton')).toHaveLength(32);

    const custom = mount(TfSkeletonRows, {
      props: { rows: 3, cols: 2, height: '20px' },
      global: globalOpts,
    });
    expect(custom.findAll('.row')).toHaveLength(3);
    expect(custom.findAll('.q-skeleton')).toHaveLength(6);
  });
});

describe('TfQueryState', () => {
  it('follows priority offline > error > loading > empty > default slot and emits retry', async () => {
    const loading = mount(TfQueryState, {
      props: { isLoading: true, isEmpty: true, rows: 2, cols: 3 },
      slots: { default: '<div class="content">OK</div>' },
      global: globalOpts,
    });
    expect(loading.findComponent(TfSkeletonRows).exists()).toBe(true);
    expect(loading.find('.content').exists()).toBe(false);

    const errored = mount(TfQueryState, {
      props: { isError: true, isLoading: true, errorMessage: 'Server 500' },
      global: globalOpts,
    });
    expect(errored.text()).toContain('Something went wrong');
    expect(errored.text()).toContain('Server 500');
    await errored.find('button').trigger('click');
    expect(errored.emitted('retry')).toHaveLength(1);

    const empty = mount(TfQueryState, {
      props: { isEmpty: true, emptyTitle: 'No records', emptyMessage: 'Try adjusting filters' },
      slots: { 'empty-action': '<button class="reset">Reset</button>' },
      global: globalOpts,
    });
    expect(empty.text()).toContain('No records');
    expect(empty.find('button.reset').exists()).toBe(true);

    const ok = mount(TfQueryState, {
      props: { isLoading: false, isError: false, isEmpty: false },
      slots: { default: '<div class="content">Loaded</div>' },
      global: globalOpts,
    });
    expect(ok.find('.content').text()).toBe('Loaded');
  });

  it('switches to offline state when navigator goes offline during error', async () => {
    const originalOnLine = Object.getOwnPropertyDescriptor(Navigator.prototype, 'onLine');
    let onLineValue = true;
    Object.defineProperty(Navigator.prototype, 'onLine', {
      configurable: true,
      get: () => onLineValue,
    });

    try {
      const wrapper = mount(TfQueryState, {
        props: { isError: true, errorMessage: 'Failed' },
        global: globalOpts,
      });
      expect(wrapper.text()).toContain('Something went wrong');

      onLineValue = false;
      window.dispatchEvent(new Event('offline'));
      await nextTick();
      expect(wrapper.text()).toContain('You are offline');

      await wrapper.find('button').trigger('click');
      expect(wrapper.emitted('retry')).toHaveLength(1);

      onLineValue = true;
      window.dispatchEvent(new Event('online'));
      await nextTick();
      expect(wrapper.text()).toContain('Something went wrong');

      wrapper.unmount();
    } finally {
      if (originalOnLine) {
        Object.defineProperty(Navigator.prototype, 'onLine', originalOnLine);
      }
    }
  });
});

describe('TfSegmented', () => {
  it('renders options and updates modelValue on click', async () => {
    const wrapper = mount(TfSegmented, {
      props: {
        modelValue: 'list',
        options: [
          { label: 'List', value: 'list' },
          { label: 'Grid', value: 'grid' },
        ],
      },
      global: globalOpts,
    });

    const buttons = wrapper.findAll('button');
    expect(buttons).toHaveLength(2);
    await buttons[1]!.trigger('click');
    expect(wrapper.emitted('update:modelValue')?.[0]).toEqual(['grid']);
  });
});

describe('TfTabs', () => {
  it('renders tab items and emits update:modelValue when another tab is clicked', async () => {
    const origResizeObserver = globalThis.ResizeObserver;
    if (typeof globalThis.ResizeObserver === 'undefined') {
      globalThis.ResizeObserver = class {
        observe() {}
        unobserve() {}
        disconnect() {}
      } as unknown as typeof ResizeObserver;
    }

    try {
      const wrapper = mount(TfTabs, {
        props: {
          modelValue: 'overview',
          tabs: [
            { name: 'overview', label: 'Overview' },
            { name: 'history', label: 'History', icon: 'ph ph-clock' },
          ],
        },
        global: globalOpts,
      });

      const tabs = wrapper.findAll('[role="tab"]');
      expect(tabs).toHaveLength(2);
      expect(tabs[0]!.text()).toContain('Overview');
      expect(tabs[1]!.text()).toContain('History');

      await tabs[1]!.trigger('click');
      expect(wrapper.emitted('update:modelValue')?.[0]).toEqual(['history']);
      wrapper.unmount();
    } finally {
      globalThis.ResizeObserver = origResizeObserver;
    }
  });
});
