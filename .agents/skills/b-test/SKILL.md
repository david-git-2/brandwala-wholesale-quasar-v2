---
name: b-test
description: Bug-hunting Supabase SQL (pgTAP) test generator. Triggered via /b-test alongside any feature description, file path, or conversation context.
---

# Backend Bug-Hunting pgTAP Test Generator (`/b-test`)

Generate bug-hunting PostgreSQL / Supabase pgTAP tests in `supabase/tests/`.

## Input Handling

Take whatever feature, flow, table, RPC, or bug scenario the user describes alongside `/b-test` (or from the current conversation context) and automatically locate the relevant SQL implementation files in `supabase/schemas/` and `supabase/migrations/` before starting.

## Strict 4-Phase Workflow

Follow these 4 phases strictly in order. Do not skip ahead or write tests before completing Phases 1 and 2.

### Phase 1: Analyze Implementation

1. Locate and read the actual SQL implementation files (`supabase/schemas/**/*.sql` and relevant `supabase/migrations/*.sql`) — tables, constraints, indexes, triggers, RLS policies, RPCs, `SECURITY DEFINER` / `SECURITY INVOKER` settings, `SET search_path`, and auth/membership helpers.
2. Never guess behavior from filenames, migration titles, or frontend callers; verify every column, policy expression, and function body directly in the SQL.

### Phase 2: Gap & Edge-Case Audit

Before writing any test, explicitly list all identified gaps and edge cases across:
- **Security & RLS gaps**: cross-tenant leaks, spoofable parameters (e.g., client-supplied `tenant_id` or `user_id` not validated against `auth.uid()` / membership), `GRANT` precedence, `SECURITY DEFINER` privilege escalation, inactive/suspended tenants or memberships, `anon` vs `authenticated` exposure.
- **Data integrity & constraint gaps**: missing `CHECK` / `UNIQUE` / `FK` constraints, nullable columns that should be `NOT NULL`, negative/zero quantity or amount edge cases, state-transition bypasses.
- **Trigger & RPC concurrency / idempotency bugs**: race conditions, missing row locks, non-idempotent retries, partial updates, stale derived totals.
- **Specification vs. SQL contradictions**: mismatches between intended business rules and what the SQL actually enforces.

### Phase 3: Write pgTAP SQL Tests

1. Create the test file in `supabase/tests/<descriptive_name>.sql` following the repo's pgTAP conventions:
   - Wrap the entire test in `BEGIN;`, `SELECT plan(N);`, ..., `SELECT * FROM finish();`, `ROLLBACK;`.
   - Use `CREATE TEMP TABLE` and `CREATE OR REPLACE FUNCTION pg_temp.*` for isolated test fixtures and helpers (mirroring existing suites like `supabase/tests/auth_login_membership_security.sql` and `supabase/tests/money_kernel_02_security_rls.sql`).
2. Test realistic roles (`authenticated`, `anon`, and cross-tenant / unprivileged users) using `SET LOCAL role` (or `set_config('role', ..., true)`) together with JWT claim settings (`request.jwt.claims`, `request.jwt.claim.sub`, `request.jwt.claim.role`, `request.jwt.claim.tenant_id`).
3. Cover happy paths **plus** every gap and edge case identified in Phase 2.
4. Tag every test assertion or block targeting a suspected production bug with:
   ```sql
   -- BUG-HUNT: <concise reason explaining the suspected bug>
   ```

### Phase 4: Bug-First Integrity

1. Assert the **expected correct behavior**, never mirror buggy SQL just to make a test pass.
2. Run the test suite if local Supabase is available:
   - `supabase test db` (or `pnpm exec supabase test db` / `node scripts/test-backend.mjs <test_file_name>`).
   - **Never** run `pnpm run backend:reset` or `supabase db reset`.
3. If any test fails:
   - Do **NOT** alter, weaken, skip, or delete the test assertion to make it pass.
   - Report the exact SQL file, function/trigger/policy name, and root cause of the failure, then wait for user confirmation before modifying implementation or test code.
