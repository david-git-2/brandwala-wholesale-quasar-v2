import { ref } from 'vue';
import { describe, expect, it } from 'vitest';

import {
  calculateOfferPriceBdt,
  computeDistributedVendorChargePerUnit,
  computeProfitRatePercentOnCost,
  computeTotalVendorChargesGbp,
  getPriceGbpWithVat,
  getUnitCostBdt,
  getUnitTotalCostGbp,
  normalizeOfferPriceBdt,
  normalizeOfferPricingMode,
  resolveEffectiveBuyPriceGbp,
  resolveEffectiveOfferPriceBdt,
  toNumberSafe,
} from '../pricing';
import {
  computePbcFileSummaryMetrics,
  mapPbcFileSummaryFromRpc,
  usePbcFileSummaryMetrics,
} from '../../composables/usePbcFileSummaryMetrics';
import { mapPbcSummaryToCostingTotals } from '../mapPbcSummaryToCostingTotals';
import {
  pbcCurrencyMark,
  pbcFileBuyCurrencyCode,
  pbcFileSellCurrencyCode,
} from '../pbcFileCurrencies';
import type { ProductBasedCostingItem } from '../../types';

const makePbcItem = (overrides: Partial<ProductBasedCostingItem> = {}): ProductBasedCostingItem =>
  ({
    id: 1,
    file_id: 100,
    name: 'Sneaker',
    quantity: 2,
    price_gbp: 20,
    product_weight: 500,
    package_weight: 100,
    offer_price: null,
    is_offer_price_manual: false,
    ...overrides,
  }) as ProductBasedCostingItem;

describe('product_based_costing pricing & summary calculations', () => {
  describe('toNumberSafe & normalizeOfferPricingMode', () => {
    it('parses formatted currency strings and rejects NaN/nullish safely', () => {
      expect(toNumberSafe('£1,234.50')).toBe(1234.5);
      expect(toNumberSafe('')).toBe(0);
      expect(toNumberSafe(null)).toBe(0);
      expect(toNumberSafe(undefined)).toBe(0);
      expect(toNumberSafe('invalid')).toBe(0);
      expect(toNumberSafe(Number.NaN)).toBe(0);
    });

    it('normalizes offer pricing mode with landed_cost_plus fallback', () => {
      expect(normalizeOfferPricingMode('gbp_vat_then_profit')).toBe('gbp_vat_then_profit');
      expect(normalizeOfferPricingMode('landed_cost_plus')).toBe('landed_cost_plus');
      expect(normalizeOfferPricingMode('unknown')).toBe('landed_cost_plus');
      expect(normalizeOfferPricingMode(null)).toBe('landed_cost_plus');
    });
  });

  describe('VAT, landed cost, FX, freight allocation, and offer pricing', () => {
    it('computes getPriceGbpWithVat rounded to 2 decimal places', () => {
      expect(getPriceGbpWithVat(10, 20)).toBe(12);
      expect(getPriceGbpWithVat(19.99, 20)).toBe(23.99);
      expect(getPriceGbpWithVat(0, 20)).toBe(0);
    });

    it('computes unit total cost GBP and BDT with 2dp GBP alignment and epsilon ceiling', () => {
      const totalGbp = getUnitTotalCostGbp({
        priceGbp: 2,
        productWeight: 50,
        packageWeight: 40,
        cargoRate: 10,
      });
      // 2 + (90 / 1000) * 10 = 2.90
      expect(totalGbp).toBeCloseTo(2.9, 6);

      // 2.90 * 150 in IEEE-754 can be 435.00000000000006; -1e-9 keeps it at 435
      const costBdt = getUnitCostBdt({
        priceGbp: 2,
        productWeight: 50,
        packageWeight: 40,
        cargoRate: 10,
        conversionRate: 150,
      });
      expect(costBdt).toBe(435);
    });

    it('calculates offer price in landed_cost_plus mode and rounds up to 0 or 5', () => {
      // priceGbp=20, weight=600g, cargoRate=10 -> cargo=6 -> totalGbp=26
      // costBdt = 26 * 150 = 3900; profit 12% -> 4368 -> 4370
      const offer = calculateOfferPriceBdt({
        priceGbp: 20,
        productWeight: 500,
        packageWeight: 100,
        cargoRate: 10,
        conversionRate: 150,
        profitRate: 12,
        offerPricingMode: 'landed_cost_plus',
      });
      expect(offer).toBe(4370);
    });

    it('calculates offer price in gbp_vat_then_profit mode', () => {
      // priceGbp=20 with 20% VAT -> 24; cargo=6 -> totalGbp=30
      // costBdt = 30 * 150 = 4500; profit 10% -> 4950
      const offer = calculateOfferPriceBdt({
        priceGbp: 20,
        productWeight: 500,
        packageWeight: 100,
        cargoRate: 10,
        conversionRate: 150,
        profitRate: 10,
        vatRate: 20,
        offerPricingMode: 'gbp_vat_then_profit',
      });
      expect(offer).toBe(4950);
    });

    it('respects manual offer_price lock only when is_offer_price_manual is true', () => {
      const rateInput = {
        priceGbp: 20,
        productWeight: 500,
        packageWeight: 100,
        cargoRate: 10,
        conversionRate: 150,
        profitRate: 12,
      };

      expect(
        resolveEffectiveOfferPriceBdt(
          { is_offer_price_manual: true, offer_price: 4102 },
          rateInput,
        ),
      ).toBe(4105);

      expect(
        resolveEffectiveOfferPriceBdt(
          { is_offer_price_manual: false, offer_price: 4102 },
          rateInput,
        ),
      ).toBe(4370);

      expect(normalizeOfferPriceBdt(-50)).toBe(0);
    });

    it('guards against zero costBdt in computeProfitRatePercentOnCost', () => {
      expect(computeProfitRatePercentOnCost(0, 100)).toBe(0);
      expect(computeProfitRatePercentOnCost(-10, 100)).toBe(0);
      expect(computeProfitRatePercentOnCost(500, 125)).toBe(25);
    });
  });

  describe('usePbcFileSummaryMetrics & mapPbcSummaryToCostingTotals', () => {
    it('computes file summary metrics, skips zero-qty items from totals, and counts incomplete lines', () => {
      const items = [
        makePbcItem({ id: 1, quantity: 2, price_gbp: 20, product_weight: 500, package_weight: 100 }),
        makePbcItem({ id: 2, quantity: 0, price_gbp: 99, product_weight: 100, package_weight: 0 }),
        makePbcItem({ id: 3, quantity: 1, price_gbp: 0, product_weight: 0, package_weight: 0 }),
      ];

      const metrics = computePbcFileSummaryMetrics(items, {
        cargoRate: 10,
        conversionRate: 150,
        profitRate: 10,
      });

      // lineCount includes all rows; totals skip qty <= 0
      expect(metrics.lineCount).toBe(3);
      expect(metrics.totalQuantity).toBe(3);
      expect(metrics.incompleteLineCount).toBe(1);
      expect(metrics.goodsCostGbp).toBe(40);
      expect(metrics.cargoWeightKg).toBeCloseTo(1.2, 6);
      expect(metrics.cargoCostGbp).toBeCloseTo(12, 6);
      expect(metrics.totalCostBdt).toBe(7800); // 2 * (26 * 150) + 1 * 0
      expect(metrics.totalOfferPriceBdt).toBe(8580); // 2 * 4290
      expect(metrics.totalProfitBdt).toBe(780);
      expect(metrics.profitMarginPercent).toBeCloseTo((780 / 8580) * 100, 4);

      const totals = mapPbcSummaryToCostingTotals(metrics);
      expect(totals.grandTotalLandedSell).toBe(7800);
      expect(totals.grandTotalFinalOffer).toBe(8580);
      expect(totals.overallFinalOfferMargin).toBeCloseTo(10, 4);
    });

    it('updates reactively via usePbcFileSummaryMetrics and maps RPC rows safely', () => {
      const itemsRef = ref<ProductBasedCostingItem[]>([makePbcItem()]);
      const ratesRef = ref({ cargoRate: 10, conversionRate: 150, profitRate: 10 });
      const { summaryMetrics } = usePbcFileSummaryMetrics(itemsRef, ratesRef);

      expect(summaryMetrics.value.totalQuantity).toBe(2);
      ratesRef.value = { cargoRate: 10, conversionRate: 160, profitRate: 10 };
      expect(summaryMetrics.value.goodsCostBdt).toBe(40 * 160);

      const mappedNull = mapPbcFileSummaryFromRpc(null);
      expect(mappedNull.totalCostBdt).toBe(0);

      const mappedRpc = mapPbcFileSummaryFromRpc({
        line_count: 5,
        total_quantity: '10',
        total_cost_bdt: '12000',
        total_offer_price_bdt: '15000',
      });
      expect(mappedRpc.lineCount).toBe(5);
      expect(mappedRpc.totalQuantity).toBe(10);
      expect(mappedRpc.totalCostBdt).toBe(12000);
      expect(mappedRpc.totalOfferPriceBdt).toBe(15000);
    });
  });

  describe('pbcFileCurrencies', () => {
    it('returns fallback GBP/BDT codes and currency marks', () => {
      expect(pbcFileBuyCurrencyCode(null)).toBe('GBP');
      expect(pbcFileSellCurrencyCode(undefined)).toBe('BDT');
      expect(pbcFileBuyCurrencyCode({ buy_currency_code: ' usd ' })).toBe('USD');
      expect(pbcCurrencyMark('gbp')).toBe('£');
      expect(pbcCurrencyMark('BDT')).toBe('৳');
      expect(pbcCurrencyMark('eur')).toBe('EUR ');
    });
  });

  describe('vendor charges & net_price_gbp', () => {
    it('sums vendor charges and computes per-unit distributed charge', () => {
      expect(
        computeTotalVendorChargesGbp({
          vendor_shipping_charge: 15,
          vendor_tax_charge: 10,
          vendor_other_charge: 5,
        }),
      ).toBe(30);
      expect(computeDistributedVendorChargePerUnit(30, 10)).toBe(3);
      expect(computeDistributedVendorChargePerUnit(30, 0)).toBe(0);
    });

    it('uses net_price_gbp in landed_cost_plus mode and base price_gbp in gbp_vat_then_profit mode', () => {
      const item = { price_gbp: 10, net_price_gbp: 13 };
      expect(resolveEffectiveBuyPriceGbp(item, 'landed_cost_plus')).toBe(13);
      expect(resolveEffectiveBuyPriceGbp(item, 'gbp_vat_then_profit')).toBe(10);
      expect(
        resolveEffectiveBuyPriceGbp({ price_gbp: 10, net_price_gbp: null }, 'landed_cost_plus'),
      ).toBe(10);
    });

    it('uses net_price_gbp in computePbcFileSummaryMetrics for landed_cost_plus mode', () => {
      const items = [
        makePbcItem({
          id: 1,
          quantity: 4,
          price_gbp: 10,
          net_price_gbp: 13,
          product_weight: 0,
          package_weight: 0,
        }),
      ];
      const metrics = computePbcFileSummaryMetrics(items, {
        cargoRate: 0,
        conversionRate: 150,
        profitRate: 20,
        offerPricingMode: 'landed_cost_plus',
      });
      expect(metrics.goodsCostGbp).toBe(52);
      expect(metrics.totalCostBdt).toBe(4 * 1950);
      expect(metrics.totalOfferPriceBdt).toBe(4 * 2340);
    });
  });
});
