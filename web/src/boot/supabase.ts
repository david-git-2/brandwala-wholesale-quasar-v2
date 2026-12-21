import { defineBoot } from '#q-app';
import { createClient } from '@supabase/supabase-js';
import { beginGlobalRequest, endGlobalRequest } from 'src/composables/useGlobalNetworkActivity';
import {
  parseUserJwtClaims,
  syncJwtSessionTenant,
  isDeskSessionTenantSynced,
} from 'src/modules/workspace/submodules/auth/utils/jwtSessionTenant';

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL || '';
const supabaseAnonKey = import.meta.env.VITE_SUPABASE_ANON_KEY || '';
const ENV_URL_STORAGE_KEY = 'brandwala.env.supabaseUrl';
const AUTH_STORAGE_KEYS = [
  'brandwala.auth.access.v4',
  'brandwala.tenant.workspace.v1',
  'brandwala.tenant.preference.v1',
  'brandwala.membership.preference.v1',
  'brandwala.shop.selected-group.v1',
];

const wipeAuthStorageForEnvSwitch = () => {
  if (typeof window === 'undefined' || !supabaseUrl) {
    return;
  }

  const previousUrl = window.localStorage.getItem(ENV_URL_STORAGE_KEY);
  if (previousUrl === supabaseUrl) {
    return;
  }

  if (previousUrl) {
    for (const key of AUTH_STORAGE_KEYS) {
      window.localStorage.removeItem(key);
    }
    const keysToRemove: string[] = [];
    for (let i = 0; i < window.localStorage.length; i += 1) {
      const key = window.localStorage.key(i);
      if (key && (key.startsWith('sb-') || key.startsWith('supabase.'))) {
        keysToRemove.push(key);
      }
    }
    keysToRemove.forEach((key) => window.localStorage.removeItem(key));
    window.sessionStorage.removeItem('brandwala.auth.freshness.timestamp');
  }

  window.localStorage.setItem(ENV_URL_STORAGE_KEY, supabaseUrl);
  if (previousUrl) {
    window.location.reload();
  }
};

wipeAuthStorageForEnvSwitch();

const defaultFetch: typeof fetch = globalThis.fetch.bind(globalThis);
const AUTH_RETRY_HEADER = 'x-brandwala-auth-retry';

const readAuthAccessTenantId = (): {
  scope: string | null;
  tenantId: string | null;
  customerGroupId: string | null;
} => {
  const authRaw = window.localStorage.getItem('brandwala.auth.access.v4');
  if (!authRaw) {
    return { scope: null, tenantId: null, customerGroupId: null };
  }

  try {
    const parsed = JSON.parse(authRaw) as {
      scope?: string | null;
      tenant?: { id?: number | null } | null;
      member?: { tenantId?: number | null } | null;
      customerGroup?: { id?: number | null } | null;
    };
    const tenantId = parsed?.tenant?.id ?? parsed?.member?.tenantId ?? null;
    const customerGroupId = parsed?.customerGroup?.id ?? null;
    return {
      scope: parsed?.scope ?? null,
      tenantId: tenantId != null ? String(tenantId) : null,
      customerGroupId: customerGroupId != null ? String(customerGroupId) : null,
    };
  } catch {
    return { scope: null, tenantId: null, customerGroupId: null };
  }
};

const readMembershipPreferenceWorkspaceTenantId = (): string | null => {
  const raw = window.localStorage.getItem('brandwala.membership.preference.v1');
  if (!raw) {
    return null;
  }

  try {
    const parsed = JSON.parse(raw) as {
      preference?: {
        ui?: { admin?: { workspaceTenant?: { id?: number | string | null } } };
      };
    };
    const id = parsed?.preference?.ui?.admin?.workspaceTenant?.id;
    if (id != null && id !== '') {
      return String(id);
    }
  } catch {
    // Ignore parse errors
  }

  return null;
};

const readWorkspaceSelectedTenantId = (): string | null => {
  const workspaceRaw = window.localStorage.getItem('brandwala.tenant.workspace.v1');
  if (!workspaceRaw) {
    return null;
  }

  try {
    const parsed = JSON.parse(workspaceRaw) as { selectedTenantId?: number | string | null };
    if (parsed?.selectedTenantId != null && parsed.selectedTenantId !== '') {
      return String(parsed.selectedTenantId);
    }
  } catch {
    // Ignore parse errors
  }

  return null;
};

const readSelectedTenantIdFromStorage = (): string | null => {
  if (typeof window === 'undefined') {
    return null;
  }

  const authAccess = readAuthAccessTenantId();
  if (authAccess.scope === 'shop') {
    return authAccess.tenantId;
  }

  if (authAccess.scope === 'app' || authAccess.scope === 'platform') {
    return (
      readMembershipPreferenceWorkspaceTenantId() ??
      authAccess.tenantId ??
      readWorkspaceSelectedTenantId()
    );
  }

  return (
    readMembershipPreferenceWorkspaceTenantId() ??
    authAccess.tenantId ??
    readWorkspaceSelectedTenantId()
  );
};

const withSelectedTenantHeader = (init?: RequestInit): RequestInit | undefined => {
  const selectedTenantId = readSelectedTenantIdFromStorage();
  const authAccess = typeof window === 'undefined' ? null : readAuthAccessTenantId();
  const customerGroupId =
    authAccess?.scope === 'shop' ? authAccess.customerGroupId : null;

  if (!selectedTenantId && !customerGroupId) {
    return init;
  }

  const nextInit = { ...init };
  const headers = new Headers(nextInit.headers);
  if (selectedTenantId) {
    headers.set('x-selected-tenant-id', selectedTenantId);
  }
  if (customerGroupId) {
    headers.set('x-selected-customer-group-id', customerGroupId);
  }
  nextInit.headers = headers;
  return nextInit;
};

const isMonitoredSupabase401 = (urlStr: string): boolean => {
  if (!urlStr.startsWith(supabaseUrl)) {
    return false;
  }

  try {
    const path = new URL(urlStr).pathname;
    const isMonitored =
      path.startsWith('/rest/v1/') ||
      path.startsWith('/functions/v1/') ||
      path.startsWith('/storage/v1/');
    const isExcluded = path.startsWith('/auth/v1/token') || path.startsWith('/auth/v1/authorize');

    return isMonitored && !isExcluded;
  } catch {
    return false;
  }
};

const ensureJwtMatchesSelectedTenant = async (
  urlStr: string,
  modifiedInit: RequestInit | undefined,
): Promise<RequestInit | undefined> => {
  if (!modifiedInit?.headers || !urlStr.startsWith(supabaseUrl)) {
    return modifiedInit;
  }
  let path = '';
  try {
    path = new URL(urlStr).pathname;
  } catch {
    return modifiedInit;
  }
  if (!path.startsWith('/rest/v1/') || path === '/rest/v1/rpc/set_session_tenant') {
    return modifiedInit;
  }

  const headers = new Headers(modifiedInit.headers);
  const selectedRaw = headers.get('x-selected-tenant-id');
  const targetTenantId = selectedRaw ? Number(selectedRaw) : NaN;
  if (!Number.isFinite(targetTenantId) || targetTenantId <= 0) {
    return modifiedInit;
  }

  const authHeader = headers.get('Authorization') ?? headers.get('authorization') ?? '';
  const bearerToken = authHeader.toLowerCase().startsWith('bearer ')
    ? authHeader.slice(7).trim()
    : '';
  if (isDeskSessionTenantSynced(targetTenantId, bearerToken || undefined)) {
    return modifiedInit;
  }

  const claims = parseUserJwtClaims(bearerToken);
  if (!claims.isUserJwt) {
    return modifiedInit;
  }

  const freshToken = await syncJwtSessionTenant(targetTenantId);
  if (!freshToken) {
    return modifiedInit;
  }

  headers.set('Authorization', `Bearer ${freshToken}`);
  return { ...modifiedInit, headers };
};

const trackedFetch: typeof fetch = async (input, init) => {
  beginGlobalRequest();
  try {
    const urlStr = typeof input === 'string' ? input : input instanceof Request ? input.url : '';
    const modifiedInit = await ensureJwtMatchesSelectedTenant(
      urlStr,
      withSelectedTenantHeader(init),
    );
    let response = await defaultFetch(input, modifiedInit);

    if (response.status === 401 && isMonitoredSupabase401(urlStr)) {
      const headers = new Headers(modifiedInit?.headers);
      const alreadyRetried = headers.get(AUTH_RETRY_HEADER) === '1';
      const { tryRefreshSession, handleUnauthorizedResponse } =
        await import('src/modules/workspace/submodules/auth/utils/forceAuthLogout');

      if (alreadyRetried) {
        void handleUnauthorizedResponse();
      } else {
        const refreshed = await tryRefreshSession();
        if (!refreshed) {
          void handleUnauthorizedResponse();
        } else {
          const {
            data: { session },
          } = await supabase.auth.getSession();
          if (session?.access_token) {
            const retryInit = { ...modifiedInit };
            const retryHeaders = new Headers(retryInit.headers);
            retryHeaders.set('Authorization', `Bearer ${session.access_token}`);
            retryHeaders.set(AUTH_RETRY_HEADER, '1');
            retryInit.headers = retryHeaders;
            response = await defaultFetch(input, retryInit);
          }

          if (response.status === 401) {
            void handleUnauthorizedResponse();
          }
        }
      }
    } else if (response.status === 403 && isMonitoredSupabase401(urlStr)) {
      void import('src/modules/workspace/submodules/auth/utils/handleForbiddenResponse').then(
        ({ handleForbiddenResponse }) => {
          void handleForbiddenResponse(response);
        },
      );
    }

    return response;
  } finally {
    endGlobalRequest();
  }
};

export const supabase = createClient(supabaseUrl, supabaseAnonKey, {
  global: {
    fetch: trackedFetch,
  },
  auth: {
    detectSessionInUrl: true,
    flowType: 'pkce',
  },
});

const SESSION_REFRESH_BOOT_TIMEOUT_MS = 8_000;

const withTimeout = <T>(promise: Promise<T>, timeoutMs: number, fallback: T): Promise<T> =>
  Promise.race([
    promise,
    new Promise<T>((resolve) => {
      window.setTimeout(() => resolve(fallback), timeoutMs);
    }),
  ]);

export default defineBoot(({ app, router }) => {
  const recoverStaleAccess = async () => {
    try {
      const {
        data: { session },
      } = await supabase.auth.getSession();
      const { useAuthStore } = await import('src/modules/workspace/submodules/auth/stores/authStore');
      const authStore = useAuthStore();

      if (!authStore.hasAccess || session) {
        return;
      }

      await withTimeout(router.isReady(), SESSION_REFRESH_BOOT_TIMEOUT_MS, undefined);
      const { tryRefreshSession, handleUnauthorizedResponse } =
        await import('src/modules/workspace/submodules/auth/utils/forceAuthLogout');
      const refreshed = await withTimeout(
        tryRefreshSession(),
        SESSION_REFRESH_BOOT_TIMEOUT_MS,
        false,
      );
      if (!refreshed) {
        await handleUnauthorizedResponse();
      }
    } catch (error) {
      console.error('[supabase boot] session recovery error:', error);
    }
  };

  void recoverStaleAccess();

  supabase.auth.onAuthStateChange((event, session) => {
    if (event === 'SIGNED_OUT' || (event === 'TOKEN_REFRESHED' && !session)) {
      void import('src/modules/workspace/submodules/auth/stores/authStore').then(({ useAuthStore }) => {
        const authStore = useAuthStore();
        if (authStore.isAuthenticated) {
          void import('src/modules/workspace/submodules/auth/utils/forceAuthLogout').then(
            ({ handleUnauthorizedResponse }) => {
              void handleUnauthorizedResponse();
            },
          );
        }
      });
    }
  });

  app.config.globalProperties.$supabase = supabase;
});
