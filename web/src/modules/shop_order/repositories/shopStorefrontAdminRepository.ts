import { supabase } from 'src/boot/supabase';
import type {
  ShopStorefrontAdminListing,
  ShopStorefrontAdminListingsCursor,
  ShopStorefrontAdminListingsResult,
  ShopStorefrontListingPriceCalculation,
} from '../types';

const parseStorefrontListingsCursor = (
  raw: unknown,
): ShopStorefrontAdminListingsCursor | null => {
  if (!raw || typeof raw !== 'object') return null;
  const cursor = raw as { name?: unknown; grade?: unknown; listing_id?: unknown };
  const listingId = Number(cursor.listing_id);
  if (!Number.isFinite(listingId)) return null;
  return {
    name: typeof cursor.name === 'string' ? cursor.name : '',
    grade: typeof cursor.grade === 'string' ? cursor.grade : '',
    listing_id: listingId,
  };
};

const listStorefrontAdminListings = async (
  shopId: number,
  opts: {
    search?: string | null;
    limit?: number;
    cursor?: ShopStorefrontAdminListingsCursor | null;
  } = {},
): Promise<ShopStorefrontAdminListingsResult> => {
  const cursor = opts.cursor ?? null;
  const { data, error } = await supabase.rpc('list_shop_storefront_listings_for_admin', {
    p_shop_id: shopId,
    p_search: opts.search?.trim() || null,
    p_limit: opts.limit ?? 20,
    p_cursor_name: cursor?.name ?? undefined,
    p_cursor_grade: cursor?.grade ?? undefined,
    p_cursor_listing_id: cursor?.listing_id ?? undefined,
  });

  if (error) {
    throw error;
  }

  const payload = (data ?? {}) as ShopStorefrontAdminListingsResult;
  const rows = payload.data;
  const meta = payload.meta ?? {
    has_more: false,
    page_size: 0,
    next_cursor: null,
    shop: null,
  };

  return {
    data: Array.isArray(rows) ? rows : [],
    meta: {
      ...meta,
      next_cursor: parseStorefrontListingsCursor(meta.next_cursor),
    },
  };
};

const getStorefrontListingPriceCalculation = async (
  shopId: number,
  listingId: number,
): Promise<ShopStorefrontListingPriceCalculation> => {
  const { data, error } = await supabase.rpc('get_shop_storefront_listing_price_calculation', {
    p_shop_id: shopId,
    p_listing_id: listingId,
  });

  if (error) {
    throw error;
  }

  return data as ShopStorefrontListingPriceCalculation;
};

export const shopStorefrontAdminRepository = {
  listStorefrontAdminListings,
  getStorefrontListingPriceCalculation,
};

export type { ShopStorefrontAdminListing };