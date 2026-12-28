// @vitest-environment jsdom
import { QueryClient, VueQueryPlugin } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { QLayout, QPageContainer, Quasar } from 'quasar';
import { defineComponent, h } from 'vue';
import { createMemoryHistory, createRouter } from 'vue-router';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { listGroupsMock, listMembersMock } = vi.hoisted(() => {
  const createMemStorage = (): Storage => {
    const store = new Map<string, string>();
    return {
      get length() { return store.size; },
      clear() { store.clear(); },
      getItem(key: string) { return store.has(key) ? store.get(key)! : null; },
      key(index: number) { return Array.from(store.keys())[index] ?? null; },
      removeItem(key: string) { store.delete(key); },
      setItem(key: string, value: string) { store.set(key, String(value)); },
    };
  };
  const ls = createMemStorage();
  const ss = createMemStorage();
  vi.stubGlobal('localStorage', ls);
  vi.stubGlobal('sessionStorage', ss);
  if (typeof window !== 'undefined') {
    Object.defineProperty(window, 'localStorage', { configurable: true, value: ls });
    Object.defineProperty(window, 'sessionStorage', { configurable: true, value: ss });
    Object.defineProperty(window, 'innerWidth', { configurable: true, value: 1280 });
  }
  vi.stubGlobal(
    'ResizeObserver',
    class ResizeObserver {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  return {
    listGroupsMock: vi.fn(),
    listMembersMock: vi.fn(),
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

vi.mock('../../repositories/ppPeopleRepository', () => ({
  ppPeopleRepository: {
    listGroups: listGroupsMock,
    listMembers: listMembersMock,
    createGroup: vi.fn(),
    updateGroupProfitRate: vi.fn(),
    createMember: vi.fn(),
  },
}));

vi.mock('src/modules/people/composables/useProfileCashMovementNav', () => ({
  useProfileCashMovementNav: () => ({ goToCashMovement: vi.fn() }),
}));

import { useAuthStore, type AuthAccessSnapshot } from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyPeopleGroupsPanel from '../ProxyPeopleGroupsPanel.vue';
import PpPeopleGroupDrawer from '../PpPeopleGroupDrawer.vue';

function buildSnapshot(): AuthAccessSnapshot {
  return {
    scope: 'app',
    matchedRole: 'owner',
    savedAt: new Date().toISOString(),
    user: {
      id: 'u-1',
      email: 'owner@acme.test',
      fullName: 'Owner User',
      avatarUrl: null,
      provider: 'google',
    },
    member: {
      id: 1,
      email: 'owner@acme.test',
      role: 'owner',
      actorType: 'membership',
      name: 'Owner User',
      tenantId: 10,
      customerGroupId: null,
      isActive: true,
      createdAt: null,
      updatedAt: null,
    },
    tenant: { id: 10, name: 'Acme', slug: 'acme', isActive: true },
    customerGroup: null,
    activeModuleKeys: ['proxy_purchase'],
    effectiveGrants: [],
    tenantRoleId: null,
    isAdmin: true,
    permissionVersion: 1,
  };
}

describe('PpPeopleGroupDrawer on ProxyPeopleGroupsPanel', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());
    listGroupsMock.mockReset();
    listMembersMock.mockReset();
    listGroupsMock.mockResolvedValue([
      {
        id: 42,
        tenant_id: 10,
        name: 'VIP Customer',
        type: 'customer',
        profit_rate: 10,
        member_count: 1,
        profile_id: 99,
      },
    ]);
    listMembersMock.mockResolvedValue([
      {
        id: 7,
        group_id: 42,
        name: 'Alice',
        email: 'alice@vip.test',
        role: 'admin',
      },
    ]);
  });

  it('keeps the customer details drawer open when route query updates with groupId and drawerTab', async () => {
    const router = createRouter({
      history: createMemoryHistory(),
      routes: [
        {
          path: '/app/proxy-purchase/config',
          name: 'proxy-purchase-config-page',
          component: defineComponent({
            setup() {
              return () =>
                h(QLayout, { view: 'hHh lpR fFf' }, () =>
                  h(QPageContainer, null, () => h(ProxyPeopleGroupsPanel)),
                );
            },
          }),
        },
      ],
    });

    await router.push('/app/proxy-purchase/config?peopleTab=customer');
    await router.isReady();

    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });

    const Host = defineComponent({
      setup() {
        return () => h(router.currentRoute.value.matched[0]!.components!.default as ReturnType<typeof defineComponent>);
      },
    });

    const wrapper = mount(Host, {
      global: {
        plugins: [Quasar, router, [VueQueryPlugin, { queryClient }]],
        stubs: {
          ProfileOperatingAccountPanel: true,
          ProfileCashLocationsPanel: true,
        },
      },
    });

    await flushPromises();

    const row = wrapper.find('.tf-entity-list-item');
    expect(row.exists()).toBe(true);

    await row.trigger('click');
    await flushPromises();

    expect(router.currentRoute.value.query.groupId).toBe('42');
    const drawer = wrapper.findComponent(PpPeopleGroupDrawer);
    expect(drawer.props('modelValue')).toBe(true);
    expect(drawer.props('group')?.id).toBe(42);

    // Switching to Members tab also updates route.query.drawerTab; drawer must stay open.
    const membersTab = drawer.findAll('[role="tab"]').find((t) => t.text().includes('Members'));
    expect(membersTab).toBeDefined();
    await membersTab!.trigger('click');
    await flushPromises();

    expect(router.currentRoute.value.query.drawerTab).toBe('members');
    expect(drawer.props('modelValue')).toBe(true);
    expect(drawer.text()).toContain('alice@vip.test');
  });
});
