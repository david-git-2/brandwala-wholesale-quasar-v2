import { describe, expect, it } from 'vitest';
import {
  normalizeBatchCodeList,
  parseBillDeliveryNoteMeta,
  resolveLineBatchCodes,
} from '../billDeliveryNoteMeta';

describe('billDeliveryNoteMeta', () => {
  it('parses saved line_batches from channel_meta.delivery_note', () => {
    const parsed = parseBillDeliveryNoteMeta({
      print: { invoice_brand_id: 1 },
      delivery_note: {
        line_batches: {
          '101': [' B-2401 ', 'B-2402', 'B-2401', ''],
          '102': [],
        },
      },
    });
    expect(parsed.line_batches).toEqual({
      '101': ['B-2401', 'B-2402'],
      '102': [],
    });
  });

  it('prefers saved bill-level batch codes (even if cleared to empty) over defaults', () => {
    expect(
      resolveLineBatchCodes({
        lineId: 101,
        savedLineBatches: { '101': ['CUSTOM-1'] },
        productBatchCode: 'PROD-1',
        shipmentBatchCodes: ['SHIP-1'],
      }),
    ).toEqual(['CUSTOM-1']);

    expect(
      resolveLineBatchCodes({
        lineId: 101,
        savedLineBatches: { '101': [] },
        productBatchCode: 'PROD-1',
        shipmentBatchCodes: ['SHIP-1'],
      }),
    ).toEqual([]);
  });

  it('falls back to shipment batch codes, then product batch code when no saved override exists', () => {
    expect(
      resolveLineBatchCodes({
        lineId: 201,
        savedLineBatches: {},
        productBatchCode: 'PROD-1',
        shipmentBatchCodes: ['SHIP-1', 'SHIP-2'],
      }),
    ).toEqual(['SHIP-1', 'SHIP-2']);

    expect(
      resolveLineBatchCodes({
        lineId: 202,
        savedLineBatches: {},
        productBatchCode: 'PROD-1',
        shipmentBatchCodes: [],
      }),
    ).toEqual(['PROD-1']);

    expect(normalizeBatchCodeList('  B-99  ')).toEqual(['B-99']);
    expect(
      normalizeBatchCodeList(
        '107D4X, 106647- 04/16/2026 00:00:00, 104942- 06/30/2026 00:00:00, B-2401, 107D4X',
      ),
    ).toEqual(['107D4X', '106647', '104942', 'B-2401']);
  });
});
