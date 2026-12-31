import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  supabaseFromMock,
  shipmentRepoMock,
  stockRepoMock,
  locationRepoMock,
  cargoRepoMock,
  invalidateCostingCacheMock,
} = vi.hoisted(() => ({
  supabaseFromMock: vi.fn(),
  shipmentRepoMock: {
    listInboundShipmentsWorkspace: vi.fn(),
    listPaginated: vi.fn(),
    getShipmentOverviewDetails: vi.fn(),
    createShipmentDraft: vi.fn(),
    updateShipment: vi.fn(),
    archiveShipment: vi.fn(),
    unarchiveShipment: vi.fn(),
    purgeArchivedShipment: vi.fn(),
    deleteShipment: vi.fn(),
    checkShipmentStockReferences: vi.fn(),
    checkShipmentInvoiceReferences: vi.fn(),
    updateShipmentItem: vi.fn(),
    updateShipmentItemsOrder: vi.fn(),
    postShipmentOutcomeStock: vi.fn(),
    generateTrackingToken: vi.fn(),
    revokeTrackingToken: vi.fn(),
  },
  stockRepoMock: {
    listPaginated: vi.fn(),
  },
  locationRepoMock: {
    listStockLocations: vi.fn(),
    upsertStockLocation: vi.fn(),
    setDefaultStockLocation: vi.fn(),
    deleteStockLocation: vi.fn(),
  },
  cargoRepoMock: {
    listCargoCompanies: vi.fn(),
    createCargoCompany: vi.fn(),
    updateCargoCompany: vi.fn(),
    deleteCargoCompany: vi.fn(),
  },
  invalidateCostingCacheMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    from: supabaseFromMock,
    rpc: vi.fn(),
  },
}));

vi.mock('../../repositories/globalShipmentRepository', () => ({
  globalShipmentRepository: shipmentRepoMock,
  mergeShipmentApFxSnapshot: (s: unknown) => s,
}));

vi.mock('../../repositories/globalStockRepository', () => ({
  globalStockRepository: stockRepoMock,
}));

vi.mock('../../repositories/stockLocationRepository', () => ({
  stockLocationRepository: locationRepoMock,
}));

vi.mock('../../repositories/cargoCompanyRepository', () => ({
  cargoCompanyRepository: cargoRepoMock,
}));

vi.mock(
  'src/modules/procurement_stock/submodules/global_stock/composables/useShipmentItemsCostingCache',
  () => ({
    invalidateSharedShipmentItemsCostingCache: invalidateCostingCacheMock,
    seedSharedShipmentItemsCostingCache: vi.fn(),
  }),
);

vi.mock('../../repositories/shipmentMoneyKernelRepository', () => ({
  fetchShipmentMoneyKernelBundle: vi.fn().mockResolvedValue({
    costEntries: [],
    apBills: [],
    apFx: null,
    apIssueParties: null,
  }),
  parseShipmentApBillRows: vi.fn(() => []),
  syncShipmentApBills: vi.fn().mockResolvedValue(undefined),
}));

import { useGlobalShipmentStore } from '../globalShipmentStore';
import { useGlobalStockStore } from '../globalStockStore';
import { useStockLocationStore } from '../stockLocationStore';
import { useCargoCompanyStore } from '../cargoCompanyStore';
import { useVendorStore } from 'src/modules/people/submodules/vendor/stores/vendorStore';
import type { GlobalShipment, GlobalShipmentItem } from '../../repositories/globalShipmentRepository';

const makeShipment = (id: number, overrides: Partial<GlobalShipment> = {}): GlobalShipment => ({
  id,
  tenant_id: 10,
  vendor_id: 1,
  cargo_company_id: 2,
  name: `Shipment #${id}`,
  type: 'international',
  status: 'draft',
  shipment_purchase_currency_id: 1,
  shipment_cost_currency_id: 2,
  cargo_invoice_total: null,
  purchase_invoice_total: null,
  received_weight: null,
  received_date: null,
  stock_ready: false,
  created_at: '2026-01-01T00:00:00Z',
  updated_at: '2026-01-01T00:00:00Z',
  ...overrides,
});

const makeItem = (id: number, shipmentId: number, sortOrder = 1): GlobalShipmentItem => ({
  id,
  shipment_id: shipmentId,
  product_id: 100 + id,
  vendor_id: 1,
  name: `Item ${id}`,
  ordered_quantity: 5,
  image_url: null,
  add_method: 'manual',
  purchase_price: 10,
  product_weight: 0.2,
  package_weight: 0.25,
  barcode: null,
  product_code: `P-${id}`,
  source_child_tenant_id: null,
  source_type: null,
  source_id: null,
  sort_order: sortOrder,
  created_at: '2026-01-01T00:00:00Z',
  updated_at: '2026-01-01T00:00:00Z',
});

describe('useGlobalShipmentStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('fetchShipments seeds vendor & cargo stores in workspace mode and supports append', async () => {
    const store = useGlobalShipmentStore();
    const vendorStore = useVendorStore();
    const cargoStore = useCargoCompanyStore();

    shipmentRepoMock.listInboundShipmentsWorkspace.mockResolvedValueOnce({
      data: [makeShipment(1)],
      meta: { pageSize: 10, nextCursor: 1, hasMore: true, archivedTotal: 3 },
      vendors: [{ id: 1, name: 'V1', code: 'V1', market_code: 'UK', tenant_id: 10, is_default: true }],
      cargoCompanies: [{ id: 2, name: 'Air', code: 'AIR', is_default: true }],
    });

    await store.fetchShipments(10);
    expect(store.rows.map((r) => r.id)).toEqual([1]);
    expect(store.archivedTotal).toBe(3);
    expect(vendorStore.items).toHaveLength(1);
    expect(cargoStore.items).toHaveLength(1);

    shipmentRepoMock.listInboundShipmentsWorkspace.mockResolvedValueOnce({
      data: [makeShipment(2)],
      meta: { pageSize: 10, nextCursor: null, hasMore: false },
      vendors: [],
      cargoCompanies: [],
    });

    await store.fetchShipments(10, { append: true });
    expect(store.rows.map((r) => r.id)).toEqual([1, 2]);
    expect(store.hasMore).toBe(false);
  });

  it('archive, unarchive, and purgeArchivedShipment maintain active/archived lists and counters', async () => {
    const store = useGlobalShipmentStore();
    const s1 = makeShipment(1);
    store.rows = [s1];
    store.currentShipment = s1;

    shipmentRepoMock.archiveShipment.mockResolvedValueOnce({ ...s1, is_archived: true });
    await store.archiveShipment(1);
    expect(store.rows).toHaveLength(0);
    expect(store.archivedRows).toHaveLength(1);
    expect(store.archivedTotal).toBe(1);
    expect(store.currentShipment?.is_archived).toBe(true);

    shipmentRepoMock.unarchiveShipment.mockResolvedValueOnce({ ...s1, is_archived: false });
    await store.unarchiveShipment(1);
    expect(store.rows).toHaveLength(1);
    expect(store.archivedRows).toHaveLength(0);
    expect(store.archivedTotal).toBe(0);

    store.archivedRows = [{ ...s1, is_archived: true }];
    store.archivedTotal = 1;
    shipmentRepoMock.purgeArchivedShipment.mockResolvedValueOnce(undefined);
    await store.purgeArchivedShipment(1);
    expect(store.rows).toHaveLength(0);
    expect(store.archivedRows).toHaveLength(0);
    expect(store.currentShipment).toBeNull();
  });

  it('deleteShipment refuses when shipment is referenced in warehouse stock', async () => {
    const store = useGlobalShipmentStore();
    store.rows = [makeShipment(1)];
    shipmentRepoMock.checkShipmentStockReferences.mockResolvedValueOnce(true);

    await expect(store.deleteShipment(1)).rejects.toThrow('referenced in Warehouse Stock');
    expect(shipmentRepoMock.deleteShipment).not.toHaveBeenCalled();
    expect(store.rows).toHaveLength(1);
  });

  it('updateShipmentItem applies optimistic patch and rolls back on RPC failure', async () => {
    const store = useGlobalShipmentStore();
    store.currentShipment = makeShipment(10);
    store.currentShipmentItems = [makeItem(101, 10, 1)];

    let rejectRpc!: (err: Error) => void;
    shipmentRepoMock.updateShipmentItem.mockReturnValueOnce(
      new Promise((_res, rej) => {
        rejectRpc = rej;
      }),
    );

    const pending = store.updateShipmentItem(101, { ordered_quantity: 25 });
    // Optimistically updated immediately
    expect(store.currentShipmentItems[0]?.ordered_quantity).toBe(25);

    rejectRpc(new Error('constraint failed'));
    await expect(pending).rejects.toThrow('constraint failed');
    // Rolled back
    expect(store.currentShipmentItems[0]?.ordered_quantity).toBe(5);
    expect(store.error).toBe('constraint failed');
  });

  it('reorderShipmentItems rolls back order on RPC error', async () => {
    const store = useGlobalShipmentStore();
    store.currentShipment = makeShipment(10);
    store.currentShipmentItems = [makeItem(1, 10, 1), makeItem(2, 10, 2)];

    shipmentRepoMock.updateShipmentItemsOrder.mockRejectedValueOnce(new Error('reorder failed'));

    await expect(
      store.reorderShipmentItems(10, [
        { id: 2, sort_order: 1 },
        { id: 1, sort_order: 2 },
      ]),
    ).rejects.toThrow('reorder failed');

    expect(store.currentShipmentItems.map((i) => i.id)).toEqual([1, 2]);
  });

  it('finalizeShipment validates stamp counts and transitions currentShipment to received', async () => {
    const store = useGlobalShipmentStore();
    store.currentShipment = makeShipment(10, { status: 'in_transit' });

    shipmentRepoMock.postShipmentOutcomeStock.mockResolvedValueOnce({
      shipment_id: 10,
      items_stamped: undefined,
      stock_rows_posted: 1,
      stock_ready: true,
    });
    await expect(
      store.finalizeShipment(10, [{ shipment_item_id: 101, quantity: 5 }]),
    ).rejects.toThrow('missing stamp counts');

    shipmentRepoMock.postShipmentOutcomeStock.mockResolvedValueOnce({
      shipment_id: 10,
      items_stamped: 2,
      stock_rows_posted: 2,
      stock_ready: true,
      movement_id: 50,
    });
    shipmentRepoMock.getShipmentOverviewDetails.mockResolvedValueOnce({
      shipment: makeShipment(10, { status: 'received', stock_ready: true }),
      sections: [],
      items: [],
      boxes: [],
      cost_entries: [],
      flow_stages: [],
      item_outcomes: [],
      outcome_vendor_credits: [],
      batch_code_list: null,
      batch_code_items: [],
      ap_fx: null,
    });

    const result = await store.finalizeShipment(10, [{ shipment_item_id: 101, quantity: 5 }]);
    expect(result.stock_ready).toBe(true);
    expect(result.wallet_posted).toBe(false);
    expect(store.currentShipment?.status).toBe('received');
  });

  it('rollbackShipmentToDraft blocks when invoices reference stock, otherwise deletes stocks and resets to draft', async () => {
    const store = useGlobalShipmentStore();
    store.currentShipment = makeShipment(10, { status: 'received', stock_ready: true });
    store.currentShipmentItems = [makeItem(101, 10)];

    shipmentRepoMock.checkShipmentInvoiceReferences.mockResolvedValueOnce(['INV-001', 'INV-002']);
    await expect(store.rollbackShipmentToDraft(10)).rejects.toThrow('INV-001, INV-002');
    expect(supabaseFromMock).not.toHaveBeenCalled();

    shipmentRepoMock.checkShipmentInvoiceReferences.mockResolvedValueOnce([]);
    const inMock = vi.fn().mockResolvedValueOnce({ error: null });
    const deleteMock = vi.fn(() => ({ in: inMock }));
    supabaseFromMock.mockReturnValueOnce({ delete: deleteMock });
    shipmentRepoMock.updateShipment.mockResolvedValueOnce(
      makeShipment(10, { status: 'draft', stock_ready: false }),
    );
    shipmentRepoMock.getShipmentOverviewDetails.mockResolvedValueOnce({
      shipment: makeShipment(10, { status: 'draft', stock_ready: false }),
      sections: [],
      items: [makeItem(101, 10)],
      boxes: [],
      cost_entries: [],
      flow_stages: [],
      item_outcomes: [],
      outcome_vendor_credits: [],
      batch_code_list: null,
      batch_code_items: [],
      ap_fx: null,
    });

    await store.rollbackShipmentToDraft(10);
    expect(supabaseFromMock).toHaveBeenCalledWith('global_stocks');
    expect(inMock).toHaveBeenCalledWith('shipment_item_id', [101]);
    expect(store.currentShipment?.status).toBe('draft');
  });

  it('generateTrackingToken and revokeTrackingToken sync both currentShipment and rows', async () => {
    const store = useGlobalShipmentStore();
    const s = makeShipment(10);
    store.currentShipment = s;
    store.rows = [s];

    shipmentRepoMock.generateTrackingToken.mockResolvedValueOnce('tok-999');
    expect(await store.generateTrackingToken(10)).toBe('tok-999');
    expect(store.currentShipment?.public_tracking_token).toBe('tok-999');
    expect(store.rows[0]?.public_tracking_token).toBe('tok-999');

    shipmentRepoMock.revokeTrackingToken.mockResolvedValueOnce(undefined);
    await store.revokeTrackingToken(10);
    expect(store.currentShipment?.public_tracking_token).toBeNull();
    expect(store.rows[0]?.public_tracking_token).toBeNull();
  });
});

describe('useGlobalStockStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('fetches, appends, persists filters, and captures errors', async () => {
    const store = useGlobalStockStore();
    stockRepoMock.listPaginated.mockResolvedValueOnce({
      data: [{ id: 1, item_name: 'Tee', quantity: 5 }],
      meta: { total: 2, page: 1, pageSize: 1, totalPages: 2 },
    });

    await store.fetchStocks(10, { search: 'Tee', locationId: 4, availability: 'sellable' });
    expect(store.rows).toHaveLength(1);
    expect(store.search).toBe('Tee');
    expect(store.locationFilter).toBe(4);
    expect(store.availabilityFilter).toBe('sellable');

    stockRepoMock.listPaginated.mockResolvedValueOnce({
      data: [{ id: 2, item_name: 'Tee L', quantity: 3 }],
      meta: { total: 2, page: 2, pageSize: 1, totalPages: 2 },
    });
    await store.fetchStocks(10, { page: 2, append: true });
    expect(store.rows.map((r) => r.id)).toEqual([1, 2]);

    stockRepoMock.listPaginated.mockRejectedValueOnce(new Error('stock fetch failed'));
    await store.fetchStocks(10);
    expect(store.error).toBe('stock fetch failed');
    expect(store.loading).toBe(false);
  });

  it('persists shipmentIdFilter across paginated fetchStocks calls', async () => {
    const store = useGlobalStockStore();
    stockRepoMock.listPaginated
      .mockResolvedValueOnce({
        data: [{ id: 1, item_name: 'Lot A', quantity: 2 }],
        meta: { total: 2, page: 1, pageSize: 1, totalPages: 2 },
      })
      .mockResolvedValueOnce({
        data: [{ id: 2, item_name: 'Lot B', quantity: 3 }],
        meta: { total: 2, page: 2, pageSize: 1, totalPages: 2 },
      });

    await store.fetchStocks(10, { shipmentId: 42 });
    expect(store.shipmentIdFilter).toBe(42);

    await store.fetchStocks(10, { page: 2, append: true });
    expect(stockRepoMock.listPaginated).toHaveBeenLastCalledWith(
      10,
      2,
      1,
      undefined,
      null,
      null,
      null,
      true,
      null,
      null,
      42,
    );
  });
});

describe('useStockLocationStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('sorts locations by sort_order then code, and re-syncs after upsert/delete', async () => {
    const store = useStockLocationStore();
    locationRepoMock.listStockLocations.mockResolvedValueOnce([
      { id: 2, tenant_id: 10, code: 'BIN-B', name: 'Bin B', kind: 'bin', sort_order: 2, is_default: false, is_pickable: true, is_active: true, parent_location_id: null },
      { id: 1, tenant_id: 10, code: 'BIN-A', name: 'Bin A', kind: 'bin', sort_order: 2, is_default: true, is_pickable: true, is_active: true, parent_location_id: null },
      { id: 3, tenant_id: 10, code: 'WH-1', name: 'WH 1', kind: 'warehouse', sort_order: 1, is_default: false, is_pickable: false, is_active: true, parent_location_id: null },
    ]);

    await store.fetchLocations(10);
    expect(store.items.map((i) => i.code)).toEqual(['WH-1', 'BIN-A', 'BIN-B']);

    locationRepoMock.upsertStockLocation.mockResolvedValueOnce({ id: 4, code: 'BIN-C' });
    locationRepoMock.listStockLocations.mockResolvedValueOnce([
      { id: 4, tenant_id: 10, code: 'BIN-C', name: 'Bin C', kind: 'bin', sort_order: 1, is_default: true, is_pickable: true, is_active: true, parent_location_id: null },
    ]);
    await store.upsertLocation(10, {
      code: 'BIN-C',
      name: 'Bin C',
      kind: 'bin',
      is_pickable: true,
      sort_order: 1,
      is_active: true,
    });
    expect(store.items.map((i) => i.id)).toEqual([4]);

    locationRepoMock.deleteStockLocation.mockResolvedValueOnce(undefined);
    locationRepoMock.listStockLocations.mockResolvedValueOnce([]);
    await store.deleteLocation(10, 4);
    expect(store.items).toEqual([]);
  });
});

describe('useCargoCompanyStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('caches per tenant, invalidates on tenant switch, upgrades cache when includeInactive=true, and supports CRUD', async () => {
    const store = useCargoCompanyStore();

    store.seedFromListReference(10, [
      { id: 2, name: 'Beta', code: 'BETA', is_default: false },
      { id: 1, name: 'Alpha', code: 'ALP', is_default: true },
    ]);
    expect(store.items.map((c) => c.id)).toEqual([1, 2]);
    expect(store.defaultCompany?.id).toBe(1);
    expect(store.selectOptions).toEqual([
      { label: 'Alpha (ALP)', value: 1 },
      { label: 'Beta (BETA)', value: 2 },
    ]);

    // Active-only cache hit skips RPC
    await store.fetchCompanies(10, false);
    expect(cargoRepoMock.listCargoCompanies).not.toHaveBeenCalled();

    // Upgrading to includeInactive=true triggers fetch
    cargoRepoMock.listCargoCompanies.mockResolvedValueOnce([
      { id: 1, tenant_id: 10, name: 'Alpha', code: 'ALP', is_default: true, is_active: true },
      { id: 3, tenant_id: 10, name: 'Old', code: 'OLD', is_default: false, is_active: false },
    ]);
    await store.fetchCompanies(10, true);
    expect(cargoRepoMock.listCargoCompanies).toHaveBeenCalledTimes(1);
    expect(store.activeItems.map((c) => c.id)).toEqual([1]);

    // Tenant switch clears and refetches
    cargoRepoMock.listCargoCompanies.mockResolvedValueOnce([
      { id: 9, tenant_id: 20, name: 'Other', code: 'OTH', is_default: true, is_active: true },
    ]);
    await store.fetchCompanies(20, false);
    expect(store.cachedParentTenantId).toBe(20);
    expect(store.items.map((c) => c.id)).toEqual([9]);

    // Create & delete
    cargoRepoMock.createCargoCompany.mockResolvedValueOnce({
      id: 10,
      tenant_id: 20,
      name: 'FastAir',
      code: 'FAST',
      is_default: false,
      is_active: true,
    });
    await store.createCompany({ tenant_id: 20, name: 'FastAir', code: 'FAST' });
    expect(store.items.map((c) => c.id)).toEqual([9, 10]);

    cargoRepoMock.deleteCargoCompany.mockResolvedValueOnce(undefined);
    await store.deleteCompany(10, 20);
    expect(store.items.map((c) => c.id)).toEqual([9]);
  });
});
