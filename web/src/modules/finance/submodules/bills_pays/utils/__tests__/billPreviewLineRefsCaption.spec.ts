import { describe, expect, it } from 'vitest';
import { billPreviewLineRefsCaption } from '../billLineMeta';

describe('billPreviewLineRefsCaption', () => {
  const sampleLine = {
    sku: 'SKU-1234',
    globalStockId: 42,
    shipmentItemId: 77,
    shipmentId: 99,
  };

  it('omits SKU and stock refs on wholesale AR bills', () => {
    expect(
      billPreviewLineRefsCaption(
        { invoice_type: 'wholesale', invoice_no: 'INV-WS-0001' },
        sampleLine,
      ),
    ).toBeNull();
  });

  it('keeps SKU on non-wholesale bills', () => {
    expect(
      billPreviewLineRefsCaption(
        { invoice_type: 'retail', invoice_no: 'INV-RT-0001' },
        sampleLine,
      ),
    ).toBe('SKU-1234');

    expect(
      billPreviewLineRefsCaption(
        { invoice_type: 'ap', invoice_no: 'AP-0001' },
        sampleLine,
      ),
    ).toBe('SKU-1234');
  });
});
