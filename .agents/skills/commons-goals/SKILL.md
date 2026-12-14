---
name: commons-goals
description: Sync goals, milestones, modules, Definition of Done items, and tasks with The Commons Goal & Task API for this repository. Use when inspecting open work, creating well-scoped tasks, claiming or completing tasks, or managing milestones, modules, and DoD items in The Commons.
---

# The Commons Goal & Task Sync (`tradeflow`)

Sync goals, milestones, modules, Definition of Done (DoD) items, and tasks for **TradeFlow BD** with The Commons Goal & Task API using the local `.commons/` file cache.

## Environment & Auth

Load `.env` from the repo root (never commit `.env` or `.commons/.sync-state.json`, and never print or expose `THE_COMMONS_GOAL_TOKEN`):

- `THE_COMMONS_API_URL=https://the-commons-cl5.pages.dev/api/v1`
- `THE_COMMONS_PROJECT_KEY=tradeflow`
- `THE_COMMONS_GOAL_TOKEN` (`tc_goal_...` token)

Required headers on every API call:

- `Authorization: Bearer $THE_COMMONS_GOAL_TOKEN`
- `Content-Type: application/json`

**Goal Scope:**

- **Goal ID:** `3`
- New goals cannot be created via the API. You can update Goal `3` details and create/update/delete milestones, modules, DoD items, and tasks under Goal `3`.

---

## Project Map & Conventions (TradeFlow BD)

Use this map when authoring or solving tasks so every task points to real paths, patterns, and verification checks in this repository.

### Tech Stack & Surfaces

- **Frontend (`web/`):** Vue 3 (`<script setup lang="ts">`) + Quasar 2 (`@quasar/app-vite`) + TypeScript 5.9 + Pinia 3 + TanStack Vue Query v5 (`@tanstack/vue-query`) + Vue Router 5 + Phosphor Icons (`ph ph-*`).
- **Four App Surfaces (`web/src/router/routes.ts`):**
  - `platform` — `/auth/platform/login` -> `/platform/*`
  - `app` — `/app/*` (internal tenant workspace; legacy `/:tenantSlug/app/*` redirects to `/app/*`)
  - `shop` — `/shop/:tenantSlug/*` or tenant `public_domain`
  - `investor` — `/investor/*` (v1 read-only investor portal)
- **Backend (`supabase/`):** Multi-tenant Supabase Postgres scoped by `tenant_id` (`parent_tenant_id` is retired), declarative SQL schemas, timestamped migrations, RPC-first writes where RLS is computed, Deno Edge Functions, and pgTAP SQL tests.
- **Edge & Feeds:** Cloudflare Pages middleware in `web/functions/_middleware.js`; Python supplier scrapers, Excel uploaders, and catalog sync scripts in `python/`.

### Exact Root Paths by Layer

| Layer | Exact Root Path(s) | Conventions & Key Files |
|---|---|---|
| **Domain Modules** | `web/src/modules/<module>/` (and `submodules/<sub>/`) | `workspace` (`auth`, `dashboard`, `landing`, `navigation`, `notifications`), `tenant` (`access_control`, `feature_catalog`, `global_reference`, `membership`, `settings`), `people` (`customer`, `vendor`, `investor_capital`, `investor_portal`), `preorder_costing_file`, `procurement_stock` (`global_stock`, shipments, WMS), `proxy_purchase`, `shop_order` (`products`, `product_based_costing`, orders/dropship), `koba`, `thrift`, `finance` (`bills_pays`, `invoice_shared`, `reporting_treasury`), `tasks`, `comments`, `docs` (`help`, `operating_manual`) |
| **Module Internals** | `web/src/modules/<module>/{routes,pages,components,composables,stores,services,repositories,types,utils,__tests__}/` | Flow: PascalCase `.vue` Page/Component -> `use*Query.ts` composable or `<module>Store.ts` -> `<entity>Service.ts` -> `<entity>Repository.ts` -> Supabase client / RPC |
| **Router** | `web/src/router/routes.ts`, `web/src/router/index.ts` | Aggregates `routes` from each module/submodule; scope-prefixed paths |
| **UI Design System (`Tf*`)** | `web/src/components/ui/`, `web/src/components/`, `web/src/css/app.scss` | Use `--tf-*` tokens (never `--bw-*` or raw hex); `<TfBtn>`, `<TfStatusBadge>` (`statusMap.ts`), `<TfSideSheet>`, `<TfDrawerSectionTabs>`, `<TfEntityListShell>`, `<TfEmptyState>`, `<TfConfirmDialog>`, `<TfSkeletonRows>`, `<SmartImage>`. New ops lists mirror `docs/guides/OpsListPage.skeleton.vue` (`q-page.page-fixed-layout`, `outlined dense hide-bottom-space` inputs) |
| **Global State & Helpers** | `web/src/stores/`, `web/src/composables/`, `web/src/query/`, `web/src/utils/`, `web/src/shared/`, `web/src/boot/` | Toasts/feedback via `useNotify.ts` or `appFeedback.ts`; query client & stale times in `web/src/query/` |
| **Generated DB Types** | `web/src/types/database.types.ts` | Generated via `pnpm run backend:local` or `pnpm run backend:types` — **grep only; never full-read or hand-edit** |
| **DB Declarative Schemas** | `supabase/schemas/<domain>/` | Domains: `bills_pays`, `comments`, `costing`, `global_reference`, `money_kernel_v2`, `permissions`, `proxy_purchase`, `reporting`, `shop`, `tag`, `tasks`, `tenants`, `thrift`, `wallet`, `wms` (+ legacy `public.sql` — never full-read) |
| **DB Migrations** | `supabase/migrations/YYYYMMDDHHMMSS_description.sql` | Create unique timestamp via `pnpm run backend:new-migration <name>`; snake_case SQL; RPCs named `verb_noun_for_scope` |
| **Edge Functions** | `supabase/functions/<fn-name>/` | `cloudinary-delete`, `dispatch-notification`, `drive-delete`, `drive-sync-shipment`, `drive-upload`, `image-proxy`, `_shared` |
| **Python Pipelines** | `python/` (`scripts/uk/`, `*_uploader/`, `check_fresh/`) | Supplier catalog scraping, normalization, Excel uploaders (`pc`, `wts`, `elf`, `koba`, `lavishta`) |
| **Tests** | `web/src/**/__tests__/*.{test,spec}.ts`, `web/e2e/*.spec.ts`, `supabase/tests/*.sql` | Co-located Vitest unit tests, Playwright E2E specs, and pgTAP database test suites |

### Critical Repo Guardrails

- **Local Database Safety:** Default to `pnpm run backend:local` (applies new migrations + updates local TS types while keeping data). **NEVER** run `pnpm run backend:reset`, `backend:pull-prod-data`, or `backend:restore-dumps` unless the user explicitly asks.
- **Locked Domain Boundaries:** Stock-backed shops sell from `global_stock_allocations` only; never mix `global_stocks` with `koba_*` or `thrift_*`; scope column is `tenant_id`.
- **Code First:** Inspect code and `supabase/schemas/<domain>/` directly; do not open `docs/` unless named by the user (except `docs/guides/OpsListPage.skeleton.vue` for new ops list chrome).

### Local Verification Commands

- **Frontend full check (prepare + typecheck + lint):** `pnpm run frontend:check`
- **Typecheck / Lint individually:** `pnpm run type-check` / `pnpm run lint`
- **Targeted Vitest unit tests:** `pnpm --filter web exec vitest run <path-under-web/src>` (or full suite: `pnpm run frontend:test`)
- **UI & naming guards:** `pnpm run check:ui-colors`, `pnpm run check:contrast`, `pnpm run check:tenant-naming`
- **Apply local DB migrations + types:** `pnpm run backend:local`
- **Database pgTAP tests:** `pnpm run backend:test:<module>` (`proxy_purchase`, `shipment`, `bills_pays`, `dropship`, `stock`), `node scripts/test-backend.mjs --file supabase/tests/<file>.sql`, or `pnpm run backend:test`
- **Money kernel invariants (when touching `bills_pays` / `money_kernel_v2`):** `pnpm run verify:money` and `pnpm run test:money:concurrency`
- **Playwright E2E (when UI flow requires browser verification):** `pnpm run e2e:test`

---

## Plain, Human-Understandable English (Mandatory)

- Write `north_star`, `final_outcome`, milestone/module/task titles, `resolution_note`, `retrospective_note`, DoD criteria, and the top **Summary** of each task in **clear, everyday English** that a **non-technical end user** can read and understand.
- Explain *what* the feature or fix achieves for the user and *why* it matters.
- Put commit SHAs and branch names in `external_ref` only.

---

## Task-Creation Rules & Per-Type Context (Mandatory — Zero-Research Solving)

Whenever adding or creating a task:

1. **Do one quick targeted lookup in this repo at task-creation time** (`grep` / `glob` / targeted `read_file`) so the solving agent later has exact paths and symbols without wasting tokens researching.
2. **Never write vague references** like `"the modal"` or `"the list page"` without exact repo paths. Prefix files that must be created with `[NEW]`. Keep context compact (paths, component/store/RPC names, constraints — no large code dumps).
3. **Format every task `description` in GFM** starting with a `## Summary` (1–2 plain-English sentences for non-technical readers) followed by `## Implementation Context` tailored to its `tag`:

### 1. `feature` / `design`

```markdown
## Summary
<1–2 plain-English sentences explaining what users or operators can do and why it helps.>

## Implementation Context
- **Surface & Route:** `<app|shop|platform|investor>` — `<route path>` (`web/src/modules/<module>/routes/...`)
- **Files & Symbols:**
  - `web/src/modules/<module>/pages/<Page>.vue` (or `[NEW] web/src/modules/<module>/components/<Component>.vue`)
  - `web/src/modules/<module>/composables/use<Name>Query.ts` / `repositories/<entity>Repository.ts`
- **Pattern to Mirror:** `<exact existing file/component in this repo to follow>`
- **Data / Schema / RPC Impact:** `<none, or supabase/schemas/<domain>/... + new migration + RPC name>`
```

### 2. `bug`

```markdown
## Summary
<1–2 plain-English sentences explaining what is going wrong for users and what fixing it restores.>

## Implementation Context
- **Repro / Trigger:** <exact user steps, input state, or condition>
- **Actual vs. Expected:** <what currently happens> vs. <what should happen>
- **Suspected Location:** `<exact file / component / composable / RPC path>` (or `Unknown — investigate first` if unconfirmed)
```

### 3. `refactor` / `perf` / `chore` / `test` / `docs`

```markdown
## Summary
<1–2 plain-English sentences explaining why this cleanup, test, or speed improvement matters.>

## Implementation Context
- **Target Files & Symbols:** `<exact file paths and functions/components/tables>`
- **Out of Scope:** <adjacent files, schemas, or behaviors that must remain untouched>
- **Invariant:** <exact user-visible or financial/RLS behavior that must not change>
```

### `acceptance_note` Format (All Task Tags)

Always format `acceptance_note` as a GFM checklist (`- [ ]`) combining user-visible outcomes with this repo's exact verification command(s):

```markdown
- [ ] <User-visible outcome 1 in plain English>
- [ ] <User-visible outcome 2 in plain English>
- [ ] Verification passes: `pnpm --filter web exec vitest run src/modules/<module>` and `pnpm run frontend:check` (plus `pnpm run backend:test:<module>` if SQL/RPC changed)
```

---

## GitHub-Flavored Markdown (GFM) & Mermaid Format (Mandatory)

- Write all long-form fields (`goals.north_star`, `goals.final_outcome`, `milestones.retrospective_note`, `modules.description`, `dod_items.criterion`, and `tasks.{description, acceptance_note, resolution_note}`) in clean **GitHub-Flavored Markdown (GFM)** (`## headings`, `- bullets`, `- [ ] checklists`, `` `code` ``, GFM tables, blockquotes) — **never raw HTML** (no `<p>`, `<ul>`, `<div>`, etc.).
- Use fenced ```` ```mermaid ```` blocks (`flowchart`, `sequenceDiagram`, `stateDiagram-v2`) inside `modules.description` or other Markdown fields to document business logic, state transitions, and workflows.
- Scope Milestone Definition of Done items by setting `milestone_id` on `dod_items` (or `null` for Goal-level DoD).

---

## Local Workspace Cache & File-Wise Sync (`.commons/`)

Work locally against `.commons/` instead of calling the API on every small edit. Commit `.commons/*.json`, `.commons/milestones/*.json`, and `.commons/modules/*.json` to git; keep `.commons/.sync-state.json` gitignored.

- `.commons/goal.json` — Goal `3` metadata + `project_key` (committed)
- `.commons/dod.json` — Definition of Done items (committed)
- `.commons/milestones/m-<id>-<slug>.json` — Milestone metadata (committed)
- `.commons/modules/mod-<id>-<slug>.json` — Module metadata + its `tasks` array (committed)
- `.commons/.sync-state.json` — Gitignored sync state tracking per-file SHA-256 `hash`, `last_synced_at`, and `remote_updated_at`

Sync rules:

1. **Pull (Delta-Only):** Call `GET $THE_COMMONS_API_URL/goals/3/sync?since=<last_sync_at>` (omit `since` on first pull) so only changed records are downloaded and written.
2. **Push (File-Wise):** Only `POST`/`PATCH` files whose local SHA-256 hash differs from `.commons/.sync-state.json`.
3. **Conflicts:** Before pushing, check `/goals/3/sync?since=<last_sync_at>`; abort and warn if both the local file hash and remote `updated_at` changed.

---

## CLI Sync Script (`pnpm commons`)

Use `scripts/commons-sync.mjs` (`"commons": "node scripts/commons-sync.mjs"` in `package.json`) for 0-token delta pulls, file-wise pushes, and task transitions:

- **Pull remote delta into `.commons/`:**
  `pnpm commons pull`
- **Push all locally modified `.commons/` files (or one file):**
  `pnpm commons push`
  `pnpm commons push --file .commons/modules/mod-<id>-<slug>.json`
- **Do not claim / `in_progress`:** skip `pnpm commons start`. Leave the task `todo` until it is finished.
- **Complete a task after verification passes (`done`) — this is the only status sync:**
  `pnpm commons done <taskId> --minutes <n> --note "<plain-English GFM summary of what changed and checks passed>" --ref "<commit-or-branch>"`
  *(Add `--no-push` to update the local `.commons/modules/*.json` file first and push later via `pnpm commons push`.)*

---

## Direct HTTP Endpoints Reference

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
  - `PATCH $THE_COMMONS_API_URL/dod/{dodId}` (set `is_done: true` when related tasks are done)
  - `DELETE $THE_COMMONS_API_URL/dod/{dodId}`
- **Create task:**
  `POST $THE_COMMONS_API_URL/goals/3/tasks`
  Always set both `tag` and `priority`. `tag` defaults to `"feature"`; `priority` defaults to `"medium"`.
  - `urgent`: blockers, broken builds, data-loss/security bugs, or critical-path items.
  - `high`: core milestone deliverables or high-impact user-facing fixes.
  - `medium`: standard feature work, refactors, or improvements.
  - `low`: nice-to-have polish, minor docs, or non-blocking cleanups.
  - `none`: unprioritized backlog/research items.
  ```json
  {
    "module_id": 0,
    "title": "...",
    "tag": "feature|bug|test|refactor|perf|docs|chore|design|research",
    "priority": "urgent|high|medium|low|none",
    "description": "...",
    "acceptance_note": "...",
    "estimated_minutes": 60
  }
  ```
- **Update priority:**
  `PATCH $THE_COMMONS_API_URL/tasks/{taskId}` with `{ "priority": "urgent|high|medium|low|none" }`.
- **Filter tasks:**
  `GET $THE_COMMONS_API_URL/goals/3/tasks` (or `/tasks`) with `?priority=urgent,high` alongside `?status=`, `?tag=`, and `?q=`.
- **Do not PATCH `in_progress`.** Only complete after tests/typecheck pass:
  `PATCH $THE_COMMONS_API_URL/tasks/{taskId}`
  ```json
  {
    "status": "done",
    "actual_minutes": 30,
    "resolution_note": "<plain-English summary of what changed and checks passed>",
    "external_ref": "<commit/branch>"
  }
  ```
- **Drop task (soft-cut only):**
  `DELETE $THE_COMMONS_API_URL/tasks/{taskId}`
