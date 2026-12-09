---
name: f-test
description: Bug-hunting frontend Vitest test generator. Triggered via /f-test alongside any feature description, component/store/composable, or conversation context.
---

# Frontend Bug-Hunting Vitest Test Generator (`/f-test`)

Generate bug-hunting frontend Vitest tests in `web/src/`.

## Input Handling

Take whatever feature, page, store, composable, or bug scenario the user describes alongside `/f-test` (or from the current conversation context) and automatically locate the relevant frontend files in `web/src/` before starting.

## Strict 4-Phase Workflow

Follow these 4 phases strictly in order. Do not skip ahead or write tests before completing Phases 1 and 2.

### Phase 1: Analyze Implementation

1. Locate and read the actual target files in `web/src/` — components (`.vue`), Pinia stores, composables, route guards, interceptors, and utilities.
2. Check `web/vitest.config.ts` (note: `environment: 'node'`, `src` alias -> `web/src`) and existing test files (e.g., `web/src/modules/**/__tests__/*.spec.ts`, `web/src/utils/__tests__/*.test.ts`) to match import paths, `vi.hoisted` / `vi.mock` patterns, and conventions.

### Phase 2: Gap & Edge-Case Audit

Before writing any test, explicitly list all identified gaps and edge cases across:
- **State & reactivity bugs**: stale session/cache across tenant or user switches, broken optimistic updates or rollback failures, out-of-order async responses overwriting newer state, mutated shared refs.
- **Validation & boundary gaps**: empty/whitespace inputs, negative/zero/overflow numbers, missing client-side guards, NaN/undefined formatting or calculations.
- **Auth & permission guard holes**: unauthenticated or wrong-role access, missing route guard checks, stale permission flags, UI actions enabled when disallowed.
- **Concurrency & failure modes**: double-submit / missing in-flight lock (`isPending` / loading state), unhandled RPC/network errors, partial failure recovery.

### Phase 3: Write Vitest Tests

1. Pick the right scope (unit test, composable/store test, or component logic test) and place the spec file following repo conventions (e.g., `web/src/modules/<module>/__tests__/<name>.spec.ts` or `web/src/utils/__tests__/<name>.test.ts`).
2. Mock **only** external boundaries (network, `src/boot/supabase`, `vue-router`, `@tanstack/vue-query` if needed, `localStorage`/storage, notification helpers) — never mock the unit under test.
3. Cover happy paths **plus** every gap and edge case identified in Phase 2.
4. Tag every test targeting a suspected production bug with:
   ```ts
   // BUG-HUNT: <concise reason explaining the suspected bug>
   ```

### Phase 4: Bug-First Integrity

1. Assert the **expected correct behavior**, never copy buggy app behavior into assertions.
2. Run Vitest on the new spec file:
   ```bash
   pnpm --filter web exec vitest run <path-relative-to-web>
   ```
3. If any test fails:
   - Do **NOT** loosen, skip, or rewrite assertions to make it pass.
   - Report the exact file, line, and root cause of the failure, then wait for user confirmation before modifying implementation or test code.
