import { shopPricingRepository } from '../repositories/shopPricingRepository';
import type { ShopServiceResult } from '../types';

const fetchPreviewProducts = async (
  vendorFilters: Array<{ vendor_code: string; brands: string[] }>,
): Promise<ShopServiceResult<unknown[]>> => {
  try {
    const data = await shopPricingRepository.fetchPreviewProducts(vendorFilters);
    return { success: true, data };
  } catch (error) {
    return {
      success: false,
      error: error instanceof Error ? error.message : 'Failed to fetch preview products.',
    };
  }
};

export const shopPricingService = {
  fetchPreviewProducts,
};
