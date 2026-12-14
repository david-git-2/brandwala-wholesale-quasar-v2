import { describe, expect, it } from 'vitest';
import { buildShipmentItemsMarkdownTable } from '../buildShipmentItemsMarkdown';

describe('buildShipmentItemsMarkdownTable', () => {
  it('omits landed cost from the default packing list', () => {
    const md = buildShipmentItemsMarkdownTable(
      [
        {
          sl: 1,
          name: 'Blue shirt',
          price: 12.5,
          quantity: 4,
          weightKg: 0.8,
        },
      ],
      { purchaseSymbol: '£' },
    );

    expect(md).toContain('Price (£)');
    expect(md).toContain('Blue shirt');
    expect(md).toContain('12.50');
    expect(md).not.toMatch(/\bCost\b/i);
    expect(md).not.toContain('landed');
  });
});
