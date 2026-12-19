import { supabase } from 'src/boot/supabase';

/** Books-tenant **main** cash location id for tenant treasury deposits. */
export async function resolveMainCashbookPointId(booksTenantId: number): Promise<number> {
  const { data, error } = await supabase.rpc('rpc_provision_tenant_cashbook', {
    p_tenant_id: booksTenantId,
    p_currency_code: 'BDT',
  });
  if (error) throw error;
  const locationId = Number((data as { cash_location_id?: unknown } | null)?.cash_location_id);
  if (!Number.isFinite(locationId) || locationId <= 0) {
    throw new Error('No active cashbook location found (expected code main).');
  }
  return locationId;
}