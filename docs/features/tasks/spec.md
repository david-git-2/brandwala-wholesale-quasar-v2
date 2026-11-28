# Tasks — spec

## As-built (planned)

| | |
| :--- | :--- |
| Spec | `docs/features/tasks/spec.md` |
| UI | `web/src/modules/tasks/` (single `/app/tasks` page) |
| SQL | `supabase/schemas/tasks/` (`02_tables`, `03_rpcs`, `04_rls`) |
| Model | Cross-cutting — internal app-scoped tenant work tracking |
| State | Vue Query — cursor infinite/paginated query + mutations |
| Access | `app` scope only — any active app-scoped tenant member (`has_active_tenant_membership` + app-scope role); no `access_control` module permission |

## Where to look

| Need | Path |
| :--- | :--- |
| Tables, RPCs, RLS | `supabase/schemas/tasks/` |
| Page, components, repository | `web/src/modules/tasks/` |
| Comments integration | `web/src/modules/comments/components/CommentPanel.vue` (`entityType="task"`) |

## Scope

| | |
| :--- | :--- |
| Surfaces | `app` only |
| In | `tasks` table, `task_projects` table, cursor-paginated single-page list, filters, client-side group-by on loaded rows, app-member assignee picker, `CommentPanel` attachment |
| Out | `access_control` permission grants, `shop` / `investor` surfaces, subtasks, file attachments, @mentions, notifications, per-group server pagination |

See [scopes](../../architecture/scopes.md).

## What / who

App-scoped tenant members create, assign, track, and comment on plain-and-simple tasks within their tenant, optionally organizing them under lightweight projects.

| Role | Actions |
| :--- | :--- |
| App-scoped tenant member | View tasks, create/edit/soft-delete tasks, create projects, assign tasks to app-scoped members, comment on tasks |
| Shop / investor / non-app member | No access |

## Rules (only what is not in `docs/README.md`)

- **App scope only:** Only active tenant members in `app` scope (excluding `shop`-scoped roles, customers, and investors) can access tasks or appear in the `assigned_to` member list.
- **No module permission:** No `access_control` permission key is required; access is gated by active app-scoped tenant membership.
- **Two tables:** `task_projects` (`id`, `tenant_id`, `name`, `slug`) and `tasks` (`id`, `tenant_id`, `title`, `description`, `created_by`, `assigned_to`, `due_date`, `status`, `priority`, `project_slug`, `created_at`, `updated_at`, `deleted_at`).
- **Project slug:** `task_projects.slug` is unique per tenant `UNIQUE (tenant_id, slug)`. `tasks.project_slug` is **nullable** and references `task_projects(tenant_id, slug)` (`ON DELETE SET NULL`).
- **Status & priority:** Fixed text enums/checks — `status` in `('todo', 'in_progress', 'done')` (default `'todo'`), `priority` in `('low', 'medium', 'high')` (default `'medium'`).
- **Assignee (`assigned_to`):** Nullable `text` storing the selected tenant member's `email` (matching `tasks.created_by` and `comments.created_by`).
- **Comments:** Reuse the `comments` kernel (`CommentPanel` with `entity-type="task"` and `:entity-id="String(task.id)"`). Do not add a separate task-comments table.
- **Cursor pagination:** Single-page list uses keyset cursor pagination (`created_at DESC, id DESC`) via RPC with server-side filters (`status`, `priority`, `assigned_to`, `project_slug`, `search`).
- **Group by:** Grouping (`none`, `status`, `priority`, `project_slug`, `assigned_to`) is applied client-side over the currently loaded cursor pages.

### Target schema

#### `public.task_projects`

| Column | Type | Notes |
| :--- | :--- | :--- |
| `id` | `bigserial` | PK |
| `tenant_id` | `bigint` | NOT NULL, FK → `tenants(id)` |
| `name` | `text` | NOT NULL, trimmed non-empty |
| `slug` | `text` | NOT NULL, trimmed non-empty |
| `created_at` | `timestamptz` | NOT NULL, default `now()` |

Unique constraint: `(tenant_id, slug)`.

#### `public.tasks`

| Column | Type | Notes |
| :--- | :--- | :--- |
| `id` | `bigserial` | PK |
| `tenant_id` | `bigint` | NOT NULL, FK → `tenants(id)` |
| `title` | `text` | NOT NULL, trimmed non-empty |
| `description` | `text` | NULL |
| `status` | `text` | NOT NULL, default `'todo'` (`todo`, `in_progress`, `done`) |
| `priority` | `text` | NOT NULL, default `'medium'` (`low`, `medium`, `high`) |
| `due_date` | `date` | NULL |
| `project_slug` | `text` | NULL, FK `(tenant_id, project_slug)` → `task_projects(tenant_id, slug)` |
| `created_by` | `text` | NOT NULL, default `current_user_email()` |
| `assigned_to` | `text` | NULL (member email) |
| `created_at` | `timestamptz` | NOT NULL, default `now()` |
| `updated_at` | `timestamptz` | NOT NULL, default `now()` |
| `deleted_at` | `timestamptz` | NULL |

Index: `(tenant_id, created_at DESC, id DESC)` partial `WHERE deleted_at IS NULL`.

### Target RPCs

| RPC | Purpose |
| :--- | :--- |
| `list_tasks_cursor(p_tenant_id, p_status, p_priority, p_assigned_to, p_project_slug, p_search, p_cursor_created_at, p_cursor_id, p_limit)` | Cursor-paginated task list with filters |
| `create_task(...)` / `update_task(...)` / `soft_delete_task(p_tenant_id, p_task_id)` | Task CRUD |
| `list_task_projects(p_tenant_id)` / `create_task_project(p_tenant_id, p_name, p_slug)` | List & create projects |
| `list_app_tenant_members(p_tenant_id)` | Active app-scoped tenant members (`email`, `name`, role info) for assignee picker |

### Target web layout

```
web/src/modules/tasks/
  types/index.ts
  repositories/tasksRepository.ts
  shared/queryKeys/tasksQueryKeys.ts
  composables/useTasksQuery.ts
  composables/useTaskMutations.ts
  composables/useTaskProjects.ts
  composables/useAppTenantMembers.ts
  components/TaskFiltersBar.vue
  components/TaskDetailDrawer.vue
  components/AddProjectDialog.vue
  pages/TasksPage.vue
  routes/index.ts
```

```mermaid
flowchart LR
  Page["TasksPage (/app/tasks)"] --> Filters["Filters & Group By"]
  Page --> Repo["tasksRepository"]
  Page --> Drawer["TaskDetailDrawer"]
  Drawer --> Comments["CommentPanel (entityType='task')"]
  Repo --> RPCs["list_tasks_cursor / CRUD / projects / app members"]
  RPCs --> Tables["public.tasks & public.task_projects"]
```

## Stories

### US-1: Cursor-paginated task list with filters and group-by
- App-scoped member opens `/app/tasks` and sees active tenant tasks loaded by cursor.
  - [ ] `list_tasks_cursor` enforces app-scoped tenant membership and returns `items` + `nextCursor`.
  - [ ] Filters work for `status`, `priority`, `assigned_to`, `project_slug`, and `search`.
  - [ ] Group-by selector (`none`, `status`, `priority`, `project_slug`, `assigned_to`) groups loaded items client-side.
  - [ ] "Load more" fetches the next page using the cursor.

### US-2: Create and edit task
- Member creates or edits a task with `title`, `description`, `status`, `priority`, `due_date`, `assigned_to`, and nullable `project_slug`.
  - [ ] Blank `title` is rejected.
  - [ ] `assigned_to` options come only from active app-scoped tenant members.
  - [ ] `created_by` defaults to `current_user_email()`.

### US-3: Add project
- Member creates a project with `name` and unique `slug`.
  - [ ] Duplicate `slug` within the same tenant returns a clear validation error.
  - [ ] Newly created project is immediately selectable in task create/edit and filter dropdowns.

### US-4: Comment on task
- Member opens a task and posts/deletes plain-text comments.
  - [ ] `CommentPanel` mounts with `entity-type="task"` and `:entity-id="String(task.id)"`.
  - [ ] Existing `comments` kernel RPCs handle listing, adding, and author-only soft-deleting.
