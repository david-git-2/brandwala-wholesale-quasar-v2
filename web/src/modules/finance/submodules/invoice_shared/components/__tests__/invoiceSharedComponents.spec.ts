// @vitest-environment jsdom
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { describe, expect, it } from 'vitest';
import InvoicePrintSheet from '../InvoicePrintSheet.vue';
import InvoiceTypeChip from '../InvoiceTypeChip.vue';
import type { InvoicePrintModel } from '../../types/invoicePrintModel';

function makePrintModel(overrides: Partial<InvoicePrintModel> = {}): InvoicePrintModel {
  return {
    id: 42,
    invoiceNo: 'INV-0042',
    invoiceDate: '2026-04-01',
    invoiceType: 'retail',
    isWholesale: false,
    brandName: 'Brandwala Studio',
    brandAddress: 'Dhaka, Bangladesh',
    clientName: 'Acme Buyer',
    clientTr: 'TR-99',
    recipientName: 'End Customer',
    recipientPhone: '+8801711000000',
    recipientAddress: 'Banani, Dhaka',
    lines: [
      {
        id: 1,
        name: 'Face Serum 30ml',
        quantity: 2,
        unitPrice: 500,
        lineTotal: 1000,
        imageUrl: 'https://cdn.example.test/serum.jpg',
      },
      {
        id: 2,
        name: 'Lip Balm',
        quantity: 3,
        unitPrice: 200,
        lineTotal: 600,
        imageUrl: null,
      },
    ],
    subtotal: 1600,
    charges: [{ type: 'shipping', label: 'Delivery Fee', amount: 100 }],
    discount: 50,
    total: 1650,
    paid: 1000,
    due: 650,
    thankYouMessage: 'Thank you for your business!',
    ...overrides,
  };
}

describe('InvoiceTypeChip.vue', () => {
  it('renders wholesale, dropship, retail, and default fallback colors/labels', () => {
    const wholesale = mount(InvoiceTypeChip, {
      props: { type: 'wholesale' },
      global: { plugins: [Quasar] },
    });
    expect(wholesale.text()).toContain('wholesale');
    expect(wholesale.html()).toContain('bg-purple-2');
    expect(wholesale.html()).toContain('text-purple-10');

    const dropship = mount(InvoiceTypeChip, {
      props: { type: 'dropship' },
      global: { plugins: [Quasar] },
    });
    expect(dropship.text()).toContain('dropship');
    expect(dropship.html()).toContain('bg-orange-2');
    expect(dropship.html()).toContain('text-orange-10');

    const fallback = mount(InvoiceTypeChip, {
      props: { type: null },
      global: { plugins: [Quasar] },
    });
    expect(fallback.text()).toContain('retail');
    expect(fallback.html()).toContain('bg-blue-2');
    expect(fallback.html()).toContain('text-blue-10');
  });
});

describe('InvoicePrintSheet.vue', () => {
  it('renders retail invoice with end customer details, image column, charges, discount, and total qty', () => {
    const wrapper = mount(InvoicePrintSheet, {
      props: { model: makePrintModel() },
      global: { plugins: [Quasar] },
    });

    const text = wrapper.text();
    expect(text).toContain('Brandwala Studio');
    expect(text).toContain('INV-0042');
    expect(text).toContain('Acme Buyer');
    expect(text).toContain('TR: TR-99');
    expect(text).toContain('End customer:');
    expect(text).toContain('End Customer');
    expect(text).toContain('+8801711000000');
    expect(text).toContain('Delivery Fee');
    expect(text).toContain('Discount');
    expect(text).toContain('Thank you for your business!');
    // Total Qty = 2 + 3 = 5
    expect(text).toContain('Total Qty');
    expect(text).toContain('5');
    // Image column rendered with img for line 1 and fallback for line 2
    expect(wrapper.findAll('th').map((th) => th.text())).toContain('Image');
    expect(wrapper.find('img.print-item-image').attributes('src')).toBe(
      'https://cdn.example.test/serum.jpg',
    );
    expect(wrapper.find('.print-item-image-fallback').text()).toBe('No Image');
  });

  it('hides end-customer block for wholesale, hides discount when 0, and hides image column when showImages=false', () => {
    const wrapper = mount(InvoicePrintSheet, {
      props: {
        model: makePrintModel({
          isWholesale: true,
          invoiceType: 'wholesale',
          brandName: '',
          clientTr: null,
          discount: 0,
          thankYouMessage: null,
        }),
        showImages: false,
      },
      global: { plugins: [Quasar] },
    });

    const text = wrapper.text();
    expect(text).toContain('COMPANY BRAND');
    expect(text).not.toContain('End customer:');
    expect(text).not.toContain('TR:');
    expect(text).not.toContain('Discount');
    expect(wrapper.findAll('th').map((th) => th.text())).not.toContain('Image');
    expect(wrapper.findAll('img.print-item-image')).toHaveLength(0);
  });

  it('hides image column automatically when no line has an imageUrl', () => {
    const wrapper = mount(InvoicePrintSheet, {
      props: {
        model: makePrintModel({
          lines: [
            { id: 1, name: 'No Pic Item', quantity: 1, unitPrice: 100, lineTotal: 100, imageUrl: null },
          ],
        }),
        showImages: true,
      },
      global: { plugins: [Quasar] },
    });

    expect(wrapper.findAll('th').map((th) => th.text())).not.toContain('Image');
  });
});
