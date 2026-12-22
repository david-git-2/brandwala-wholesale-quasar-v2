import type { TaskFilters } from '../../types';

const root = ['tasks'] as const;

export const tasksQueryKeys = {
  root,
  lists: (tenantId: number | null) => [...root, 'list', tenantId] as const,
  list: (tenantId: number | null, filters: TaskFilters) =>
    [
      ...root,
      'list',
      tenantId,
      {
        entryType: filters.entryType,
        status: filters.status,
        priority: filters.priority,
        assignedUserId: filters.assignedUserId,
        projectSlug: filters.projectSlug,
        search: filters.search.trim(),
        overdue: filters.overdue,
      },
    ] as const,
  projects: (tenantId: number | null) => [...root, 'projects', tenantId] as const,
  appMembers: (tenantId: number | null) => [...root, 'appMembers', tenantId] as const,
  dashboardSummary: (tenantId: number | null) => [...root, 'dashboardSummary', tenantId ?? 0] as const,
};
