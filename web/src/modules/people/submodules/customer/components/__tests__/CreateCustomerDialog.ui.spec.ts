// @vitest-environment jsdom
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { findCreateConflictMock, isGroupNameTakenMock } = vi.hoisted(() => ({
  findCreateConflictMock: vi.fn(),
  isGroupNameTakenMock: vi.fn(),
}));

vi.mock('../../repositories/customerRepository', () => ({
  customerRepository: {
    findCreateConflict: findCreateConflictMock,
    isGroupNameTaken: isGroupNameTakenMock,
  },
}));

import CreateCustomerDialog from '../CreateCustomerDialog.vue';

const mountDialog = (props: Partial<{ modelValue: boolean; tenantId: number; saving: boolean }> = {}) =>
  mount(CreateCustomerDialog, {
    props: {
      modelValue: true,
      tenantId: 10,
      saving: false,
      ...props,
    },
    global: {
      plugins: [Quasar],
      stubs: {
        QDialog: {
          props: ['modelValue'],
          template: '<div v-if="modelValue"><slot /></div>',
        },
      },
    },
  });

describe('CreateCustomerDialog', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    findCreateConflictMock.mockResolvedValue({ phone_group_name: null, name_group_name: null });
    isGroupNameTakenMock.mockResolvedValue(false);
  });

  it('strips non-digits from phone, checks duplicate phone/name, and emits create on valid submit', async () => {
    const wrapper = mountDialog();
    const phoneInput = wrapper.find('[data-test="create-customer-phone"]');
    const nameInput = wrapper.find('[data-test="create-customer-name"]');

    await phoneInput.setValue('17-11-223344');
    await nameInput.setValue('  Acme Traders  ');
    await wrapper.find('[data-test="create-customer-submit"]').trigger('click');
    await flushPromises();

    expect(findCreateConflictMock).toHaveBeenCalledWith(10, {
      phone: '1711223344',
      phone_country_code: '+880',
    });
    expect(isGroupNameTakenMock).toHaveBeenCalledWith(10, 'Acme Traders');
    expect(wrapper.emitted('create')).toEqual([
      [{ group_name: 'Acme Traders', phone: '1711223344', phone_country_code: '+880' }],
    ]);
  });

  it('shows duplicate phone conflict banner and blocks submit', async () => {
    findCreateConflictMock.mockResolvedValueOnce({
      phone_group_name: 'Existing Corp',
      name_group_name: null,
    });

    const wrapper = mountDialog();
    await wrapper.find('[data-test="create-customer-phone"]').setValue('01711223344');
    await wrapper.find('[data-test="create-customer-name"]').setValue('New Corp');
    await wrapper.find('[data-test="create-customer-submit"]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-test="create-customer-phone-conflict"]').text()).toContain(
      'Existing Corp',
    );
    expect(wrapper.emitted('create')).toBeUndefined();
  });

  it('shows duplicate group name conflict banner and blocks submit', async () => {
    isGroupNameTakenMock.mockResolvedValueOnce(true);

    const wrapper = mountDialog();
    await wrapper.find('[data-test="create-customer-phone"]').setValue('01711223344');
    await wrapper.find('[data-test="create-customer-name"]').setValue('Taken Corp');
    await wrapper.find('[data-test="create-customer-submit"]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-test="create-customer-name-conflict"]').text()).toContain(
      'Taken Corp',
    );
    expect(wrapper.emitted('create')).toBeUndefined();
  });

  it('blocks submit when phone number does not satisfy ITU-T E.164 minimum digit length', async () => {
    const wrapper = mountDialog();
    await wrapper.find('[data-test="create-customer-phone"]').setValue('123');
    await wrapper.find('[data-test="create-customer-name"]').setValue('Short Phone Corp');
    await wrapper.find('[data-test="create-customer-submit"]').trigger('click');
    await flushPromises();

    expect(wrapper.emitted('create')).toBeUndefined();
  });

  it('handles duplicate-check RPC rejection gracefully without throwing unhandled rejection', async () => {
    findCreateConflictMock.mockRejectedValueOnce(new Error('Network timeout'));

    const wrapper = mountDialog();
    await wrapper.find('[data-test="create-customer-phone"]').setValue('01711223344');

    // BUG-HUNT: checkPhone() has no try/catch error handler, so RPC failure causes unhandled rejection on blur
    await expect(
      (wrapper.vm as unknown as { checkPhone: () => Promise<void> }).checkPhone(),
    ).resolves.not.toThrow();
  });

  it('disables submit while saving is true', async () => {
    const wrapper = mountDialog({ saving: true });
    await wrapper.find('[data-test="create-customer-phone"]').setValue('01711223344');
    await wrapper.find('[data-test="create-customer-name"]').setValue('Valid Corp');
    await flushPromises();

    const submitBtn = wrapper.find('[data-test="create-customer-submit"]');
    // BUG-HUNT: canSubmit does not check props.saving or isCheckingPhone/isCheckingName
    expect(submitBtn.attributes('disabled')).toBeDefined();
  });
});
