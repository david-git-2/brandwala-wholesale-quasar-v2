import { supabase } from 'src/boot/supabase';
import type {
  AppTenantMember,
  CreateTaskParams,
  CreateTaskProjectParams,
  DeleteTaskProjectParams,
  ListTasksCursorParams,
  SoftDeleteTaskParams,
  SoftDeleteTasksForStaffParams,
  TaskCursor,
  TaskCursorPage,
  TaskItem,
  TaskProject,
  UpdateTaskParams,
  UpdateTaskProjectParams,
} from '../types';

function isRecord(value: unknown): value is Record<string, unknown> {
  return value != null && typeof value === 'object' && !Array.isArray(value);
}

function parseTaskItem(data: unknown): TaskItem {
  if (!isRecord(data) || typeof data.id !== 'number' || typeof data.title !== 'string') {
    throw new Error('Invalid task response.');
  }
  return {
    id: data.id,
    tenant_id: Number(data.tenant_id),
    entry_type: data.entry_type as TaskItem['entry_type'],
    title: data.title,
    description: typeof data.description === 'string' ? data.description : null,
    status: (typeof data.status === 'string' ? data.status : null) as TaskItem['status'],
    priority: (typeof data.priority === 'string' ? data.priority : null) as TaskItem['priority'],
    due_date: typeof data.due_date === 'string' ? data.due_date : null,
    project_slug: typeof data.project_slug === 'string' ? data.project_slug : null,
    created_by_user_id: String(data.created_by_user_id),
    created_by: String(data.created_by),
    assigned_user_ids: Array.isArray(data.assigned_user_ids)
      ? data.assigned_user_ids.filter((id): id is string => typeof id === 'string')
      : [],
    created_at: String(data.created_at),
    updated_at: String(data.updated_at),
  };
}

function parseTaskCursor(data: unknown): TaskCursor | null {
  if (!isRecord(data)) return null;
  if (typeof data.created_at !== 'string' || typeof data.id !== 'number') return null;
  return { created_at: data.created_at, id: data.id };
}

function parseTaskProject(data: unknown): TaskProject {
  if (
    !isRecord(data)
    || typeof data.id !== 'number'
    || typeof data.name !== 'string'
    || typeof data.slug !== 'string'
  ) {
    throw new Error('Invalid task project response.');
  }
  return {
    id: data.id,
    tenant_id: Number(data.tenant_id),
    name: data.name,
    slug: data.slug,
    created_at: String(data.created_at),
  };
}

function parseAppTenantMember(data: unknown): AppTenantMember | null {
  if (!isRecord(data) || typeof data.user_id !== 'string' || typeof data.email !== 'string') {
    return null;
  }
  return {
    user_id: data.user_id,
    email: data.email,
    name: typeof data.name === 'string' ? data.name : null,
    role: typeof data.role === 'string' ? data.role : 'staff',
    tenant_role_id: typeof data.tenant_role_id === 'number' ? data.tenant_role_id : null,
    tenant_role_name: typeof data.tenant_role_name === 'string' ? data.tenant_role_name : null,
  };
}

const listTasksCursor = async (params: ListTasksCursorParams): Promise<TaskCursorPage> => {
  const { filters, cursor, limit = 30 } = params;
  const search = filters.search.trim();

  const { data, error } = await supabase.rpc('list_tasks_cursor', {
    p_tenant_id: params.tenantId,
    ...(filters.entryType !== 'all' ? { p_entry_type: filters.entryType } : {}),
    ...(filters.status !== 'all' ? { p_status: filters.status } : {}),
    ...(filters.priority !== 'all' ? { p_priority: filters.priority } : {}),
    ...(filters.assignedUserId ? { p_assigned_user_id: filters.assignedUserId } : {}),
    ...(filters.overdue ? { p_overdue: true } : {}),
    ...(filters.projectSlug ? { p_project_slug: filters.projectSlug } : {}),
    ...(search.length > 0 ? { p_search: search } : {}),
    ...(cursor ? { p_cursor_created_at: cursor.created_at, p_cursor_id: cursor.id } : {}),
    p_limit: limit,
  });

  if (error) throw error;
  if (!isRecord(data)) {
    return { items: [], nextCursor: null };
  }

  const rawItems = Array.isArray(data.items) ? data.items : [];
  return {
    items: rawItems.map(parseTaskItem),
    nextCursor: parseTaskCursor(data.nextCursor),
  };
};

const createTask = async (params: CreateTaskParams): Promise<TaskItem> => {
  const { data, error } = await supabase.rpc('create_task', {
    p_tenant_id: params.tenantId,
    p_entry_type: params.entryType,
    p_title: params.title,
    ...(params.description !== undefined && params.description !== null
      ? { p_description: params.description }
      : {}),
    ...(params.status !== undefined && params.status !== null ? { p_status: params.status } : {}),
    ...(params.priority !== undefined && params.priority !== null
      ? { p_priority: params.priority }
      : {}),
    ...(params.dueDate !== undefined && params.dueDate !== null
      ? { p_due_date: params.dueDate }
      : {}),
    ...(params.projectSlug !== undefined && params.projectSlug !== null
      ? { p_project_slug: params.projectSlug }
      : {}),
    ...(params.assignedUserIds !== undefined
      ? { p_assigned_user_ids: params.assignedUserIds }
      : {}),
  });

  if (error) throw error;
  return parseTaskItem(data);
};

const updateTask = async (params: UpdateTaskParams): Promise<TaskItem> => {
  const { data, error } = await supabase.rpc('update_task', {
    p_tenant_id: params.tenantId,
    p_task_id: params.taskId,
    ...(params.entryType !== undefined ? { p_entry_type: params.entryType } : {}),
    ...(params.title !== undefined ? { p_title: params.title } : {}),
    ...(params.description !== undefined && params.description !== null
      ? { p_description: params.description }
      : {}),
    ...(params.status !== undefined && params.status !== null ? { p_status: params.status } : {}),
    ...(params.priority !== undefined && params.priority !== null
      ? { p_priority: params.priority }
      : {}),
    ...(params.dueDate !== undefined && params.dueDate !== null
      ? { p_due_date: params.dueDate }
      : {}),
    ...(params.projectSlug !== undefined && params.projectSlug !== null
      ? { p_project_slug: params.projectSlug }
      : {}),
    ...(params.assignedUserIds !== undefined
      ? { p_assigned_user_ids: params.assignedUserIds }
      : {}),
    ...(params.clearDescription ? { p_clear_description: true } : {}),
    ...(params.clearDueDate ? { p_clear_due_date: true } : {}),
    ...(params.clearProjectSlug ? { p_clear_project_slug: true } : {}),
  });

  if (error) throw error;
  return parseTaskItem(data);
};

const softDeleteTask = async (params: SoftDeleteTaskParams): Promise<void> => {
  const { error } = await supabase.rpc('soft_delete_task', {
    p_tenant_id: params.tenantId,
    p_task_id: params.taskId,
  });
  if (error) throw error;
};

const softDeleteTasksForStaff = async (params: SoftDeleteTasksForStaffParams): Promise<void> => {
  const { error } = await supabase.rpc('soft_delete_tasks_for_staff', {
    p_tenant_id: params.tenantId,
    p_task_ids: params.taskIds,
  });
  if (error) throw error;
};

const listTaskProjects = async (tenantId: number): Promise<TaskProject[]> => {
  const { data, error } = await supabase.rpc('list_task_projects', {
    p_tenant_id: tenantId,
  });
  if (error) throw error;
  if (!Array.isArray(data)) return [];
  return data.map(parseTaskProject);
};

const createTaskProject = async (params: CreateTaskProjectParams): Promise<TaskProject> => {
  const { data, error } = await supabase.rpc('create_task_project', {
    p_tenant_id: params.tenantId,
    p_name: params.name,
    p_slug: params.slug,
  });
  if (error) throw error;
  return parseTaskProject(data);
};

const updateTaskProject = async (params: UpdateTaskProjectParams): Promise<TaskProject> => {
  const { data, error } = await supabase.rpc('update_task_project', {
    p_tenant_id: params.tenantId,
    p_project_id: params.projectId,
    p_name: params.name,
    p_slug: params.slug,
  });
  if (error) throw error;
  return parseTaskProject(data);
};

const deleteTaskProject = async (params: DeleteTaskProjectParams): Promise<void> => {
  const { error } = await supabase.rpc('delete_task_project', {
    p_tenant_id: params.tenantId,
    p_project_id: params.projectId,
  });
  if (error) throw error;
};

const listAppTenantMembers = async (tenantId: number): Promise<AppTenantMember[]> => {
  const { data, error } = await supabase.rpc('list_app_tenant_members', {
    p_tenant_id: tenantId,
  });
  if (error) throw error;
  if (!Array.isArray(data)) return [];
  return data.map(parseAppTenantMember).filter((m): m is AppTenantMember => m !== null);
};

export type TasksDashboardSummary = {
  open_total: number;
  overdue: number;
  due_today: number;
  in_progress: number;
};

const getTasksDashboardSummary = async (tenantId: number): Promise<TasksDashboardSummary> => {
  const { data, error } = await supabase.rpc('rpc_tasks_dashboard_summary', {
    p_tenant_id: tenantId,
  });
  if (error) throw error;
  const obj = isRecord(data) ? data : {};
  return {
    open_total: Number(obj.open_total ?? 0),
    overdue: Number(obj.overdue ?? 0),
    due_today: Number(obj.due_today ?? 0),
    in_progress: Number(obj.in_progress ?? 0),
  };
};

export const tasksRepository = {
  listTasksCursor,
  createTask,
  updateTask,
  softDeleteTask,
  softDeleteTasksForStaff,
  listTaskProjects,
  createTaskProject,
  updateTaskProject,
  deleteTaskProject,
  listAppTenantMembers,
  getTasksDashboardSummary,
};
