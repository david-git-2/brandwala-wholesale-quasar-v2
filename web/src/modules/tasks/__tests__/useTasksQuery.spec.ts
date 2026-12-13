// @vitest-environment jsdom
import { QueryClient, VueQueryPlugin } from '@tanstack/vue-query';
import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { defineComponent, ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import type { TaskFilters } from '../types';

const { listMock, authState } = vi.hoisted(() => ({
  listMock: vi.fn(),
  authState: {
    selectedTenant: { id: 10 } as { id: number } | null,
  },
}));

vi.mock('../repositories/tasksRepository', () => ({
  tasksRepository: { listTasksCursor: listMock },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

import { useTasksQuery } from '../composables/useTasksQuery';
import { tasksQueryKeys } from '../shared/queryKeys/tasksQueryKeys';

const filters = (): TaskFilters => ({
  entryType: 'all',
  status: 'all',
  priority: 'all',
  assignedUserId: null,
  projectSlug: null,
  search: '  needle  ',
  overdue: true,
});

function setupQuery() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  let api!: ReturnType<typeof useTasksQuery>;
  const Host = defineComponent({
    setup() {
      api = useTasksQuery(ref(filters()));
      return () => null;
    },
  });
  mount(Host, {
    global: { plugins: [[VueQueryPlugin, { queryClient }]] },
  });
  return { api, queryClient };
}

describe('useTasksQuery', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    authState.selectedTenant = { id: 10 };
    listMock.mockResolvedValue({ items: [], nextCursor: null });
  });

  it('does not fetch when tenant is missing', async () => {
    authState.selectedTenant = null;
    setupQuery();
    await flushPromises();
    expect(listMock).not.toHaveBeenCalled();
  });

  it('puts overdue and trimmed search on the list query key', () => {
    const key = tasksQueryKeys.list(10, filters());
    expect(key[3]).toMatchObject({ overdue: true, search: 'needle' });
  });

  it('drops duplicate ids across pages', async () => {
    listMock.mockResolvedValueOnce({
      items: [
        {
          id: 1,
          tenant_id: 10,
          entry_type: 'task',
          title: 'A',
          description: null,
          status: 'todo',
          priority: 'low',
          due_date: null,
          project_slug: null,
          created_by_user_id: 'u',
          created_by: 'u@x.com',
          assigned_user_ids: [],
          created_at: '2026-12-01',
          updated_at: '2026-12-01',
        },
        {
          id: 1,
          tenant_id: 10,
          entry_type: 'task',
          title: 'A dup',
          description: null,
          status: 'todo',
          priority: 'low',
          due_date: null,
          project_slug: null,
          created_by_user_id: 'u',
          created_by: 'u@x.com',
          assigned_user_ids: [],
          created_at: '2026-12-01',
          updated_at: '2026-12-01',
        },
      ],
      nextCursor: null,
    });

    const { api } = setupQuery();
    await flushPromises();
    expect(api.items.value).toHaveLength(1);
    expect(api.items.value[0]?.title).toBe('A');
  });
});
