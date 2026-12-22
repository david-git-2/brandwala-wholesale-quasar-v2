import type { ProductBasedCostingFileListInput } from '../../types';

export const PBC_ITEMS_PAGE_SIZE = 25;

export const productBasedCostingQueryKeys = {
  all: ['productBasedCosting'] as const,
  filesList: (params: ProductBasedCostingFileListInput) =>
    ['productBasedCosting', 'files', 'list', params] as const,
  fileDetail: (id: number) => ['productBasedCosting', 'files', 'detail', id] as const,
  billsForFile: (tenantId: number, fileId: number) =>
    ['productBasedCosting', 'files', 'bills', tenantId, fileId] as const,
  fileBillCoverage: (fileId: number) =>
    ['productBasedCosting', 'files', 'billCoverage', fileId] as const,
  billLines: (billId: number) => ['productBasedCosting', 'billLines', billId] as const,
  itemsRoot: (fileId: number) => ['productBasedCosting', 'items', fileId] as const,
  itemsList: (fileId: number) =>
    [...productBasedCostingQueryKeys.itemsRoot(fileId), 'list'] as const,
  itemsInfinite: (fileId: number, pageSize = PBC_ITEMS_PAGE_SIZE) =>
    [...productBasedCostingQueryKeys.itemsRoot(fileId), 'infinite', pageSize] as const,
  itemProductCatalog: (fileId: number, productIds: number[]) =>
    [
      ...productBasedCostingQueryKeys.itemsRoot(fileId),
      'productCatalog',
      [...productIds].sort((a, b) => a - b).join(','),
    ] as const,
  fileSummaryRoot: (fileId: number) =>
    ['productBasedCosting', 'files', 'summary', fileId] as const,
  fileSummary: (
    fileId: number,
    rates: {
      conversionRate: number;
      cargoRate: number;
      profitRate: number;
      vatRate: number;
      offerPricingMode: string;
    },
  ) =>
    [
      ...productBasedCostingQueryKeys.fileSummaryRoot(fileId),
      rates.conversionRate,
      rates.cargoRate,
      rates.profitRate,
      rates.vatRate,
      rates.offerPricingMode,
    ] as const,
  fileDetailsPageRoot: (fileId: number) =>
    ['productBasedCosting', 'files', 'detailsPage', fileId] as const,
  fileDetailsPage: (fileId: number, pageSize: number) =>
    [...productBasedCostingQueryKeys.fileDetailsPageRoot(fileId), pageSize] as const,
};
