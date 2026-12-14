import { describe, expect, test } from 'vitest';
import type { StockLocation } from '../types/stockLocation';
import { getReturnInboundDestinations } from './stockLocationOptions';

function loc(partial: Partial<StockLocation> & Pick<StockLocation, 'id' | 'code' | 'kind'>): StockLocation {
  return {
    tenant_id: 1,
    name: partial.code,
    parent_location_id: null,
    is_default: false,
    is_pickable: true,
    sort_order: partial.id,
    is_active: true,
    ...partial,
  };
}

describe('getReturnInboundDestinations', () => {
  test('offers only leaf bins under a returns root', () => {
    const locations = [
      loc({ id: 1, code: 'MAIN', kind: 'warehouse' }),
      loc({ id: 2, code: 'Z1', kind: 'zone', parent_location_id: 1 }),
      loc({ id: 3, code: 'BIN-A', kind: 'bin', parent_location_id: 2 }),
      loc({ id: 10, code: 'RETURNS', kind: 'returns' }),
      loc({ id: 11, code: 'RZ', kind: 'zone', parent_location_id: 10 }),
      loc({ id: 12, code: 'RBIN', kind: 'bin', parent_location_id: 11 }),
      loc({ id: 13, code: 'OLD', kind: 'bin', parent_location_id: 11, is_active: false }),
    ];

    expect(getReturnInboundDestinations(locations).map((row) => row.code)).toEqual(['RBIN']);
  });

  test('falls back to all active leaves when no returns area exists', () => {
    const locations = [
      loc({ id: 1, code: 'MAIN', kind: 'warehouse' }),
      loc({ id: 2, code: 'BIN-A', kind: 'bin', parent_location_id: 1 }),
      loc({ id: 3, code: 'BIN-B', kind: 'bin', parent_location_id: 1, is_default: true, sort_order: 9 }),
    ];

    expect(getReturnInboundDestinations(locations).map((row) => row.code)).toEqual(['BIN-B', 'BIN-A']);
  });
});
