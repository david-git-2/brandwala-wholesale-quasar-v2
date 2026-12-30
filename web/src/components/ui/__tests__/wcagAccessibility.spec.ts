// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { nextTick } from 'vue';

import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfCraftTabs from 'src/components/ui/TfCraftTabs.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfQueryState from 'src/components/ui/TfQueryState.vue';

describe('WCAG 2.1/2.2 AA UI accessibility', () => {
  describe('AppResizableOverlayPanel', () => {
    it('exposes dialog semantics, traps Tab/Shift+Tab focus, and restores trigger focus on close', async () => {
      const trigger = document.createElement('button');
      trigger.type = 'button';
      trigger.textContent = 'Open panel';
      document.body.appendChild(trigger);
      trigger.focus();
      expect(document.activeElement).toBe(trigger);

      const wrapper = mount(AppResizableOverlayPanel, {
        attachTo: document.body,
        props: {
          modelValue: false,
          containInParent: true,
          ariaLabel: 'Details panel',
          resizable: false,
        },
        slots: {
          default: '<button id="first-btn" type="button">First</button><button id="last-btn" type="button">Last</button>',
        },
        global: { plugins: [Quasar] },
      });

      await wrapper.setProps({ modelValue: true });
      await nextTick();

      const panel = wrapper.find('aside[role="dialog"]');
      expect(panel.exists()).toBe(true);
      expect(panel.attributes('aria-modal')).toBe('true');
      expect(panel.attributes('aria-label')).toBe('Details panel');

      const firstBtn = wrapper.find('#first-btn').element as HTMLButtonElement;
      const lastBtn = wrapper.find('#last-btn').element as HTMLButtonElement;

      // Tab from last wraps to first
      lastBtn.focus();
      await panel.trigger('keydown', { key: 'Tab' });
      expect(document.activeElement).toBe(firstBtn);

      // Shift+Tab from first wraps to last
      await panel.trigger('keydown', { key: 'Tab', shiftKey: true });
      expect(document.activeElement).toBe(lastBtn);

      // Escape emits close
      await panel.trigger('keydown', { key: 'Escape' });
      expect(wrapper.emitted('update:modelValue')?.[0]).toEqual([false]);

      // Closing restores focus to trigger
      await wrapper.setProps({ modelValue: false });
      await nextTick();
      expect(document.activeElement).toBe(trigger);

      wrapper.unmount();
      trigger.remove();
    });

    it('supports keyboard resizing on the separator handle', async () => {
      const wrapper = mount(AppResizableOverlayPanel, {
        attachTo: document.body,
        props: {
          modelValue: true,
          containInParent: true,
          side: 'right',
          defaultWidth: 500,
          minWidth: 320,
          maxWidth: 900,
          resizable: true,
        },
        global: { plugins: [Quasar] },
      });

      const sep = wrapper.find('[role="separator"]');
      expect(sep.exists()).toBe(true);
      expect(sep.attributes('tabindex')).toBe('0');
      const initial = Number(sep.attributes('aria-valuenow'));

      await sep.trigger('keydown', { key: 'ArrowLeft' });
      expect(Number(sep.attributes('aria-valuenow'))).toBeGreaterThan(initial);

      await sep.trigger('keydown', { key: 'ArrowRight' });
      expect(Number(sep.attributes('aria-valuenow'))).toBe(initial);

      wrapper.unmount();
    });
  });

  describe('TfCraftTabs', () => {
    it('supports roving tabindex and Arrow/Home/End keyboard navigation', async () => {
      const wrapper = mount(TfCraftTabs, {
        attachTo: document.body,
        props: {
          modelValue: 'a',
          tabs: [
            { name: 'a', label: 'Alpha' },
            { name: 'b', label: 'Beta' },
            { name: 'c', label: 'Gamma' },
          ],
          'onUpdate:modelValue': (v: string | number) => {
            void wrapper.setProps({ modelValue: v });
          },
        },
        global: { plugins: [Quasar] },
      });

      const tabs = wrapper.findAll('[role="tab"]');
      expect(tabs.map((t) => t.attributes('tabindex'))).toEqual(['0', '-1', '-1']);

      const track = wrapper.find('[role="tablist"]');
      await track.trigger('keydown', { key: 'ArrowRight' });
      await nextTick();
      expect(wrapper.props('modelValue')).toBe('b');
      expect(document.activeElement).toBe(tabs[1]?.element);

      await track.trigger('keydown', { key: 'End' });
      await nextTick();
      expect(wrapper.props('modelValue')).toBe('c');

      await track.trigger('keydown', { key: 'Home' });
      await nextTick();
      expect(wrapper.props('modelValue')).toBe('a');

      await track.trigger('keydown', { key: 'ArrowLeft' });
      await nextTick();
      expect(wrapper.props('modelValue')).toBe('c');

      wrapper.unmount();
    });
  });

  describe('TfDrawerSectionTabs', () => {
    it('skips disabled tabs on ArrowRight/ArrowLeft navigation', async () => {
      const wrapper = mount(TfDrawerSectionTabs, {
        attachTo: document.body,
        props: {
          modelValue: 'one',
          tabs: [
            { name: 'one', label: 'One' },
            { name: 'two', label: 'Two', disable: true },
            { name: 'three', label: 'Three' },
          ],
          'onUpdate:modelValue': (v: string | number) => {
            void wrapper.setProps({ modelValue: v });
          },
        },
        global: { plugins: [Quasar] },
      });

      const track = wrapper.find('[role="tablist"]');
      await track.trigger('keydown', { key: 'ArrowRight' });
      await nextTick();
      expect(wrapper.props('modelValue')).toBe('three');

      wrapper.unmount();
    });
  });

  describe('TfQueryState', () => {
    it('announces error state with role="alert" and empty state with aria-live="polite"', () => {
      const errWrapper = mount(TfQueryState, {
        props: { isError: true, errorMessage: 'Failed to load orders' },
        global: { plugins: [Quasar] },
      });
      const alertEl = errWrapper.find('[role="alert"]');
      expect(alertEl.exists()).toBe(true);
      expect(alertEl.attributes('aria-live')).toBe('assertive');

      const emptyWrapper = mount(TfQueryState, {
        props: { isEmpty: true, emptyTitle: 'No orders' },
        global: { plugins: [Quasar] },
      });
      expect(emptyWrapper.find('[aria-live="polite"]').exists()).toBe(true);
    });
  });
});
