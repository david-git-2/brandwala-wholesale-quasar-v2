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
| In | `tasks` table (Bullet Journal entry types: `task`, `event`, `note`), `task_projects` table, single-page `/app/tasks` list with `•` / `○` / `-` signifiers, filters (`entry_type`, `status`, `priority`, `assigned_user_id`, `project_slug`, `search`), client-side group-by on loaded rows, multi-user `assigned_user_ids` picker (`uuid[]`) with creator + assignee visibility, owner-only gear config dialog (add/edit/delete projects), `CommentPanel` attachment |
| Out | `access_control` permission grants, `shop` / `investor` surfaces, subtasks, file attachments, @mentions, notifications, per-group server pagination |

See [scopes](../../architecture/scopes.md).

## What / who

App-scoped tenant members create, assign/share, track, and comment on Bullet Journal-style work entries (`task` `•`, `event` `○`, `note` `-`) within their tenant, optionally organizing them under lightweight projects. Entries are visible to their creator and any assigned users.

| Role | Actions |
| :--- | :--- |
| App-scoped tenant member | View own or assigned entries, create/edit/soft-delete entries (`task`, `event`, `note`), assign/share entries to app-scoped members (`assigned_user_ids`), comment on visible entries, filter/select projects |
| Owner (app scope) | All member actions + gear icon on `/app/tasks` to open config and add, edit, or delete `task_projects` |
| Shop / investor / non-app member | No access |

## Rules (only what is not in `docs/README.md`)

- **App scope only:** Only active tenant members in `app` scope (excluding `shop`-scoped roles, customers, and investors) can access `/app/tasks` or appear in the `assigned_user_ids` member list.
- **No module permission:** No `access_control` permission key is required; access is gated by active app-scoped tenant membership, except project management which is restricted to the `owner` role.
- **Owner-only project config:** Only users with the `owner` role see the gear icon on `/app/tasks` to open the config dialog and add, edit, or delete `task_projects`. All app-scoped members can view and filter by projects.
- **Bullet Journal entry types (`entry_type`):** Fixed text enum `entry_type IN ('task', 'event', 'note')` (default `'task'`), rendered with Ryder Carroll signifiers:
  - `task` (`•` dot; `×` when `done`) — actionable work item; uses `status` and `priority`.
  - `event` (`○` circle) — date-bound occurrence, meeting, or milestone; uses `due_date` as the event date; `status` and `priority` are `NULL`.
  - `note` (`-` dash) — non-actionable fact, idea, or observation; `status` and `priority` are `NULL`.
- **Two tables:** `task_projects` (`id`, `tenant_id`, `name`, `slug`) and `tasks` (`id`, `tenant_id`, `entry_type`, `title`, `description`, `created_by_user_id`, `created_by`, `assigned_user_ids`, `due_date`, `status`, `priority`, `project_slug`, `created_at`, `updated_at`, `deleted_at`).
- **Project slug:** `task_projects.slug` is unique per tenant `UNIQUE (tenant_id, slug)`. `tasks.project_slug` is **nullable** and references `task_projects(tenant_id, slug)` (`ON DELETE SET NULL`).
- **Status & priority:** Nullable text enums/checks — `status` in `('todo', 'in_progress', 'done')`, `priority` in `('low', 'medium', 'high')`. For `entry_type = 'task'`, both are required (default `'todo'` and `'medium'`); for `'event'` and `'note'`, both are `NULL` and hidden in the UI.
- **Assignees & visibility (`assigned_user_ids`):** `uuid[] NOT NULL DEFAULT '{}'` storing selected active app-scoped tenant members' `user_id`s. Applies to all entry types (`task`, `event`, `note`) so notes and events can also be shared/assigned to other members. **Visibility:** an entry is visible only to its creator (`created_by_user_id = auth.uid()`) and users in `assigned_user_ids` (`auth.uid() = ANY(assigned_user_ids)`), enforced by RLS and RPCs.
- **Comments:** Reuse the `comments` kernel (`CommentPanel` with `entity-type="task"` and `:entity-id="String(task.id)"`). Do not add a separate task-comments table.
- **Create / edit right-window drawer (`TfSideSheet`):** Creating and editing entries uses `TaskDetailDrawer.vue` built on the shared `TfSideSheet` component (`web/src/components/ui/TfSideSheet.vue`). Form field order:
  1. `entry_type` (`task` `•`, `event` `○`, `note` `-`)
  2. `title`
  3. Metadata (`due_date`, `assigned_user_ids`, `project_slug`, plus `status` and `priority` when `entry_type = 'task'`)
  4. `description`
- **Cursor pagination:** Single-page list uses keyset cursor pagination (`created_at DESC, id DESC`) via RPC with server-side filters (`entry_type`, `status`, `priority`, `assigned_user_id`, `project_slug`, `search`).
- **Group by:** Grouping (`none`, `entry_type`, `status`, `priority`, `project_slug`) is applied client-side over the currently loaded cursor pages.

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
| `entry_type` | `text` | NOT NULL, default `'task'` (`task`, `event`, `note`) |
| `title` | `text` | NOT NULL, trimmed non-empty |
| `description` | `text` | NULL |
| `status` | `text` | NULL (`todo`, `in_progress`, `done`); NOT NULL default `'todo'` when `entry_type = 'task'`, `NULL` for `'event'`/`'note'` |
| `priority` | `text` | NULL (`low`, `medium`, `high`); NOT NULL default `'medium'` when `entry_type = 'task'`, `NULL` for `'event'`/`'note'` |
| `due_date` | `date` | NULL (task due date or event date) |
| `project_slug` | `text` | NULL, FK `(tenant_id, project_slug)` → `task_projects(tenant_id, slug)` |
| `created_by_user_id` | `uuid` | NOT NULL, default `auth.uid()` |
| `created_by` | `text` | NOT NULL, default `current_user_email()` |
| `assigned_user_ids` | `uuid[]` | NOT NULL, default `'{}'` (app-scoped member `user_id`s) |
| `created_at` | `timestamptz` | NOT NULL, default `now()` |
| `updated_at` | `timestamptz` | NOT NULL, default `now()` |
| `deleted_at` | `timestamptz` | NULL |

Indexes:
- `(tenant_id, created_at DESC, id DESC)` partial `WHERE deleted_at IS NULL`.
- GIN index on `assigned_user_ids` partial `WHERE deleted_at IS NULL`.

### Target RPCs

| RPC | Purpose |
| :--- | :--- |
| `list_tasks_cursor(p_tenant_id, p_entry_type, p_status, p_priority, p_assigned_user_id, p_project_slug, p_search, p_cursor_created_at, p_cursor_id, p_limit)` | Cursor-paginated entry list visible to caller (`created_by_user_id = auth.uid()` or `auth.uid() = ANY(assigned_user_ids)`) with filters |
| `create_task(...)` / `update_task(...)` / `soft_delete_task(p_tenant_id, p_task_id)` | Entry CRUD (`task`, `event`, `note`) |
| `list_task_projects(p_tenant_id)` | List projects (all app-scoped members) |
| `create_task_project(p_tenant_id, p_name, p_slug)` / `update_task_project(p_tenant_id, p_project_id, p_name, p_slug)` / `delete_task_project(p_tenant_id, p_project_id)` | Create, edit, and delete projects (`owner` role only) |
| `list_app_tenant_members(p_tenant_id)` | Active app-scoped tenant members (`user_id`, `email`, `name`, role info) for `assigned_user_ids` picker |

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
  components/TaskEntrySignifier.vue
  components/TaskDetailDrawer.vue
  components/TaskConfigDialog.vue
  pages/TasksPage.vue
  routes/index.ts
```

```mermaid
flowchart LR
  Page["TasksPage (/app/tasks)"] --> Filters["TaskFiltersBar (filters & group by)"]
  Page --> Signifier["TaskEntrySignifier (• / × / ○ / -)"]
  Page --> Repo["tasksRepository"]
  Page --> Drawer["TaskDetailDrawer"]
  Page -->|"owner only (gear icon)"| Config["TaskConfigDialog (projects CRUD)"]
  Drawer --> Comments["CommentPanel (entityType='task')"]
  Repo --> RPCs["list_tasks_cursor / CRUD / projects / app members"]
  RPCs --> Tables["public.tasks & public.task_projects"]
```

## Stories

### US-1: Single-page entry list with BuJo signifiers, filters, and group-by
- App-scoped member opens `/app/tasks` and sees their own and assigned entries rendered with Bullet Journal signifiers (`•` / `×` for `task`, `○` for `event`, `-` for `note`), loaded by cursor.
  - [ ] `list_tasks_cursor` enforces app-scoped tenant membership, restricts rows to `created_by_user_id = auth.uid() OR auth.uid() = ANY(assigned_user_ids)`, and returns `items` + `nextCursor`.
  - [ ] Each list row displays the entry's signifier (`•` / `×`, `○`, or `-`); clicking `•` / `×` on a `task` toggles completion.
  - [ ] Filter bar supports `entry_type` (`all`, `task`, `event`, `note`), `status`, `priority`, `assigned_user_id`, `project_slug`, and `search`.
  - [ ] Group-by selector (`none`, `entry_type`, `status`, `priority`, `project_slug`) groups loaded items client-side.
  - [ ] "Load more" fetches the next page using the cursor.

### US-2: Create and edit entry (`task`, `event`, `note`)
- Member opens the right-side `TfSideSheet` (`TaskDetailDrawer`) to create or edit an entry in field order: `entry_type` (`task` `•`, `event` `○`, `note` `-`) → `title` → metadata (`due_date`, `assigned_user_ids`, `project_slug`, plus `status` and `priority` when `entry_type = 'task'`) → `description`.
  - [ ] Blank `title` is rejected.
  - [ ] `status` and `priority` are hidden in UI and stored as `NULL` when `entry_type` is `'event'` or `'note'`.
  - [ ] `assigned_user_ids` options come only from active app-scoped tenant members (`user_id`s); assigning users makes tasks, events, and notes visible to those users.
  - [ ] `created_by_user_id` defaults to `auth.uid()` and `created_by` defaults to `current_user_email()`.

### US-3: Manage projects via owner gear config
- Tenant `owner` clicks the gear icon on `/app/tasks` to open `TaskConfigDialog` and add, edit, or delete projects.
  - [ ] Gear icon is rendered and RPCs (`create_task_project`, `update_task_project`, `delete_task_project`) are authorized only for the `owner` role.
  - [ ] Duplicate `slug` within the same tenant returns a clear validation error on create/edit.
  - [ ] Deleting a project sets `tasks.project_slug` to `NULL` (`ON DELETE SET NULL`) without deleting tasks.
  - [ ] Project changes immediately reflect in entry create/edit and filter dropdowns.

### US-4: Comment on task
- Member opens an entry and posts/deletes plain-text comments.
  - [ ] `CommentPanel` mounts with `entity-type="task"` and `:entity-id="String(task.id)"`.
  - [ ] Existing `comments` kernel RPCs handle listing, adding, and author-only soft-deleting.

## Implementation Phases

### Phase 1: Database schema, RLS, and RPCs (`supabase/schemas/tasks/`)
- Create `02_tables.sql` for `public.task_projects` and `public.tasks` (including `entry_type`, nullable `status`/`priority` constraints, `created_by_user_id`, `assigned_user_ids uuid[]`, cursor index, and GIN index on `assigned_user_ids`).
- Create `04_rls.sql` enforcing active app-scoped tenant membership, creator + `assigned_user_ids` visibility on `tasks`, and `owner`-only writes on `task_projects`.
- Create `03_rpcs.sql` for `list_tasks_cursor`, `create_task`, `update_task`, `soft_delete_task`, `list_task_projects`, `create_task_project`, `update_task_project`, `delete_task_project`, and `list_app_tenant_members`.
- Generate migration / run `backend:reset` and regenerate TypeScript database types.

### Phase 2: Frontend data layer (`web/src/modules/tasks/`)
- Add `types/index.ts` (`EntryType`, `TaskStatus`, `TaskPriority`, `TaskItem`, `TaskProject`, `AppTenantMember`, filter/group-by types).
- Add `repositories/tasksRepository.ts` and `shared/queryKeys/tasksQueryKeys.ts`.
- Add Vue Query composables: `useTasksQuery.ts`, `useTaskMutations.ts`, `useTaskProjects.ts`, and `useAppTenantMembers.ts`.

### Phase 3: Single-page list, BuJo signifiers, and filters
- Build `TaskEntrySignifier.vue` rendering `•` / `×` (`task`), `○` (`event`), and `-` (`note`) with quick status toggle for tasks.
- Build `TaskFiltersBar.vue` with filter controls (`entry_type`, `status`, `priority`, `assigned_user_id`, `project_slug`, `search`) and client-side `group_by`.
- Build `TasksPage.vue` (single-page `/app/tasks` view with cursor "Load more" pagination and grouped/flat list) and register `routes/index.ts`.

### Phase 4: Entry drawer, comments, and owner gear config
- Build `TaskDetailDrawer.vue` using `TfSideSheet` (`web/src/components/ui/TfSideSheet.vue`) for creating/editing `task`, `event`, and `note` entries in field order (`entry_type` → `title` → `due_date` / `assigned_user_ids` / `project_slug` / conditional `status` & `priority` → `description`), plus embedded `CommentPanel` on existing entries.
- Build `TaskConfigDialog.vue` opened from the header gear icon (visible only to `owner` role) to add, edit, and delete `task_projects`.

### Phase 5: Verification
- Run `vue-tsc` and ESLint on `web/src/modules/tasks/`.
- Verify RLS/RPC behavior and UI flows: `• / ○ / -` creation & filtering, `assigned_user_ids` cross-member visibility, and `owner`-only gear config project CRUD.
