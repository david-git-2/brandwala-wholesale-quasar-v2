import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

if (typeof globalThis.document === 'undefined') {
  (globalThis as Record<string, unknown>).document = {
    visibilityState: 'visible',
    addEventListener: vi.fn(),
    removeEventListener: vi.fn(),
  };
}

const { rpcMock, removeChannelMock, channelMock, showErrorNotificationMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  removeChannelMock: vi.fn(),
  channelMock: vi.fn(),
  showErrorNotificationMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    channel: channelMock,
    removeChannel: removeChannelMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  showErrorNotification: showErrorNotificationMock,
}));

vi.mock('../notificationsFeature', () => ({
  NOTIFICATIONS_ENABLED: true,
}));

import { useNotificationStore } from '../stores/notificationStore';
import { resolveNotificationLink } from '../utils/resolveNotificationLink';

describe('resolveNotificationLink', () => {
  it('returns null for null/undefined/empty linkPath', () => {
    expect(resolveNotificationLink(null, 'acme')).toBeNull();
    expect(resolveNotificationLink(undefined, 'acme')).toBeNull();
    expect(resolveNotificationLink('', 'acme')).toBeNull();
  });

  it('prefixes /app/ and /shop/ paths with tenantSlug', () => {
    expect(resolveNotificationLink('/app/orders/12', 'acme')).toBe('/acme/app/orders/12');
    expect(resolveNotificationLink('/shop/cart', 'acme')).toBe('/acme/shop/cart');
  });

  it('leaves non-app/non-shop paths or missing tenantSlug unchanged', () => {
    expect(resolveNotificationLink('/admin/tenants/1', 'acme')).toBe('/admin/tenants/1');
    expect(resolveNotificationLink('/app/orders/12', null)).toBe('/app/orders/12');
  });
});

describe('useNotificationStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('optimistically marks notification read and rolls back on failure', async () => {
    const store = useNotificationStore();
    store.inboxItems = [
      {
        notification_id: 'n1',
        event_type: 'order_created',
        title: 'New order',
        body: 'Order #1',
        link_path: '/app/orders/1',
        created_at: '2026-12-01T00:00:00Z',
        read_at: null,
        is_unread: true,
        metadata: {},
      },
    ];
    store.unreadCount = 1;

    rpcMock.mockResolvedValueOnce({
      data: { success: false, error: 'DB failure' },
      error: null,
    });

    await store.markRead('n1');

    expect(store.unreadCount).toBe(1);
    expect(store.inboxItems[0]?.is_unread).toBe(true);
    expect(store.inboxItems[0]?.read_at).toBeNull();
    expect(showErrorNotificationMock).toHaveBeenCalledWith('DB failure');
  });

  it('optimistically marks all read and rolls back when RPC errors', async () => {
    const store = useNotificationStore();
    store.previewItems = [
      {
        notification_id: 'n1',
        event_type: 'order_created',
        title: 'New order',
        body: 'Order #1',
        link_path: null,
        created_at: '2026-12-01T00:00:00Z',
        read_at: null,
        is_unread: true,
        metadata: {},
      },
    ];
    store.unreadCount = 3;

    rpcMock.mockResolvedValueOnce({
      data: null,
      error: new Error('Network error'),
    });

    await store.markAllRead(10);

    expect(store.unreadCount).toBe(3);
    expect(store.previewItems[0]?.is_unread).toBe(true);
    expect(showErrorNotificationMock).toHaveBeenCalledWith('Network error');
  });

  it('ignores stale loadPage response after switching tenant / reset', async () => {
    const store = useNotificationStore();
    let resolveFirst!: (val: unknown) => void;
    const firstPromise = new Promise((resolve) => {
      resolveFirst = resolve;
    });

    rpcMock.mockReturnValueOnce(firstPromise);

    const p1 = store.loadPage(10, 1);
    store.reset();
    resolveFirst({
      data: {
        data: [
          {
            notification_id: 'old-tenant-n1',
            event_type: 'x',
            title: 'Old tenant',
            body: '',
            link_path: null,
            created_at: '2026-12-01',
            read_at: null,
            is_unread: true,
            metadata: {},
          },
        ],
        meta: { total_count: 1, page: 1, page_size: 20, total_pages: 1, unread_count: 1 },
      },
      error: null,
    });
    await p1;

    // BUG-HUNT: notificationStore.loadPage has no stale-request/reset guard, so old tenant items overwrite state after reset()
    expect(store.inboxItems).toEqual([]);
  });
});
