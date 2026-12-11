# Money Kernel (`money_kernel`) — Exhaustive Test Cases Specification (Happy Paths + Edge Cases)

> **Source Spec:** [money-kernel-specification.md](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/docs/architecture/money-kernel-specification.md) (including Clarifications #1–#4 and Decisions D1–D5)  
> **Target Suites:** `supabase/tests/` (`pgTAP`) + multi-session concurrency harness (Node `pg` / `dblink` / `psql`).  
> **Coverage Standard:** Every table constraint, trigger, RLS policy, and all 35 RPCs (20 Write, 8 Read, 7 Bundle) must have both **Happy Path** and **Edge/Corner Case** tests.  
> **Non-Regression Gate:** `pnpm run backend:test:bills_pays`, `pnpm run verify:money`, and `pnpm run backend:test` must remain green.

---

## Harness & Execution Rules

1. **Role Discipline:** Run all security/RLS tests under `SET LOCAL ROLE authenticated` with JWT claims (`sub`, `role = 'authenticated'`, `request.jwt.claim.tenant_id`). Also test `anon` (total deny) and `service_role` (bypass where permitted).
2. **Deferred Trigger Modes:** Test both mid-transaction state (via `flush_deferred_pays()`) **and** natural `COMMIT` firing of `DEFERRABLE INITIALLY DEFERRED` triggers (`trg_pays_apply`, `trg_check_pays_overalloc`).
3. **Concurrency Isolation:** All `MK-CONC-*` cases must run across 2+ independent DB sessions outside a single rollback transaction, using a synchronization barrier (e.g., advisory lock or `pg_sleep` stagger) to force lock contention.
4. **Invariants Checked After Every Mutation Test:**
   - `cash_bundles.amount >= 0` and `(closed_at IS NULL OR amount = 0)`
   - `bills.status = 'voided' OR (paid_amount + due_amount + written_off_amount = total_amount)`
   - `SUM(pay_bundle_lines)` per bundle (posted `pays` only) equals `cash_bundles.amount`

---

## Suite 1: Schema Constraints, Boundaries & Guard Triggers (`MK-SCHEMA-*`) — [x] Done

| ID | Type | Target | Setup & Action | Expected Result |
| --- | --- | --- | --- | --- |
| **MK-SCHEMA-01** | Edge | Composite currency FK (P3-2) | Insert into `cash_bundles`, `pays`, and `bills` with `currency_id` of `BDT` paired with `currency_code = 'USD'`. | Fails with foreign-key violation (`23503`). |
| **MK-SCHEMA-02** | Edge | `meta` 8KB size limit | Insert/update `pays`, `bills`, and `bill_bundles` with `meta` of `pg_column_size = 8100` bytes (pass) vs `>= 8192` bytes (fail). | `8100` succeeds; `>= 8192` fails `CHECK` (`23514`). |
| **MK-SCHEMA-03** | Edge | Zero & negative monetary/rate bounds (P3-3) | Attempt `amount = 0`, `amount = -1`, `books_amount = 0`, `books_rate = 0`, `exchange_rate = 0` on `pays`/`pay_bundle_lines`/`cash_bundles`; `line_total = -0.01` on `bill_lines`. | All rejected by `CHECK` constraints or `invalid_amount`/`invalid_rate`. |
| **MK-SCHEMA-04** | Edge | `bills` status-amount CHECKs (P3-4, Clarif. #4) | Direct SQL updates attempting: `draft` with `paid_amount = 1`, `paid` with `due_amount = 1`, `written_off` with `due_amount = 1`, `paid + due + written_off != total_amount`, and `voided` with `due = 0, written_off = 0, total = 100`. | First 4 fail `CHECK`; `voided` passes (exempted). |
| **MK-SCHEMA-05** | Edge | `bill_lines` structural checks | Insert `bill_lines` with `source_entity = 'order'` and `source_id = NULL` (and vice versa); insert duplicate `(bill_id, line_no)`. | Fails `CHECK` (`23514`) and `UNIQUE` (`23505`). |
| **MK-SCHEMA-06** | Edge | `bill_settlements` structural checks | Insert: (a) `settlement_kind='pay'` with `pays_id IS NULL`; (b) `'document'` with `pays_id IS NOT NULL`; (c) `'document'` with `source_bill_id = bill_id` (self-settlement); (d) duplicate `(bill_id, pays_id)`. | All 4 fail `CHECK` / `UNIQUE`. |
| **MK-SCHEMA-07** | Edge | `trg_bundle_guard` & `trg_validate_default_bundle` | (a) `INSERT INTO cash_bundles (..., amount = 10)`. (b) `UPDATE cash_bundles SET amount = 10` without `money.bundle_writer = '1'`. (c) Set `cashbooks.default_cash_bundle_id` to a bundle belonging to another cashbook. | All 3 rejected by triggers. |
| **MK-SCHEMA-08** | Edge | Immutability & delete blocks (`pays`, `pay_bundle_lines`, `bill_settlements`, `bill_events`, `bills`) | Attempt direct `UPDATE` on `voided` `pays`, `bill_settlements`, `bill_events`, `pay_bundle_lines.amount`; attempt `DELETE`/`TRUNCATE` without `money.allow_kernel_delete = '1'`. | All blocked; `pay_bundle_lines` allows **only** `balance_after` backfill from `NULL` when `money.bundle_writer = '1'` (Clarif. #1). |

---

## Suite 2: Security, RLS & Cross-Tenant Isolation (`MK-SEC-*`) — [x] Done

| ID | Type | Target | Setup & Action | Expected Result |
| --- | --- | --- | --- | --- |
| **MK-SEC-01** | Edge | `anon` role total deny | `SET LOCAL ROLE anon`; call any `rpc_*` and `SELECT` from `money_kernel.*`. | All fail with permission denied (`42501`). |
| **MK-SEC-02** | Happy | `service_role` execution | `SET LOCAL ROLE service_role` (`auth.uid() IS NULL`); call `rpc_allocate_invoice_no`, `rpc_deposit`, `rpc_get_bill`. | All succeed. |
| **MK-SEC-03** | Edge | `rpc_provision_cashbook_currency` auth (P0-1) | (a) Read-only user (`payments:view`) calls `rpc_provision_cashbook_currency`. (b) User with `deposit` (`collect_payment`) but no `fx_override` (`allocate_payment`) passes `p_books_rate => 125` vs `NULL`. | (a) `access_denied`. (b) `125` → `access_denied`; `NULL` → succeeds. |
| **MK-SEC-04** | Edge | `rpc_update_pays` dual permission (P0-1) | User A has `pay` only (no `void`); User B has `void` only (no `pay`). Both call `rpc_update_pays`. | Both fail with `access_denied`. |
| **MK-SEC-05** | Edge | `rpc_transfer_*` permission & spend check (P0-1) | User with `withdraw` only (no `transfer`); or authorized user transferring from a profile with `is_active = false` or `deleted_at IS NOT NULL`. | Fails with `access_denied`. |
| **MK-SEC-06** | Edge | Read RPCs & Bundle Read auth (P0-1) | Tenant member with **no** `payments` or `global_invoice` permissions calls `rpc_query_bills`, `rpc_profile_transactions`, `rpc_get_bill`, `rpc_get_pot_balance`, `rpc_get_pot_balances`, `rpc_list_profile_cashbook_bundles`, `rpc_get_bill_bundle`, `rpc_list_bill_bundles`. | All fail with `access_denied`. |
| **MK-SEC-07** | Edge | Direct PostgREST `SELECT` & Views RLS (P0-1) | Unauthorized tenant member runs `SELECT` on all 11 sensitive tables and all 4 `v_*` views (`v_bills_unified`, `v_bill_lines_unified`, `v_bill_events`, `v_pot_balances`), plus `invoice_no_counters`, `money_outbox`, `bill_kind_registry`. | `0` rows on all 11 tables, 4 views, `invoice_no_counters`, `money_outbox`; `bill_kind_registry` readable. |
| **MK-SEC-08** | Happy/Perf | Authorized Read RLS + `InitPlan` check (Clarif. #2) | Authorized user in Tenant A queries Tenant A + Tenant B data via `rpc_query_bills`, `v_bills_unified`, and direct `SELECT`. Inspect `EXPLAIN`. | Returns Tenant A rows only; `EXPLAIN` confirms uncorrelated `InitPlan` for `auth_tenant_id()` and `can_read_money_kernel(...)`. |
| **MK-SEC-09** | Edge | **Cross-tenant ID injection into `SECURITY DEFINER` RPCs** | Authorized user of Tenant A calls `rpc_deposit`, `rpc_withdraw`, `rpc_transfer_p2p`, `rpc_pay_bills`, `rpc_void_pays`, `rpc_revert_pays`, `rpc_issue_bill`, `rpc_void_bill`, `rpc_write_off_bill`, `rpc_add_bills_to_bundle`, `rpc_get_bill` passing `p_tenant_id = Tenant A` but referencing a `pot_id`, `profile_id`, `bill_id`, `pays_id`, or `bundle_id` owned by **Tenant B**. | Every call fails with `not_found` / `access_denied`; zero Tenant B rows read or mutated. |
| **MK-SEC-10** | Edge | Direct DML & internal RPC block | Full-permission `authenticated` user attempts `INSERT`/`UPDATE`/`DELETE` on `money_kernel.*` tables and calls `rpc_allocate_invoice_no`. | Permission denied (`42501`). |
| **MK-SEC-11** | Edge | `p_uid` helper fidelity (P2-6) | Call `membership_has_money_action(unprivileged_uid, tenant, 'pay')` while session `auth.uid()` is privileged. | Returns `false` (honors `p_uid`, not session `auth.uid()`). |

---

## Suite 3: Provisioning, Cashbook & FX-Lot Conservation (`MK-LOT-*`) — [x] Done

| ID | Type | Target | Setup & Action | Expected Result |
| --- | --- | --- | --- | --- |
| **MK-LOT-01** | Happy | Auto-provisioning trigger | Insert `public.profiles` for `customer`, `tenant`, and `supplier`. | `customer`/`tenant` get `cashbook`, `'main'` + `'courier_bdt'` locations + default BDT bundle; `supplier` gets `'main'` + default BDT bundle. |
| **MK-LOT-02** | Happy | `rpc_deposit` new lot vs existing lot | (a) `rpc_deposit(p_pot_id => NULL, 'USD', 100)` with `books_rate = 120`. (b) `rpc_deposit(p_pot_id => existing_lot, 'USD', 50)`. | (a) Opens new USD `cash_bundle` (`opened_pay_id` set, `amount = 100`). (b) Credits existing lot (`amount = 150`). `to_balance_after` populated immediately. |
| **MK-LOT-03** | Happy | `rpc_withdraw` default resolution & exact drain | Deposit `250.5000` into default bundle. Call `rpc_withdraw(p_pot_id => NULL, 100.2500)` then `rpc_withdraw(150.2500)`. | Balance steps `250.5000 -> 150.2500 -> 0.0000`; `from_balance_after` matches; attempting another `0.0001` fails `insufficient_balance`. |
| **MK-LOT-04** | Edge | Missing FX rate / invalid currency | Call `rpc_deposit` / `rpc_provision_cashbook_currency` with unknown currency `'ZZZ'` or a valid currency with no `books_exchange_rates` row and `p_books_rate => NULL`. | Fails with `not_found`. |
| **MK-LOT-05** | Edge | `p_bundle_debits` sum, ownership, currency & balance | `L1 = 300 BDT`, `L2 = 200 BDT`, `L_other` (Profile B), `L_usd` (USD). Bill = `500 BDT`. Test `p_bundle_debits` with: sum `300`, sum `600`, `L_other`, `L_usd`, and `{L1: 350, L2: 150}` (overdrafts `L1`). | Fails with `invalid_amount`, `not_found`, `invalid_arguments`, and `insufficient_balance` respectively. |
| **MK-LOT-06** | Happy | Split `p_bundle_debits` + `rpc_void_pays` restore | Pay `500` using `[{L1, 300}, {L2, 200}]`, then `rpc_void_pays`. | After pay: `L1=0, L2=0`. After void: `L1=300, L2=200`, bill restored to `issued` (`due = 500`). |
| **MK-LOT-07** | Happy/Edge | `rpc_close_cash_bundle` (with balance, zero balance, last bundle) | (a) Close default bundle `L1` (`amount = 250`) when `L2` exists. (b) Close bundle `L2` (`amount = 0`, no other open bundle). (c) Re-call close on `L1`. | (a) Drains `250`, sets `closed_at`, reassigns `default_cash_bundle_id = L2`. (b) Closes without creating a `0`-amount withdrawal; `default_cash_bundle_id = NULL`. (c) Idempotent. |
| **MK-LOT-08** | Edge | Closed bundle rejection & `CHECK` (P0-6) | `L1` closed (`closed_at IS NOT NULL, amount = 0`). Attempt `rpc_deposit`, `rpc_withdraw`, `rpc_transfer_*`, `rpc_pay_bills` on `L1`, and direct `UPDATE amount = 10`. | All RPCs reject closed bundle; direct `UPDATE` fails `CHECK (closed_at IS NULL OR amount = 0)`. |
| **MK-LOT-09** | Edge | Closed bundle auto-reopen on void/revert (D1, P0-6) | Pay `100` from `L1`, drain & close `L1`, then call `rpc_void_pays` (and same for `rpc_revert_pays` on a withdrawal from `L1`). | `L1` atomically updated to `amount = 100, closed_at = NULL`; `pays.meta` logs `reopened_by_pay_id`; visible in `rpc_get_pot_balances`. |
| **MK-LOT-10** | Edge | `pay_bundle_lines` kind-direction & zero-line guard (P1-4) | Insert `pays` with: (a) `0` `pay_bundle_lines`; (b) `kind='deposit'` + `'debit'` line; (c) `kind='payment'` missing `'credit'` line; (d) `SUM(debit) != pays.amount`. Flush. | Rejected with `pay_bundle_lines_required` / direction / sum mismatch errors. |

---

## Suite 4: Transfers, FX Rates & Reversals (`MK-FX-*`)

| ID | Type | Target | Setup & Action | Expected Result |
| --- | --- | --- | --- | --- |
| **MK-FX-01** | Happy | Same-profile & P2P transfers (same & cross currency) | (a) `rpc_transfer_same_profile` BDT→BDT (location `'main'` → `'courier_bdt'`). (b) `rpc_transfer_same_profile` USD→BDT (`100 USD @ 120` → `12,000 BDT`). (c) `rpc_transfer_p2p` Profile A → Profile B (`USD → EUR` via BDT pivot). | Balances move accurately; `fn_resolve_transfer_rate` uses `round(usd_rate / eur_rate, 6)`; `pay_bundle_lines.amount` stores exact leg amounts. |
| **MK-FX-02** | Edge | `rpc_transfer_same_profile` cross-profile rejection | Call `rpc_transfer_same_profile` with `from` on Profile A and `to` on Profile B. | Fails with `invalid_arguments`. |
| **MK-FX-03** | Edge | Self-transfer & insufficient balance | Call `rpc_transfer_same_profile(L1, L1, 10)`, `rpc_transfer_p2p(L1, L1, 10)`, and transfer `> L1.amount`. | Fails with `invalid_arguments` and `insufficient_balance`. |
| **MK-FX-04** | Edge | Differing `books_rate` transfer revaluation (D3, P1-1) | `USD` Lot A (`100 USD, rate=115`) → explicit `USD` Lot B (`0 USD, rate=122`). | `100 USD` lands in `B`; `pays.meta` records FX revaluation (`115 -> 122`, `+700 BDT`); `SUM(pay_bundle_lines) = cash_bundles.amount`. |
| **MK-FX-05** | Happy | `fn_resolve_books_rate` historical selection | Insert 3 rates for `USD`: `2026-10-01 (118)`, `2026-11-01 (120)`, `2026-11-01 (121, higher id)`, `NULL date (115)`. | Resolves `121` (`rate_date DESC NULLS LAST, id DESC`). `'BDT'` always returns `1`. |
| **MK-FX-06** | Happy | `rpc_revert_pays` (deposit, withdrawal, same- & cross-currency transfer) | Revert each kind; verify cross-currency `100 USD -> 12,000 BDT` reversal. | Counter-`pays` posted; exact balances restored (`BDT` debited `12000`, `USD` credited `100`); originals tagged with `reverted_at`, `revert_reason`, `reversal_pays_id`. |
| **MK-FX-07** | Edge | `rpc_revert_pays` invalid targets & empty reason | Call `rpc_revert_pays` on: (a) `kind = 'payment'`; (b) already `'voided'` `pays`; (c) empty/whitespace `p_reason`; (d) already reverted `pays`; (e) a reversal `pays` itself. | All rejected with `invalid_state` / `invalid_arguments`. |
| **MK-FX-08** | Edge | Double-reversal `rpc_revert_pays` + `rpc_void_pays` (P0-5) | Revert `P1` → `R1`. Then call `rpc_void_pays(P1)` and `rpc_void_pays(R1)`. | Both fail with `invalid_state`. |
| **MK-FX-09** | Edge | Tiny FX reversal division-by-zero guard (P2-5) | Transfer `0.0001` at `exchange_rate = 0.0001` (`round = 0.0000`), then `rpc_revert_pays`. | Fails cleanly with `invalid_amount`/`invalid_rate`, not `22012` (`division_by_zero`). |

---

## Suite 5: Payments, Allocations, Precision & `rpc_update_pays` (`MK-PAY-*`) — [x] Done

| ID | Type | Target | Setup & Action | Expected Result |
| --- | --- | --- | --- | --- |
| **MK-PAY-01** | Happy | Full lifecycle: `rpc_pay_bill` (partial → paid) & `rpc_pay_bills` (multi-bill) | (a) Bill `B1 (500)`: pay `200` (`partial`), then `300` (`paid`), with `p_to_pot_id => NULL` (auto-resolves payee default bundle). (b) Single payment `1000` split across `B2 (333.3333)`, `B3 (333.3333)`, `B4 (333.3334)`. | All statuses/due amounts exact; payee default bundle credited; `from_balance_after`/`to_balance_after` populated without manual flush. |
| **MK-PAY-02** | Edge | Allocation validation errors | Call `rpc_pay_bills` with: (a) empty `[]` allocations; (b) duplicate `bill_id`; (c) `alloc_amt <= 0`; (d) `alloc_amt > bill.due_amount`; (e) `draft`/`paid`/`voided`/`written_off`/`credit_note` bill; (f) wrong `p_payer_profile_id`; (g) wrong `p_to_pot_id` payee profile (P0-3); (h) currency mismatch. | Every invalid case fails with `invalid_arguments` / `invalid_state` / `invalid_amount`. |
| **MK-PAY-03** | Edge | 4-decimal precision & partial allocation `allocated_books_amount` (P0-3) | `USD` lot (`rate = 120`). (a) Pay `99.9990`, try allocating `100.0000`. (b) Pay `1000.0000` (`books = 120000`), allocate `600.0000` to `B1`. | (a) Rejected. (b) `B1` gets `allocated_amount = 600.0000`, `allocated_books_amount = 72000.0000` (not `120000`). |
| **MK-PAY-04** | Edge | Multi-lot `p_bundle_debits` `books_amount` & zero-drift (P1-1, Clarif. #3) | `USD` Lot A (`50 @ 115`), Lot B (`50 @ 122`). Pay `100 USD` (`v_sum_alloc = 100`) to `B1`; also test 3-way split `33.3333 + 33.3333 + 33.3334`. | `pays.books_amount = 11850.0000`; `SUM(allocated_books_amount) = 11850.0000` exact (zero `0.0001` drift). |
| **MK-PAY-05** | Edge | `trg_check_pays_overalloc` exact bounds (P0-3) | Posted `pays` (`amount = 100.0000, books = 100.0000`). Insert settlements totaling `100.0050` and commit/flush. | Rejected by `trg_check_pays_overalloc`. |
| **MK-PAY-06** | Happy/Edge | `rpc_void_pays` (multi-bill, idempotency, clawback overdraft) | (a) Void multi-bill payment `P_multi` (3 bills). (b) Re-void `P_multi`. (c) Payee withdraws received funds, then attempt `rpc_void_pays` on that payment. | (a) All 3 bills restored to `issued` and payer refunded. (b) Returns idempotently. (c) Fails with `insufficient_balance` (cannot drive payee bundle negative). |
| **MK-PAY-07** | Happy/Edge | `rpc_update_pays` orchestrator, multi-bill rejection & timeout retry (P0-2, Clarif. #2) | (a) Update `P1 (300)` on `B1 (500)` to `400` (payer balance `100` + `300` void refund = `400`). (b) Retry identical `rpc_update_pays` with same `p_idempotency_key` (now that `P1` is voided) vs mutated `p_amount = 450`. (c) Attempt `rpc_update_pays` on a `pays` with `2` `bill_settlements`. | (a) Succeeds; `P1` voided, `P2 (400)` posted, `B1.due = 100`. (b) Identical retry replays `P2`; mutated retry raises `idempotency_conflict`. (c) Rejected (`> 1` settlements). |

---

## Suite 6: Bill Lifecycle, Credit Notes, Write-Offs & Events (`MK-BILL-*`)

| ID | Type | Target | Setup & Action | Expected Result |
| --- | --- | --- | --- | --- |
| **MK-BILL-01** | Happy | Full bill lifecycle & sequential `invoice_no` | Create 2 `sales_invoice_wholesale` drafts (one with auto-issue, one manual) → update draft lines → issue. | `invoice_no` increments sequentially (`INV-WS-000001`, `INV-WS-000002`); `total_amount` equals `SUM(bill_lines.line_total)`. |
| **MK-BILL-02** | Edge | `bill_kind_registry` validation | Call `rpc_create_bill` with: (a) unknown `kind`; (b) `is_active = false` kind; (c) `sales_invoice_retail` missing `retail_billing_mode` in `meta`; (d) `proxy_purchase_ar` missing `profit_pct`. | All rejected with `invalid_arguments` / `not_found`. |
| **MK-BILL-03** | Edge | `source_entity`/`source_key` uniqueness & re-issue after void | Create bill `B1` with `(source_entity='order', source_id='100', source_key='main')`. Re-create with same source (active) → idempotent/conflict. Void `B1`, then create `B2` with same source. | Active duplicate handled cleanly; `B2` succeeds after `B1` is `'voided'`. |
| **MK-BILL-04** | Edge | `rpc_issue_bill` & `rpc_update_draft_bill_v2` guards | (a) Issue bill with `total_amount = 0`, `0` lines, `NULL` profile, `'stock'` line missing stock links, or `paid` status. (b) Re-issue already `'issued'` bill. (c) Call `rpc_update_draft_bill_v2` or DML on `bill_lines` for an `'issued'` bill. | (a) Rejected. (b) Idempotent. (c) Rejected (`status = 'draft'` required). |
| **MK-BILL-05** | Edge | `item_kind` default parity (D4, P2-2) | Create draft and update draft omitting `item_kind`; also test explicit `item_kind = 'stock'` without `shipment_item_id`. | Both default to `'charge'` (issuable without stock links); explicit `'stock'` without links fails `rpc_issue_bill`. |
| **MK-BILL-06** | Edge | `total_amount` immutable on `issued` bills (P1-3) | `issued` bill with `0` settlements; attempt `UPDATE bills SET total_amount = 999`. | Blocked by `trg_bills_guard_financial_spine`. |
| **MK-BILL-07** | Happy/Edge | `credit_note` multi-target settlement, void & guards | `CN1 (400)` (`from=Tenant, to=Cust`), `B1 (300)` & `B2 (300)` (`from=Cust, to=Tenant`). (a) Apply `250` to `B1` and `150` to `B2` (including `0.0050` 4-decimal test). (b) Attempt `0.0001` more (`> CN1.due`). (c) Non-swapped profiles CN. (d) Void `document` settlement. (e) Void `CN1` while settled against `B1`. | (a) Both `B1`/`B2` and `CN1` update accurately. (b)–(c) Rejected. (d) Restores both bills. (e) `rpc_void_bill(CN1)` reverses settlement on `B1` and voids `CN1`. |
| **MK-BILL-08** | Edge | `credit_note` + `deposit` rejected (D5, P3-8) | Insert `bill_settlements (settlement_kind='pay', bill_id=CN1, pays_id=deposit_pay)`. | Rejected by `trg_bill_settlements_pay_guard`. |
| **MK-BILL-09** | Happy/Edge | `rpc_write_off_bill` & voiding payment on `written_off` bill (D2, P1-2) | (a) Partial write-off (`due=100`, write off `30` → `due=70`) and full write-off (`70` → `written_off`). (b) Reject `draft`, `paid`, `voided`, `credit_note`, empty `p_reason`, `amount > due`. (c) Bill `100`: pay `60`, write off `40` (`written_off`), then `rpc_void_pays(60)`. | (a) Succeeds. (b) Rejected. (c) Transitions `written_off -> partial`/`issued` with `paid=0, written_off=40, due=60`. |
| **MK-BILL-10** | Happy/Edge | `rpc_void_bill` matrix | (a) Void `draft` bill. (b) Void bill with single-bill `pay` + `document` settlement (`p_reverse_payments => true` vs `false`). (c) Void bill linked to multi-bill `pays`. (d) Re-void `'voided'` bill. | (a) Voids cleanly. (b) `false` fails; `true` reverses both and voids bill. (c) Fails (must void multi-bill `pays` first). (d) Idempotent. |
| **MK-BILL-11** | Edge | Compound `UPDATE` events & `money_outbox` (P2-1, P3-7) | Single `UPDATE` on `issued` bill (`100`) setting `paid_amount = 60, written_off_amount = 40, due_amount = 0, status = 'written_off'`. | Both `payment_applied` and `written_off` inserted into `bill_events` and `money_outbox` (`xid = pg_current_xact_id()`, `processed_at IS NULL`, `attempts = 0`). |

---

## Suite 7: Bill Bundles & Rollover (`MK-BND-*`)

| ID | Type | Target | Setup & Action | Expected Result |
| --- | --- | --- | --- | --- |
| **MK-BND-01** | Happy | Full bundle lifecycle | `rpc_create_bill_bundle` (with initial `p_bill_ids`) → `rpc_add_bills_to_bundle` → `rpc_remove_bill_from_bundle` → `rpc_get_bill_bundle` → `rpc_list_bill_bundles` → `rpc_update_bill_bundle(status='closed')`. | All succeed; `rpc_get_bill_bundle` live totals exclude any subsequently `'voided'` bill. |
| **MK-BND-02** | Edge | Stapling validation & closed-bundle mutation | Attempt to add: `voided` bill, wrong-currency bill, wrong-counterparty bill, duplicate bill in same bundle, bill already in another open/closed bundle, or add/remove on a `'closed'` bundle. | All rejected. |
| **MK-BND-03** | Edge | Terminal bundle statuses (P1-6) | Bundle in `'voided'` or `'rolled_over'` status; call `rpc_update_bill_bundle(p_status => 'open')` and `rpc_add_bills_to_bundle`. | Rejected with `invalid_state`. |
| **MK-BND-04** | Happy/Edge | `rpc_rollover_bill_bundle` (new target, existing target, zero-due) | (a) Rollover `'open'` or `'closed'` bundle with `B1 (due=200)`, `B2 (paid)`, `B3 (voided)` into new bundle. (b) Rollover into existing open `p_target_bundle_id` (matching vs mismatched counterparty/currency). (c) Rollover bundle where all bills have `due_amount = 0`. | (a) Source → `'rolled_over'`; target contains only `B1`. (b) Matching succeeds; mismatched fails. (c) Rejected (`>= 1` open bill with `due > 0` required). |

---

## Suite 8: Read RPCs, Pagination & Statements (`MK-READ-*`)

| ID | Type | Target | Setup & Action | Expected Result |
| --- | --- | --- | --- | --- |
| **MK-READ-01** | Happy | `rpc_get_bill` includes | Call `rpc_get_bill` with `p_include => '{lines,settlements,events,meta_expanded}'` and `'{lines}'`. | Returns exact requested nested arrays without extraneous payloads. |
| **MK-READ-02** | Happy/Edge | `rpc_query_bills` filters, keyset pagination & `group_by` | Seed 60 bills across kinds, statuses, dates, counterparties, and voided rows. Test: (a) keyset pagination (`limit=20`) across all 3 pages (no duplicates/gaps); (b) `limit=100` with nested includes (clamped/rejected `<= 50`); (c) `include_voided=false` vs `true`, `has_due=true`, `changed_since`; (d) `p_group_by` (`kind`, `status`, `counterparty`, `month`). | Exact counts, zero pagination drift, accurate grouped aggregates. |
| **MK-READ-03** | Happy/Edge | `rpc_profile_transactions` multi-currency, multi-lot & tie pagination (P2-4) | Profile with `BDT` (`L1`, `L2`) + `USD` (`L3`), split `p_bundle_debits`, FX transfer, voided `pays`, and 2 `pays` with identical `created_at`. Paginate with `limit=2`. | `balance_after` matches persisted `pay_bundle_lines.balance_after`; zero cross-currency mixing; voided `pays` do not corrupt running balances; tie-breaker `(created_at, pays_id, direction)` yields zero skipped/duplicate legs. |
| **MK-READ-04** | Happy | `rpc_get_pot_balance` & `rpc_get_pot_balances` | Profile with default BDT bundle `L1`, open `L2`, and closed `L3`. | `rpc_get_pot_balance` prioritizes `L1` (`default_cash_bundle_id`); `rpc_get_pot_balances` and `rpc_list_profile_cashbook_bundles` return `L1` + `L2` and exclude `L3`. |

---

## Suite 9: Idempotency, Timezones & Deferred Commit (`MK-IDEM-*`, `MK-DATE-*`) — [x] Done

| ID | Type | Target | Setup & Action | Expected Result |
| --- | --- | --- | --- | --- |
| **MK-IDEM-01** | Happy/Edge | Canonical `request_hash` across all write RPCs (P1-5) | For `rpc_deposit`, `rpc_withdraw`, `rpc_transfer_same_profile`, `rpc_transfer_p2p`, `rpc_pay_bills`, `rpc_apply_document_settlement`, `rpc_revert_pays`, `rpc_create_bill`: (a) replay identical params (including `' bdt '` vs `'BDT'`); (b) replay with each param mutated (`amount`, `profile_id`, `pot_id`, `books_rate`, `location_code`, `allocations`). | (a) Returns `idempotent: true` with populated `*_balance_after`. (b) Raises `idempotency_conflict`. |
| **MK-IDEM-02** | Edge | Cross-tenant `idempotency_key` isolation | Tenant A and Tenant B both call `rpc_deposit` with `p_idempotency_key = 'shared-key-1'`. | Both succeed independently (unique index is `(tenant_id, idempotency_key)`). |
| **MK-DATE-01** | Edge | Tenant-local `fn_tenant_payment_date` (P2-3) | Simulate/mock `now()` at `19:00 UTC` (`01:00+06:00` next day in `Asia/Dhaka`). Call `rpc_deposit`, `rpc_pay_bills`, `rpc_create_bill`. | `payment_date` and `invoice_date` equal the `Asia/Dhaka` date (UTC + 1 day). |
| **MK-DEFER-01** | Happy/Edge | Natural `COMMIT` deferred trigger firing | In a real committed transaction (no manual `flush_deferred_pays()`), insert a valid `pays` + `pay_bundle_lines` (and separately an over-allocated `bill_settlements`). | Valid tx commits with updated `cash_bundles.amount` and `balance_after`; invalid tx rolls back at `COMMIT` via `trg_check_pays_overalloc`. |

---

## Suite 10: Multi-Session Concurrency & Contention (`MK-CONC-*`)

> Run via 2+ parallel DB connections (not single-tx `ROLLBACK`), repeated 10–20 iterations per case.

| ID | Target | Concurrent Sessions | Expected Result |
| --- | --- | --- | --- |
| **MK-CONC-01** | Opposing `rpc_pay_bills` (P0-4) | S1: `rpc_pay_bills(L1 -> L2, B_12)`. S2: `rpc_pay_bills(L2 -> L1, B_21)` (`L1 < L2`, `B_12 < B_21`). | Zero `40P01` deadlocks; both commit cleanly. |
| **MK-CONC-02** | Multi-lot `p_bundle_debits` opposite order (P0-4) | S1: `rpc_pay_bills` with `p_bundle_debits = [{L1, 50}, {L2, 50}]`. S2: `rpc_pay_bills` with `[{L2, 50}, {L1, 50}]`. | Zero `40P01` deadlocks (`fn_lock_cash_bundles` sorts ascending). |
| **MK-CONC-03** | `rpc_void_pays` vs `rpc_revert_pays` (P0-4, P0-5) | S1: `rpc_void_pays(P1)`. S2: `rpc_revert_pays(P1)` on same transfer `P1`. | Zero `40P01` deadlocks; exactly one succeeds, the other fails with `invalid_state`. |
| **MK-CONC-04** | Double-spend race on `cash_bundles` | `L1 = 100`. S1 and S2 both call `rpc_withdraw(L1, 80)` (and separately `rpc_pay_bills` `80`). | Exactly one succeeds (`L1 = 20`); the other fails `insufficient_balance`; `L1` never goes `< 0`. |
| **MK-CONC-05** | Double-pay race on `bills` | `B1.due = 100`. S1 and S2 both call `rpc_pay_bill(B1, 80)` from distinct funded bundles. | Exactly one succeeds (`due = 20`); the other fails (`alloc_amt > due_amount`); `due_amount` never goes `< 0`. |
| **MK-CONC-06** | Concurrent `idempotency_key` race (`23505` handler) | S1 and S2 simultaneously call `rpc_deposit` (and `rpc_transfer_same_profile`, `rpc_pay_bills`) with the **same** `idempotency_key` (once with identical params, once with different `amount`). | Identical: both return the same `pays_id` (only 1 row created). Different: one succeeds, the other fails `idempotency_conflict`. |
| **MK-CONC-07** | `rpc_add_bills_to_bundle` exclusivity race (P1-6) | S1: `rpc_add_bills_to_bundle(BND1, [B1])`. S2: `rpc_add_bills_to_bundle(BND2, [B1])`. | Exactly one succeeds; the second fails exclusivity check. |
| **MK-CONC-08** | `rpc_close_cash_bundle` vs `rpc_deposit` (P0-6) | S1: `rpc_close_cash_bundle(L1)`. S2: `rpc_deposit(p_pot_id => L1, 50)`. | Either deposit lands first and close drains all `50` to `0`, or close finishes first and deposit fails; `closed_at IS NULL OR amount = 0` always holds. |
| **MK-CONC-09** | `rpc_rollover_bill_bundle` vs `rpc_pay_bill` | `BND1` has 1 open bill `B1 (100)`. S1: `rpc_rollover_bill_bundle(BND1)`. S2: `rpc_pay_bill(B1, 100)`. | Serialized cleanly: either `B1` is paid first and rollover fails (0 open due bills), or rollover completes first and `B1` is paid cleanly in both/target bundle without lock deadlock. |
| **MK-CONC-10** | `invoice_no` counter contention | 5 concurrent sessions call `rpc_create_bill` for the same `(tenant_id, 'sales_invoice_wholesale')`. | All 5 succeed with 5 distinct, contiguous `invoice_no` values and zero `23505` collisions. |

---

## Suite 11: Non-Regression Gate (`REG-*`) — [x] Done

- [x] **REG-01:** `pnpm run backend:test:bills_pays` passes with zero regressions.
- [x] **REG-02:** `pnpm run verify:money` passes with zero regressions.
- [x] **REG-03:** `pnpm run backend:test` passes with zero regressions.

---

## Agent Implementation Notes

1. **File Organization:** Split `pgTAP` suites cleanly under `supabase/tests/money_kernel/` (`01_schema_guards.test.sql`, `02_security_rls.test.sql`, `03_cashbooks_lots.test.sql`, `04_fx_transfers_reverts.test.sql`, `05_payments_allocations.test.sql`, `06_bills_cn_writeoffs.test.sql`, `07_bill_bundles.test.sql`, `08_reads_idempotency_dates.test.sql`), and put Suite 10 (`MK-CONC-*`) + `MK-DEFER-01` in a Node `pg` concurrency script (e.g., `scripts/test-money-kernel-concurrency.mjs`) wired into `package.json`.
2. **Helper Fixtures:** Create a shared SQL fixture helper that provisions two isolated tenants (`Tenant A`, `Tenant B`), role profiles per tenant (`admin_full`, `cashier_collect_only`, `readonly_view`, `no_finance_member`), profiles (`tenant`, `customer_a`, `customer_b`, `supplier_a`, `inactive_profile`), and `books_exchange_rates` (`USD`, `EUR`).
3. **Error Prefix Assertions:** Use `pgTAP`'s `throws_like(...)` matching the exact kernel error prefixes (`access_denied`, `invalid_amount:`, `invalid_arguments:`, `invalid_rate:`, `invalid_state:`, `not_found:`, `insufficient_balance:`, `idempotency_conflict:`) so tests verify the *intended* guard fired rather than an accidental runtime error.
