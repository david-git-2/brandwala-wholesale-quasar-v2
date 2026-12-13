// @vitest-environment jsdom
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { describe, expect, it, vi } from 'vitest';
import { COMMENT_ENTITY_TYPE } from '../../types/commentEntityTypes';
import RecordCommentsDialog from '../RecordCommentsDialog.vue';
import StaffOrderRecordCommentsDialog from '../StaffOrderRecordCommentsDialog.vue';

vi.mock('../RecordCommentsDialog.vue', () => ({
  default: {
    name: 'RecordCommentsDialog',
    props: ['modelValue', 'entityType', 'entityId', 'readonly', 'title'],
    template: '<div data-test="record-comments-dialog" />',
  },
}));

describe('StaffOrderRecordCommentsDialog', () => {
  it('passes shop_order entity type and order id', () => {
    const wrapper = mount(StaffOrderRecordCommentsDialog, {
      props: { modelValue: true, orderId: 9001 },
      global: { plugins: [Quasar] },
    });

    const dialog = wrapper.findComponent(RecordCommentsDialog);
    expect(dialog.props('entityType')).toBe(COMMENT_ENTITY_TYPE.shopOrder);
    expect(dialog.props('entityId')).toBe('9001');
  });
});