// @vitest-environment jsdom
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { describe, expect, it } from 'vitest';
import TaskFiltersBar from '../TaskFiltersBar.vue';
import type { TaskFilters } from '../../types';

const baseFilters = (): TaskFilters => ({
  entryType: 'all',
  status: 'all',
  priority: 'all',
  assignedUserId: 'u-me',
  projectSlug: 'ops',
  search: 'needle',
  overdue: true,
});

const mountBar = (filters: TaskFilters = baseFilters()) =>
  mount(TaskFiltersBar, {
    props: {
      filters,
      groupBy: 'none',
      projects: [{ id: 1, tenant_id: 10, name: 'Ops', slug: 'ops', created_at: '' }],
      members: [{ user_id: 'u-me', email: 'me@acme.com', name: 'Me', role: 'staff' }],
    },
    global: { plugins: [Quasar] },
  });

describe('TaskFiltersBar', () => {
  it('Reset clears assignee, project, search, and overdue', async () => {
    const wrapper = mountBar();
    await flushPromises();

    const reset = wrapper.findAll('button').find((b) => b.text().includes('Reset'));
    expect(reset).toBeTruthy();
    await reset!.trigger('click');
    const emitted = wrapper.emitted('update:filters');
    expect(emitted?.at(-1)?.[0]).toEqual({
      entryType: 'all',
      status: 'all',
      priority: 'all',
      assignedUserId: null,
      projectSlug: null,
      search: '',
      overdue: false,
    });
  });

  it('Overdue toggle emits overdue true/false without dropping other filters', async () => {
    const wrapper = mountBar({ ...baseFilters(), overdue: false });
    await flushPromises();

    await wrapper.find('[data-test="tasks-filter-overdue"]').trigger('click');
    const payload = wrapper.emitted('update:filters')?.at(-1)?.[0] as TaskFilters;
    expect(payload.overdue).toBe(true);
    expect(payload.assignedUserId).toBe('u-me');
  });
});
