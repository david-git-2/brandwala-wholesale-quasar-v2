import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, signOutMock, getSessionMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  signOutMock: vi.fn(),
  getSessionMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    auth: {
      signOut: signOutMock,
      getSession: getSessionMock,
    },
  },
}));

import { useAuthStore } from './stores/authStore';

describe('Auth Security, Freshness & Grant Hardening (TC-5.2, TC-10.1, TC-15)', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    if (typeof localStorage !== 'undefined') {
      localStorage.clear();
    }
    if (typeof sessionStorage !== 'undefined') {
      sessionStorage.clear();
    }
  });

  it('TC-5.2: investor silentRebootstrap clears access when investor_portal module is disabled (module_keys: [])', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({
      scope: 'investor',
      matchedRole: 'investor_portal',
      user: {
        id: 'u-inv',
        email: 'ceo@acme.co',
        fullName: 'CEO',
        avatarUrl: null,
        provider: 'google',
      },
      member: {
        id: 10,
        email: 'ceo@acme.co',
        role: 'investor_portal',
        actorType: 'membership',
        name: null,
        tenantId: 1,
        customerGroupId: null,
        isActive: true,
        createdAt: null,
        updatedAt: null,
      },
      tenant: { id: 1, name: 'Acme', slug: 'acme', isActive: true },
      customerGroup: null,
      activeModuleKeys: ['investor_portal'],
      effectiveGrants: [{ module_key: 'investor_portal', action: 'view' }],
      tenantRoleId: null,
      isAdmin: false,
      permissionVersion: 1,
      savedAt: new Date().toISOString(),
    });

    rpcMock.mockResolvedValueOnce({
      data: {
        authenticated: true,
        tenant: { id: 1, name: 'Acme', slug: 'acme', is_active: true },
        investor_account: { id: 10, investor_id: 10, email: 'ceo@acme.co', tenant_id: 1, is_active: true },
        module_keys: [],
        effective_grants: [],
        permission_version: 2,
      },
      error: null,
    });

    const ok = await authStore.silentRebootstrap();
    expect(ok).toBe(false);
  });

  it('TC-10.1: platform checkFreshness does not early-return when tenant is null', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({
      scope: 'platform',
      matchedRole: 'superadmin',
      user: {
        id: 'u-super',
        email: 'super@sys.com',
        fullName: 'Super',
        avatarUrl: null,
        provider: 'google',
      },
      member: {
        id: 1,
        email: 'super@sys.com',
        role: 'superadmin',
        actorType: 'membership',
        name: null,
        tenantId: null,
        customerGroupId: null,
        isActive: true,
        createdAt: null,
        updatedAt: null,
      },
      tenant: null,
      customerGroup: null,
      activeModuleKeys: [],
      effectiveGrants: [],
      tenantRoleId: null,
      isAdmin: true,
      permissionVersion: null,
      savedAt: new Date().toISOString(),
    });

    rpcMock.mockResolvedValueOnce({ data: false, error: null });

    await authStore.checkFreshness();
    expect(rpcMock).toHaveBeenCalled();
  });

  it('TC-15: investor silentRebootstrap uses backend effective_grants instead of fabricating investor_portal:view', async () => {
    const authStore = useAuthStore();
    authStore.saveAccess({
      scope: 'investor',
      matchedRole: 'investor_portal',
      user: {
        id: 'u-inv',
        email: 'ceo@acme.co',
        fullName: 'CEO',
        avatarUrl: null,
        provider: 'google',
      },
      member: {
        id: 10,
        email: 'ceo@acme.co',
        role: 'investor_portal',
        actorType: 'membership',
        name: null,
        tenantId: 1,
        customerGroupId: null,
        isActive: true,
        createdAt: null,
        updatedAt: null,
      },
      tenant: { id: 1, name: 'Acme', slug: 'acme', isActive: true },
      customerGroup: null,
      activeModuleKeys: ['investor_portal'],
      effectiveGrants: [{ module_key: 'investor_portal', action: 'view' }],
      tenantRoleId: null,
      isAdmin: false,
      permissionVersion: 1,
      savedAt: new Date().toISOString(),
    });

    rpcMock.mockResolvedValueOnce({
      data: {
        authenticated: true,
        tenant: { id: 1, name: 'Acme', slug: 'acme', is_active: true },
        investor_account: { id: 10, investor_id: 10, email: 'ceo@acme.co', tenant_id: 1, is_active: true },
        module_keys: ['investor_portal'],
        effective_grants: [],
        permission_version: 2,
      },
      error: null,
    });

    await authStore.silentRebootstrap();
    expect(authStore.effectiveGrants).toEqual([]);
  });
});
