import { ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  invalidateQueriesMock,
  setQueryDataMock,
  removeQueriesMock,
  demandRepoMock,
  shipmentRepoMock,
} = vi.hoisted(() => ({
  invalidateQueriesMock: vi.fn(),
  setQueryDataMock: vi.fn(),
  removeQueriesMock: vi.fn(),
  demandRepoMock: {
    upsertPreorderDemand: vi.fn(),
    bulkUpsertPreorderDemandVendorPlacements: vi.fn(),
    fillPreorderDemandPlacedQuantitiesForDocument: vi.fn(),
    fillPreorderDemandOldestStockForDocument: vi.fn(),
    setPreorderDemandVendorForDocument: vi.fn(),
  },
  shipmentRepoMock: {
    deleteShipmentItemsBulk: vi.fn(),
    updateShipment: vi.fn(),
    archiveShipment: vi.fn(),
    unarchiveShipment: vi.fn(),
    purgeArchivedShipment: vi.fn(),
  },
}));

vi.mock('@tanstack/vue-query', () => ({
  useQueryClient: () => ({
    invalidateQueries: invalidateQueriesMock,
    setQueryData: setQueryDataMock,
    removeQueries: removeQueriesMock,
  }),
  useMutation: (config: { mutationFn: (...args: any[]) => Promise<any>; onSuccess?: (...args: any[]) => void }) => ({
    mutateAsync: async (variables: any) => {
      const result = await config.mutationFn(variables);
      config.onSuccess?.(result, variables);
      return result;
    },
  }),
}));

vi.mock('../../repositories/procurementDemandRepository', () => ({
  procurementDemandRepository: demandRepoMock,
}));

vi.mock('../../repositories/globalShipmentRepository', () => ({
  globalShipmentRepository: shipmentRepoMock,
}));

import {
  useUpsertPreorderDemandMutation,
  useBulkUpsertPreorderDemandVendorPlacementsMutation,
  useFillPreorderDemandPlacedQuantitiesMutation,
  useFillPreorderDemandOldestStockMutation,
  useSetPreorderDemandVendorMutation,
} from '../useProcurementPlacementMutations';
import {
  useBulkDeleteShipmentItemsMutation,
  useUpdateShipmentMutation,
  useArchiveShipmentMutation,
  useUnarchiveShipmentMutation,
  usePurgeArchivedShipmentMutation,
} from '../useProcurementStockMutations';
import { procurementStockQueryKeys } from '../../shared/queryKeys/procurementStockQueryKeys';

describe('useProcurementPlacementMutations', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('guards missing tenantId on every placement mutation', async () => {
    const tenantId = ref<number | null>(null);
    const status = ref<'procuring'>('procuring');

    const upsert = useUpsertPreorderDemandMutation({ tenantId, procurementStatus: status });
    const bulk = useBulkUpsertPreorderDemandVendorPlacementsMutation({ tenantId });
    const fillPlaced = useFillPreorderDemandPlacedQuantitiesMutation({ tenantId, procurementStatus: status });
    const fillOldest = useFillPreorderDemandOldestStockMutation({ tenantId });
    const setVendor = useSetPreorderDemandVendorMutation({ tenantId, procurementStatus: status });

    await expect(upsert.mutateAsync({ sourceType: 'shop_order_item', sourceId: 1 })).rejects.toThrow(
      'Tenant is required',
    );
    await expect(bulk.mutateAsync({ lines: [] })).rejects.toThrow('Tenant is required');
    await expect(
      fillPlaced.mutateAsync({ documentType: 'shop_order', documentId: 1 }),
    ).rejects.toThrow('Tenant is required');
    await expect(
      fillOldest.mutateAsync({ documentType: 'shop_order', documentId: 1 }),
    ).rejects.toThrow('Tenant is required');
    await expect(
      setVendor.mutateAsync({ documentType: 'shop_order', documentId: 1, vendorId: 2 }),
    ).rejects.toThrow('Tenant is required');
  });

  it('calls repository with tenantId and invalidates all 4 demand desk query families on success', async () => {
    const tenantId = ref<number | null>(12);
    const status = ref<'procuring'>('procuring');
    demandRepoMock.upsertPreorderDemand.mockResolvedValueOnce({ id: 99 });

    const mutation = useUpsertPreorderDemandMutation({ tenantId, procurementStatus: status });
    await mutation.mutateAsync({
      sourceType: 'shop_order_item',
      sourceId: 55,
      placedQuantity: 4,
    });

    expect(demandRepoMock.upsertPreorderDemand).toHaveBeenCalledWith({
      tenantId: 12,
      sourceType: 'shop_order_item',
      sourceId: 55,
      placedQuantity: 4,
    });
    expect(invalidateQueriesMock).toHaveBeenCalledWith({
      queryKey: ['procurementStock', 'demandBuyDocuments'],
    });
    expect(invalidateQueriesMock).toHaveBeenCalledWith({
      queryKey: ['procurementStock', 'demandBuyDocument'],
    });
    expect(invalidateQueriesMock).toHaveBeenCalledWith({
      queryKey: ['procurementStock', 'demandGroups'],
    });
    expect(invalidateQueriesMock).toHaveBeenCalledWith({
      queryKey: ['procurementStock', 'demandGroupItems'],
    });
  });

  it('fillOldestStock forwards document params and invalidates demand queries', async () => {
    const tenantId = ref<number | null>(12);
    demandRepoMock.fillPreorderDemandOldestStockForDocument.mockResolvedValueOnce({
      updated_count: 3,
      skipped_count: 1,
    });

    const mutation = useFillPreorderDemandOldestStockMutation({ tenantId });
    const res = await mutation.mutateAsync({ documentType: 'pbc_costing_file', documentId: 77 });
    expect(res.updated_count).toBe(3);
    expect(demandRepoMock.fillPreorderDemandOldestStockForDocument).toHaveBeenCalledWith({
      tenantId: 12,
      documentType: 'pbc_costing_file',
      documentId: 77,
    });
    expect(invalidateQueriesMock).toHaveBeenCalledTimes(4);
  });
});

describe('useProcurementStockMutations', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('useBulkDeleteShipmentItemsMutation removes deleted ids from cached shipmentOverview', async () => {
    shipmentRepoMock.deleteShipmentItemsBulk.mockResolvedValueOnce(2);
    const mutation = useBulkDeleteShipmentItemsMutation(15);

    await mutation.mutateAsync([101, 103]);

    expect(shipmentRepoMock.deleteShipmentItemsBulk).toHaveBeenCalledWith(15, [101, 103]);
    expect(setQueryDataMock).toHaveBeenCalledWith(
      procurementStockQueryKeys.shipmentOverview(15),
      expect.any(Function),
    );
    const updater = setQueryDataMock.mock.calls[0]?.[1] as (old: any) => any;
    const next = updater({ items: [{ id: 101 }, { id: 102 }, { id: 103 }] });
    expect(next.items.map((i: { id: number }) => i.id)).toEqual([102]);
    expect(updater(undefined)).toBeUndefined();
  });

  it('useUpdateShipmentMutation merges updated fields into overview cache and invalidates list', async () => {
    shipmentRepoMock.updateShipment.mockResolvedValueOnce({ id: 15, status: 'in_transit' });
    const mutation = useUpdateShipmentMutation(15);

    await mutation.mutateAsync({ status: 'in_transit' });

    const updater = setQueryDataMock.mock.calls[0]?.[1] as (old: any) => any;
    const next = updater({ shipment: { id: 15, name: 'Ship 15', status: 'draft' } });
    expect(next.shipment).toEqual({ id: 15, name: 'Ship 15', status: 'in_transit' });
    expect(invalidateQueriesMock).toHaveBeenCalledWith({
      queryKey: ['procurementStock', 'shipments'],
    });
  });

  it('archive, unarchive, and purge mutations update or remove overview cache and invalidate lists', async () => {
    shipmentRepoMock.archiveShipment.mockResolvedValueOnce({ id: 15, is_archived: true });
    await useArchiveShipmentMutation().mutateAsync(15);
    expect(invalidateQueriesMock).toHaveBeenCalledWith({
      queryKey: ['procurementStock', 'archivedShipments'],
    });

    shipmentRepoMock.unarchiveShipment.mockResolvedValueOnce({ id: 15, is_archived: false });
    await useUnarchiveShipmentMutation().mutateAsync(15);
    expect(setQueryDataMock).toHaveBeenCalledWith(
      procurementStockQueryKeys.shipmentOverview(15),
      expect.any(Function),
    );

    shipmentRepoMock.purgeArchivedShipment.mockResolvedValueOnce(undefined);
    await usePurgeArchivedShipmentMutation().mutateAsync(15);
    expect(removeQueriesMock).toHaveBeenCalledWith({
      queryKey: procurementStockQueryKeys.shipmentOverview(15),
    });
  });
});
