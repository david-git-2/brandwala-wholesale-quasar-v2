// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ref } from 'vue';

const {
  toggleMutateMock,
  updateMutateMock,
  softDeleteMutateAsyncMock,
  bulkSoftDeleteMutateAsyncMock,
  fetchNextPageMock,
  itemsRef,
  isLoadingRef,
} = vi.hoisted(() => ({
  toggleMutateMock: vi.fn(),
  updateMutateMock: vi.fn(),
  softDeleteMutateAsyncMock: vi.fn(),
  bulkSoftDeleteMutateAsyncMock: vi.fn(),
  fetchNextPageMock: vi.fn(),
  itemsRef: { value: [] as any[] },
  isLoadingRef: { value: false },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('src/modules/tenant/stores/tenantStore', () => ({
  useTenantStore: () => ({ items: [] }),
}));

vi.mock('../../composables/useTasksQuery', () => ({
  useTasksQuery: () => ({
    items: ref(itemsRef.value),
    isLoading: ref(isLoadingRef.value),
    hasNextPage: ref(false),
    isFetchingNextPage: ref(false),
    fetchNextPage: fetchNextPageMock,
  }),
}));

vi.mock('../../composables/useTaskMutations', () => ({
  useTaskMutations: () => ({
    toggleTaskStatus: { mutate: toggleMutateMock, isPending: ref(false) },
    updateTask: { mutate: updateMutateMock, isPending: ref(false) },
    softDeleteTask: { mutateAsync: softDeleteMutateAsyncMock, isPending: ref(false) },
    bulkSoftDeleteTasks: { mutateAsync: bulkSoftDeleteMutateAsyncMock, isPending: ref(false) },
  }),
}));

vi.mock('../../composables/useTaskProjects', () => ({
  useTaskProjects: () => ({
    projects: ref([{ id: 1, tenant_id: 10, name: 'Logistics', slug: 'logistics', created_at: '' }]),
  }),
}));

vi.mock('../../composables/useAppTenantMembers', () => ({
  useAppTenantMembers: () => ({
    members: ref([{ user_id: 'u1', email: 'ali@acme.com', name: 'Ali', role: 'admin' }]),
  }),
}));

import TasksPage from '../TasksPage.vue';

const makeTask = (overrides: Record<string, unknown> = {}) => ({
  id: 1,
  tenant_id: 10,
  entry_type: 'task',
  title: 'Verify invoice',
  description: null,
  status: 'todo',
  priority: 'high',
  due_date: null,
  project_slug: 'logistics',
  created_by_user_id: 'u1',
  created_by: 'ali@acme.com',
  assigned_user_ids: ['u1'],
  created_at: '2026-12-01',
  updated_at: '2026-12-01',
  ...overrides,
});

const mountPage = () =>
  mount(TasksPage, {
    global: {
      plugins: [Quasar],
      stubs: {
        QPage: { template: '<div><slot /></div>' },
        FilterSidebar: true,
        TaskDetailDrawer: true,
        TaskConfigDialog: true,
        TaskFiltersBar: true,
        TaskRowSquares: true,
      },
    },
  });

describe('TasksPage', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    itemsRef.value = [];
    isLoadingRef.value = false;
  });

  it('renders empty state when there are no entries', async () => {
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('No entries yet');
  });

  it('renders tasks and toggles task status from todo to done', async () => {
    itemsRef.value = [makeTask({ id: 10, status: 'todo' })];
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Verify invoice');
    expect(wrapper.text()).toContain('Logistics');

    await wrapper.findComponent({ name: 'TaskEntrySignifier' }).vm.$emit('toggle');
    expect(toggleMutateMock).toHaveBeenCalledWith({ taskId: 10, nextStatus: 'done' });
  });

  it('does not toggle non-task entries (events/notes)', async () => {
    itemsRef.value = [makeTask({ id: 11, entry_type: 'note', status: null })];
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.findComponent({ name: 'TaskEntrySignifier' }).vm.$emit('toggle');
    expect(toggleMutateMock).not.toHaveBeenCalled();
  });

  it('ignores status change when selected status matches current status', async () => {
    const task = makeTask({ id: 12, status: 'todo' });
    itemsRef.value = [task];
    const wrapper = mountPage();
    await flushPromises();

    (wrapper.vm as unknown as { onChangeStatus: (t: any, s: string) => void }).onChangeStatus(
      task,
      'todo',
    );
    expect(updateMutateMock).not.toHaveBeenCalled();

    (wrapper.vm as unknown as { onChangeStatus: (t: any, s: string) => void }).onChangeStatus(
      task,
      'in_progress',
    );
    expect(updateMutateMock).toHaveBeenCalledWith({ taskId: 12, status: 'in_progress' });
  });

  it('shows row delete icon only for done tasks and deletes on confirm', async () => {
    itemsRef.value = [
      makeTask({ id: 21, status: 'todo', title: 'Todo task' }),
      makeTask({ id: 22, status: 'done', title: 'Done task' }),
    ];
    const wrapper = mountPage();
    await flushPromises();

    const deleteButtons = wrapper.findAll('[data-test="task-row-delete"]');
    expect(deleteButtons).toHaveLength(1);

    await deleteButtons[0]!.trigger('click');
    await wrapper.findComponent({ name: 'TfConfirmDialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(softDeleteMutateAsyncMock).toHaveBeenCalledWith(22);
  });

  it('supports multiselect checkboxes and bulk-deletes selected done tasks', async () => {
    itemsRef.value = [
      makeTask({ id: 31, status: 'todo', title: 'Open task' }),
      makeTask({ id: 32, status: 'done', title: 'Done 1' }),
      makeTask({ id: 33, status: 'done', title: 'Done 2' }),
    ];
    const wrapper = mountPage();
    await flushPromises();

    const checkboxes = wrapper.findAll('[data-test="task-row-checkbox"]');
    expect(checkboxes).toHaveLength(3);

    await checkboxes[1]!.trigger('click');
    await checkboxes[2]!.trigger('click');
    await flushPromises();

    const bulkBtn = wrapper.find('[data-test="tasks-bulk-delete"]');
    expect(bulkBtn.exists()).toBe(true);
    expect(bulkBtn.text()).toContain('Delete (2)');

    await bulkBtn.trigger('click');
    await wrapper.findComponent({ name: 'TfConfirmDialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(bulkSoftDeleteMutateAsyncMock).toHaveBeenCalledWith([32, 33]);
  });
});
