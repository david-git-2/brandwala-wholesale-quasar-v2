// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ref } from 'vue';

Object.defineProperty(globalThis, 'localStorage', {
  configurable: true,
  value: {
    getItem: () => null,
    setItem: () => undefined,
    removeItem: () => undefined,
    clear: () => undefined,
    key: () => null,
    length: 0,
  },
});

const {
  createMutateAsyncMock,
  updateMutateAsyncMock,
  softDeleteMutateAsyncMock,
} = vi.hoisted(() => ({
  createMutateAsyncMock: vi.fn(),
  updateMutateAsyncMock: vi.fn(),
  softDeleteMutateAsyncMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('src/modules/tenant/stores/tenantStore', () => ({
  useTenantStore: () => ({ items: [] }),
}));

vi.mock('../../composables/useTaskMutations', () => ({
  useTaskMutations: () => ({
    createTask: { mutateAsync: createMutateAsyncMock, isPending: ref(false) },
    updateTask: { mutateAsync: updateMutateAsyncMock, isPending: ref(false) },
    softDeleteTask: { mutateAsync: softDeleteMutateAsyncMock, isPending: ref(false) },
  }),
}));

import TaskDetailDrawer from '../TaskDetailDrawer.vue';

const task = {
  id: 9,
  tenant_id: 10,
  entry_type: 'task' as const,
  title: 'Follow up',
  description: null,
  status: 'todo' as const,
  priority: 'medium' as const,
  due_date: null,
  project_slug: null,
  created_by_user_id: 'u1',
  created_by: 'ali@acme.com',
  assigned_user_ids: [] as string[],
  created_at: '2026-12-01',
  updated_at: '2026-12-01',
};

const mountDrawer = (overrides: { task?: typeof task | null; entryType?: 'task' | 'note' } = {}) => {
  const row =
    overrides.task === undefined
      ? { ...task, entry_type: overrides.entryType ?? 'task' }
      : overrides.task;
  return mount(TaskDetailDrawer, {
    props: {
      modelValue: true,
      task: row,
      projects: [],
      members: [{ user_id: 'u1', email: 'ali@acme.com', name: 'Ali', role: 'staff' }],
    },
    global: {
      plugins: [Quasar],
      stubs: {
        FilterSidebar: { template: '<div><slot /><slot name="footer" /><slot name="header" /></div>' },
        CommentPanel: true,
        TfConfirmDialog: true,
      },
    },
  });
};

describe('TaskDetailDrawer', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.stubGlobal('localStorage', {
      getItem: () => null,
      setItem: () => undefined,
      removeItem: () => undefined,
      clear: () => undefined,
      key: () => null,
      length: 0,
    });
    vi.clearAllMocks();
    createMutateAsyncMock.mockResolvedValue({});
    updateMutateAsyncMock.mockResolvedValue({});
    softDeleteMutateAsyncMock.mockResolvedValue({});
  });

  it('hides comments for notes and shows them for tasks', async () => {
    const note = mountDrawer({ entryType: 'note' });
    await flushPromises();
    expect(note.text()).not.toContain('Comments');
    note.unmount();

    const taskWrap = mountDrawer({ entryType: 'task' });
    await flushPromises();
    expect(taskWrap.text()).toContain('Comments');
  });

  it('does not save a whitespace-only title', async () => {
    const wrapper = mountDrawer({ task: null });
    await flushPromises();

    (wrapper.vm as unknown as { form: { title: string } }).form.title = '   ';
    await (wrapper.vm as unknown as { onSave: () => Promise<void> }).onSave();

    expect(createMutateAsyncMock).not.toHaveBeenCalled();
    expect(updateMutateAsyncMock).not.toHaveBeenCalled();
  });

  it('does not offer delete for an open (not done) task', async () => {
    const wrapper = mountDrawer({ entryType: 'task' });
    await flushPromises();

    const trash = wrapper.find('[aria-label="Delete entry"]');
    expect(trash.exists()).toBe(false);
  });

  it('offers delete for a done task', async () => {
    const wrapper = mountDrawer({
      task: { ...task, status: 'done' },
    });
    await flushPromises();

    expect(wrapper.find('[aria-label="Delete entry"]').exists()).toBe(true);
  });
});
