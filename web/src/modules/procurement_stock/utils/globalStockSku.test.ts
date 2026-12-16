import { describe, expect, it } from 'vitest';
import { formatGlobalStockConditionCode, formatGlobalStockSku } from './globalStockSku';

describe('globalStockSku', () => {
  it('formats a full catalog-linked stock lot SKU', () => {
    expect(
      formatGlobalStockSku({
        id: 891,
        shipment_id: 104,
        product_id: 552,
        shipment_item_id: 312,
        grade_name: 'Box Damage',
      }),
    ).toBe('S104-P552-BDM-891');
  });

  it('falls back to shipment_item_id when product_id is missing', () => {
    expect(
      formatGlobalStockSku({
        id: 892,
        shipment_id: 104,
        product_id: null,
        shipment_item_id: 312,
        grade_slug: 'standard',
      }),
    ).toBe('S104-I312-STD-892');
  });

  it('falls back cleanly when both shipment_id and product_id are missing', () => {
    expect(
      formatGlobalStockSku({
        id: 893,
        shipment_id: null,
        product_id: null,
        shipment_item_id: null,
        grade_tag_id: null,
      }),
    ).toBe('S0-X0-STD-893');
  });

  it('resolves known and custom condition codes', () => {
    expect(formatGlobalStockConditionCode({ gradeName: 'Box Less' })).toBe('BLS');
    expect(formatGlobalStockConditionCode({ gradeSlug: 'expired' })).toBe('EXP');
    expect(formatGlobalStockConditionCode({ gradeName: 'Clearance' })).toBe('CLE');
    expect(formatGlobalStockConditionCode({ gradeTagId: 14 })).toBe('G14');
    expect(formatGlobalStockConditionCode({})).toBe('STD');
  });
});
