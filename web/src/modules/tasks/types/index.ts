export type EntryType = 'task' | 'event' | 'note';

export type TaskStatus = 'todo' | 'in_progress' | 'done';

export type TaskPriority = 'low' | 'medium' | 'high';

export type TaskGroupBy = 'none' | 'entry_type' | 'status' | 'priority' | 'project_slug';

export type TaskCursor = {
  created_at: string;
  id: number;
};

export type TaskItem = {
  id: number;
  tenant_id: number;
  entry_type: EntryType;
  title: string;
  description: string | null;
  status: TaskStatus | null;
  priority: TaskPriority | null;
  due_date: string | null;
  project_slug: string | null;
  created_by_user_id: string;
  created_by: string;
  assigned_user_ids: string[];
  created_at: string;
  updated_at: string;
};

export type TaskProject = {
  id: number;
  tenant_id: number;
  name: string;
  slug: string;
  created_at: string;
};

export type AppTenantMember = {
  user_id: string;
  email: string;
  name: string | null;
  role: string;
  tenant_role_id: number | null;
  tenant_role_name: string | null;
};

export type TaskFilters = {
  entryType: EntryType | 'all';
  status: TaskStatus | 'all';
  priority: TaskPriority | 'all';
  assignedUserId: string | null;
  projectSlug: string | null;
  search: string;
  overdue: boolean;
};

export type TaskCursorPage = {
  items: TaskItem[];
  nextCursor: TaskCursor | null;
};

export type ListTasksCursorParams = {
  tenantId: number;
  filters: TaskFilters;
  cursor: TaskCursor | null;
  limit?: number;
};

export type CreateTaskParams = {
  tenantId: number;
  entryType: EntryType;
  title: string;
  description?: string | null;
  status?: TaskStatus | null;
  priority?: TaskPriority | null;
  dueDate?: string | null;
  projectSlug?: string | null;
  assignedUserIds?: string[];
};

export type UpdateTaskParams = {
  tenantId: number;
  taskId: number;
  entryType?: EntryType;
  title?: string;
  description?: string | null;
  status?: TaskStatus | null;
  priority?: TaskPriority | null;
  dueDate?: string | null;
  projectSlug?: string | null;
  assignedUserIds?: string[];
  clearDescription?: boolean;
  clearDueDate?: boolean;
  clearProjectSlug?: boolean;
};

export type SoftDeleteTaskParams = {
  tenantId: number;
  taskId: number;
};

export type SoftDeleteTasksForStaffParams = {
  tenantId: number;
  taskIds: number[];
};

export type CreateTaskProjectParams = {
  tenantId: number;
  name: string;
  slug: string;
};

export type UpdateTaskProjectParams = {
  tenantId: number;
  projectId: number;
  name: string;
  slug: string;
};

export type DeleteTaskProjectParams = {
  tenantId: number;
  projectId: number;
};
