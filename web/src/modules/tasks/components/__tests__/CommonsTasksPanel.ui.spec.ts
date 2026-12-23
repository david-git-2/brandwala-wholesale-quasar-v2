// @vitest-environment jsdom
import { flushPromises, mount } from '@vue/test-utils';
import { Notify, Quasar, copyToClipboard } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import CommonsTasksPanel from '../CommonsTasksPanel.vue';
import {
  formatCommonsAgentPrompt,
  isCommonsTaskNotDone,
  loadCommonsTasks,
} from '../../commons/loadCommonsTasks';

const { routerReplaceMock, routeState } = vi.hoisted(() => ({
  routerReplaceMock: vi.fn(),
  routeState: { query: {} as Record<string, string> },
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ replace: routerReplaceMock }),
}));

vi.mock('quasar', async (importOriginal) => {
  const actual = await importOriginal();
  return {
    ...(actual as Record<string, unknown>),
    copyToClipboard: vi.fn().mockResolvedValue(undefined),
  };
});

const mountPanel = () =>
  mount(CommonsTasksPanel, {
    global: {
      plugins: [[Quasar, { plugins: { Notify } }]],
      stubs: {
        FilterSidebar: {
          template: '<div><slot /></div>',
          props: ['modelValue'],
        },
        CommonsTaskDetailDrawer: {
          name: 'CommonsTaskDetailDrawer',
          template: '<div data-test="commons-detail-stub"><slot /></div>',
          props: ['modelValue', 'task'],
        },
      },
    },
  });

describe('CommonsTasksPanel', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    routeState.query = {};
  });
  it('hides done tasks under the default open filter', async () => {
    const wrapper = mountPanel();
    await flushPromises();

    expect(wrapper.find('[data-test="commons-task-row-48"]').exists()).toBe(false);

    (wrapper.vm as { filters: { status: string } }).filters.status = 'done';
    await flushPromises();

    const row = wrapper.find('[data-test="commons-task-row-48"]');
    expect(row.exists()).toBe(true);
    expect(row.findComponent({ name: 'CommonsTaskRowSquares' }).exists()).toBe(true);
    expect(row.text()).not.toContain('Vendor Management');
  });

  it('opens read-only detail when a row is clicked', async () => {
    const wrapper = mountPanel();
    await flushPromises();

    (wrapper.vm as { filters: { status: string } }).filters.status = 'done';
    await flushPromises();

    await wrapper.find('[data-test="commons-task-row-48"]').trigger('click');
    await flushPromises();

    const drawer = wrapper.findComponent({ name: 'CommonsTaskDetailDrawer' });
    expect(drawer.props('task') as { id: number }).toMatchObject({ id: 48 });
  });

  it('shows a count chip for every task tag', async () => {
    const wrapper = mountPanel();
    await flushPromises();

    const chips = wrapper.findAll('[data-test^="commons-summary-"]');
    const total = Number(wrapper.find('[data-test="commons-summary-total"]').text().replace(/\D/g, ''));
    const tagSum = chips
      .filter((chip) => chip.attributes('data-test') !== 'commons-summary-total')
      .reduce((sum, chip) => sum + Number(chip.text().replace(/\D/g, '')), 0);

    expect(chips.length).toBeGreaterThan(4);
    expect(wrapper.find('[data-test="commons-summary-feature"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="commons-summary-bug"]').exists()).toBe(true);
    expect(total).toBe(loadCommonsTasks().filter(isCommonsTaskNotDone).length);
    expect(total).toBeLessThan(loadCommonsTasks().length);
    expect(tagSum).toBe(total);
  });

  it('does not show workspace create or delete actions', async () => {
    const wrapper = mountPanel();
    await flushPromises();

    expect(wrapper.find('[data-test="tasks-new-entry"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="tasks-bulk-delete"]').exists()).toBe(false);
  });

  it('copies a concise agent prompt from a row without opening the drawer', async () => {
    const wrapper = mountPanel();
    await flushPromises();

    (wrapper.vm as { filters: { status: string } }).filters.status = 'done';
    await flushPromises();

    await wrapper.find('[data-test="commons-row-copy-48"]').trigger('click');
    await flushPromises();

    expect(copyToClipboard).toHaveBeenCalledTimes(1);
    const copied = vi.mocked(copyToClipboard).mock.calls[0]?.[0] ?? '';
    expect(copied).toContain('Commons Task #48:');
    expect(copied).toContain('.commons/modules/');
    expect(copied).toContain('ask me concise questions before implementing');

    const drawer = wrapper.findComponent({ name: 'CommonsTaskDetailDrawer' });
    expect(drawer.props('modelValue')).toBe(false);
  });

  it('omits empty description and acceptance from formatted prompt', () => {
    const prompt = formatCommonsAgentPrompt({
      id: 99,
      title: 'Fix tag colors',
      description: '   ',
      acceptanceNote: null,
      status: 'todo',
      priority: 'high',
      tag: 'bug',
      moduleId: 12,
      moduleTitle: 'Tasks',
      milestoneId: 3,
      milestoneTitle: 'M1',
    });

    expect(prompt).toContain('Commons Task #99: Fix tag colors');
    expect(prompt).toContain('Source: .commons/modules/12.json (task id 99)');
    expect(prompt).not.toContain('Description:');
    expect(prompt).not.toContain('Acceptance:');
  });

  it('hydrates filters from URL query and persists changes', async () => {
    routeState.query = {
      tab: 'commons',
      cq: 'deposit',
      cstatus: 'done',
      cpriority: 'high',
      ctag: 'bug',
    };
    const wrapper = mountPanel();
    await flushPromises();

    const vm = wrapper.vm as unknown as {
      filters: {
        search: string;
        status: string;
        priority: string;
        tag: string;
        moduleTitle: string;
        milestoneTitle: string;
      };
    };

    expect(vm.filters).toEqual({
      search: 'deposit',
      status: 'done',
      priority: 'high',
      tag: 'bug',
      moduleTitle: 'all',
      milestoneTitle: 'all',
    });

    vm.filters.tag = 'feature';
    vm.filters.status = 'open';
    await flushPromises();

    expect(routerReplaceMock).toHaveBeenCalledWith({
      query: {
        tab: 'commons',
        cq: 'deposit',
        cpriority: 'high',
        ctag: 'feature',
      },
    });
  });
});