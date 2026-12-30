import { describe, expect, it } from 'vitest';
import {
  formatGlobalStockConditionCode,
  formatGlobalStockSku,
  isGlobalStockSku,
  parseGlobalStockSku,
} from './globalStockSku';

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

  it('parses valid stock lot SKUs case-insensitively', () => {
    expect(parseGlobalStockSku('S104-P552-BDM-891')).toEqual({
      shipmentId: 104,
      itemKind: 'P',
      itemId: 552,
      conditionCode: 'BDM',
      stockId: 891,
      normalized: 'S104-P552-BDM-891',
    });

    expect(parseGlobalStockSku('  s104-i312-std-892  ')).toEqual({
      shipmentId: 104,
      itemKind: 'I',
      itemId: 312,
      conditionCode: 'STD',
      stockId: 892,
      normalized: 'S104-I312-STD-892',
    });

    expect(parseGlobalStockSku('S0-X0-G14-893')).toEqual({
      shipmentId: null,
      itemKind: 'X',
      itemId: null,
      conditionCode: 'G14',
      stockId: 893,
      normalized: 'S0-X0-G14-893',
    });
  });

  it('rejects non-SKU barcodes and invalid strings', () => {
    expect(parseGlobalStockSku('')).toBeNull();
    expect(parseGlobalStockSku(null)).toBeNull();
    expect(parseGlobalStockSku('8711000279502')).toBeNull();
    expect(parseGlobalStockSku('S104-P552-BDM-0')).toBeNull();
    expect(isGlobalStockSku('S104-P552-BDM-891')).toBe(true);
    expect(isGlobalStockSku('8711000279502')).toBe(false);
  });
});
