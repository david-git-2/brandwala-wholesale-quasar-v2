// @vitest-environment jsdom
import { QueryClient, VueQueryPlugin } from '@tanstack/vue-query';
import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { defineComponent } from 'vue';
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

import { useTaskMutations } from '../composables/useTaskMutations';

function setupComposable() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
  });
  const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
  let api!: ReturnType<typeof useTaskMutations>;

  const Host = defineComponent({
    setup() {
      api = useTaskMutations();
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

describe('useTaskMutations', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    authState.selectedTenant = { id: 10 };
  });

  it('creates a task and invalidates task list queries', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        id: 1,
        tenant_id: 10,
        entry_type: 'task',
        title: 'Pack shipment',
        status: 'todo',
        created_by_user_id: 'u1',
        created_by: 'u1@example.com',
        assigned_user_ids: [],
        created_at: '2026-12-01T00:00:00Z',
        updated_at: '2026-12-01T00:00:00Z',
      },
      error: null,
    });

    const { api, invalidateSpy } = setupComposable();
    const created = await api.createTask.mutateAsync({
      entryType: 'task',
      title: 'Pack shipment',
    });

    expect(created.id).toBe(1);
    expect(showSuccessNotificationMock).toHaveBeenCalledWith('Entry created.');
    expect(invalidateSpy).toHaveBeenCalled();
  });

  it('rejects with "Tenant not ready." and notifies when selectedTenant is null', async () => {
    authState.selectedTenant = null;
    const { api } = setupComposable();

    await expect(
      api.createTask.mutateAsync({ entryType: 'task', title: 'Orphan task' }),
    ).rejects.toThrow('Tenant not ready.');

    expect(rpcMock).not.toHaveBeenCalled();
    expect(showErrorNotificationMock).toHaveBeenCalledWith('Tenant not ready.');
  });

  it('toggles task status and handles RPC errors without showing success toast', async () => {
    rpcMock.mockResolvedValueOnce({
      data: null,
      error: new Error('Permission denied'),
    });

    const { api } = setupComposable();
    await expect(
      api.toggleTaskStatus.mutateAsync({ taskId: 5, nextStatus: 'done' }),
    ).rejects.toThrow('Permission denied');

    expect(showSuccessNotificationMock).not.toHaveBeenCalled();
    expect(showErrorNotificationMock).toHaveBeenCalledWith('Permission denied');
  });
});
