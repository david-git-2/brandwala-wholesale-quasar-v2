import { beforeEach, describe, expect, it, vi } from 'vitest';

const rpcMock = vi.hoisted(() => vi.fn());

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: rpcMock },
}));

import { tasksRepository } from '../repositories/tasksRepository';
import type { TaskFilters } from '../types';

const baseFilters = (): TaskFilters => ({
  entryType: 'all',
  status: 'all',
  priority: 'all',
  assignedUserId: null,
  projectSlug: null,
  search: '',
  overdue: false,
});

describe('tasksRepository.listTasksCursor', () => {
  beforeEach(() => {
    rpcMock.mockReset();
    rpcMock.mockResolvedValue({ data: { items: [], nextCursor: null }, error: null });
  });

  it('omits assignee and overdue RPC args by default', async () => {
    await tasksRepository.listTasksCursor({
      tenantId: 10,
      filters: baseFilters(),
      cursor: null,
    });

    expect(rpcMock).toHaveBeenCalledWith(
      'list_tasks_cursor',
      expect.not.objectContaining({
        p_assigned_user_id: expect.anything(),
        p_overdue: expect.anything(),
      }),
    );
  });

  it('omits p_search when the query is only whitespace', async () => {
    await tasksRepository.listTasksCursor({
      tenantId: 10,
      filters: { ...baseFilters(), search: '   ' },
      cursor: null,
    });

    expect(rpcMock).toHaveBeenCalledWith(
      'list_tasks_cursor',
      expect.not.objectContaining({ p_search: expect.anything() }),
    );
  });

  it('rejects an invalid list payload', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { items: [{ id: 'bad', title: 1 }], nextCursor: null },
      error: null,
    });

    await expect(
      tasksRepository.listTasksCursor({
        tenantId: 10,
        filters: baseFilters(),
        cursor: null,
      }),
    ).rejects.toThrow('Invalid task response.');
  });

  it('passes signed-in assignee and overdue flags to list_tasks_cursor', async () => {
    await tasksRepository.listTasksCursor({
      tenantId: 10,
      filters: {
        ...baseFilters(),
        assignedUserId: 'u-me',
        overdue: true,
      },
      cursor: null,
    });

    expect(rpcMock).toHaveBeenCalledWith(
      'list_tasks_cursor',
      expect.objectContaining({
        p_tenant_id: 10,
        p_assigned_user_id: 'u-me',
        p_overdue: true,
      }),
    );
  });
});
