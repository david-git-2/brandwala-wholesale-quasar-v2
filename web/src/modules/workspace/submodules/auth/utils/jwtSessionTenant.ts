import { supabase } from 'src/boot/supabase';

export const parseUserJwtClaims = (
  accessToken: string | undefined,
): { isUserJwt: boolean; sub: string | null; tenantId: number | null } => {
  if (!accessToken) return { isUserJwt: false, sub: null, tenantId: null };
  const parts = accessToken.split('.');
  if (parts.length !== 3 || !parts[1]) return { isUserJwt: false, sub: null, tenantId: null };
  try {
    const base64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const payload = JSON.parse(atob(base64)) as { sub?: unknown; tenant_id?: unknown };
    const sub = typeof payload.sub === 'string' && payload.sub.length > 0 ? payload.sub : null;
    if (!sub) return { isUserJwt: false, sub: null, tenantId: null };
    const parsed = Number(payload.tenant_id);
    const tenantId = Number.isFinite(parsed) && parsed > 0 ? parsed : null;
    return { isUserJwt: true, sub, tenantId };
  } catch {
    return { isUserJwt: false, sub: null, tenantId: null };
  }
};

let pendingJwtTenantId: number | null = null;
let pendingJwtSync: Promise<string | null> | null = null;
/** Last desk tenant applied via set_session_tenant in this browser session. */
let appliedSessionTenantId: number | null = null;
const failedTenantSyncAt = new Map<string, number>();
const FAILED_TENANT_SYNC_COOLDOWN_MS = 15_000;

export const resetAppliedSessionTenant = (): void => {
  appliedSessionTenantId = null;
};

/** True when the JWT or a recent set_session_tenant already targets this desk tenant. */
export const isDeskSessionTenantSynced = (
  tenantId: number,
  accessToken: string | undefined,
): boolean => {
  if (!Number.isFinite(tenantId) || tenantId <= 0) return false;
  const claims = parseUserJwtClaims(accessToken);
  if (claims.tenantId === tenantId) return true;
  return appliedSessionTenantId === tenantId;
};

export const syncJwtSessionTenant = (tenantId: number): Promise<string | null> => {
  if (
    !Number.isFinite(tenantId) ||
    tenantId <= 0 ||
    typeof supabase?.auth?.getSession !== 'function' ||
    typeof supabase?.auth?.refreshSession !== 'function' ||
    typeof supabase?.rpc !== 'function'
  ) {
    return Promise.resolve(null);
  }
  if (pendingJwtTenantId === tenantId && pendingJwtSync) {
    return pendingJwtSync;
  }
  pendingJwtTenantId = tenantId;
  pendingJwtSync = (async () => {
    try {
      const { data } = await supabase.auth.getSession();
      const session = data?.session;
      const claims = parseUserJwtClaims(session?.access_token);
      if (!claims.isUserJwt || !session?.access_token) return null;
      if (claims.tenantId === tenantId) {
        appliedSessionTenantId = tenantId;
        return session.access_token;
      }
      if (appliedSessionTenantId === tenantId) {
        return session.access_token;
      }

      const failKey = `${claims.sub}:${tenantId}`;
      const lastFail = failedTenantSyncAt.get(failKey);
      if (lastFail && Date.now() - lastFail < FAILED_TENANT_SYNC_COOLDOWN_MS) {
        return null;
      }

      const { error } = await supabase.rpc('set_session_tenant', { p_tenant_id: tenantId });
      if (error) {
        failedTenantSyncAt.set(failKey, Date.now());
        return null;
      }

      const { data: refreshed } = await supabase.auth.refreshSession();
      const token = refreshed?.session?.access_token ?? null;
      if (token) {
        appliedSessionTenantId = tenantId;
      }
      return token;
    } catch {
      return null;
    } finally {
      if (pendingJwtTenantId === tenantId) {
        pendingJwtSync = null;
      }
    }
  })();
  return pendingJwtSync;
};
