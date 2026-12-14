export type Vendor = {
  id: number;
  name: string;
  code: string;
  market_code: string;
  tenant_id: number | null;
  is_default: boolean;
  email: string | null;
  phone: string | null;
  address: string | null;
  website: string | null;
  created_at?: string;
  updated_at?: string;
};

export type VendorMarket = {
  code: string;
  name: string;
  region: string;
};

export type VendorCreateInput = {
  name: string;
  code: string;
  market_code: string;
  tenant_id: number | null;
  email?: string | null;
  phone?: string | null;
  address?: string | null;
  website?: string | null;
};

export type VendorUpdateInput = VendorCreateInput & {
  id: number;
};

export type VendorDeleteInput = {
  id: number;
  tenant_id?: number | null;
};

export type VendorServiceResult<T> = {
  success: boolean;
  data?: T;
  error?: string;
};

export type VendorStoreState = {
  items: Vendor[];
  /** Tenant the current `items` were loaded for. Null until the first successful load. */
  loadedTenantKey: string | null;
  markets: VendorMarket[];
  loading: boolean;
  saving: boolean;
  error: string | null;
};
