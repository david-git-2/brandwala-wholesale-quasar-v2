import { supabase } from 'src/boot/supabase';
import { dropTenantSetupLookups } from 'src/modules/shop_order/utils/tenantSetupLookupCache';
import { normalizeMarketCode } from 'src/utils/iso3166';
import {
  DEFAULT_PHONE_COUNTRY_DIAL,
  getPhoneCountryByIso,
  toE164Phone,
} from 'src/utils/phoneCountryCodes';

import type {
  Vendor,
  VendorCreateInput,
  VendorDeleteInput,
  VendorMarket,
  VendorUpdateInput,
} from '../types';

const normalizeVendorCode = (code: string) => code.trim().toUpperCase();
const normalizeVendorMarketCode = (code: string) =>
  normalizeMarketCode(code) ?? code.trim().toUpperCase();

const VENDORS_CACHE_TTL_MS = 20 * 60 * 1000;
const vendorsByTenantCache = new Map<number, { fetchedAt: number; rows: Vendor[] }>();

function invalidateVendorListCache(tenantId?: number | null) {
  if (typeof tenantId === 'number') {
    vendorsByTenantCache.delete(tenantId);
    dropTenantSetupLookups(tenantId);
    return;
  }
  vendorsByTenantCache.clear();
}

const listVendors = async (tenantId?: number | null): Promise<Vendor[]> => {
  if (typeof tenantId === 'number') {
    const cached = vendorsByTenantCache.get(tenantId);
    if (cached && Date.now() - cached.fetchedAt < VENDORS_CACHE_TTL_MS) {
      return cached.rows;
    }

    const { readTenantSetupLookups } = await import(
      'src/modules/shop_order/utils/tenantSetupLookupCache'
    );
    const fromBundle = readTenantSetupLookups(tenantId);
    if (fromBundle) {
      vendorsByTenantCache.set(tenantId, { fetchedAt: Date.now(), rows: fromBundle.vendors });
      return fromBundle.vendors;
    }

    const { data, error } = await supabase.rpc('list_vendors_for_tenant', {
      p_tenant_id: tenantId,
    });

    if (error) {
      throw error;
    }

    const rows = (data as Vendor[] | null) ?? [];
    vendorsByTenantCache.set(tenantId, { fetchedAt: Date.now(), rows });
    return rows;
  }

  let query = supabase.from('vendors').select('*').order('id', { ascending: true });

  if (tenantId === null) {
    query = query.is('tenant_id', null);
  }

  const { data, error } = await query;

  if (error) {
    throw error;
  }

  return (data as Vendor[] | null) ?? [];
};

const getVendorById = async (id: number, tenantId?: number | null): Promise<Vendor | null> => {
  if (typeof tenantId === 'number') {
    const { data, error } = await supabase.rpc('get_vendor_for_tenant', {
      p_id: id,
      p_tenant_id: tenantId,
    });

    if (error) {
      throw error;
    }

    return (data as Vendor | null) ?? null;
  }

  let query = supabase.from('vendors').select('*').eq('id', id);

  if (tenantId === null) {
    query = query.is('tenant_id', null);
  }

  const { data, error } = await query.maybeSingle();

  if (error) {
    throw error;
  }

  return data as Vendor | null;
};

const listVendorMarkets = async (): Promise<VendorMarket[]> => {
  const { data, error } = await supabase
    .from('markets')
    .select('*')
    .order('id', { ascending: true });

  if (error) {
    throw error;
  }

  return (data as VendorMarket[] | null) ?? [];
};

const isVendorCodeAvailable = async (
  code: string,
  tenantId?: number | null,
  excludeId?: number | null,
): Promise<boolean> => {
  const candidateCode = normalizeVendorCode(code);
  if (!candidateCode) return false;

  const { data, error } = await supabase.rpc('list_vendors_for_tenant', {
    p_tenant_id: typeof tenantId === 'number' ? tenantId : (null as unknown as number),
  });

  if (error) {
    throw error;
  }

  const rows = (data ?? []) as Array<{ id: number; code: string | null }>;
  return !rows.some((row) => {
    if (typeof excludeId === 'number' && row.id === excludeId) return false;
    return (row.code ?? '').trim().toUpperCase() === candidateCode;
  });
};

const throwVendorCreateError = (error: { message?: string }): never => {
  const message = error.message ?? '';
  if (/DEFAULT is reserved/i.test(message)) {
    throw new Error('The code DEFAULT is reserved for the system default vendor.');
  }
  if (/vendor code .+ already exists/i.test(message)) {
    throw new Error('A vendor with this code already exists.');
  }
  if (/vendor email .+ already exists/i.test(message)) {
    throw new Error('A vendor with this email already exists.');
  }
  throw error;
};

const normalizeVendorPhone = (
  phone: string | null | undefined,
  marketCode: string | null | undefined,
): string | null => {
  const trimmed = phone?.trim() || '';
  if (!trimmed) return null;
  const dial = getPhoneCountryByIso(marketCode)?.dial ?? DEFAULT_PHONE_COUNTRY_DIAL;
  return toE164Phone(trimmed, dial) ?? trimmed;
};

const createVendor = async (payload: VendorCreateInput): Promise<Vendor> => {
  const vendorCode = normalizeVendorCode(payload.code);
  const marketCode = normalizeVendorMarketCode(payload.market_code);
  const normalizedPhone = normalizeVendorPhone(payload.phone, marketCode);
  if (typeof payload.tenant_id !== 'number') {
    const { data, error } = await supabase
      .from('vendors')
      .insert([
        {
          name: payload.name.trim(),
          code: vendorCode,
          market_code: marketCode,
          tenant_id: payload.tenant_id,
          email: payload.email?.trim() || null,
          phone: normalizedPhone,
          address: payload.address?.trim() || null,
          website: payload.website?.trim() || null,
        },
      ])
      .select()
      .single();

    if (error) throw error;
    if (!data) throw new Error('Vendor was not created.');
    return data as Vendor;
  }

  const { data, error } = await supabase.rpc('create_vendor_with_wallet', {
    p_tenant_id: payload.tenant_id,
    p_name: payload.name.trim(),
    p_code: vendorCode,
    p_market_code: marketCode,
    p_email: payload.email?.trim() || undefined,
    p_phone: normalizedPhone ?? undefined,
    p_address: payload.address?.trim() || undefined,
    p_website: payload.website?.trim() || undefined,
    p_currency_code: 'BDT',
  });

  if (error) throwVendorCreateError(error);

  const vendor = (data as { vendor?: Vendor } | null)?.vendor;
  if (!vendor) throw new Error('Vendor was not created.');

  invalidateVendorListCache(payload.tenant_id);
  return vendor;
};

const updateVendor = async (payload: VendorUpdateInput): Promise<Vendor> => {
  const vendorCode = normalizeVendorCode(payload.code);
  const marketCode = normalizeVendorMarketCode(payload.market_code);
  const normalizedPhone = normalizeVendorPhone(payload.phone, marketCode);
  let query = supabase
    .from('vendors')
    .update({
      name: payload.name.trim(),
      code: vendorCode,
      market_code: marketCode,
      tenant_id: payload.tenant_id,
      email: payload.email?.trim() || null,
      phone: normalizedPhone,
      address: payload.address?.trim() || null,
      website: payload.website?.trim() || null,
    })
    .eq('id', payload.id);

  if (typeof payload.tenant_id === 'number') {
    query = query.eq('tenant_id', payload.tenant_id);
  } else if (payload.tenant_id === null) {
    query = query.is('tenant_id', null);
  }

  const { data, error } = await query.select().single();

  if (error) {
    throw error;
  }

  if (!data) {
    throw new Error('Vendor was not updated.');
  }

  invalidateVendorListCache(payload.tenant_id);
  return data as Vendor;
};

const deleteVendor = async (payload: VendorDeleteInput): Promise<void> => {
  let query = supabase.from('vendors').delete().eq('id', payload.id);

  if (typeof payload.tenant_id === 'number') {
    query = query.eq('tenant_id', payload.tenant_id);
  } else if (payload.tenant_id === null) {
    query = query.is('tenant_id', null);
  }

  const { error } = await query;

  if (error) {
    const code = (error as { code?: string }).code;
    const message = String((error as { message?: string }).message ?? '');
    if (code === '23503' || /global_shipments_vendor_id_fkey|global_shipment_sections_vendor_id_fkey/i.test(message)) {
      throw new Error(
        'This vendor still has shipments. Reassign those shipments before deleting the vendor.',
      );
    }
    if (/default vendor cannot be deleted/i.test(message)) {
      throw new Error('The default vendor cannot be deleted.');
    }
    throw error;
  }

  invalidateVendorListCache(payload.tenant_id);
};

const recordVendorPayment = async (payload: {
  tenant_id: number;
  vendor_id: number;
  amount: number;
  payment_method?: string;
  reference?: string;
  note?: string;
}): Promise<any> => {
  const { data, error } = await supabase.rpc('record_vendor_payment_outflow', {
    p_tenant_id: payload.tenant_id,
    p_vendor_id: payload.vendor_id,
    p_amount: payload.amount,
    p_payment_method: payload.payment_method || 'bank_transfer',
    p_reference: payload.reference || null,
    p_note: payload.note || null,
  });

  if (error) throw error;
  return data;
};

export const vendorRepository = {
  listVendors,
  getVendorById,
  listVendorMarkets,
  isVendorCodeAvailable,
  createVendor,
  updateVendor,
  deleteVendor,
  recordVendorPayment,
};
