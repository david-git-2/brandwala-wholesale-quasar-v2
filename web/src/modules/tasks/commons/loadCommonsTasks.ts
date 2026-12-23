export interface CommonsTaskListItem {
  id: number;
  title: string;
  description: string | null;
  acceptanceNote: string | null;
  status: string;
  priority: string;
  tag: string;
  moduleId: number;
  moduleTitle: string;
  milestoneId: number;
  milestoneTitle: string;
}

export type CommonsStatusFilter = 'open' | 'all' | 'todo' | 'in_progress' | 'done';

export interface CommonsTaskFilters {
  search: string;
  status: CommonsStatusFilter;
  priority: string;
  tag: string;
  moduleTitle: string;
  milestoneTitle: string;
}

interface CommonsMilestoneFile {
  id: number;
  title: string;
}

interface CommonsModuleTask {
  id: number;
  title: string;
  description: string | null;
  acceptance_note: string | null;
  status: string;
  priority: string;
  tag: string;
}

interface CommonsModuleFile {
  id: number;
  milestone_id: number;
  title: string;
  tasks?: CommonsModuleTask[];
}

const milestoneModules = import.meta.glob(
  '../../../../../.commons/milestones/*.json',
  { eager: true, import: 'default' },
) as Record<string, CommonsMilestoneFile>;

const moduleFiles = import.meta.glob('../../../../../.commons/modules/*.json', {
  eager: true,
  import: 'default',
}) as Record<string, CommonsModuleFile>;

function buildMilestoneTitleById(): Map<number, string> {
  const map = new Map<number, string>();
  for (const file of Object.values(milestoneModules)) {
    if (file?.id != null && file.title) {
      map.set(file.id, file.title);
    }
  }
  return map;
}

export function loadCommonsTasks(): CommonsTaskListItem[] {
  const milestoneTitleById = buildMilestoneTitleById();
  const rows: CommonsTaskListItem[] = [];

  for (const mod of Object.values(moduleFiles)) {
    if (!mod?.id || !Array.isArray(mod.tasks)) continue;
    const milestoneId = mod.milestone_id ?? 0;
    const milestoneTitle = milestoneTitleById.get(milestoneId) ?? '—';
    const moduleTitle = mod.title?.trim() || `Module ${mod.id}`;

    for (const task of mod.tasks) {
      if (task?.id == null || !task.title) continue;
      rows.push({
        id: task.id,
        title: task.title,
        description: task.description ?? null,
        acceptanceNote: task.acceptance_note ?? null,
        status: task.status ?? 'todo',
        priority: task.priority ?? 'none',
        tag: task.tag ?? 'feature',
        moduleId: mod.id,
        moduleTitle,
        milestoneId,
        milestoneTitle,
      });
    }
  }

  rows.sort((a, b) => {
    if (a.milestoneId !== b.milestoneId) return a.milestoneId - b.milestoneId;
    if (a.moduleId !== b.moduleId) return a.moduleId - b.moduleId;
    return a.id - b.id;
  });

  return rows;
}

export function isCommonsTaskNotDone(item: Pick<CommonsTaskListItem, 'status'>): boolean {
  return item.status !== 'done';
}

export function matchesCommonsFilters(item: CommonsTaskListItem, filters: CommonsTaskFilters): boolean {
  const q = filters.search.trim().toLowerCase();
  if (q) {
    const haystack = [
      item.title,
      item.description ?? '',
      item.moduleTitle,
      item.milestoneTitle,
      item.tag,
      item.status,
      item.priority,
      String(item.id),
    ]
      .join(' ')
      .toLowerCase();
    if (!haystack.includes(q)) return false;
  }

  if (filters.status === 'open') {
    if (item.status !== 'todo' && item.status !== 'in_progress') return false;
  } else if (filters.status !== 'all' && item.status !== filters.status) {
    return false;
  }

  if (filters.priority !== 'all' && item.priority !== filters.priority) return false;
  if (filters.tag !== 'all' && item.tag !== filters.tag) return false;
  if (filters.moduleTitle !== 'all' && item.moduleTitle !== filters.moduleTitle) return false;
  if (filters.milestoneTitle !== 'all' && item.milestoneTitle !== filters.milestoneTitle) return false;

  return true;
}

export function formatCommonsAgentPrompt(item: CommonsTaskListItem): string {
  const lines = [
    `Commons Task #${item.id}: ${item.title}`,
    `Module: ${item.moduleTitle} (#${item.moduleId}) | Milestone: ${item.milestoneTitle} | Tag: ${item.tag} | Priority: ${item.priority} | Status: ${item.status}`,
    `Source: .commons/modules/${item.moduleId}.json (task id ${item.id})`,
  ];

  const description = item.description?.trim();
  if (description) {
    lines.push('', `Description:\n${description}`);
  }

  const acceptance = item.acceptanceNote?.trim();
  if (acceptance) {
    lines.push('', `Acceptance:\n${acceptance}`);
  }

  lines.push(
    '',
    'Read this task and the relevant code. If anything is unclear or has edge cases, ask me concise questions before implementing; otherwise complete the task.',
  );

  return lines.join('\n');
}