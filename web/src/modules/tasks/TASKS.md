# Task Management

Internal **Bullet Journal** list: tasks, events, notes. Staff create, assign, filter, and soft-delete **done** tasks. Not shop orders, not Commons Goal tasks.

Commons: `.commons/modules/mod-58-task-management.json` (module 58, milestone 16).

**Not this module:** Comments product (drawer uses `CommentPanel`), notification dispatch settings, Koba/Thrift.

## Who and where

- **Users:** App-scoped owner / manager / staff (write); viewer (read). `/app/tasks` (`TasksPage.vue`). Route guard is **app + tenant only** — no `requiredModule`.
- **Data:** `public.tasks` (soft `deleted_at`), `task_projects`. RPCs in `supabase/schemas/tasks/03_rpcs.sql`. Client: `tasksRepository.ts`.

Entry types: `task` (status + priority required), `event`, `note` (no status/priority). Status: `todo` / `in_progress` / `done`.

```mermaid
flowchart LR
  List[list_tasks_cursor] --> Page[TasksPage]
  Create[create_task] --> Row[tasks]
  Assign[assigned_user_ids] --> Row
  Done[status done] --> Delete[soft_delete_task]
```

## Rules that must stay true

1. Other companies cannot list or write this book’s tasks (B7).
2. Assignees must be **active app-scoped** members (`trg_fn_tasks_guardrails` + `create_task`).
3. `created_by_user_id` cannot change; `tenant_id` cannot change.
4. UI bulk-delete is **done tasks only** (`TasksPage` `selectedDoneIds`).
5. Cursor list does not return `deleted_at` rows.

## Open gaps

`GRANT ALL` on `tasks` / RPCs to **anon**. Bulk delete is N× `soft_delete_task` (`Promise.all`) and SQL does **not** require `done`. Assign does **not** enqueue a notification. Shop-scoped members can comment on task entities (B7 T32). No default “assigned to me” / overdue filter. B7 T18/T19 still tagged against RLS even though the trigger now checks assignees and `created_by`.

## Tests already in repo

- Vitest: `web/src/modules/tasks/__tests__/useTaskMutations.spec.ts`, `pages/__tests__/TasksPage.ui.spec.ts`.
- pgTAP: `supabase/tests/b7_tasks_comments_notifications_bug_hunt.sql`.

Verify: `pnpm --filter web exec vitest run src/modules/tasks` and `node scripts/test-backend.mjs --file supabase/tests/b7_tasks_comments_notifications_bug_hunt.sql`.
