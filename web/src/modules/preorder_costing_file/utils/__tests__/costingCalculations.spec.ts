import { describe, expect, it } from 'vitest';

import {
  calculateAuxiliaryPriceGbp,
  calculateBuyerSellPrice,
  calculateCostingItem,
  calculateCostingPriceBdt,
  calculateCostingPriceGbp,
  calculateItemPriceGbp,
  calculateItemTypeSurchargeGbp,
  calculateOfferPriceBdt,
  calculateTotalWeight,
  roundBdtUpToZeroOrFive,
  roundGbp,
  selectCargoRate,
} from '../costingCalculations';
import {
  buildAdminProductRows,
  buildAdminReviewRows,
  buildCustomerProductRows,
  buildStaffProductRows,
  summarizeAdminReviewRows,
  summarizeCustomerProductRows,
} from '../../composables/useCostingFileDetailRows';
import type { CostingFileItem } from '../../types';

const makeCostingItem = (overrides: Partial<CostingFileItem> = {}): CostingFileItem => ({
  id: 1,
  costing_file_id: 10,
  name: 'Test Item',
  item_type: 'clothing',
  size: 'M',
  color: 'Black',
  extra_information_1: null,
  extra_information_2: null,
  image_url: null,
  website_url: 'https://example.com',
  quantity: 2,
  product_weight: 300,
  package_weight: 200,
  price_in_web_gbp: 20,
  delivery_price_gbp: 5,
  auxiliary_price_gbp: null,
  item_price_gbp: null,
  cargo_rate: null,
  cargo_rate_is_manual: false,
  costing_price_gbp: null,
  costing_price_bdt: null,
  offer_price_override_bdt: null,
  offer_price_bdt: 5000,
  customer_profit_rate: 10,
  status: 'offered' as any,
  assigned_shipment_id: null,
  created_by_email: 'staff@example.com',
  created_at: '2026-01-01T00:00:00Z',
  updated_at: '2026-01-01T00:00:00Z',
  ...overrides,
});

describe('preorder_costing_file/utils/costingCalculations', () => {
  describe('roundGbp & roundBdtUpToZeroOrFive', () => {
    it('rounds GBP to 2 decimal places and handles nullish/zero', () => {
      expect(roundGbp(0)).toBe(0);
      expect(roundGbp(0.1 + 0.2)).toBe(0.3);
      expect(roundGbp(12.345)).toBe(12.35);
      expect(roundGbp(null as unknown as number)).toBe(0);
    });

    it('rounds BDT up to nearest 0 or 5', () => {
      expect(roundBdtUpToZeroOrFive(0)).toBe(0);
      expect(roundBdtUpToZeroOrFive(100)).toBe(100);
      expect(roundBdtUpToZeroOrFive(100.01)).toBe(105);
      expect(roundBdtUpToZeroOrFive(101)).toBe(105);
      expect(roundBdtUpToZeroOrFive(105)).toBe(105);
      expect(roundBdtUpToZeroOrFive(105.0001)).toBe(110);
    });

    // BUG-HUNT: negative numbers in roundBdtUpToZeroOrFive produce a positive remainder jump (-1 % 5 === -1 => -1 + 6 = 5)
    it('handles negative values without jumping to positive 5', () => {
      expect(roundBdtUpToZeroOrFive(-1)).toBeLessThanOrEqual(0);
    });
  });

  describe('calculateTotalWeight', () => {
    it('truncates fractional grams and clamps negative sums to 0', () => {
      expect(calculateTotalWeight(250.9, 100.8)).toBe(350);
      expect(calculateTotalWeight(-50, 20)).toBe(0);
      expect(calculateTotalWeight(null, undefined)).toBe(0);
    });
  });

  describe('calculateAuxiliaryPriceGbp & calculateItemTypeSurchargeGbp', () => {
    it('applies tiered auxiliary pricing across boundaries 10, 100, 150', () => {
      expect(calculateAuxiliaryPriceGbp(10, 0)).toBe(0);
      expect(calculateAuxiliaryPriceGbp(8, 2)).toBe(0);
      expect(calculateAuxiliaryPriceGbp(10.01, 0)).toBe(2);
      expect(calculateAuxiliaryPriceGbp(95, 5)).toBe(2);
      expect(calculateAuxiliaryPriceGbp(100.01, 0)).toBe(3);
      expect(calculateAuxiliaryPriceGbp(150, 0)).toBe(3);
      expect(calculateAuxiliaryPriceGbp(150.01, 0)).toBe(4);
    });

    it('adds £3 surcharge for watch and perfume (case/whitespace insensitive)', () => {
      expect(calculateItemTypeSurchargeGbp('watch')).toBe(3);
      expect(calculateItemTypeSurchargeGbp('  Watch ')).toBe(3);
      expect(calculateItemTypeSurchargeGbp('PERFUME')).toBe(3);
      expect(calculateItemTypeSurchargeGbp('shoes')).toBe(0);
      expect(calculateItemTypeSurchargeGbp(null)).toBe(0);
    });
  });

  describe('selectCargoRate & freight allocation', () => {
    it('selects cargoRate1Kg when itemPriceGbp <= 10 and cargoRate2Kg when > 10', () => {
      expect(selectCargoRate(10, 8, 12)).toBe(8);
      expect(selectCargoRate(10.01, 8, 12)).toBe(12);
    });

    it('uses manual cargoRateOverride when cargoRateIsManual is true', () => {
      expect(selectCargoRate(50, 8, 12, 15.5, true)).toBe(15.5);
      // Falls back to automatic tier when manual flag is false or override is null
      expect(selectCargoRate(50, 8, 12, 15.5, false)).toBe(12);
      expect(selectCargoRate(50, 8, 12, null, true)).toBe(12);
    });

    it('allocates freight by total weight in kg and converts FX + markup', () => {
      const itemPrice = calculateItemPriceGbp(20, 5, 2); // 27
      expect(itemPrice).toBe(27);

      const costingGbp = calculateCostingPriceGbp(itemPrice, 500, 12); // 27 + 0.5 * 12 = 33
      expect(costingGbp).toBe(33);

      const costingBdt = calculateCostingPriceBdt(costingGbp, 150); // 33 * 150 = 4950
      expect(costingBdt).toBe(4950);

      const offerBdt = calculateOfferPriceBdt(costingBdt, 10); // 4950 + 495 = 5445
      expect(offerBdt).toBe(5445);

      const buyerSell = calculateBuyerSellPrice(offerBdt, 10); // 5445 + 544.5 = 5989.5 -> 5990
      expect(buyerSell).toBe(5990);
    });
  });

  describe('calculateCostingItem', () => {
    it('computes full landed cost, FX, freight, admin offer, and buyer sell price', () => {
      const result = calculateCostingItem(
        {
          cargoRate1Kg: 8,
          cargoRate2Kg: 12,
          conversionRate: 150,
          adminProfitRate: 15,
        },
        {
          itemType: 'watch',
          productWeight: 200,
          packageWeight: 300,
          priceInWebGbp: 20,
          deliveryPriceGbp: 5,
          customerProfitRate: 10,
        },
      );

      // base = 25 (>10, <=100 -> aux 2) + watch surcharge 3 = 5
      expect(result.totalWeight).toBe(500);
      expect(result.auxiliaryPriceGbp).toBe(5);
      expect(result.itemPriceGbp).toBe(30);
      expect(result.cargoRate).toBe(12);
      expect(result.costingPriceGbp).toBe(36); // 30 + 0.5 * 12
      expect(result.costingPriceBdt).toBe(5400); // 36 * 150
      expect(result.calculatedOfferPriceBdt).toBe(6210); // 5400 * 1.15
      expect(result.offerPriceBdt).toBe(6210);
      expect(result.buyerSellPrice).toBe(6835); // 6210 * 1.10 = 6831 -> 6835
    });

    it('respects offerPriceOverrideBdt while still computing calculatedOfferPriceBdt', () => {
      const result = calculateCostingItem(
        {
          cargoRate1Kg: 8,
          cargoRate2Kg: 12,
          conversionRate: 150,
          adminProfitRate: 15,
          offerPriceOverrideBdt: 6000,
        },
        {
          itemType: 'clothing',
          productWeight: 500,
          packageWeight: 0,
          priceInWebGbp: 20,
          deliveryPriceGbp: 5,
          customerProfitRate: 20,
        },
      );

      expect(result.offerPriceBdt).toBe(6000);
      expect(result.calculatedOfferPriceBdt).toBe(5695); // 33 * 150 = 4950 * 1.15 = 5692.5 -> 5695
      expect(result.buyerSellPrice).toBe(7200); // 6000 * 1.2
    });
  });

  describe('useCostingFileDetailRows builders & summarizers', () => {
    it('builds role-specific rows and summarizes admin review & customer totals', () => {
      const items = [makeCostingItem({ id: 1, quantity: 2, offer_price_bdt: 6000, customer_profit_rate: 10 })];

      const adminProductRows = buildAdminProductRows(items);
      expect(adminProductRows[0]?.totalWebPriceGbpValue).toBe(40);

      const staffRows = buildStaffProductRows(items);
      expect(staffRows[0]?.webPriceGbp).toBe('GBP 20');
      // Staff rows should not expose admin offer/costing fields
      expect('offerPriceBdt' in staffRows[0]!).toBe(false);
      expect('costingPriceBdt' in staffRows[0]!).toBe(false);

      const adminReviewRows = buildAdminReviewRows(items, {
        cargoRate1Kg: 8,
        cargoRate2Kg: 12,
        conversionRate: 150,
        adminProfitRate: 10,
      });
      const adminSummary = summarizeAdminReviewRows(adminReviewRows);
      expect(adminSummary.quantity).toBe(2);
      expect(adminSummary.totalCostBdt).toBe(adminReviewRows[0]!.totalCostBdtValue);
      expect(adminSummary.profitRate).toBeCloseTo(10, 1);

      const customerRows = buildCustomerProductRows(items, null);
      expect(customerRows[0]?.buyerSellingPriceBdtValue).toBe(6600);
      const customerSummary = summarizeCustomerProductRows(customerRows);
      expect(customerSummary.customerProfitAmountBdt).toBe(600);
      expect(customerSummary.customerProfitRate).toBeCloseTo(10, 2);
    });
  });
});
