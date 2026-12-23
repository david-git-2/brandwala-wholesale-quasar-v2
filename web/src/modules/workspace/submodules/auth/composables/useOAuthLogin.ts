import { ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';

import { supabase } from 'src/boot/supabase';
import { mapProxyRoleToAccessRole, mapShopRoleToAccessRole } from '../guards/accessGuard';
import {
  rememberShopTypePath,
} from 'src/modules/shop_order/utils/catalogShop';
import { isShopTypePathSegment, shopTypeFromPathSegment } from 'src/modules/shop_order/utils/shopRouteTypes';
import type { ShopType } from 'src/modules/shop_order/types';
import {
  getAppRouteLocation,
  getShopDashboardRouteLocation,
  getShopTypePathFromRoute,
  getTenantHostnameForEntry,
  getInvestorDashboardRouteLocation,
  getInvestorLoginRouteLocation,
  getProxyDashboardRouteLocation,
  getProxyLoginRouteLocation,
  getProxySelectGroupRouteLocation,
  getShopLoginRouteLocation,
  getShopSelectCompanyRouteLocation,
  getTenantSlugFromRoute,
} from 'src/modules/tenant/utils/tenantRouteContext';
import { tenantService } from 'src/modules/tenant/services/tenantService';
import { appLoginBundleRepository } from '../repositories/appLoginBundleRepository';
import { useTenantStore } from 'src/modules/tenant/stores/tenantStore';
import { useTenantPreferenceStore } from 'src/modules/tenant/stores/tenantPreferenceStore';
import { useMembershipPreferenceStore } from 'src/modules/tenant/submodules/membership/stores/membershipPreferenceStore';
import { clearShopOrderQueryCache } from 'src/query/queryClient';
import {
  useAuthStore,
  type AuthAccessSnapshot,
  type AuthTenantSnapshot,
  type AuthUserSnapshot,
} from '../stores/authStore';
import { readLastShopCustomerGroupId } from '../utils/shopSelectedGroupStorage';
import {
  bootstrapShopCustomerGroup,
  listShopLoginGroups,
} from '../utils/shopCustomerGroupSession';
import {
  bootstrapProxyPeopleGroup,
  listProxyLoginGroups,
} from '../utils/proxyPeopleGroupSession';

export type AuthScope = 'platform' | 'app' | 'shop' | 'investor' | 'proxy';

const scopeConfig: Record<
  AuthScope,
  {
    homeRouteName: string;
    loginRouteName: string;
  }
> = {
  platform: {
    homeRouteName: 'superadmin-dashboard',
    loginRouteName: 'superadmin-login-page',
  },
  app: {
    homeRouteName: 'admin-dashboard',
    loginRouteName: 'admin-login-page',
  },
  shop: {
    homeRouteName: 'customer-dashboard',
    loginRouteName: 'customer-login-page',
  },
  investor: {
    homeRouteName: 'investor-dashboard-page',
    loginRouteName: 'investor-login-page',
  },
  proxy: {
    homeRouteName: 'proxy-dashboard-page',
    loginRouteName: 'proxy-login-page',
  },
};

const normalizeModuleKeys = (moduleKeys: string[] | null | undefined) =>
  Array.isArray(moduleKeys)
    ? moduleKeys
        .map((moduleKey) => moduleKey?.trim())
        .filter((moduleKey): moduleKey is string => Boolean(moduleKey))
    : [];

const normalizeCallbackBaseUrl = (value: string | undefined) =>
  value?.trim().replace(/\/+$/, '') || null;

const normalizeTenantSlug = (value: string | null | undefined) =>
  value?.trim().toLowerCase() || null;

const getOAuthCallbackBaseUrl = () => {
  const localUrl = normalizeCallbackBaseUrl(import.meta.env.VITE_LOCAL_APP_URL);
  const productionUrl = normalizeCallbackBaseUrl(import.meta.env.VITE_PRODUCTION_APP_URL);

  if (import.meta.env.DEV) {
    return localUrl ?? window.location.origin;
  }

  return productionUrl ?? window.location.origin;
};

export function useOAuthLogin(
  scope?: AuthScope,
  options?: {
    tenantSlug?: string | null;
    shopTypePath?: string | null;
  },
) {
  const route = useRoute();
  const router = useRouter();
  const authStore = useAuthStore();
  const tenantStore = useTenantStore();
  const isLoading = ref(false);
  const resolvedScope = scope ?? (route.meta as { authScope?: AuthScope }).authScope ?? 'app';
  const currentScope = scopeConfig[resolvedScope];

  const sendBackToLogin = async (
    _message: string,
    _payload?: unknown,
    loginError = 'no_membership',
  ) => {
    authStore.clearAccess();
    if (resolvedScope === 'shop') {
      clearShopOrderQueryCache();
    }
    await supabase.auth.signOut();

    const redirectPath =
      typeof route.query.redirect === 'string' ? route.query.redirect.trim() : '';
    const extraQuery: Record<string, string> = {
      login_error: loginError,
      ...(redirectPath ? { redirect: redirectPath } : {}),
    };

    if (resolvedScope === 'shop') {
      await router.replace(
        getShopLoginRouteLocation(
          route,
          extraQuery,
          options?.tenantSlug,
          options?.shopTypePath ?? getShopTypePathFromRoute(route),
        ),
      );
      return;
    }

    if (resolvedScope === 'app') {
      const tenantSlug = getTenantSlugFromRoute(route);
      const loginRouteLocation = getAppRouteLocation(
        {
          name: currentScope.loginRouteName,
          params: tenantSlug ? { tenantSlug } : {},
          query: {},
        },
        tenantSlug,
      );

      await router.replace({
        ...(typeof loginRouteLocation === 'string'
          ? { path: loginRouteLocation }
          : loginRouteLocation),
        query: extraQuery,
      });
      return;
    }

    if (resolvedScope === 'investor') {
      await router.replace(
        getInvestorLoginRouteLocation(route, extraQuery, options?.tenantSlug ?? null),
      );
      return;
    }

    if (resolvedScope === 'proxy') {
      await router.replace(
        getProxyLoginRouteLocation(route, extraQuery, options?.tenantSlug ?? null),
      );
      return;
    }

    await router.replace({
      name: currentScope.loginRouteName,
      query: extraQuery,
    });
  };

  const resolveShopTenantEntry = async () => {
    const tenantSlug = options?.tenantSlug ?? getTenantSlugFromRoute(route);
    const hostname = getTenantHostnameForEntry();
    const result = await tenantService.resolveTenantForEntry({
      slug: tenantSlug,
      hostname,
    });

    if (!result.success || !result.data) {
      await sendBackToLogin(
        'Shop route could not be resolved to an active tenant',
        {
          tenantSlug,
          hostname,
          result,
        },
        'invalid_tenant',
      );
      return null;
    }

    return result.data;
  };

  const buildUserSnapshot = (
    session: NonNullable<Awaited<ReturnType<typeof supabase.auth.getSession>>['data']['session']>,
    userEmail: string,
  ): AuthUserSnapshot => ({
    id: session.user.id,
    email: userEmail,
    fullName:
      (session.user.user_metadata?.full_name as string | undefined) ??
      (session.user.user_metadata?.name as string | undefined) ??
      null,
    avatarUrl:
      (session.user.user_metadata?.avatar_url as string | undefined) ??
      (session.user.user_metadata?.picture as string | undefined) ??
      null,
    provider: session.user.app_metadata?.provider ?? null,
  });

  const saveAndRedirect = async (payload: Omit<AuthAccessSnapshot, 'savedAt'>) => {
    authStore.saveAccess({
      ...payload,
      savedAt: new Date().toISOString(),
    });

    if (payload.scope === 'shop') {
      clearShopOrderQueryCache();
      const shopTypePath =
        normalizeTenantSlug(options?.shopTypePath) ?? getShopTypePathFromRoute(route);
      if (payload.tenant?.id && shopTypePath && isShopTypePathSegment(shopTypePath)) {
        rememberShopTypePath(payload.tenant.id, shopTypePath);
      }
    }

    if (payload.scope === 'app' || payload.scope === 'shop' || payload.scope === 'proxy') {
      tenantStore.hydrateSelectedTenantFromAuth(payload.tenant);
    }

    const redirectPath =
      typeof route.query.redirect === 'string' ? route.query.redirect.trim() : '';
    const resolvedRedirectRoute = redirectPath ? router.resolve(redirectPath) : null;
    const redirectTenantSlug = resolvedRedirectRoute
      ? getTenantSlugFromRoute(resolvedRedirectRoute)
      : null;

    const isLoginOrAuthRoute = (path: string) =>
      path.includes('/login') || path.includes('/auth/callback');

    const isSafeInternalRedirect = (path: string) =>
      path.startsWith('/') && !path.startsWith('//') && !path.startsWith('/\\');

    if (
      redirectPath &&
      isSafeInternalRedirect(redirectPath) &&
      !isLoginOrAuthRoute(redirectPath) &&
      !(
        (payload.scope === 'shop' || payload.scope === 'proxy') &&
        payload.tenant?.slug &&
        redirectTenantSlug &&
        redirectTenantSlug !== payload.tenant.slug
      )
    ) {
      let finalRedirect = redirectPath;
      if (
        payload.scope === 'app' &&
        payload.tenant?.slug &&
        redirectTenantSlug &&
        redirectTenantSlug !== payload.tenant.slug
      ) {
        finalRedirect = redirectPath.replace(
          `/${redirectTenantSlug}/`,
          `/${payload.tenant.slug}/`,
        );
      }
      await router.replace(finalRedirect);
      return;
    }

    if (resolvedScope === 'shop') {
      await router.replace(
        getShopDashboardRouteLocation(
          route,
          payload.tenant?.slug,
          options?.shopTypePath ?? getShopTypePathFromRoute(route),
        ),
      );
      return;
    }

    if (resolvedScope === 'investor') {
      await router.replace(getInvestorDashboardRouteLocation(route, payload.tenant?.slug));
      return;
    }

    if (resolvedScope === 'proxy') {
      await router.replace(getProxyDashboardRouteLocation(route, payload.tenant?.slug));
      return;
    }

    if (resolvedScope === 'app' && payload.matchedRole === 'viewer') {
      await router.replace({ name: 'viewer-costing-file-page' });
      return;
    }

    await router.replace({ name: currentScope.homeRouteName });
  };

  const processPlatformLogin = async (userEmail: string, user: AuthUserSnapshot) => {
    const { data, error } = await supabase.rpc('get_platform_bootstrap_context');

    if (error) {
      console.error('[auth:platform] Login access check failed', error);
      await sendBackToLogin('Login access check failed', error);
      return false;
    }

    const result = data as {
      authenticated?: boolean;
      member_id?: number;
      member_email?: string;
      matched_role?: string;
      member_is_active?: boolean;
      is_admin?: boolean;
      effective_grants?: Array<{ module_key: string; action: string }>;
    } | null;

    if (
      !result?.authenticated ||
      result.member_id === undefined ||
      result.member_id === null ||
      !result.member_email ||
      !result.matched_role
    ) {
      await sendBackToLogin('No matching membership found for this route', result);
      return false;
    }

    await saveAndRedirect({
      scope: 'platform',
      matchedRole: result.matched_role as AuthAccessSnapshot['matchedRole'],
      user,
      member: {
        id: result.member_id,
        email: result.member_email.trim().toLowerCase(),
        role: result.matched_role as AuthAccessSnapshot['matchedRole'],
        actorType: 'membership',
        name: null,
        tenantId: null,
        customerGroupId: null,
        isActive: Boolean(result.member_is_active),
        createdAt: null,
        updatedAt: null,
      },
      tenant: null,
      customerGroup: null,
      activeModuleKeys: [],
      effectiveGrants: result.effective_grants ?? [],
      tenantRoleId: null,
      isAdmin: Boolean(result.is_admin),
      permissionVersion: null,
    });

    return true;
  };

  const processAppLogin = async (userEmail: string, user: AuthUserSnapshot) => {
    const requestedTenantSlug = normalizeTenantSlug(
      options?.tenantSlug ?? getTenantSlugFromRoute(route),
    );

    let bundle;
    try {
      bundle = await appLoginBundleRepository.fetchBundle(
        userEmail,
        requestedTenantSlug || null,
      );
    } catch (error) {
      console.error('[auth:app] Login bundle fetch failed', error);
      await sendBackToLogin('App login bundle fetch failed', error);
      return false;
    }

    if (!bundle.has_match || !bundle.login?.member_id || !bundle.login.member_email || !bundle.login.matched_role) {
      await sendBackToLogin('No matching membership found for this route', bundle);
      return false;
    }

    const result = bundle.login;
    const availableTenants = bundle.tenants ?? [];

    if (availableTenants.length === 0) {
      await sendBackToLogin('No tenant access found for this route', bundle);
      return false;
    }

    if (bundle.error_code === 'invalid_tenant') {
      await sendBackToLogin(
        'Requested tenant slug was not available for this app user',
        {
          requestedTenantSlug,
          availableTenants,
        },
        'invalid_tenant',
      );
      return false;
    }

    if (bundle.error_code === 'no_tenant_access' || bundle.error_code === 'no_workspace') {
      await sendBackToLogin('No tenant access found for this route', bundle);
      return false;
    }

    tenantStore.items = availableTenants;
    tenantStore.setAvailableAdminTenants(availableTenants);

    const bootstrap = bundle.bootstrap;

    if (
      !bootstrap ||
      bootstrap.member_id === null ||
      bootstrap.tenant_id === null ||
      !bootstrap.tenant_name ||
      !bootstrap.tenant_slug ||
      !bootstrap.member_role
    ) {
      await sendBackToLogin('App bootstrap returned no usable context', bundle);
      return false;
    }

    const tenant: AuthTenantSnapshot = {
      id: bootstrap.tenant_id,
      name: bootstrap.tenant_name,
      slug: bootstrap.tenant_slug,
      isActive: Boolean(bootstrap.tenant_is_active),
    };

    useTenantPreferenceStore().setPreference(bootstrap.tenant_id, bootstrap.tenant_preference);

    useMembershipPreferenceStore().setPreference(bootstrap.member_id, bootstrap.member_preference);

    if (
      !tenantStore.applyWorkspaceFromPreference(bootstrap.member_preference) &&
      bootstrap.tenant_id &&
      bootstrap.tenant_slug
    ) {
      tenantStore.setSelectedTenant({
        id: bootstrap.tenant_id,
        slug: bootstrap.tenant_slug,
      });
    }

    await saveAndRedirect({
      scope: 'app',
      matchedRole: bootstrap.member_role,
      user,
      member: {
        id: bootstrap.member_id,
        email: bootstrap.member_email?.trim().toLowerCase() ?? userEmail,
        role: bootstrap.member_role,
        actorType: 'membership',
        name: null,
        tenantId: bootstrap.tenant_id,
        customerGroupId: null,
        isActive: Boolean(bootstrap.member_is_active),
        createdAt: result.member_created_at ?? null,
        updatedAt: result.member_updated_at ?? null,
      },
      tenant,
      customerGroup: null,
      activeModuleKeys: normalizeModuleKeys(bootstrap.active_module_keys),
      effectiveGrants: bootstrap.effective_grants || [],
      tenantRoleId: bootstrap.tenant_role_id ?? null,
      isAdmin: Boolean(bootstrap.is_admin),
      permissionVersion: bootstrap.permission_version ?? null,
    });

    return true;
  };

  const resolveShopLoginType = (): ShopType | null => {
    const shopTypePath =
      normalizeTenantSlug(options?.shopTypePath) ?? getShopTypePathFromRoute(route);
    return shopTypeFromPathSegment(shopTypePath);
  };

  const processShopLogin = async (userEmail: string, user: AuthUserSnapshot) => {
    const entryTenant = await resolveShopTenantEntry();

    if (!entryTenant) {
      return false;
    }

    const shopType = resolveShopLoginType();
    if (!shopType) {
      await sendBackToLogin('Shop login requires a shop type in the URL', {
        tenantId: entryTenant.id,
        tenantSlug: entryTenant.slug,
      });
      return false;
    }

    let matches;
    try {
      matches = await listShopLoginGroups(userEmail, entryTenant.id, shopType);
    } catch (error) {
      console.error('[auth:shop] Login access check failed', error);
      await sendBackToLogin('Shop login access check failed', error);
      return false;
    }

    if (matches.length === 0) {
      await sendBackToLogin(
        'No matching customer access found for this tenant route',
        {
          tenantId: entryTenant.id,
          tenantSlug: entryTenant.slug,
        },
        'wrong_tenant',
      );
      return false;
    }

    const lastGroupId = readLastShopCustomerGroupId(userEmail, entryTenant.id);
    const remembered =
      lastGroupId != null
        ? (matches.find((row) => row.customer_group_id === lastGroupId) ?? null)
        : null;
    const chosen = matches.length === 1 ? matches[0] : remembered;

    if (!chosen) {
      const first = matches[0];
      const pendingRole = mapShopRoleToAccessRole(first?.matched_role ?? '') ?? 'customer_staff';
      authStore.saveAccess({
        scope: 'shop',
        matchedRole: pendingRole,
        user,
        member: {
          id: first?.member_id ?? 0,
          email: userEmail,
          role: pendingRole,
          actorType: 'customer_group_member',
          name: first?.member_name ?? null,
          tenantId: entryTenant.id,
          customerGroupId: null,
          isActive: true,
          createdAt: first?.member_created_at ?? null,
          updatedAt: first?.member_updated_at ?? null,
        },
        tenant: {
          id: entryTenant.id,
          name: entryTenant.name,
          slug: entryTenant.slug,
          isActive: true,
        },
        customerGroup: null,
        activeModuleKeys: [],
        effectiveGrants: [],
        tenantRoleId: null,
        isAdmin: false,
        permissionVersion: null,
        savedAt: new Date().toISOString(),
      });
      tenantStore.hydrateSelectedTenantFromAuth({
        id: entryTenant.id,
        slug: entryTenant.slug,
      });

      const redirectPath =
        typeof route.query.redirect === 'string' ? route.query.redirect.trim() : '';
      await router.replace(
        getShopSelectCompanyRouteLocation(
          route,
          redirectPath ? { redirect: redirectPath } : undefined,
          undefined,
          options?.shopTypePath ?? getShopTypePathFromRoute(route),
        ),
      );
      return true;
    }

    try {
      const snapshot = await bootstrapShopCustomerGroup({
        user,
        email: userEmail,
        tenantId: entryTenant.id,
        memberId: chosen.member_id,
        shopType,
        createdAt: chosen.member_created_at,
        updatedAt: chosen.member_updated_at,
      });

      if (!snapshot) {
        await sendBackToLogin('Shop bootstrap returned no usable context', chosen);
        return false;
      }

      if (snapshot.tenant?.id !== entryTenant.id) {
        await sendBackToLogin(
          'Shop bootstrap tenant did not match the entry tenant',
          {
            snapshot,
            entryTenant,
          },
          'wrong_tenant',
        );
        return false;
      }

      await saveAndRedirect(snapshot);
      return true;
    } catch (error) {
      console.error('[auth:shop] Bootstrap fetch failed', error);
      await sendBackToLogin('Shop bootstrap fetch failed', error);
      return false;
    }
  };

  const processInvestorLogin = async (userEmail: string, user: AuthUserSnapshot) => {
    const entryTenant = await resolveShopTenantEntry();

    if (!entryTenant) {
      return false;
    }

    const { data, error } = await supabase.rpc('get_investor_bootstrap_context', {
      p_tenant_id: entryTenant.id,
    });

    if (error) {
      console.error('[auth:investor] Bootstrap fetch failed', error);
      await sendBackToLogin('Investor bootstrap fetch failed', error);
      return false;
    }

    const bootstrap = data as {
      authenticated?: boolean;
      tenant?: { id: number; name: string; slug: string; is_active?: boolean };
      investor_account?: {
        id: number;
        investor_id: number;
        email: string;
        tenant_id: number;
        is_active?: boolean;
      };
      module_keys?: string[];
      effective_grants?: Array<{ module_key: string; action: string }>;
      permission_version?: number;
    };

    if (!bootstrap?.authenticated || !bootstrap.investor_account || !bootstrap.tenant) {
      await sendBackToLogin('No investor account linked to this email', bootstrap);
      return false;
    }

    const tenant: AuthTenantSnapshot = {
      id: bootstrap.tenant.id,
      name: bootstrap.tenant.name,
      slug: bootstrap.tenant.slug,
      isActive: bootstrap.tenant.is_active ?? true,
    };
    await saveAndRedirect({
      scope: 'investor',
      matchedRole: 'investor_portal',
      user,
      member: {
        id: bootstrap.investor_account.investor_id,
        email: bootstrap.investor_account.email.trim().toLowerCase(),
        role: 'investor_portal',
        actorType: 'membership',
        name: null,
        tenantId: bootstrap.tenant.id,
        customerGroupId: null,
        isActive: Boolean(bootstrap.investor_account.is_active ?? true),
        createdAt: null,
        updatedAt: null,
      },
      tenant,
      customerGroup: null,
      activeModuleKeys: normalizeModuleKeys(bootstrap.module_keys ?? []),
      effectiveGrants: bootstrap.effective_grants ?? [],
      tenantRoleId: null,
      isAdmin: false,
      permissionVersion: bootstrap.permission_version ?? null,
    });

    return true;
  };

  const processProxyLogin = async (userEmail: string, user: AuthUserSnapshot) => {
    const entryTenant = await resolveShopTenantEntry();

    if (!entryTenant) {
      return false;
    }

    let matches;
    try {
      matches = await listProxyLoginGroups(userEmail, entryTenant.id);
    } catch (error) {
      console.error('[auth:proxy] Login access check failed', error);
      await sendBackToLogin('Proxy login access check failed', error);
      return false;
    }

    if (matches.length === 0) {
      await sendBackToLogin(
        'No matching proxy group membership for this tenant',
        {
          tenantId: entryTenant.id,
          tenantSlug: entryTenant.slug,
        },
        'wrong_tenant',
      );
      return false;
    }

    const chosen = matches.length === 1 ? matches[0] : null;

    if (!chosen) {
      const first = matches[0];
      const pendingRole =
        mapProxyRoleToAccessRole(first?.people_group_type ?? '', first?.matched_role ?? '') ??
        'proxy_customer_staff';
      authStore.saveAccess({
        scope: 'proxy',
        matchedRole: pendingRole,
        user,
        member: {
          id: first?.member_id ?? 0,
          email: userEmail,
          role: pendingRole,
          actorType: 'pp_people_group_member',
          name: first?.member_name ?? null,
          tenantId: entryTenant.id,
          customerGroupId: null,
          isActive: true,
          createdAt: first?.member_created_at ?? null,
          updatedAt: first?.member_updated_at ?? null,
        },
        tenant: {
          id: entryTenant.id,
          name: entryTenant.name,
          slug: entryTenant.slug,
          isActive: true,
        },
        customerGroup: null,
        activeModuleKeys: [],
        effectiveGrants: [],
        tenantRoleId: null,
        isAdmin: false,
        permissionVersion: null,
        savedAt: new Date().toISOString(),
      });
      tenantStore.hydrateSelectedTenantFromAuth({
        id: entryTenant.id,
        slug: entryTenant.slug,
      });

      const redirectPath =
        typeof route.query.redirect === 'string' ? route.query.redirect.trim() : '';
      const resolvedRedirectRoute = redirectPath ? router.resolve(redirectPath) : null;
      const redirectTenantSlug = resolvedRedirectRoute
        ? getTenantSlugFromRoute(resolvedRedirectRoute)
        : null;
      const safeRedirectPath =
        redirectPath &&
        redirectPath.startsWith('/') &&
        !redirectPath.startsWith('//') &&
        !redirectPath.startsWith('/\\') &&
        (!redirectTenantSlug || redirectTenantSlug === entryTenant.slug)
          ? redirectPath
          : '';
      await router.replace(
        getProxySelectGroupRouteLocation(
          route,
          safeRedirectPath ? { redirect: safeRedirectPath } : undefined,
          entryTenant.slug,
        ),
      );
      return true;
    }

    try {
      const snapshot = await bootstrapProxyPeopleGroup({
        user,
        email: userEmail,
        tenantId: entryTenant.id,
        memberId: chosen.member_id,
        createdAt: chosen.member_created_at,
        updatedAt: chosen.member_updated_at,
      });

      if (!snapshot) {
        await sendBackToLogin('Proxy bootstrap returned no usable context', chosen);
        return false;
      }

      if (snapshot.tenant?.id !== entryTenant.id) {
        await sendBackToLogin(
          'Proxy bootstrap tenant did not match the entry tenant',
          { snapshot, entryTenant },
          'wrong_tenant',
        );
        return false;
      }

      await saveAndRedirect(snapshot);
      return true;
    } catch (error) {
      console.error('[auth:proxy] Bootstrap fetch failed', error);
      await sendBackToLogin('Proxy bootstrap fetch failed', error);
      return false;
    }
  };

  const processLoginResult = async () => {
    let session: Awaited<ReturnType<typeof supabase.auth.getSession>>['data']['session'] = null;
    try {
      const { data: sessionData, error: sessionError } = await supabase.auth.getSession();
      if (sessionError) {
        await sendBackToLogin('Failed to hydrate OAuth session', sessionError);
        return false;
      }
      session = sessionData.session;
    } catch (error) {
      await sendBackToLogin('Failed to hydrate OAuth session', error);
      return false;
    }

    if (!session?.user) {
      await sendBackToLogin('No OAuth session yet on this page', {
        path: route.path,
        fullPath: route.fullPath,
        url: window.location.href,
      });
      return false;
    }

    const userEmail = session.user.email?.trim().toLowerCase() ?? '';

    if (!userEmail) {
      await sendBackToLogin('OAuth session did not include an email address', {
        userId: session.user.id,
        scope: resolvedScope,
      });
      return false;
    }

    const user = buildUserSnapshot(session, userEmail);

    if (resolvedScope === 'platform') {
      return processPlatformLogin(userEmail, user);
    }

    if (resolvedScope === 'app') {
      return processAppLogin(userEmail, user);
    }

    if (resolvedScope === 'investor') {
      return processInvestorLogin(userEmail, user);
    }

    if (resolvedScope === 'proxy') {
      return processProxyLogin(userEmail, user);
    }

    return processShopLogin(userEmail, user);
  };

  const handleGoogleLogin = async () => {
    isLoading.value = true;
    const callbackBaseUrl = getOAuthCallbackBaseUrl();
    const callbackSearchParams = new URLSearchParams({
      scope: resolvedScope,
    });
    const redirectPath =
      typeof route.query.redirect === 'string' ? route.query.redirect.trim() : '';
    const tenantSlug = normalizeTenantSlug(options?.tenantSlug) ?? getTenantSlugFromRoute(route);

    if (redirectPath) {
      callbackSearchParams.set('redirect', redirectPath);
    }

    if (
      (resolvedScope === 'shop' ||
        resolvedScope === 'app' ||
        resolvedScope === 'investor' ||
        resolvedScope === 'proxy') &&
      tenantSlug
    ) {
      callbackSearchParams.set('tenant_slug', tenantSlug);
    }

    if (resolvedScope === 'shop') {
      const shopType =
        normalizeTenantSlug(options?.shopTypePath) ?? getShopTypePathFromRoute(route);
      if (shopType) {
        callbackSearchParams.set('shop_type', shopType);
      }
    }

    const { data, error } = await supabase.auth.signInWithOAuth({
      provider: 'google',
      options: {
        redirectTo: `${callbackBaseUrl}/auth/callback?${callbackSearchParams.toString()}`,
      },
    });

    isLoading.value = false;

    if (error) {
      console.error(`[auth:${resolvedScope}] Google OAuth error`, error);
      return;
    }

  };

  return {
    handleGoogleLogin,
    isLoading,
    processLoginResult,
  };
}
