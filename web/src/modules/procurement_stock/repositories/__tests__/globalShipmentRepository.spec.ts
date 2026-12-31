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

import { globalShipmentRepository } from '../globalShipmentRepository';

const makeShipmentRow = (overrides: Record<string, unknown> = {}) => ({
  id: 10,
  tenant_id: 5,
  vendor_id: 2,
  cargo_company_id: 3,
  name: 'UK Air #10',
  type: 'international',
  status: 'draft',
  shipment_purchase_currency_id: 1,
  shipment_cost_currency_id: 2,
  cargo_invoice_total: 100,
  purchase_invoice_total: 500,
  received_weight: 25,
  received_date: null,
  stock_ready: false,
  created_at: '2026-01-01T00:00:00Z',
  updated_at: '2026-01-01T00:00:00Z',
  ...overrides,
});

describe('globalShipmentRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  describe('getShipmentOverviewDetails', () => {
    it('normalizes shipment dual-write fields, merges ap_fx, and defaults empty arrays', async () => {
      rpcMock.mockResolvedValueOnce({
        data: {
          shipment: makeShipmentRow({
            received_weight: 18.5,
            total_weight_kg: undefined,
            stock_ready: true,
            inventory_added: undefined,
          }),
          sections: null,
          items: [{ id: 101, shipment_id: 10, name: 'Jacket', ordered_quantity: 5 }],
          boxes: undefined,
          cost_entries: [],
          flow_stages: [],
          item_outcomes: [],
          outcome_vendor_credits: [],
          batch_code_list: null,
          batch_code_items: null,
          ap_fx: {
            product_conversion_rate: 155,
            cargo_conversion_rate: 150,
            cargo_rate: 12,
            transaction_rate: 154,
          },
        },
        error: null,
      });

      const overview = await globalShipmentRepository.getShipmentOverviewDetails(10);

      expect(rpcMock).toHaveBeenCalledWith('get_shipment_overview_details', {
        p_shipment_id: 10,
      });
      expect(overview.shipment.total_weight_kg).toBe(18.5);
      expect(overview.shipment.inventory_added).toBe(true);
      expect(overview.shipment.product_conversion_rate).toBe(155);
      expect(overview.shipment.cargo_rate).toBe(12);
      expect(overview.sections).toEqual([]);
      expect(overview.boxes).toEqual([]);
      expect(overview.items).toHaveLength(1);
    });

    it('throws when RPC returns an error or null data', async () => {
      rpcMock.mockResolvedValueOnce({ data: null, error: new Error('db down') });
      await expect(globalShipmentRepository.getShipmentOverviewDetails(10)).rejects.toThrow(
        'db down',
      );

      rpcMock.mockResolvedValueOnce({ data: null, error: null });
      await expect(globalShipmentRepository.getShipmentOverviewDetails(10)).rejects.toThrow(
        'Shipment not found',
      );
    });
  });

  describe('listInboundShipmentsWorkspace & listPaginated', () => {
    it('maps workspace parameters and returns normalized rows + reference lists', async () => {
      rpcMock.mockResolvedValueOnce({
        data: {
          data: [makeShipmentRow({ total_weight_kg: 40, received_weight: null })],
          meta: { page_size: 15, next_cursor: 9, has_more: true, archived_total: 4 },
          vendors: [{ id: 2, name: 'V1', code: 'V1', market_code: 'UK', tenant_id: 5, is_default: true }],
          cargo_companies: [{ id: 3, name: 'AirCargo', code: 'AIR', is_default: true }],
        },
        error: null,
      });

      const res = await globalShipmentRepository.listInboundShipmentsWorkspace(
        5,
        15,
        20,
        'UK',
        'in_transit',
        false,
        2,
        3,
        true,
      );

      expect(rpcMock).toHaveBeenCalledWith('list_inbound_shipments_workspace', {
        p_tenant_id: 5,
        p_page_size: 15,
        p_cursor: 20,
        p_search: 'UK',
        p_status: 'in_transit',
        p_is_archived: false,
        p_vendor_id: 2,
        p_cargo_company_id: 3,
        p_include_reference_data: true,
      });
      expect(res.data[0]?.received_weight).toBe(40);
      expect(res.meta).toEqual({
        pageSize: 15,
        nextCursor: 9,
        hasMore: true,
        archivedTotal: 4,
      });
      expect(res.vendors).toHaveLength(1);
      expect(res.cargoCompanies).toHaveLength(1);
    });

    it('maps listPaginated defaults and propagates RPC errors', async () => {
      rpcMock.mockResolvedValueOnce({
        data: { data: [], meta: { page_size: 20, next_cursor: null, has_more: false } },
        error: null,
      });

      const res = await globalShipmentRepository.listPaginated(5);
      expect(rpcMock).toHaveBeenCalledWith('list_global_shipments_paginated', {
        p_tenant_id: 5,
        p_page_size: 20,
        p_cursor: null,
        p_search: null,
        p_status: null,
        p_is_archived: false,
        p_vendor_id: null,
        p_cargo_company_id: null,
      });
      expect(res.data).toEqual([]);
      expect(res.meta.hasMore).toBe(false);

      rpcMock.mockResolvedValueOnce({ data: null, error: new Error('list failed') });
      await expect(globalShipmentRepository.listPaginated(5)).rejects.toThrow('list failed');
    });
  });

  describe('lifecycle RPCs (create, archive, unarchive, purge, lock, dates, return, tracking)', () => {
    it('createShipmentDraft trims name and forwards optional vendor/cargo ids', async () => {
      rpcMock.mockResolvedValueOnce({
        data: makeShipmentRow({ name: 'Spring Lot' }),
        error: null,
      });

      const created = await globalShipmentRepository.createShipmentDraft(5, {
        name: '  Spring Lot  ',
        type: 'international',
        vendor_id: 2,
      });

      expect(rpcMock).toHaveBeenCalledWith('create_shipment_draft', {
        p_tenant_id: 5,
        p_name: 'Spring Lot',
        p_type: 'international',
        p_vendor_id: 2,
        p_cargo_company_id: null,
      });
      expect(created.name).toBe('Spring Lot');
    });

    it('createShipment skips updateShipment when both currencies are null, updates when provided', async () => {
      rpcMock.mockResolvedValueOnce({ data: makeShipmentRow({ id: 21 }), error: null });
      const draftOnly = await globalShipmentRepository.createShipment(5, {
        name: 'Local Run',
        type: 'local',
        shipment_purchase_currency_id: null,
        shipment_cost_currency_id: null,
      });
      expect(draftOnly.id).toBe(21);
      expect(fromMock).not.toHaveBeenCalled();

      rpcMock.mockResolvedValueOnce({ data: makeShipmentRow({ id: 22 }), error: null });
      const singleMock = vi.fn().mockResolvedValueOnce({
        data: makeShipmentRow({ id: 22, shipment_purchase_currency_id: 1, shipment_cost_currency_id: 2 }),
        error: null,
      });
      const selectMock = vi.fn(() => ({ single: singleMock }));
      const eqMock = vi.fn(() => ({ select: selectMock }));
      const updateMock = vi.fn(() => ({ eq: eqMock }));
      fromMock.mockReturnValueOnce({ update: updateMock });

      const updated = await globalShipmentRepository.createShipment(5, {
        name: 'Intl Run',
        type: 'international',
        shipment_purchase_currency_id: 1,
        shipment_cost_currency_id: 2,
      });
      expect(updated.id).toBe(22);
      expect(updateMock).toHaveBeenCalledWith({
        shipment_purchase_currency_id: 1,
        shipment_cost_currency_id: 2,
      });
    });

    it('archive, unarchive, purge, lockShipmentCosts, and updateShipmentDates call expected RPCs', async () => {
      rpcMock
        .mockResolvedValueOnce({ data: makeShipmentRow({ is_archived: true }), error: null })
        .mockResolvedValueOnce({ data: makeShipmentRow({ is_archived: false }), error: null })
        .mockResolvedValueOnce({ error: null })
        .mockResolvedValueOnce({ data: makeShipmentRow({ costs_locked: true }), error: null })
        .mockResolvedValueOnce({ error: null });

      const archived = await globalShipmentRepository.archiveShipment(10);
      expect(archived.is_archived).toBe(true);
      expect(rpcMock).toHaveBeenNthCalledWith(1, 'archive_shipment', { p_id: 10 });

      const restored = await globalShipmentRepository.unarchiveShipment(10);
      expect(restored.is_archived).toBe(false);
      expect(rpcMock).toHaveBeenNthCalledWith(2, 'unarchive_shipment', { p_id: 10 });

      await globalShipmentRepository.purgeArchivedShipment(10);
      expect(rpcMock).toHaveBeenNthCalledWith(3, 'purge_archived_shipment', { p_id: 10 });

      const locked = await globalShipmentRepository.lockShipmentCosts(10);
      expect(locked.costs_locked).toBe(true);
      expect(rpcMock).toHaveBeenNthCalledWith(4, 'lock_global_shipment_costs', {
        p_shipment_id: 10,
      });

      await globalShipmentRepository.updateShipmentDates(5, 10, {
        flight_boarded_date: '2026-02-01',
        received_date: null,
        closed_at: null,
        bill_dates: [{ bill_id: 7, invoice_date: '2026-02-02' }],
      });
      expect(rpcMock).toHaveBeenNthCalledWith(5, 'update_shipment_report_dates', {
        p_tenant_id: 5,
        p_shipment_id: 10,
        p_flight_boarded_date: '2026-02-01',
        p_received_date: undefined,
        p_closed_at: undefined,
        p_bill_dates: [{ bill_id: 7, invoice_date: '2026-02-02' }],
      });
    });

    it('returnShipmentToVendor, generateTrackingToken, and revokeTrackingToken work and propagate errors', async () => {
      rpcMock
        .mockResolvedValueOnce({
          data: { shipment_id: 10, outcome: 'store_credit', return_processed: true },
          error: null,
        })
        .mockResolvedValueOnce({ data: 'tok-abc', error: null })
        .mockResolvedValueOnce({ error: null });

      const ret = await globalShipmentRepository.returnShipmentToVendor(
        10,
        [{ shipment_item_id: 101, quantity: 2 }],
        'store_credit',
      );
      expect(ret.return_processed).toBe(true);
      expect(rpcMock).toHaveBeenNthCalledWith(1, 'return_shipment_to_vendor', {
        p_shipment_id: 10,
        p_items_qty: [{ shipment_item_id: 101, quantity: 2 }],
        p_outcome: 'store_credit',
      });

      expect(await globalShipmentRepository.generateTrackingToken(10)).toBe('tok-abc');
      await globalShipmentRepository.revokeTrackingToken(10);
      expect(rpcMock).toHaveBeenNthCalledWith(3, 'revoke_shipment_tracking_token', {
        p_shipment_id: 10,
      });
    });
  });

  describe('receiving, outcomes & stock posting', () => {
    it('finalizeShipment delegates to post_shipment_outcome_stock and sets wallet_posted=false', async () => {
      rpcMock.mockResolvedValueOnce({
        data: {
          shipment_id: 10,
          items_stamped: 3,
          stock_rows_posted: 3,
          stock_ready: true,
          movement_id: 99,
        },
        error: null,
      });

      const res = await globalShipmentRepository.finalizeShipment(10, [
        { shipment_item_id: 101, quantity: 5, location_id: 7 },
        { shipment_item_id: 102, quantity: 2 },
      ]);

      expect(rpcMock).toHaveBeenCalledWith('post_shipment_outcome_stock', {
        p_shipment_id: 10,
        p_stock_rows: [
          { shipment_item_id: 101, location_id: 7 },
          { shipment_item_id: 102, location_id: null },
        ],
      });
      expect(res).toEqual({
        shipment_id: 10,
        items_stamped: 3,
        stock_rows_posted: 3,
        stock_ready: true,
        wallet_posted: false,
        movement_id: 99,
      });
    });

    it('sumOutcomeOnHandByShipmentItemIds short-circuits on empty input and aggregates quantities', async () => {
      expect(await globalShipmentRepository.sumOutcomeOnHandByShipmentItemIds([])).toEqual({
        byOutcomeId: {},
        byShipmentItemId: {},
      });
      expect(fromMock).not.toHaveBeenCalled();

      const inMock = vi.fn().mockResolvedValueOnce({
        data: [
          { shipment_item_id: 101, outcome_id: 1, quantity: 4 },
          { shipment_item_id: 101, outcome_id: 1, quantity: 3 },
          { shipment_item_id: 101, outcome_id: 2, quantity: 2 },
          { shipment_item_id: 102, outcome_id: null, quantity: 5 },
        ],
        error: null,
      });
      const selectMock = vi.fn(() => ({ in: inMock }));
      fromMock.mockReturnValueOnce({ select: selectMock });

      const snap = await globalShipmentRepository.sumOutcomeOnHandByShipmentItemIds([101, 102]);
      expect(snap).toEqual({
        byOutcomeId: { 1: 7, 2: 2 },
        byShipmentItemId: { 101: 9, 102: 5 },
      });
    });

    it('updateShipmentItemOutcome restamps on-hand only when cost/qty/kind changes and not disabled', async () => {
      const makeUpdateChain = (updatedRow: Record<string, unknown>) => ({
        update: vi.fn(() => ({
          eq: vi.fn(() => ({
            select: vi.fn(() => ({
              single: vi.fn().mockResolvedValueOnce({ data: updatedRow, error: null }),
            })),
          })),
        })),
      });

      // Triggers restamp when quantity changes and shipmentId provided
      fromMock.mockReturnValueOnce(makeUpdateChain({ id: 55, quantity: 8 }));
      rpcMock.mockResolvedValueOnce({ error: null });
      await globalShipmentRepository.updateShipmentItemOutcome(
        55,
        { quantity: 8 },
        { shipmentId: 10 },
      );
      expect(rpcMock).toHaveBeenCalledWith('restamp_global_shipment_on_hand', {
        p_shipment_id: 10,
        p_outcome_id: 55,
      });

      // Skips restamp when only description changes
      rpcMock.mockClear();
      fromMock.mockReturnValueOnce(makeUpdateChain({ id: 55, description: 'note' }));
      await globalShipmentRepository.updateShipmentItemOutcome(
        55,
        { description: 'note' },
        { shipmentId: 10 },
      );
      expect(rpcMock).not.toHaveBeenCalled();

      // Skips restamp when restampOnHand is explicitly false
      fromMock.mockReturnValueOnce(makeUpdateChain({ id: 55, quantity: 9 }));
      await globalShipmentRepository.updateShipmentItemOutcome(
        55,
        { quantity: 9 },
        { shipmentId: 10, restampOnHand: false },
      );
      expect(rpcMock).not.toHaveBeenCalled();
    });

    it('ensureReceivedGeneralOutcomes inserts only missing general outcomes', async () => {
      // First query: listShipmentItemOutcomes
      fromMock.mockReturnValueOnce({
        select: vi.fn(() => ({
          in: vi.fn(() => ({
            order: vi.fn().mockResolvedValueOnce({
              data: [{ id: 1, shipment_item_id: 101, reason: 'general' }],
              error: null,
            }),
          })),
        })),
      });

      // Second query: createShipmentItemOutcomesBulk
      const insertMock = vi.fn(() => ({
        select: vi.fn().mockResolvedValueOnce({
          data: [{ id: 2, shipment_item_id: 102, reason: 'general', quantity: 4 }],
          error: null,
        }),
      }));
      fromMock.mockReturnValueOnce({ insert: insertMock });

      const inserted = await globalShipmentRepository.ensureReceivedGeneralOutcomes(5, [
        { id: 101, ordered_quantity: 10, purchase_price: 12, landed_cost_bdt: 2000 },
        { id: 102, ordered_quantity: 4, purchase_price: 8, landed_cost_bdt: 1500 },
      ]);

      expect(insertMock).toHaveBeenCalledWith([
        {
          tenant_id: 5,
          shipment_item_id: 102,
          quantity: 4,
          kind: 'sellable',
          reason: 'general',
          purchase_price: 8,
          cost: 1500,
        },
      ]);
      expect(inserted).toHaveLength(1);
    });

    it('bulk helpers short-circuit on empty arrays without hitting RPC', async () => {
      expect(await globalShipmentRepository.createShipmentItemsBulk(10, [])).toEqual([]);
      expect(await globalShipmentRepository.updateShipmentItemsBulk(10, [])).toEqual([]);
      expect(await globalShipmentRepository.deleteShipmentItemsBulk(10, [])).toBe(0);
      expect(await globalShipmentRepository.listShipmentItemsBatch([])).toEqual({});
      expect(rpcMock).not.toHaveBeenCalled();
      expect(fromMock).not.toHaveBeenCalled();
    });
  });
});
