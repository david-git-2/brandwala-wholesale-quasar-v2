// @vitest-environment jsdom
import { QueryClient, VueQueryPlugin } from '@tanstack/vue-query';
import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';

const {
  rpcMock,
  authState,
  showSuccessNotificationMock,
  showErrorNotificationMock,
} = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  authState: {
    selectedTenant: { id: 10 } as { id: number } | null,
  },
  showSuccessNotificationMock: vi.fn(),
  showErrorNotificationMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
  },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessNotificationMock,
  showErrorNotification: showErrorNotificationMock,
}));

import { commentsRepository } from '../repositories/commentsRepository';
import { useCommentMutations } from '../composables/useCommentMutations';

function setupComposable(entityType = 'shop_order', entityId: string | null = 'order-1') {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
  });
  const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
  let api!: ReturnType<typeof useCommentMutations>;

  const Host = defineComponent({
    setup() {
      api = useCommentMutations(ref(entityType), ref(entityId));
      return () => null;
    },
  });

  mount(Host, {
    global: {
      plugins: [[VueQueryPlugin, { queryClient }]],
    },
  });

  return { api, invalidateSpy };
}

describe('commentsRepository & useCommentMutations', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    authState.selectedTenant = { id: 10 };
  });

  it('commentsRepository.listComments filters out malformed rows', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [
        { id: 1, body: 'Valid comment', created_by: 'a@b.com', created_at: '2026-12-01' },
        { id: 'bad', body: 'Missing numeric id' },
        null,
      ],
      error: null,
    });

    const rows = await commentsRepository.listComments({
      tenantId: 10,
      entityType: 'shop_order',
      entityId: '100',
    });

    expect(rows).toHaveLength(1);
    expect(rows[0]?.id).toBe(1);
  });

  it('commentsRepository.addComment throws when response is invalid', async () => {
    rpcMock.mockResolvedValueOnce({ data: null, error: null });

    await expect(
      commentsRepository.addComment({
        tenantId: 10,
        entityType: 'shop_order',
        entityId: '100',
        body: 'Hello',
      }),
    ).rejects.toThrow('Invalid comment response.');
  });

  it('addComment rejects with "Tenant or entity not ready." when entityId is blank', async () => {
    const { api } = setupComposable('shop_order', '   ');

    await expect(api.addComment.mutateAsync('Hello')).rejects.toThrow(
      'Tenant or entity not ready.',
    );
    expect(rpcMock).not.toHaveBeenCalled();
    expect(showErrorNotificationMock).toHaveBeenCalledWith('Tenant or entity not ready.');
  });

  it('addComment calls RPC, notifies, and invalidates list', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { id: 9, body: 'Shipped', created_by: 'ops@acme.com', created_at: '2026-12-01' },
      error: null,
    });

    const { api, invalidateSpy } = setupComposable('shop_order', '100');
    await api.addComment.mutateAsync('Shipped');

    expect(rpcMock).toHaveBeenCalledWith('add_comment', {
      p_tenant_id: 10,
      p_entity_type: 'shop_order',
      p_entity_id: '100',
      p_body: 'Shipped',
    });
    expect(showSuccessNotificationMock).toHaveBeenCalledWith('Comment added.');
    expect(invalidateSpy).toHaveBeenCalled();
  });
});
