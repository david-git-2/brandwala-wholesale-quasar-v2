import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, staffSetCatalogOrderedQtyMock, markPbcReadyForShipmentMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  staffSetCatalogOrderedQtyMock: vi.fn(),
  markPbcReadyForShipmentMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
  },
}));

vi.mock('src/modules/shop_order/repositories/shopOrderRepository', () => ({
  shopOrderRepository: {
    staffSetCatalogOrderedQty: staffSetCatalogOrderedQtyMock,
  },
}));

vi.mock(
  'src/modules/shop_order/submodules/product_based_costing/repositories/productBasedCostingRepository',
  () => ({
    productBasedCostingRepository: {
      markPbcReadyForShipment: markPbcReadyForShipmentMock,
    },
  }),
);

import {
  procurementDemandRepository,
  getItemNeedQuantity,
  getItemPlacedQuantity,
  getItemDeliveredQuantity,
  getItemRemainingQuantity,
  getItemRemainingToDeliver,
  type ProcurementDemandItem,
} from '../procurementDemandRepository';

describe('procurementDemandRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('listProcurementDemandBuyDocuments trims blank document_name and coerces counts', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        meta: { tenant_id: 7, document_count: 1, has_more: false },
        documents: [
          {
            document_type: 'shop_order',
            document_id: 10,
            document_name: '   ',
            document_status: 'procuring',
            vendor: null,
            line_count: undefined,
            under_ordered_line_count: undefined,
            has_under_ordered_lines: 1,
          },
        ],
      },
      error: null,
    });

    const res = await procurementDemandRepository.listProcurementDemandBuyDocuments({
      tenantId: 7,
      search: 'SO-1',
    });

    expect(rpcMock).toHaveBeenCalledWith('list_procurement_demand_buy_documents', {
      p_tenant_id: 7,
      p_search: 'SO-1',
      p_child_tenant_id: null,
      p_limit: 50,
      p_offset: 0,
    });
    expect(res.documents[0]).toMatchObject({
      document_name: null,
      line_count: 0,
      under_ordered_line_count: 0,
      has_under_ordered_lines: true,
    });
  });

  it('listProcurementDemandGroupItems parses numeric cursor and rejects invalid cursor', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        items: [{ source_type: 'shop_order_item', source_id: 33, quantity: 4 }],
        meta: {
          document_type: 'shop_order',
          document_id: 10,
          limit: 20,
          has_more: true,
          next_cursor: { source_id: '33' },
        },
      },
      error: null,
    });

    const res1 = await procurementDemandRepository.listProcurementDemandGroupItems({
      tenantId: 7,
      documentType: 'shop_order',
      documentId: 10,
      limit: 20,
      cursor: { source_id: 12 },
    });
    expect(rpcMock).toHaveBeenCalledWith('list_procurement_demand_group_items', {
      p_tenant_id: 7,
      p_document_type: 'shop_order',
      p_document_id: 10,
      p_search: null,
      p_limit: 20,
      p_cursor_source_id: 12,
    });
    expect(res1.meta.next_cursor).toEqual({ source_id: 33 });

    rpcMock.mockResolvedValueOnce({
      data: {
        items: [],
        meta: { has_more: false, next_cursor: { source_id: 'not-a-number' } },
      },
      error: null,
    });
    const res2 = await procurementDemandRepository.listProcurementDemandGroupItems({
      tenantId: 7,
      documentType: 'shop_order',
      documentId: 10,
    });
    expect(res2.meta.next_cursor).toBeNull();
  });

  it('upsertPreorderDemand and bulkUpsertPreorderDemandVendorPlacements map params cleanly', async () => {
    rpcMock
      .mockResolvedValueOnce({ data: { id: 5, placed_quantity: 8 }, error: null })
      .mockResolvedValueOnce({ data: { updated_count: '3' }, error: null });

    const row = await procurementDemandRepository.upsertPreorderDemand({
      tenantId: 7,
      sourceType: 'shop_order_item',
      sourceId: 33,
      placedQuantity: 8,
      stockPicks: [{ global_stock_id: 100, quantity: 4 }],
    });
    expect(row.id).toBe(5);
    expect(rpcMock).toHaveBeenNthCalledWith(1, 'upsert_preorder_demand', {
      p_tenant_id: 7,
      p_source_type: 'shop_order_item',
      p_source_id: 33,
      p_vendor_id: null,
      p_placed_quantity: 8,
      p_vendor_placements: null,
      p_stock_picks: [{ global_stock_id: 100, quantity: 4 }],
      p_notes: null,
    });

    const bulk = await procurementDemandRepository.bulkUpsertPreorderDemandVendorPlacements({
      tenantId: 7,
      lines: [
        {
          source_type: 'shop_order_item',
          source_id: 33,
          vendor_placements: [{ vendor_code: 'V1', quantity: 5, unit_price: 10 }],
        },
      ],
    });
    expect(bulk.updated_count).toBe(3);
  });

  it('closePreorderDemandDocument throws when success=false even with null RPC error', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { success: false, error: 'Unallocated lines remain' },
      error: null,
    });

    await expect(
      procurementDemandRepository.closePreorderDemandDocument({
        tenantId: 7,
        documentType: 'shop_order',
        documentId: 10,
        closeAction: 'take',
      }),
    ).rejects.toThrow('Unallocated lines remain');

    rpcMock.mockResolvedValueOnce({
      data: { success: true, invoice_id: 501, invoice_no: 'INV-501' },
      error: null,
    });
    const ok = await procurementDemandRepository.closePreorderDemandDocument({
      tenantId: 7,
      documentType: 'shop_order',
      documentId: 10,
      closeAction: 'take',
    });
    expect(ok.invoice_no).toBe('INV-501');
  });

  it('markDemandGroupReadyForShipment dispatches to the correct repository by document_type', async () => {
    await procurementDemandRepository.markDemandGroupReadyForShipment({
      document_type: 'shop_order',
      document_id: 41,
      document_status: 'procuring',
      vendor: null,
      item_count: 2,
      unallocated_item_count: 0,
    });
    expect(staffSetCatalogOrderedQtyMock).toHaveBeenCalledWith(41, []);
    expect(markPbcReadyForShipmentMock).not.toHaveBeenCalled();

    await procurementDemandRepository.markDemandGroupReadyForShipment({
      document_type: 'pbc_costing_file',
      document_id: 82,
      document_status: 'procuring',
      vendor: null,
      item_count: 1,
      unallocated_item_count: 0,
    });
    expect(markPbcReadyForShipmentMock).toHaveBeenCalledWith(82);
  });

  it('quantity helper functions compute fallbacks and clamp negative remaining-to-deliver to 0', () => {
    const base: ProcurementDemandItem = {
      source_type: 'shop_order_item',
      source_id: 1,
      product_id: 10,
      name: 'Shirt',
      image_url: null,
      barcode: null,
      product_code: 'SH-1',
      quantity: 10,
    };

    expect(getItemNeedQuantity(base)).toBe(10);
    expect(getItemPlacedQuantity(base)).toBe(0);
    expect(getItemDeliveredQuantity(base)).toBe(0);
    expect(getItemRemainingQuantity(base)).toBe(10);
    expect(getItemRemainingToDeliver(base)).toBe(10);

    const overDelivered: ProcurementDemandItem = {
      ...base,
      need_quantity: 6,
      placed_quantity: 4,
      delivered_quantity: 9,
    };
    expect(getItemNeedQuantity(overDelivered)).toBe(6);
    expect(getItemRemainingQuantity(overDelivered)).toBe(2);
    expect(getItemRemainingToDeliver(overDelivered)).toBe(0);
  });
});
