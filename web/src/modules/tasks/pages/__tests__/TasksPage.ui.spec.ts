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

const authState = vi.hoisted(() => ({
  user: { id: 'u-me', email: 'me@acme.com', fullName: 'Me', avatarUrl: null, provider: null },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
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

const routerReplaceMock = vi.fn();
const routeState = vi.hoisted(() => ({
  query: {} as Record<string, string>,
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ replace: routerReplaceMock }),
}));

import TasksPage from '../TasksPage.vue';
import WorkspaceTasksPanel from '../../components/WorkspaceTasksPanel.vue';
import { isCommonsTaskNotDone, loadCommonsTasks } from '../../commons/loadCommonsTasks';

function workspaceVm(wrapper: ReturnType<typeof mountPage>) {
  return wrapper.findComponent(WorkspaceTasksPanel).vm as unknown as {
    filters: { assignedUserId: string | null; overdue: boolean };
    groupBy: string;
    onChangeStatus: (t: unknown, s: string) => void;
  };
}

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
        TfDrawerSectionTabs: true,
        CommonsTasksPanel: true,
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
    routeState.query = {};
    authState.user = { id: 'u-me', email: 'me@acme.com', fullName: 'Me', avatarUrl: null, provider: null };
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

    const panel = workspaceVm(wrapper);
    panel.onChangeStatus(task, 'todo');
    expect(updateMutateMock).not.toHaveBeenCalled();

    panel.onChangeStatus(task, 'in_progress');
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

  it('Me chip filters to the signed-in user and Overdue toggles the overdue flag', async () => {
    const wrapper = mountPage();
    await flushPromises();

    const panel = workspaceVm(wrapper);
    expect(panel.filters.assignedUserId).toBeNull();
    expect(panel.filters.overdue).toBe(false);

    await wrapper.find('[data-test="tasks-filter-me"]').trigger('click');
    expect(panel.filters.assignedUserId).toBe('u-me');

    await wrapper.find('[data-test="tasks-filter-me"]').trigger('click');
    expect(panel.filters.assignedUserId).toBeNull();

    await wrapper.find('[data-test="tasks-filter-overdue"]').trigger('click');
    expect(panel.filters.overdue).toBe(true);

    await wrapper.find('[data-test="tasks-filter-overdue"]').trigger('click');
    expect(panel.filters.overdue).toBe(false);
  });

  it('disables Me when there is no signed-in user id', async () => {
    authState.user = { id: '  ', email: 'x@acme.com', fullName: null, avatarUrl: null, provider: null };
    const wrapper = mountPage();
    await flushPromises();

    const me = wrapper.find('[data-test="tasks-filter-me"]');
    expect(me.attributes('disable') !== undefined || me.attributes('disabled') !== undefined).toBe(true);

    await me.trigger('click');
    expect(workspaceVm(wrapper).filters.assignedUserId).toBeNull();
  });

  it('disables bulk delete when only open tasks are selected', async () => {
    itemsRef.value = [makeTask({ id: 41, status: 'todo', title: 'Open only' })];
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="task-row-checkbox"]').trigger('click');
    await flushPromises();

    const bulkBtn = wrapper.find('[data-test="tasks-bulk-delete"]');
    expect(bulkBtn.exists()).toBe(true);
    expect(bulkBtn.attributes('disable') !== undefined || bulkBtn.attributes('disabled') !== undefined).toBe(
      true,
    );

    await bulkBtn.trigger('click');
    expect(bulkSoftDeleteMutateAsyncMock).not.toHaveBeenCalled();
  });

  it('select-all then bulk delete sends only done task ids', async () => {
    itemsRef.value = [
      makeTask({ id: 51, status: 'todo', title: 'Open' }),
      makeTask({ id: 52, status: 'done', title: 'Done A' }),
      makeTask({ id: 53, status: 'done', title: 'Done B' }),
    ];
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="tasks-select-all"]').trigger('click');
    await flushPromises();

    await wrapper.find('[data-test="tasks-bulk-delete"]').trigger('click');
    await wrapper.findComponent({ name: 'TfConfirmDialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(bulkSoftDeleteMutateAsyncMock).toHaveBeenCalledWith([52, 53]);
    expect(softDeleteMutateAsyncMock).not.toHaveBeenCalled();
  });

  it('groups rows by status labels', async () => {
    itemsRef.value = [
      makeTask({ id: 61, status: 'todo', title: 'Open row' }),
      makeTask({ id: 62, status: 'done', title: 'Done row' }),
    ];
    const wrapper = mountPage();
    await flushPromises();

    workspaceVm(wrapper).groupBy = 'status';
    await flushPromises();

    expect(wrapper.text()).toContain('todo');
    expect(wrapper.text()).toContain('done');
  });

  it('hydrates workspace filters and groupBy from URL query and persists changes', async () => {
    routeState.query = {
      q: 'invoice',
      type: 'task',
      status: 'in_progress',
      priority: 'high',
      assignee: 'u-me',
      project: 'logistics',
      overdue: '1',
      group: 'priority',
    };
    const wrapper = mountPage();
    await flushPromises();

    const panel = workspaceVm(wrapper) as unknown as {
      filters: {
        search: string;
        entryType: string;
        status: string;
        priority: string;
        assignedUserId: string | null;
        projectSlug: string | null;
        overdue: boolean;
      };
      groupBy: string;
    };

    expect(panel.filters).toEqual({
      search: 'invoice',
      entryType: 'task',
      status: 'in_progress',
      priority: 'high',
      assignedUserId: 'u-me',
      projectSlug: 'logistics',
      overdue: true,
    });
    expect(panel.groupBy).toBe('priority');

    panel.filters.status = 'done';
    panel.filters.overdue = false;
    await flushPromises();

    expect(routerReplaceMock).toHaveBeenCalledWith({
      query: {
        q: 'invoice',
        type: 'task',
        status: 'done',
        priority: 'high',
        assignee: 'u-me',
        project: 'logistics',
        group: 'priority',
      },
    });
  });

  it('shows not-done task count on the Commons tab', async () => {
    const wrapper = mountPage();
    await flushPromises();

    const tabs = wrapper.findComponent({ name: 'TfDrawerSectionTabs' }).props('tabs') as Array<{
      name: string;
      count?: number;
    }>;
    const expectedNotDone = loadCommonsTasks().filter(isCommonsTaskNotDone).length;

    expect(tabs.find((t) => t.name === 'workspace')?.count).toBeUndefined();
    expect(tabs.find((t) => t.name === 'commons')?.count).toBe(expectedNotDone);
  });
});
