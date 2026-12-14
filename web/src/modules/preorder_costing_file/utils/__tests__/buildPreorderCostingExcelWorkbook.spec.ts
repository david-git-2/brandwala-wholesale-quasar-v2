import { describe, expect, it } from 'vitest';
import {
  buildPreorderCostingExcelWorkbook,
  resolveSelectedPreorderExcelColumns,
} from '../buildPreorderCostingExcelWorkbook';
import type { AdminReviewRow } from '../../composables/useCostingFileDetailRows';

const sampleRow: AdminReviewRow = {
  id: 1,
  sl: 1,
  imageUrl: null,
  websiteUrl: 'https://example.com',
  quantity: 2,
  name: 'Test Watch',
  itemType: 'Watch',
  size: '40mm',
  color: 'Silver',
  extraInformation1: '',
  extraInformation2: '',
  productWeight: 100,
  productWeightValue: 100,
  packageWeight: 50,
  packageWeightValue: 50,
  totalWeight: 150,
  priceInWebGbpValue: 20,
  priceInWebGbp: '20.00',
  totalWebPriceGbpValue: 40,
  totalWebPriceGbp: '40.00',
  deliveryPriceGbpValue: 0,
  deliveryPriceGbp: '0.00',
  status: 'pending',
  auxiliaryPriceGbpValue: 5,
  auxiliaryPriceGbp: '5.00',
  purchasePriceGbpValue: 25,
  purchasePriceGbp: '25.00',
  totalPurchasePriceGbpValue: 50,
  totalPurchasePriceGbp: '50.00',
  cargoRateValue: 10,
  cargoRateGbp: '10.00',
  costingPriceGbpValue: 26.5,
  costingPriceGbp: '26.50',
  costingPriceBdtValue: 4240,
  costingPriceBdt: '4240',
  offerPriceBdtValue: 5090,
  offerPriceBdt: '5090',
  offerPriceOverrideBdt: null,
  profitRateValue: 20.05,
  profitRate: '20.05',
  profitAmountValue: 850,
  profitAmount: '850',
  totalCostGbpValue: 53,
  totalCostGbp: '53.00',
  totalCostBdtValue: 8480,
  totalCostBdt: '8480',
  totalOfferPriceBdtValue: 10180,
  totalOfferPriceBdt: '10180',
  totalProfitBdtValue: 1700,
  totalProfitBdt: '1700',
  averageProfitRateValue: 20.05,
  averageProfitRate: '20.05',
};

describe('buildPreorderCostingExcelWorkbook', () => {
  it('always keeps SL, PICTURE, and Item fixed even if omitted', () => {
    const cols = resolveSelectedPreorderExcelColumns(['quantity', 'offerPriceBdt']);
    expect(cols.map((c) => c.key)).toEqual([
      'sl',
      'picture',
      'name',
      'quantity',
      'offerPriceBdt',
    ]);
  });

  it('builds workbook with only selected columns, blank receivedQty, and dynamic formulas', async () => {
    const wb = await buildPreorderCostingExcelWorkbook({
      rows: [sampleRow],
      conversionRate: 160,
      adminProfitRate: 20,
      includeImages: false,
      selectedColumns: ['quantity', 'receivedQty', 'offerPriceBdt', 'totalOfferPriceBdt'],
    });

    const sheet = wb.worksheets[0]!;
    const headerValues = sheet.getRow(2).values as unknown[];
    expect(headerValues.slice(1)).toEqual([
      'SL',
      'PICTURE',
      'Item',
      'Qty',
      'Received qty',
      'Offer price (BDT) per unit',
      'Total offer (BDT)',
    ]);

    const dataRow = sheet.getRow(3);
    expect(dataRow.getCell(5).value).toBeNull();
    // Offer price still uses a formula even when Cost (BDT) per unit is not selected
    expect(dataRow.getCell(6).value).toEqual({
      formula: expect.stringContaining('CEILING('),
    });
    // Total offer (BDT) uses dynamic formula referencing Qty (D3) and Offer price (F3)
    expect(dataRow.getCell(7).value).toEqual({ formula: 'D3*F3' });

    const footerRow = sheet.getRow(4);
    expect(footerRow.getCell(3).value).toBe('TOTAL');
    expect(footerRow.getCell(4).value).toEqual({ formula: 'SUM(D3:D3)' });
    expect(footerRow.getCell(5).value).toEqual({ formula: 'SUM(E3:E3)' });
    expect(footerRow.getCell(7).value).toEqual({ formula: 'SUM(G3:G3)' });
  });
});
