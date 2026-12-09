# Money Kernel (`money_kernel`) — Implementation Gaps & Missing Test Cases

> Scope: Static audit of `supabase/schemas/money_kernel_v2/` and test coverage inspection of `supabase/tests/`.

> [!IMPORTANT]
> **Non-Regression Constraint:** What works today **must not break**. Any fix for the gaps below must preserve existing RPC signatures, return shapes, `SECURITY DEFINER` caller behavior, legacy `public.*` / `bills_pays` bridge adapters, and all currently passing suites (`pnpm run backend:test:bills_pays`, `pnpm run verify:money`, and `pnpm run backend:test`).

---

## 1. Implementation Gaps

### Critical / High

1. **Missing RLS `SELECT` policies on `money_kernel.pays` and `money_kernel.bill_settlements` break `SECURITY INVOKER` read RPCs**
   - **Where:** `supabase/schemas/money_kernel_v2/26_money_kernel_grants.sql` (lines 10–14, 18–70), `supabase/schemas/money_kernel_v2/25_money_kernel_rpcs_read.sql` (`rpc_query_bills` line 181, `rpc_profile_transactions` line 675).
   - **Detail:** RLS is enabled on `money_kernel.pays`, `money_kernel.bill_settlements`, `money_kernel.invoice_no_counters`, and `money_kernel.money_outbox`, and `SELECT` is granted to `authenticated`, **but no `CREATE POLICY` for `SELECT` exists on any of those four tables**.
   - **Impact:** `rpc_query_bills` (when `p_include` contains `'settlements'`) and `rpc_profile_transactions` (reading `money_kernel.pays`) are `SECURITY INVOKER`. When called as an `authenticated` user, default-deny RLS silently returns 0 rows.
   - **Related:** Existing `mk_*_select` policies use `public.auth_tenant_id()` (`request.jwt.claim.tenant_id`), whereas `SECURITY DEFINER` RPCs use `money_kernel.assert_kernel_money_read(p_tenant_id)` / `membership_has_module_action`, which can diverge for multi-tenant users.

2. **Cross-currency `transfer` reversal in `rpc_revert_pays` is inverted**
   - **Where:** `supabase/schemas/money_kernel_v2/24_money_kernel_rpcs_write.sql` (`rpc_revert_pays`, lines 1353–1408) and `supabase/schemas/money_kernel_v2/27_money_kernel_cash_bundles_helpers.sql` (`fn_ensure_header_pay_bundle_lines`, lines 24–52).
   - **Detail:** `rpc_revert_pays` swaps `v_from_bundle := v_orig.to_cash_bundle_id` and `v_to_bundle := v_orig.from_cash_bundle_id`, **but keeps `amount = v_orig.amount`, `currency_code = v_orig.currency_code`, and `exchange_rate = v_orig.exchange_rate`**.
   - **Impact:** Reversing a cross-currency transfer (e.g. `100 USD → 12,000 BDT` at rate `120`) debits the destination bundle by `100` (source amount) and credits the source bundle by `100 * 120 = 12,000` (multiplying by the forward rate again).

3. **`p_bundle_debits` in `rpc_pay_bills` lacks conservation-of-money, ownership, and lock checks**
   - **Where:** `supabase/schemas/money_kernel_v2/24_money_kernel_rpcs_write.sql` (`rpc_pay_bills`, lines 893–896; `rpc_void_pays`, lines 1190–1227) and `supabase/schemas/money_kernel_v2/27_money_kernel_cash_bundles_helpers.sql` (`fn_apply_pay_bundle_debits`, lines 56–105).
   - **Detail:** When `p_bundle_debits` is passed, `fn_apply_pay_bundle_debits` inserts `'debit'` rows into `pay_bundle_lines`, causing `fn_ensure_header_pay_bundle_lines` to skip debiting `from_cash_bundle_id`.
   - **Impact:**
     - `p_bundle_debits` amounts are not validated to sum to `p_amount` (a caller can settle `1,000` of bills while debiting `1` from bundles).
     - Debit bundles are not verified to belong to `p_payer_profile_id` or match the payment currency.
     - Debit bundles are not locked with `FOR UPDATE` before `fn_pays_apply`.
     - `rpc_void_pays` only locks `from_cash_bundle_id` and `to_cash_bundle_id`, not extra bundles referenced in `pay_bundle_lines`.

---

### Medium

4. **Deadlock-prone lock order in `rpc_pay_bills`**
   - **Where:** `supabase/schemas/money_kernel_v2/24_money_kernel_rpcs_write.sql` (`rpc_pay_bills`, lines 751–770).
   - **Detail:** `v_from_lot` is locked unconditionally on line 751, then lines 766–770 branch on `IF p_from_pot_id < v_to_lot_id` with identical `SELECT ... WHERE id = v_to_lot_id FOR UPDATE` statements. Concurrent `A → B` and `B → A` payments can deadlock.

5. **`rpc_write_off_bill` does not reject `draft` bills**
   - **Where:** `supabase/schemas/money_kernel_v2/24_money_kernel_rpcs_write.sql` (`rpc_write_off_bill`, lines 2323–2351) and `22_money_kernel_triggers.sql` (`fn_bills_guard_financial_spine`, lines 278–285).
   - **Detail:** `rpc_write_off_bill` only checks `status = 'voided'`, not `'draft'`. Writing off a draft bill attempts `draft → partial` or `draft → written_off`, failing inside the guard trigger instead of returning a clean `invalid_state` error.

6. **2-decimal vs. 4-decimal rounding mismatch in `rpc_pay_bills`**
   - **Where:** `supabase/schemas/money_kernel_v2/24_money_kernel_rpcs_write.sql` (`rpc_pay_bills`, lines 801–849).
   - **Detail:** `pays.amount` is `numeric(18, 4)`, while allocations and the `p_amount` cap check use `round(..., 2)` (`v_sum_alloc > round(p_amount, 2)`). A `99.999` payment passes `round(99.999, 2) = 100.00`, allowing `100.00` to be allocated.

7. **`fn_bill_events_from_bills` skips `written_off` event if `paid_amount` changes in the same `UPDATE`**
   - **Where:** `supabase/schemas/money_kernel_v2/22_money_kernel_triggers.sql` (`fn_bill_events_from_bills`, lines 418–454).
   - **Detail:** The `paid_amount` branch returns early (`RETURN NEW;`), skipping the `written_off_amount` event/outbox insert if both columns change in one statement.

8. **UTC `CURRENT_DATE` used instead of `fn_tenant_payment_date(p_tenant_id)`**
   - **Where:** `supabase/schemas/money_kernel_v2/23_money_kernel_internal.sql` (line 180) vs. `24_money_kernel_rpcs_write.sql` (`rpc_transfer_same_profile`, `rpc_pay_bills`, `rpc_revert_pays`, etc.).
   - **Detail:** Write RPCs insert `CURRENT_DATE` rather than the tenant-local date helper.

---

### Low / Schema Hygiene

9. **Stale pot-era DDL in `22_money_kernel_triggers.sql`**
   - **Where:** `supabase/schemas/money_kernel_v2/22_money_kernel_triggers.sql` (lines 58–122, 641–660) vs. `21_money_kernel_tables.sql` & `28_money_kernel_bundle_triggers.sql`.
   - **Detail:** `22_` defines `fn_pays_apply` using `from_pot_id`/`to_pot_id` and `trg_validate_default_pot` using `default_cashbook_point_pot_id` on `cashbooks`, even though `21_` uses `from_cash_bundle_id`/`to_cash_bundle_id` and `default_cash_bundle_id` and `28_` drops/replaces those triggers. Applying `22_` on a fresh schema before `28_` fails on `CREATE TRIGGER trg_validate_default_pot ... UPDATE OF default_cashbook_point_pot_id`.

10. **Redundant `-0.01` tolerance in `fn_bill_settle_apply`**
    - **Where:** `supabase/schemas/money_kernel_v2/22_money_kernel_triggers.sql` (lines 533–535).
    - **Detail:** `source_bill_id` update allows `(due_amount - v_delta) >= -0.01`, which is immediately rejected by `chk_amounts_non_negative` (`>= 0`) on `money_kernel.bills`.

---

## 2. Why Existing Tests Miss These Gaps

1. **No pgTAP coverage of the `money_kernel` RPCs above:** `rpc_revert_pays`, `rpc_query_bills`, `rpc_profile_transactions`, `rpc_write_off_bill`, and `rpc_pay_bills` with `p_bundle_debits` are not called in any file under `supabase/tests/`.
2. **`bills_pays_bp*` tests are legacy `prosrc` / `has_function` smoke checks:** Tests like `bills_pays_bp10_bp23_reads.sql`, `bills_pays_bp12_reverse_pay.sql`, `bills_pays_bp15_transfer.sql`, and `bills_pays_bp16_ledger_pots.sql` inspect `pg_proc.prosrc` on legacy `public.*` wrappers rather than executing `money_kernel` RPCs.
3. **pgTAP runs as `postgres` (superuser):** Superuser bypasses RLS, so missing `SELECT` policies on `money_kernel.pays` and `money_kernel.bill_settlements` never fail unless a test uses `SET LOCAL ROLE authenticated`.
4. **Single-transaction & pre-migrated execution:** Single-session `BEGIN ... ROLLBACK` cannot surface lock-order deadlocks, and running against `supabase/migrations/` does not test fresh sequential execution of `supabase/schemas/money_kernel_v2/*.sql`.

---

## 3. Missing Test Cases

### A. RLS & Access Control (run as `SET LOCAL ROLE authenticated`)
- [ ] **MK-RLS-01:** `rpc_profile_transactions` called as `authenticated` (with tenant membership) returns posted `pays` rows for the tenant and excludes other tenants.
- [ ] **MK-RLS-02:** `rpc_query_bills(..., p_include => '{summary,settlements}')` called as `authenticated` returns `bill_settlements` rows for settled bills.
- [ ] **MK-RLS-03:** `authenticated` user without `payments`/`global_invoice` permissions is denied (`access_denied`) on `rpc_get_bill`, `rpc_get_pot_balance`, and write RPCs.
- [ ] **MK-RLS-04:** Direct `INSERT`/`UPDATE`/`DELETE` on all `money_kernel.*` tables as `authenticated` is rejected.

### B. Multi-Lot `p_bundle_debits` & Cash Bundle Conservation
- [ ] **MK-LOT-01:** `rpc_pay_bills` with `p_bundle_debits` summing to less than `p_amount` (or more than `p_amount`) must fail with `invalid_amount`.
- [ ] **MK-LOT-02:** `rpc_pay_bills` with `p_bundle_debits` referencing another profile's bundle or a mismatched currency must fail.
- [ ] **MK-LOT-03:** `rpc_pay_bills` with valid split `p_bundle_debits` across 2+ bundles debits each bundle accurately, and `rpc_void_pays` restores all debited bundles.
- [ ] **MK-LOT-04:** `rpc_close_cash_bundle` drains remaining balance via `rpc_withdraw`, sets `closed_at`, and reassigns `cashbooks.default_cash_bundle_id` when closing the default bundle.

### C. Transfers & FX Reversals (`rpc_transfer_same_profile`, `rpc_transfer_p2p`, `rpc_revert_pays`)
- [ ] **MK-FX-01:** `rpc_revert_pays` on a same-currency `deposit`, `withdrawal`, and `transfer` restores exact bundle balances and marks original `meta.reverted_at`.
- [ ] **MK-FX-02:** `rpc_revert_pays` on a **cross-currency `transfer`** (e.g. `100 USD → 12,000 BDT` at rate `120`) debits `12,000 BDT` from destination and credits `100 USD` to source (exact net-zero on both bundles).
- [ ] **MK-FX-03:** Double-revert (`rpc_revert_pays` twice on same `pays_id`) and reverting a reversal `pays_id` both fail with `invalid_state` / `invalid_arguments`.

### D. Bill Lifecycle, Write-Offs, Credit Notes & Rounding
- [ ] **MK-BILL-01:** `rpc_write_off_bill` on a `draft` bill fails cleanly with `invalid_state` (not a raw trigger error); write-off on `issued`/`partial` updates `due_amount`, `written_off_amount`, and `status`.
- [ ] **MK-BILL-02:** `rpc_pay_bills` with 4-decimal `p_amount` (e.g. `99.999`) cannot allocate `100.00` (`sum(allocations) > p_amount` rejected).
- [ ] **MK-BILL-03:** `rpc_apply_document_settlement` + `rpc_void_document_settlement` updates and restores both target bill and source `credit_note` `paid_amount`/`due_amount`/`status`, and enforces `target.from = source.to` / `target.to = source.from`.
- [ ] **MK-BILL-04:** `rpc_void_bill` with `p_reverse_payments => true` on a bill linked to a multi-bill `pays` is rejected (`call rpc_void_pays on that pays first`); on a single-bill `pays`, it voids both the `pays` and the bill.
- [ ] **MK-BILL-05:** `rpc_update_draft_bill_v2` succeeds on `draft` and fails on `issued`/`paid`/`voided`; `bill_lines` `INSERT`/`UPDATE`/`DELETE` fails on non-`draft` bills.

### E. Idempotency & Trigger Guards
- [ ] **MK-IDEM-01:** Replaying `rpc_deposit`, `rpc_withdraw`, `rpc_transfer_same_profile`, `rpc_pay_bills`, `rpc_apply_document_settlement`, and `rpc_revert_pays` with the same `idempotency_key` and identical params returns `idempotent: true` without double-posting; different params raise `idempotency_conflict`.
- [ ] **MK-GUARD-01:** Direct `UPDATE` on posted `pays`, `bill_settlements`, `bill_events`, and direct `DELETE`/`TRUNCATE` on `pays`/`bills`/`bill_settlements` are blocked by triggers.

---

## 4. Non-Regression Gate (Must Stay Green)

Before and after addressing any gap above, verify that existing working behavior is unchanged:
- [ ] **REG-01:** `pnpm run backend:test:bills_pays` passes with zero regressions (all existing `bills_pays_*`, `golden_bills_pays_*`, `tier1_bills_pays_invariants`, and `desk_kernel_bridge` tests).
- [ ] **REG-02:** `pnpm run verify:money` passes with zero regressions (shipment AP, S54 golden, and drift checks).
- [ ] **REG-03:** Existing `SECURITY DEFINER` read/write RPCs and legacy `public.*` wrappers (`post_money_in`, `reverse_pay`, `transfer_cashbook_point`, `v_kernel_bill_summaries`) continue to return the same shapes and balances for current callers.
- [ ] **REG-04:** Fixes are additive/backward-compatible where possible (e.g., adding RLS `SELECT` policies or validating `p_bundle_debits` only when `p_bundle_debits` is non-empty, leaving standard header-bundle payments untouched).
