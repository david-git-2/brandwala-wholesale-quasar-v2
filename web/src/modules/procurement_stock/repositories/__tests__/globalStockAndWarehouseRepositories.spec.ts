import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, fromMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  fromMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    from: fromMock,
  },
}));

import { globalStockRepository } from '../globalStockRepository';
import { stockLocationRepository } from '../stockLocationRepository';
import { stockMovementRepository } from '../stockMovementRepository';
import { cargoCompanyRepository } from '../cargoCompanyRepository';

describe('globalStockRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('listPaginated preserves explicit isSellable=false and maps pagination meta', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        data: [{ id: 1, item_name: 'Tee', quantity: 5 }],
        meta: { total: 42, page: 2, page_size: 10, total_pages: 5 },
      },
      error: null,
    });

    const res = await globalStockRepository.listPaginated(
      9,
      2,
      10,
      'Tee',
      3,
      false,
      'received',
      false,
      7,
      'held',
      15,
    );

    expect(rpcMock).toHaveBeenCalledWith('list_global_stocks_paginated', {
      p_tenant_id: 9,
      p_page: 2,
      p_page_size: 10,
      p_search: 'Tee',
      p_stock_type_id: 3,
      p_is_sellable: false,
      p_shipment_status: 'received',
      p_hide_zero_stock: false,
      p_location_id: 7,
      p_availability: 'held',
      p_shipment_id: 15,
    });
    expect(res.meta).toEqual({ total: 42, page: 2, pageSize: 10, totalPages: 5 });
    expect(res.data).toHaveLength(1);
  });

  it('listCursor sanitizes non-finite cursor ids and parses next_cursor', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        data: [{ id: 50, item_name: 'Cap', quantity: 3 }],
        meta: { has_more: true, next_cursor: { id: '50' }, total: '12' },
      },
      error: null,
    });

    const res = await globalStockRepository.listCursor(9, {
      limit: 25,
      cursor: { id: Number.NaN },
      includeTotal: true,
      groupBy: 'location',
      groupKey: 'loc-1',
    });

    expect(rpcMock).toHaveBeenCalledWith(
      'list_global_stocks_cursor',
      expect.objectContaining({
        p_tenant_id: 9,
        p_limit: 25,
        p_cursor_id: null,
        p_include_total: true,
        p_group_by: 'location',
        p_group_key: 'loc-1',
      }),
    );
    expect(res.meta).toEqual({
      has_more: true,
      next_cursor: { id: 50 },
      total: 12,
    });
  });

  it('listGroups forwards grouping options and coerces totals', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        groups: [{ key: 'bin-1', label: 'Bin A1', quantity: 14, lot_count: 2 }],
        meta: { total: '1', has_more: false },
      },
      error: null,
    });

    const res = await globalStockRepository.listGroups(9, { groupBy: 'location', limit: 30, offset: 5 });
    expect(rpcMock).toHaveBeenCalledWith(
      'list_global_stocks_groups',
      expect.objectContaining({
        p_tenant_id: 9,
        p_group_by: 'location',
        p_limit: 30,
        p_offset: 5,
      }),
    );
    expect(res.groups).toHaveLength(1);
    expect(res.meta).toEqual({ total: 1, has_more: false });
  });

  it('createAndPostMovement defaults movement_type to grade_change and propagates errors', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { success: true, movement_id: 77, movement_no: 'MV-77' },
      error: null,
    });

    const res = await globalStockRepository.createAndPostMovement({
      tenantId: 9,
      stockId: 12,
      quantity: 3,
      toLocationId: 4,
    });

    expect(rpcMock).toHaveBeenCalledWith('create_and_post_stock_movement', {
      p_tenant_id: 9,
      p_stock_id: 12,
      p_quantity: 3,
      p_to_location_id: 4,
      p_to_availability: null,
      p_to_grade_tag_id: null,
      p_movement_type: 'grade_change',
      p_notes: null,
    });
    expect(res.movement_no).toBe('MV-77');

    rpcMock.mockResolvedValueOnce({ data: null, error: new Error('insufficient qty') });
    await expect(
      globalStockRepository.createAndPostMovement({ tenantId: 9, stockId: 12, quantity: 999 }),
    ).rejects.toThrow('insufficient qty');
  });

  it('saveStockSplits upserts with the expected composite conflict target', async () => {
    const upsertMock = vi.fn().mockResolvedValueOnce({ error: null });
    fromMock.mockReturnValueOnce({ upsert: upsertMock });

    await globalStockRepository.saveStockSplits([
      {
        tenant_id: 9,
        shipment_item_id: 101,
        availability: 'sellable',
        location_id: 2,
        quantity: 5,
        is_usable: true,
      },
    ]);

    expect(fromMock).toHaveBeenCalledWith('global_stocks');
    expect(upsertMock).toHaveBeenCalledWith(
      expect.any(Array),
      { onConflict: 'shipment_item_id,availability,location_id' },
    );
  });

  it('getUnsoldStockDashboardSummary coerces missing fields to 0', async () => {
    rpcMock.mockResolvedValueOnce({ data: { available_qty: '10', total_value_bdt: '4500.5' }, error: null });
    const summary = await globalStockRepository.getUnsoldStockDashboardSummary(9);
    expect(summary).toEqual({
      available_qty: 10,
      held_qty: 0,
      unsellable_qty: 0,
      total_qty: 0,
      total_value_bdt: 4500.5,
    });
  });
});

describe('stockLocationRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('lists, upserts with defaults, sets default, and deletes locations', async () => {
    rpcMock
      .mockResolvedValueOnce({ data: null, error: null })
      .mockResolvedValueOnce({ data: { id: 4, code: 'BIN-1', name: 'Bin 1' }, error: null })
      .mockResolvedValueOnce({ data: { id: 4, is_default: true }, error: null })
      .mockResolvedValueOnce({ error: null });

    expect(await stockLocationRepository.listStockLocations(9, false)).toEqual([]);
    expect(rpcMock).toHaveBeenNthCalledWith(1, 'list_stock_locations', {
      p_tenant_id: 9,
      p_include_inactive: false,
    });

    const created = await stockLocationRepository.upsertStockLocation(9, {
      code: 'BIN-1',
      name: 'Bin 1',
      kind: 'bin',
      is_pickable: true,
      sort_order: 1,
      is_active: true,
    });
    expect(created.id).toBe(4);
    expect(rpcMock).toHaveBeenNthCalledWith(2, 'upsert_stock_location', {
      p_tenant_id: 9,
      p_code: 'BIN-1',
      p_name: 'Bin 1',
      p_kind: 'bin',
      p_parent_location_id: null,
      p_is_pickable: true,
      p_sort_order: 1,
      p_is_active: true,
      p_is_default: false,
      p_id: null,
    });

    const def = await stockLocationRepository.setDefaultStockLocation(4);
    expect(def.is_default).toBe(true);
    await stockLocationRepository.deleteStockLocation(4);
    expect(rpcMock).toHaveBeenNthCalledWith(4, 'delete_stock_location', { p_id: 4 });
  });
});

describe('stockMovementRepository (extended coverage)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('listMovements returns parsed data array or empty array', async () => {
    rpcMock.mockResolvedValueOnce({ data: { data: [{ id: 1, movement_no: 'MV-1' }] }, error: null });
    const rows = await stockMovementRepository.listMovements(9, 25, 10);
    expect(rpcMock).toHaveBeenCalledWith('list_stock_movements', {
      p_tenant_id: 9,
      p_limit: 25,
      p_offset: 10,
    });
    expect(rows).toHaveLength(1);
  });

  it('createMovement creates header then adds each line sequentially and propagates mid-loop error', async () => {
    rpcMock
      .mockResolvedValueOnce({ data: { movement: { id: 88, movement_no: 'MV-88' } }, error: null })
      .mockResolvedValueOnce({ error: null })
      .mockResolvedValueOnce({ error: new Error('line 2 invalid') });

    await expect(
      stockMovementRepository.createMovement({
        tenant_id: 9,
        movement_type: 'bin_transfer',
        notes: 'Shelf move',
        lines: [
          { stock_id: 1, quantity: 2, to_location_id: 5 },
          { stock_id: 2, quantity: 99, to_location_id: 5 },
        ],
      }),
    ).rejects.toThrow('line 2 invalid');

    expect(rpcMock).toHaveBeenNthCalledWith(1, 'create_stock_movement', {
      p_tenant_id: 9,
      p_movement_type: 'bin_transfer',
      p_notes: 'Shelf move',
      p_reference_type: null,
      p_reference_id: null,
    });
    expect(rpcMock).toHaveBeenCalledTimes(3);
  });

  it('postMovement returns RPC object or falls back to posted summary', async () => {
    rpcMock.mockResolvedValueOnce({ data: true, error: null });
    const fallback = await stockMovementRepository.postMovement(88);
    expect(fallback).toEqual({ movement_id: 88, is_posted: true });
  });

  it('getMovementDetail throws when RPC returns payload without movement', async () => {
    rpcMock.mockResolvedValueOnce({ data: {}, error: null });
    await expect(stockMovementRepository.getMovementDetail(9, 404)).rejects.toThrow(
      'movement not found',
    );
  });
});

describe('cargoCompanyRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('createCargoCompany trims/uppercases code and throws if RPC omits cargo_company', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { cargo_company: { id: 7, name: 'DHL Express', code: 'DHL', tenant_id: 9 } },
      error: null,
    });

    const created = await cargoCompanyRepository.createCargoCompany({
      tenant_id: 9,
      name: '  DHL Express ',
      code: ' dhl ',
      email: ' ops@dhl.test ',
      phone: '',
      address: null,
      notes: '  fast  ',
    });

    expect(rpcMock).toHaveBeenCalledWith('create_cargo_company_with_wallet', {
      p_tenant_id: 9,
      p_name: 'DHL Express',
      p_code: 'DHL',
      p_email: 'ops@dhl.test',
      p_phone: null,
      p_address: null,
      p_notes: 'fast',
    });
    expect(created.code).toBe('DHL');

    rpcMock.mockResolvedValueOnce({ data: {}, error: null });
    await expect(
      cargoCompanyRepository.createCargoCompany({
        tenant_id: 9,
        name: 'X',
        code: 'X',
      }),
    ).rejects.toThrow('Cargo company was not created.');
  });

  it('deleteCargoCompany blocks deleting default company or missing record', async () => {
    const makeLookup = (row: unknown) => ({
      select: vi.fn(() => ({
        eq: vi.fn(() => ({
          eq: vi.fn(() => ({
            maybeSingle: vi.fn().mockResolvedValueOnce({ data: row, error: null }),
          })),
        })),
      })),
    });

    fromMock.mockReturnValueOnce(makeLookup(null));
    await expect(cargoCompanyRepository.deleteCargoCompany(99, 9)).rejects.toThrow(
      'Cargo company not found.',
    );

    fromMock.mockReturnValueOnce(makeLookup({ id: 1, is_default: true, code: 'MAIN' }));
    await expect(cargoCompanyRepository.deleteCargoCompany(1, 9)).rejects.toThrow(
      'Cannot delete the default cargo company.',
    );

    fromMock.mockReturnValueOnce(makeLookup({ id: 2, is_default: false, code: 'default' }));
    await expect(cargoCompanyRepository.deleteCargoCompany(2, 9)).rejects.toThrow(
      'Cannot delete the default cargo company.',
    );
  });
});
