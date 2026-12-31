import { describe, expect, it, vi } from 'vitest';
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { defineComponent } from 'vue';

import TfEntityListRow from 'src/components/ui/TfEntityListRow.vue';
import TfEntityListShell from 'src/components/ui/TfEntityListShell.vue';
import TfActionRail, { type TfActionRailItem } from 'src/components/ui/TfActionRail.vue';
import TfToneSelect from 'src/components/ui/TfToneSelect.vue';

const globalOpts = { plugins: [Quasar] };

const QMenuStub = defineComponent({
  name: 'QMenu',
  inheritAttrs: false,
  props: { modelValue: { type: Boolean, default: false } },
  emits: ['update:modelValue'],
  setup(_props, { slots }) {
    return () => slots.default?.();
  },
});

describe('TfEntityListRow', () => {
  it('renders slots, active state, chevron, forwards attrs, and emits click on click/Enter/Space', async () => {
    const wrapper = mount(TfEntityListRow, {
      props: { active: true, clickable: true, showChevron: true },
      attrs: { 'data-testid': 'row-1' },
      slots: {
        avatar: '<span class="av">A</span>',
        title: '<span class="tl">Order #1</span>',
        meta: '<span class="mt">Today</span>',
        aside: '<span class="as">$50</span>',
      },
      global: globalOpts,
    });

    const row = wrapper.find('.tf-entity-list-item');
    expect(row.attributes('data-testid')).toBe('row-1');
    expect(row.classes()).toContain('tf-entity-list-item--active');
    expect(row.attributes('role')).toBe('button');
    expect(row.attributes('tabindex')).toBe('0');
    expect(wrapper.find('.av').text()).toBe('A');
    expect(wrapper.find('.tl').text()).toBe('Order #1');
    expect(wrapper.find('.mt').text()).toBe('Today');
    expect(wrapper.find('.as').text()).toBe('$50');
    expect(wrapper.find('.tf-entity-list-item__chevron').exists()).toBe(true);

    await row.trigger('click');
    await row.trigger('keydown', { key: 'Enter' });
    await row.trigger('keydown', { key: ' ' });
    expect(wrapper.emitted('click')).toHaveLength(3);
  });

  it('suppresses interaction and role/tabindex when clickable=false or skeleton=true', async () => {
    const nonClickable = mount(TfEntityListRow, {
      props: { clickable: false, showChevron: false },
      slots: { title: 'Static row' },
      global: globalOpts,
    });
    const row = nonClickable.find('.tf-entity-list-item');
    expect(row.attributes('role')).toBeUndefined();
    expect(row.attributes('tabindex')).toBeUndefined();
    expect(nonClickable.find('.tf-entity-list-item__chevron').exists()).toBe(false);
    await row.trigger('click');
    expect(nonClickable.emitted('click')).toBeUndefined();

    const skel = mount(TfEntityListRow, {
      props: { skeleton: true },
      global: globalOpts,
    });
    expect(skel.find('.tf-entity-list-item--skeleton').attributes('role')).toBe('presentation');
    await skel.find('.tf-entity-list-item--skeleton').trigger('click');
    expect(skel.emitted('click')).toBeUndefined();
  });
});

describe('TfEntityListShell', () => {
  it('renders optional header/footer slots and applies rootClass and scrollClass', () => {
    const full = mount(TfEntityListShell, {
      props: { rootClass: 'custom-root', scrollClass: 'custom-scroll' },
      slots: {
        header: '<div class="hdr">Filters</div>',
        default: '<div class="body">Rows</div>',
        footer: '<div class="ftr">Pagination</div>',
      },
    });
    expect(full.classes()).toContain('custom-root');
    expect(full.find('.tf-entity-list-scroll').classes()).toContain('custom-scroll');
    expect(full.find('.tf-entity-list-header .hdr').exists()).toBe(true);
    expect(full.find('.tf-entity-list-footer .ftr').exists()).toBe(true);

    const minimal = mount(TfEntityListShell, {
      slots: { default: '<div>Only body</div>' },
    });
    expect(minimal.find('.tf-entity-list-header').exists()).toBe(false);
    expect(minimal.find('.tf-entity-list-footer').exists()).toBe(false);
  });
});

describe('TfActionRail', () => {
  it('orders top items before bottom items, places spacer before first bottom item, and renders separators/badges/colors', async () => {
    const onSaveClick = vi.fn();
    const onDisabledClick = vi.fn();
    const items: TfActionRailItem[] = [
      { id: 'bottom-1', label: 'Settings', icon: 'ph ph-gear', position: 'bottom', color: '#123456' },
      { id: 'save', label: 'Save', icon: 'ph ph-floppy-disk', color: 'primary', active: true, badge: 0, onClick: onSaveClick },
      { id: 'delete', label: 'Delete', svg: '<svg><path /></svg>', separatorBefore: true, disable: true, onClick: onDisabledClick },
      { id: 'bottom-2', label: 'Help', icon: 'ph ph-question', position: 'bottom', badge: '' },
    ];

    const wrapper = mount(TfActionRail, {
      props: { items, side: 'left', ariaLabel: 'Order actions' },
      global: globalOpts,
    });

    const nav = wrapper.find('nav');
    expect(nav.attributes('aria-label')).toBe('Order actions');
    expect(nav.classes()).toContain('tf-action-rail--left');

    const buttons = wrapper.findAll('.tf-action-rail__btn');
    expect(buttons.map((b) => b.attributes('aria-label'))).toEqual([
      'Save',
      'Delete',
      'Settings',
      'Help',
    ]);

    // Exactly one spacer before first bottom item, and one separator before Delete
    expect(wrapper.findAll('.tf-action-rail__spacer')).toHaveLength(1);
    expect(wrapper.findAll('[role="separator"]')).toHaveLength(1);

    // Save button: active, Quasar palette token resolved, badge "0" shown
    expect(buttons[0]!.classes()).toContain('tf-action-rail__btn--active');
    expect(buttons[0]!.attributes('aria-pressed')).toBe('true');
    expect(buttons[0]!.attributes('style')).toContain('var(--q-primary)');
    expect(buttons[0]!.find('.q-badge').text()).toBe('0');

    // Settings button: custom hex color preserved
    expect(buttons[2]!.attributes('style')).toContain('--tf-rail-accent: #123456');

    // Help button: empty string badge not rendered
    expect(buttons[3]!.find('.q-badge').exists()).toBe(false);

    // Clicking enabled item invokes onClick and emits action
    await buttons[0]!.trigger('click');
    expect(onSaveClick).toHaveBeenCalledTimes(1);
    expect(wrapper.emitted('action')?.[0]?.[0]).toMatchObject({ id: 'save' });

    // Clicking disabled item does neither
    await buttons[1]!.trigger('click');
    expect(onDisabledClick).not.toHaveBeenCalled();
    expect(wrapper.emitted('action')).toHaveLength(1);
  });
});

describe('TfToneSelect', () => {
  const options = [
    { label: 'Unassigned', value: null },
    { label: 'Pending', value: 'pending' },
    { label: 'Approved', value: 'approved' },
  ];

  it('renders readonly trigger without button or menu', () => {
    const wrapper = mount(TfToneSelect, {
      props: { modelValue: 'pending', options, readonly: true, toneClass: 'tone-warn' },
      global: globalOpts,
    });

    expect(wrapper.find('.tf-tone-select__trigger--readonly').exists()).toBe(true);
    expect(wrapper.find('.tf-tone-select__trigger--readonly').classes()).toContain('tone-warn');
    expect(wrapper.text()).toContain('Pending');
    expect(wrapper.find('button').exists()).toBe(false);
  });

  it('falls back to em-dash for empty/null unmatched values and raw string for unknown values', () => {
    const empty = mount(TfToneSelect, {
      props: { modelValue: null, options: [{ label: 'A', value: 'a' }] },
      global: { plugins: [Quasar], stubs: { QMenu: QMenuStub } },
    });
    expect(empty.find('.tf-tone-select__label').text()).toBe('—');

    const unknown = mount(TfToneSelect, {
      props: { modelValue: 'custom_val', options: [{ label: 'A', value: 'a' }] },
      global: { plugins: [Quasar], stubs: { QMenu: QMenuStub } },
    });
    expect(unknown.find('.tf-tone-select__label').text()).toBe('custom_val');
  });

  it('emits update:modelValue when picking a different option, ignores same option or disabled state', async () => {
    const wrapper = mount(TfToneSelect, {
      props: { modelValue: null, options, toneClass: 'tone-neutral' },
      global: { plugins: [Quasar], stubs: { QMenu: QMenuStub } },
    });

    expect(wrapper.find('.tf-tone-select__label').text()).toBe('Unassigned');
    const items = wrapper.findAll('.tf-tone-select__item');
    expect(items).toHaveLength(3);
    expect(items[0]!.classes()).toContain('tf-tone-select__item--selected-tone');

    // Picking already-selected null option does not emit
    await items[0]!.trigger('click');
    expect(wrapper.emitted('update:modelValue')).toBeUndefined();

    // Picking a different option emits new value
    await items[2]!.trigger('click');
    expect(wrapper.emitted('update:modelValue')?.[0]).toEqual(['approved']);

    // Disabled prevents emitting
    await wrapper.setProps({ disable: true });
    await items[1]!.trigger('click');
    expect(wrapper.emitted('update:modelValue')).toHaveLength(1);
  });
});
