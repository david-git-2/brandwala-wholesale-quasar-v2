---
name: commons-goals
description: Sync goals, milestones, modules, Definition of Done items, and tasks with The Commons Goal & Task API for this repository. Use when inspecting open work, claiming or completing tasks, or managing milestones, modules, and DoD items in The Commons.
---

# The Commons Goal & Task Sync

Sync project work for `tradeflow` with The Commons Goal & Task API.

## Environment & Auth

Load `.env` (never commit `.env` or `.commons/.sync-state.json`, and never expose `THE_COMMONS_GOAL_TOKEN`):

- `THE_COMMONS_API_URL=https://the-commons-cl5.pages.dev/api/v1`
- `THE_COMMONS_PROJECT_KEY=tradeflow`
- `THE_COMMONS_GOAL_TOKEN` (`tc_goal_...` token)

Required headers on all requests:

- `Authorization: Bearer $THE_COMMONS_GOAL_TOKEN`
- `Content-Type: application/json`

## Goal Scope

- **Goal ID:** `3`
- New goals cannot be created via the API; you can update Goal `3` details and create/update/delete milestones, modules, Definition of Done (DoD) items, and tasks under Goal `3`.

## Plain, Human-Understandable English (Mandatory)

- Write `north_star`, `final_outcome`, milestone/module/task titles, `description`, `acceptance_note`, `resolution_note`, `retrospective_note`, and DoD criteria in **clear, everyday English** that a **non-technical end user** can read and understand.
- Explain *what* the feature or fix achieves for the user and *why* it matters — avoid developer jargon, raw file paths, function/symbol names, or internal implementation shorthand (put commit SHAs/branches in `external_ref` only).

## GitHub-Flavored Markdown (GFM) & Mermaid Format (Mandatory)

- Write all long-form fields (`goals.north_star`, `goals.final_outcome`, `milestones.retrospective_note`, `modules.description`, `dod_items.criterion`, and `tasks.{description, acceptance_note, resolution_note}`) in clean **GitHub-Flavored Markdown (GFM)** (`## headings`, `- bullets`, `- [ ] checklists`, `` `code` ``, GFM tables, blockquotes) — **never raw HTML** (no `<p>`, `<ul>`, `<div>`, etc.).
- Use fenced ```` ```mermaid ```` blocks (`flowchart`, `sequenceDiagram`, `stateDiagram-v2`) inside `modules.description` or other Markdown fields to document business logic, state transitions, and workflows.
- Scope Milestone Definition of Done items by setting `milestone_id` on `dod_items` (or `null` for Goal-level DoD).

## Local Workspace Cache & File-Wise Sync (`.commons/`)

Maintain a local `.commons/` folder instead of calling the API on every small step:

- `.commons/goal.json` — goal metadata + `project_key` (committed to git)
- `.commons/dod.json` — Definition of Done items (committed to git)
- `.commons/milestones/m-<id>-<slug>.json` — milestone metadata (committed to git)
- `.commons/modules/mod-<id>-<slug>.json` — module + its tasks (committed to git)
- `.commons/.sync-state.json` — gitignored; tracks per-file SHA-256 `hash`, `last_synced_at`, and `remote_updated_at`

Workflow against `.commons/`:

1. **Pull (Delta-Only):** Always call `GET $THE_COMMONS_API_URL/goals/3/sync?since=<last_sync_at>` (omit `since` on first pull) so only changed files are downloaded and written.
2. **Push (File-Wise):** Only `POST`/`PATCH` files whose local SHA-256 hash changed since `last_synced_at`.
3. **Conflicts:** Before pushing, check `/sync?since=...`; abort and warn if both the local file hash and remote `updated_at` changed.

## Endpoints & Workflow

- **Delta Sync (Preferred):**
  `GET $THE_COMMONS_API_URL/goals/3/sync?since=<iso>` (returns only changed `goal`, `dod_items`, `milestones`, and `modules` with their tasks + `server_time`)
- **Inspect full goal (first-time / fallback):**
  `GET $THE_COMMONS_API_URL/goals/3?task_status=todo,in_progress`
- **Update goal details:**
  `PATCH $THE_COMMONS_API_URL/goals/3`
- **Create / update / delete milestone (main feature):**
  - `POST $THE_COMMONS_API_URL/goals/3/milestones`
  - `PATCH $THE_COMMONS_API_URL/milestones/{milestoneId}`
  - `DELETE $THE_COMMONS_API_URL/milestones/{milestoneId}`
- **Create / update / delete module (core section):**
  - `POST $THE_COMMONS_API_URL/goals/3/modules`
  - `PATCH $THE_COMMONS_API_URL/modules/{moduleId}`
  - `DELETE $THE_COMMONS_API_URL/modules/{moduleId}`
- **Create / update / mark done / delete Definition of Done:**
  - `POST $THE_COMMONS_API_URL/goals/3/dod`
  - `PATCH $THE_COMMONS_API_URL/dod/{dodId}` (mark `is_done: true` when related tasks are done)
  - `DELETE $THE_COMMONS_API_URL/dod/{dodId}`
- **Create task:**
  `POST $THE_COMMONS_API_URL/goals/3/tasks`
  (`tag` defaults to `"feature"` and can also be updated via `PATCH /tasks/{taskId}`)
  ```json
  {
    "module_id": 0,
    "title": "...",
    "tag": "feature|bug|test|refactor|perf|docs|chore|design|research",
    "description": "...",
    "acceptance_note": "...",
    "estimated_minutes": 60
  }
  ```
- **Claim task before coding:**
  `PATCH $THE_COMMONS_API_URL/tasks/{taskId}`
  ```json
  {
    "status": "in_progress"
  }
  ```
- **Complete task after tests/typecheck pass:**
  `PATCH $THE_COMMONS_API_URL/tasks/{taskId}`
  ```json
  {
    "status": "done",
    "actual_minutes": 0,
    "resolution_note": "<plain-English summary of what changed and checks passed>",
    "external_ref": "<commit/branch>"
  }
  ```
- **Drop task (soft-cut only):**
  `DELETE $THE_COMMONS_API_URL/tasks/{taskId}`

## Optional CLI Helper

Click **Copy Sync Script** on the Access Tokens page to save `scripts/commons-sync.mjs`, then run:

- `node scripts/commons-sync.mjs pull`
- `node scripts/commons-sync.mjs push`
- `node scripts/commons-sync.mjs push --file <path>`
