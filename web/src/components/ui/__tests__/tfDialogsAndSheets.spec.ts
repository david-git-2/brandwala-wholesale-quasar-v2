import { describe, expect, it } from 'vitest';
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { defineComponent } from 'vue';

import TfBtn from 'src/components/ui/TfBtn.vue';
import TfConfirmDialog from 'src/components/ui/TfConfirmDialog.vue';
import TfSideSheet from 'src/components/ui/TfSideSheet.vue';
import TfUnsavedLeaveDialog from 'src/components/ui/TfUnsavedLeaveDialog.vue';

/** Inline QDialog stub so teleported dialog contents are directly inspectable inside the wrapper. */
const QDialogStub = defineComponent({
  name: 'QDialog',
  inheritAttrs: false,
  props: {
    modelValue: { type: Boolean, default: true },
    position: { type: String, default: 'standard' },
    persistent: { type: Boolean, default: false },
  },
  emits: ['update:modelValue', 'hide'],
  setup(props, { emit, slots, expose }) {
    const hide = () => {
      emit('update:modelValue', false);
      emit('hide');
    };
    const show = () => {
      emit('update:modelValue', true);
    };
    expose({ hide, show });
    return () => (props.modelValue ? slots.default?.() : null);
  },
});

const globalWithDialogStub = {
  plugins: [Quasar],
  stubs: { QDialog: QDialogStub },
};

describe('TfConfirmDialog', () => {
  it('renders title, message, slot, aria attributes, and emits confirm/cancel/close', async () => {
    const wrapper = mount(TfConfirmDialog, {
      props: {
        modelValue: true,
        title: 'Delete order?',
        message: 'This action cannot be undone.',
        destructive: true,
        confirmLabel: 'Delete',
        cancelLabel: 'Keep',
        confirmLoading: false,
      },
      slots: { default: '<div class="extra">Order #42</div>' },
      global: globalWithDialogStub,
    });

    const card = wrapper.find('.tf-confirm-dialog');
    expect(card.attributes('role')).toBe('alertdialog');
    const titleId = card.attributes('aria-labelledby');
    const descId = card.attributes('aria-describedby');
    expect(titleId).toBeTruthy();
    expect(descId).toBeTruthy();
    expect(wrapper.find(`#${titleId}`).text()).toBe('Delete order?');
    expect(wrapper.find(`#${descId}`).text()).toBe('This action cannot be undone.');
    expect(wrapper.find('.extra').text()).toBe('Order #42');

    const btns = wrapper.findAllComponents(TfBtn);
    expect(btns).toHaveLength(2);
    expect(btns[0]!.props('label')).toBe('Keep');
    expect(btns[0]!.props('variant')).toBe('tertiary');
    expect(btns[1]!.props('label')).toBe('Delete');
    expect(btns[1]!.props('variant')).toBe('danger');
    expect(btns[1]!.props('loading')).toBe(false);

    await btns[1]!.trigger('click');
    expect(wrapper.emitted('confirm')).toHaveLength(1);

    // Loading state blocks extra confirm clicks
    await wrapper.setProps({ confirmLoading: true });
    expect(btns[1]!.props('loading')).toBe(true);
    await btns[1]!.trigger('click');
    expect(wrapper.emitted('confirm')).toHaveLength(1);

    await btns[0]!.trigger('click');
    expect(wrapper.emitted('cancel')).toHaveLength(1);
    expect(wrapper.emitted('update:modelValue')?.[0]).toEqual([false]);
  });

  it('uses primary or success confirm variant when not destructive, and omits alertdialog role', () => {
    const primary = mount(TfConfirmDialog, {
      props: { modelValue: true, title: 'Confirm', message: 'Proceed?' },
      global: globalWithDialogStub,
    });
    expect(primary.find('.tf-confirm-dialog').attributes('role')).toBeUndefined();
    expect(primary.findAllComponents(TfBtn)[1]!.props('variant')).toBe('primary');

    const success = mount(TfConfirmDialog, {
      props: { modelValue: true, title: 'Approve', message: 'Approve now?', successConfirm: true },
      global: globalWithDialogStub,
    });
    expect(success.findAllComponents(TfBtn)[1]!.props('variant')).toBe('success');
  });
});

describe('TfSideSheet', () => {
  it('renders title, subtitle, width, slots, aria-labelledby, and closes on X button click', async () => {
    const wrapper = mount(TfSideSheet, {
      props: {
        modelValue: true,
        title: 'Customer Details',
        subtitle: 'Acme Corp',
        width: 720,
      },
      slots: {
        'header-actions': '<button class="hdr-act">Edit</button>',
        default: '<div class="body-content">Body</div>',
        footer: '<button class="foot-act">Save</button>',
      },
      global: globalWithDialogStub,
    });

    const card = wrapper.find('.tf-side-sheet');
    expect(card.attributes('style')).toContain('width: 720px');
    const titleId = card.attributes('aria-labelledby');
    expect(wrapper.find(`#${titleId}`).text()).toBe('Customer Details');
    expect(wrapper.find('.tf-side-sheet__sub').text()).toBe('Acme Corp');
    expect(wrapper.find('.hdr-act').exists()).toBe(true);
    expect(wrapper.find('.body-content').text()).toBe('Body');
    expect(wrapper.find('.tf-side-sheet__foot .foot-act').exists()).toBe(true);

    const closeBtn = wrapper.find('[aria-label="Close"]');
    await closeBtn.trigger('click');
    expect(wrapper.emitted('update:modelValue')?.[0]).toEqual([false]);
  });

  it('uses default 560px width and omits subtitle and footer when not provided', () => {
    const wrapper = mount(TfSideSheet, {
      props: { modelValue: true, title: 'Simple Sheet' },
      global: globalWithDialogStub,
    });
    expect(wrapper.find('.tf-side-sheet').attributes('style')).toContain('width: 560px');
    expect(wrapper.find('.tf-side-sheet__sub').exists()).toBe(false);
    expect(wrapper.find('.tf-side-sheet__foot').exists()).toBe(false);
  });
});

describe('TfUnsavedLeaveDialog', () => {
  it('renders alertdialog with default copy and emits ok("save"), ok("discard"), or hide on cancel', async () => {
    const wrapper = mount(TfUnsavedLeaveDialog, {
      global: globalWithDialogStub,
    });

    const card = wrapper.find('.tf-unsaved-leave-dialog');
    expect(card.attributes('role')).toBe('alertdialog');
    const titleId = card.attributes('aria-labelledby');
    const descId = card.attributes('aria-describedby');
    expect(wrapper.find(`#${titleId}`).text()).toBe('Unsaved changes');
    expect(wrapper.find(`#${descId}`).text()).toContain('Save before leaving');

    const btns = wrapper.findAllComponents(TfBtn);
    expect(btns.map((b) => b.props('label'))).toEqual([
      'Save',
      'Discard changes',
      'Continue editing',
    ]);

    await btns[0]!.trigger('click');
    expect(wrapper.emitted('ok')?.[0]).toEqual(['save']);

    await btns[1]!.trigger('click');
    expect(wrapper.emitted('ok')?.[1]).toEqual(['discard']);

    await btns[2]!.trigger('click');
    expect(wrapper.emitted('hide')).toBeTruthy();
  });

  it('supports custom title and message props', () => {
    const wrapper = mount(TfUnsavedLeaveDialog, {
      props: { title: 'Custom Title', message: 'Custom Body' },
      global: globalWithDialogStub,
    });
    expect(wrapper.find('.tf-unsaved-leave-dialog__title').text()).toBe('Custom Title');
    expect(wrapper.find('.tf-unsaved-leave-dialog__msg').text()).toBe('Custom Body');
  });
});
