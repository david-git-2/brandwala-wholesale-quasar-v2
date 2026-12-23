import { watch, type Ref } from 'vue';
import { useRoute, useRouter, type LocationQuery, type LocationQueryValue } from 'vue-router';
import type { CommonsStatusFilter, CommonsTaskFilters } from '../commons/loadCommonsTasks';
import type { EntryType, TaskFilters, TaskGroupBy, TaskPriority, TaskStatus } from '../types';

const ENTRY_TYPES = ['task', 'event', 'note'] as const satisfies readonly EntryType[];
const TASK_STATUSES = ['todo', 'in_progress', 'done'] as const satisfies readonly TaskStatus[];
const TASK_PRIORITIES = ['low', 'medium', 'high'] as const satisfies readonly TaskPriority[];
const GROUP_BYS = [
  'entry_type',
  'status',
  'priority',
  'project_slug',
] as const satisfies readonly Exclude<TaskGroupBy, 'none'>[];
const COMMONS_STATUSES = [
  'open',
  'all',
  'todo',
  'in_progress',
  'done',
] as const satisfies readonly CommonsStatusFilter[];

function readQueryString(query: LocationQuery | undefined, key: string): string | null {
  if (!query) return null;
  const raw: LocationQueryValue | LocationQueryValue[] | undefined = query[key];
  const val = Array.isArray(raw) ? raw[0] : raw;
  if (typeof val !== 'string') return null;
  return val;
}

function parseEnum<T extends string>(
  raw: string | null,
  allowed: readonly T[],
  fallback: T,
): T {
  if (raw && (allowed as readonly string[]).includes(raw)) {
    return raw as T;
  }
  return fallback;
}

function applyQueryPatch(
  route: ReturnType<typeof useRoute> | undefined,
  router: ReturnType<typeof useRouter> | undefined,
  patch: Record<string, string | null>,
): void {
  if (!route || !router) return;
  const current = route.query ?? {};
  let changed = false;

  for (const [key, val] of Object.entries(patch)) {
    const existing = readQueryString(current, key);
    if ((existing ?? null) !== (val ?? null)) {
      changed = true;
      break;
    }
  }

  if (!changed) return;

  const nextQuery: LocationQuery = { ...current };
  for (const [key, val] of Object.entries(patch)) {
    if (val === null || val === '') {
      delete nextQuery[key];
    } else {
      nextQuery[key] = val;
    }
  }
  void router.replace({ query: nextQuery });
}

export function useWorkspaceUrlFilters(
  filters: Ref<TaskFilters>,
  groupBy: Ref<TaskGroupBy>,
): void {
  const route = useRoute();
  const router = useRouter();

  const readFromRoute = (query: LocationQuery | undefined) => {
    const nextSearch = readQueryString(query, 'q') ?? '';
    const nextEntryType = parseEnum<EntryType | 'all'>(
      readQueryString(query, 'type'),
      ENTRY_TYPES,
      'all',
    );
    const nextStatus = parseEnum<TaskStatus | 'all'>(
      readQueryString(query, 'status'),
      TASK_STATUSES,
      'all',
    );
    const nextPriority = parseEnum<TaskPriority | 'all'>(
      readQueryString(query, 'priority'),
      TASK_PRIORITIES,
      'all',
    );
    const nextAssignee = readQueryString(query, 'assignee') || null;
    const nextProject = readQueryString(query, 'project') || null;
    const overdueRaw = readQueryString(query, 'overdue');
    const nextOverdue = overdueRaw === '1' || overdueRaw === 'true';
    const nextGroupBy = parseEnum<TaskGroupBy>(
      readQueryString(query, 'group'),
      GROUP_BYS,
      'none',
    );

    const f = filters.value;
    if (f.search !== nextSearch) f.search = nextSearch;
    if (f.entryType !== nextEntryType) f.entryType = nextEntryType;
    if (f.status !== nextStatus) f.status = nextStatus;
    if (f.priority !== nextPriority) f.priority = nextPriority;
    if (f.assignedUserId !== nextAssignee) f.assignedUserId = nextAssignee;
    if (f.projectSlug !== nextProject) f.projectSlug = nextProject;
    if (f.overdue !== nextOverdue) f.overdue = nextOverdue;
    if (groupBy.value !== nextGroupBy) groupBy.value = nextGroupBy;
  };

  readFromRoute(route?.query);

  watch(
    () => route?.query,
    (query) => {
      readFromRoute(query);
    },
  );

  watch(
    [filters, groupBy],
    () => {
      const f = filters.value;
      applyQueryPatch(route, router, {
        q: f.search.trim() ? f.search : null,
        type: f.entryType !== 'all' ? f.entryType : null,
        status: f.status !== 'all' ? f.status : null,
        priority: f.priority !== 'all' ? f.priority : null,
        assignee: f.assignedUserId || null,
        project: f.projectSlug || null,
        overdue: f.overdue ? '1' : null,
        group: groupBy.value !== 'none' ? groupBy.value : null,
      });
    },
    { deep: true },
  );
}

export function useCommonsUrlFilters(filters: Ref<CommonsTaskFilters>): void {
  const route = useRoute();
  const router = useRouter();

  const readFromRoute = (query: LocationQuery | undefined) => {
    const nextSearch = readQueryString(query, 'cq') ?? '';
    const nextStatus = parseEnum<CommonsStatusFilter>(
      readQueryString(query, 'cstatus'),
      COMMONS_STATUSES,
      'open',
    );
    const nextPriority = readQueryString(query, 'cpriority') || 'all';
    const nextTag = readQueryString(query, 'ctag') || 'all';
    const nextModule = readQueryString(query, 'cmodule') || 'all';
    const nextMilestone = readQueryString(query, 'cmilestone') || 'all';

    const f = filters.value;
    if (f.search !== nextSearch) f.search = nextSearch;
    if (f.status !== nextStatus) f.status = nextStatus;
    if (f.priority !== nextPriority) f.priority = nextPriority;
    if (f.tag !== nextTag) f.tag = nextTag;
    if (f.moduleTitle !== nextModule) f.moduleTitle = nextModule;
    if (f.milestoneTitle !== nextMilestone) f.milestoneTitle = nextMilestone;
  };

  readFromRoute(route?.query);

  watch(
    () => route?.query,
    (query) => {
      readFromRoute(query);
    },
  );

  watch(
    filters,
    (f) => {
      applyQueryPatch(route, router, {
        cq: f.search.trim() ? f.search : null,
        cstatus: f.status !== 'open' ? f.status : null,
        cpriority: f.priority !== 'all' ? f.priority : null,
        ctag: f.tag !== 'all' ? f.tag : null,
        cmodule: f.moduleTitle !== 'all' ? f.moduleTitle : null,
        cmilestone: f.milestoneTitle !== 'all' ? f.milestoneTitle : null,
      });
    },
    { deep: true },
  );
}
