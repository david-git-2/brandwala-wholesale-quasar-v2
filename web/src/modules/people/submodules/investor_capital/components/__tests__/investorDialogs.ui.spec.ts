// @vitest-environment jsdom
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { describe, expect, it } from 'vitest';

if (typeof globalThis.ResizeObserver === 'undefined') {
  globalThis.ResizeObserver = class ResizeObserver {
    observe() {}
    unobserve() {}
    disconnect() {}
  };
}

import InvestorProfileDialog from '../InvestorProfileDialog.vue';
import InvestorTransactionDialog from '../InvestorTransactionDialog.vue';
import ShipmentShareEditor from '../ShipmentShareEditor.vue';

const qDialogStub = {
  template: '<div v-if="modelValue" class="q-dialog-stub"><slot /></div>',
  props: ['modelValue'],
  emits: ['update:modelValue'],
};

describe('InvestorProfileDialog UI', () => {
  it('disables save when name is empty and emits trimmed payload on create/edit', async () => {
    const wrapper = mount(InvestorProfileDialog, {
      props: {
        modelValue: true,
        tenantId: 10,
        initialData: null,
      },
      global: {
        plugins: [Quasar],
        stubs: { QDialog: qDialogStub },
      },
    });

    expect(wrapper.text()).toContain('Add Investor Profile');
    const saveBtn = wrapper.findAll('button').find((b) => b.text().trim() === 'Save');
    expect(saveBtn?.attributes('disabled')).toBeDefined();

    const inputs = wrapper.findAll('input');
    await inputs[0]!.setValue('  Alice Investor  ');
    await inputs[1]!.setValue(' +8801700000000 ');
    await inputs[2]!.setValue(' alice@example.com ');

    await saveBtn!.trigger('click');

    const saved = wrapper.emitted('save');
    expect(saved).toHaveLength(1);
    expect(saved?.[0]?.[0]).toEqual({
      tenant_id: 10,
      name: 'Alice Investor',
      phone: '+8801700000000',
      email: 'alice@example.com',
      address: null,
      is_active: true,
      currency_code: 'BDT',
      notes: null,
    });
    expect(wrapper.emitted('update:modelValue')?.[0]).toEqual([false]);
  });

  it('populates edit mode fields and includes id in emitted save payload', async () => {
    const wrapper = mount(InvestorProfileDialog, {
      props: {
        modelValue: true,
        tenantId: 10,
        initialData: {
          id: 77,
          tenant_id: 10,
          name: 'Bob',
          phone: '123',
          email: 'bob@example.com',
          address: 'Dhaka',
          is_active: false,
          currency_code: 'USD',
          notes: 'VIP',
          created_at: '',
          updated_at: '',
        },
      },
      global: {
        plugins: [Quasar],
        stubs: { QDialog: qDialogStub },
      },
    });

    expect(wrapper.text()).toContain('Edit Investor Profile');
    const updateBtn = wrapper.findAll('button').find((b) => b.text().trim() === 'Update');
    await updateBtn!.trigger('click');

    expect(wrapper.emitted('save')?.[0]?.[0]).toMatchObject({
      id: 77,
      tenant_id: 10,
      name: 'Bob',
      currency_code: 'USD',
      is_active: false,
    });
  });
});

describe('InvestorTransactionDialog UI', () => {
  const investors = [
    { id: 1, tenant_id: 10, name: 'Alice', phone: null, email: null, address: null, is_active: true, currency_code: 'BDT', notes: null, created_at: '', updated_at: '' },
    { id: 2, tenant_id: 10, name: 'Bob', phone: null, email: null, address: null, is_active: true, currency_code: 'BDT', notes: null, created_at: '', updated_at: '' },
  ];

  it('requires positive amount, respects fixedInvestorId, and emits save payload', async () => {
    const wrapper = mount(InvestorTransactionDialog, {
      props: {
        modelValue: true,
        tenantId: 10,
        investors,
        fixedInvestorId: 2,
      },
      global: {
        plugins: [Quasar],
        stubs: { QDialog: qDialogStub },
      },
    });

    const saveBtn = wrapper.findAll('button').find((b) => b.text().trim() === 'Save');
    expect(saveBtn?.attributes('disabled')).toBeDefined();

    const amountInput = wrapper.find('input[type="number"]');
    await amountInput.setValue('25000');

    await saveBtn!.trigger('click');

    const emitted = wrapper.emitted('save');
    expect(emitted).toHaveLength(1);
    expect(emitted?.[0]?.[0]).toMatchObject({
      tenant_id: 10,
      investor_id: 2,
      amount: 25000,
      method: 'cash',
      type: 'capital_in',
    });
    expect(wrapper.emitted('update:modelValue')?.[0]).toEqual([false]);
  });
});

describe('ShipmentShareEditor UI', () => {
  const investorBalances = [
    { investor_id: 1, name: 'Alice' } as any,
    { investor_id: 2, name: 'Bob' } as any,
  ];

  it('caps cost_share_pct at maxAllowedPct and emits save payload in create and edit modes', async () => {
    const wrapper = mount(ShipmentShareEditor, {
      props: {
        modelValue: true,
        tenantId: 10,
        globalShipmentId: 500,
        investors: investorBalances,
        remainingPct: 40,
        initialData: null,
      },
      global: {
        plugins: [Quasar],
        stubs: { QDialog: qDialogStub },
      },
    });

    expect(wrapper.text()).toContain('Add Cost Share');
    const pctInput = wrapper.find('input[type="number"]');
    const saveBtn = wrapper.findAll('button').find((b) => b.text().trim() === 'Save');

    // Exceeding remainingPct (40) disables Save
    await pctInput.setValue('55');
    expect(saveBtn?.attributes('disabled')).toBeDefined();

    // Within remainingPct enables Save and emits payload
    await pctInput.setValue('35');
    expect(saveBtn?.attributes('disabled')).toBeUndefined();
    await saveBtn!.trigger('click');

    expect(wrapper.emitted('save')?.[0]?.[0]).toEqual({
      id: null,
      investor_id: 1,
      cost_share_pct: 35,
    });

    // Edit mode adds existing cost_share_pct (30) to remainingPct (40) => maxAllowedPct = 70
    const editWrapper = mount(ShipmentShareEditor, {
      props: {
        modelValue: true,
        tenantId: 10,
        globalShipmentId: 500,
        investors: investorBalances,
        remainingPct: 40,
        initialData: {
          id: 99,
          investor_id: 2,
          cost_share_pct: 30,
        } as any,
      },
      global: {
        plugins: [Quasar],
        stubs: { QDialog: qDialogStub },
      },
    });

    expect(editWrapper.text()).toContain('Edit Cost Share');
    const editInput = editWrapper.find('input[type="number"]');
    const editSaveBtn = editWrapper.findAll('button').find((b) => b.text().trim() === 'Save');

    await editInput.setValue('65');
    expect(editSaveBtn?.attributes('disabled')).toBeUndefined();
    await editSaveBtn!.trigger('click');

    expect(editWrapper.emitted('save')?.[0]?.[0]).toEqual({
      id: 99,
      investor_id: 2,
      cost_share_pct: 65,
    });
  });
});
