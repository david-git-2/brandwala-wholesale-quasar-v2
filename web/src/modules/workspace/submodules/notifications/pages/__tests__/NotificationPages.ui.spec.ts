// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  authState,
  notificationStoreMock,
  getMyPrefsMock,
  savePushMock,
  deletePushMock,
  upsertPrefsMock,
  requestTokenMock,
  revokeTokenMock,
  getStoredTokenMock,
  showErrorNotificationMock,
  showSuccessNotificationMock,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  authState: {
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
  },
  notificationStoreMock: {
    inboxItems: [] as any[],
    inboxLoading: false,
    unreadCount: 0,
    unreadOnly: false,
    page: 1,
    totalPages: 1,
    loadPage: vi.fn(),
    setUnreadOnly: vi.fn(),
    markAllRead: vi.fn(),
    markRead: vi.fn(),
  },
  getMyPrefsMock: vi.fn(),
  savePushMock: vi.fn(),
  deletePushMock: vi.fn(),
  upsertPrefsMock: vi.fn(),
  requestTokenMock: vi.fn(),
  revokeTokenMock: vi.fn(),
  getStoredTokenMock: vi.fn(),
  showErrorNotificationMock: vi.fn(),
  showSuccessNotificationMock: vi.fn(),
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({ push: routerPushMock }),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('../../stores/notificationStore', () => ({
  useNotificationStore: () => notificationStoreMock,
}));

vi.mock('../../repositories/notificationRepository', () => ({
  notificationRepository: {
    getMyNotificationPreferences: getMyPrefsMock,
    saveMyPushSubscription: savePushMock,
    deleteMyPushSubscription: deletePushMock,
    upsertMyNotificationPreferences: upsertPrefsMock,
  },
}));

vi.mock('../../utils/firebaseMessaging', () => ({
  isFirebaseConfigured: () => true,
  requestWebPushToken: requestTokenMock,
  revokeWebPushToken: revokeTokenMock,
  getStoredPushToken: getStoredTokenMock,
}));

vi.mock('src/utils/appFeedback', () => ({
  showErrorNotification: showErrorNotificationMock,
  showSuccessNotification: showSuccessNotificationMock,
}));

import NotificationInboxPage from '../NotificationInboxPage.vue';
import NotificationPreferencesPage from '../NotificationPreferencesPage.vue';

describe('NotificationInboxPage', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    authState.tenantId = 10;
    authState.tenantSlug = 'acme';
    notificationStoreMock.inboxItems = [];
    notificationStoreMock.unreadCount = 2;
    notificationStoreMock.totalPages = 1;
    notificationStoreMock.loadPage.mockResolvedValue(undefined);
    notificationStoreMock.markAllRead.mockResolvedValue(undefined);
    notificationStoreMock.markRead.mockResolvedValue(undefined);
  });

  it('loads page 1 on mount and filters unread items on toggle', async () => {
    const wrapper = mount(NotificationInboxPage, {
      global: { plugins: [Quasar], stubs: { QPage: { template: '<div><slot /></div>' }, NotificationList: true } },
    });
    await flushPromises();

    expect(notificationStoreMock.loadPage).toHaveBeenCalledWith(10, 1);

    await wrapper.findComponent({ name: 'QToggle' }).vm.$emit('update:model-value', true);
    await flushPromises();

    expect(notificationStoreMock.setUnreadOnly).toHaveBeenCalledWith(true);
    expect(notificationStoreMock.loadPage).toHaveBeenLastCalledWith(10, 1);
  });

  it('marks unread notification read and navigates to tenant-prefixed link on select', async () => {
    const wrapper = mount(NotificationInboxPage, {
      global: { plugins: [Quasar], stubs: { QPage: { template: '<div><slot /></div>' }, NotificationList: true } },
    });
    await flushPromises();

    await wrapper.findComponent({ name: 'NotificationList' }).vm.$emit('select', {
      notification_id: 'n-1',
      is_unread: true,
      link_path: '/app/orders/55',
    });
    await flushPromises();

    expect(notificationStoreMock.markRead).toHaveBeenCalledWith('n-1');
    expect(routerPushMock).toHaveBeenCalledWith('/acme/app/orders/55');
  });
});

describe('NotificationPreferencesPage', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    getMyPrefsMock.mockResolvedValue({ channel_push: false });
    savePushMock.mockResolvedValue({ success: true });
    deletePushMock.mockResolvedValue({ success: true });
    upsertPrefsMock.mockResolvedValue({ success: true });
    requestTokenMock.mockResolvedValue({ token: 'fcm-tok', permission: 'granted' });
    revokeTokenMock.mockResolvedValue(undefined);
    getStoredTokenMock.mockReturnValue('fcm-tok');
  });

  it('enables browser alerts when permission granted and token saved', async () => {
    const wrapper = mount(NotificationPreferencesPage, {
      global: { plugins: [Quasar], stubs: { QPage: { template: '<div><slot /></div>' } } },
    });
    await flushPromises();

    getMyPrefsMock.mockResolvedValueOnce({ channel_push: true });
    await wrapper.findComponent({ name: 'QToggle' }).vm.$emit('update:model-value', true);
    await flushPromises();

    expect(requestTokenMock).toHaveBeenCalled();
    expect(savePushMock).toHaveBeenCalledWith('fcm-tok');
    expect(showSuccessNotificationMock).toHaveBeenCalledWith('Browser alerts enabled');
  });

  it('reverts toggle and shows error when permission is denied', async () => {
    requestTokenMock.mockResolvedValueOnce({ token: null, permission: 'denied' });

    const wrapper = mount(NotificationPreferencesPage, {
      global: { plugins: [Quasar], stubs: { QPage: { template: '<div><slot /></div>' } } },
    });
    await flushPromises();

    await wrapper.findComponent({ name: 'QToggle' }).vm.$emit('update:model-value', true);
    await flushPromises();

    expect(savePushMock).not.toHaveBeenCalled();
    expect(showErrorNotificationMock).toHaveBeenCalledWith(
      'Allow alerts in your browser settings to enable browser alerts.',
    );
  });

  it('does not throw unhandled rejection if loadPreferences fails in finally block', async () => {
    const wrapper = mount(NotificationPreferencesPage, {
      global: { plugins: [Quasar], stubs: { QPage: { template: '<div><slot /></div>' } } },
    });
    await flushPromises();

    getMyPrefsMock.mockRejectedValueOnce(new Error('Prefs reload failed'));

    // BUG-HUNT: onTogglePush finally block awaits loadPreferences() without try/catch
    await expect(
      (wrapper.vm as unknown as { onTogglePush: (v: boolean) => Promise<void> }).onTogglePush(true),
    ).resolves.not.toThrow();
  });
});
