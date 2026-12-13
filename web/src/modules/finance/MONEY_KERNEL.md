# Auditable Accounting Ledger (Money Kernel)

Every deposit, withdrawal, transfer, and bill settlement for the **books tenant** must post through this engine. Balance truth is **cash lots** (`money_kernel.cash_bundles.amount`), not a spreadsheet and not `public.pays`.

Commons: `.commons/modules/mod-51-auditable-accounting-ledger-money-kernel.json` (module 51, milestone 14).

This is **not** the finance desk UI (bills list chrome), **not** module 62 (test runner packaging), **not** Koba/Thrift tills.

## Who and where

- **Writers:** Any module that moves money (`rpc_deposit`, `rpc_withdraw`, `rpc_transfer_*`, `rpc_pay_bills`, bill issue/void/write-off). UI: `web/src/modules/finance/submodules/bills_pays/repositories/moneyKernelRepository.ts`.
- **Reviewers:** Controllers with `payments` / `global_invoice` view or collect/allocate grants (`money_kernel.can_read_money_kernel`).
- **Schema:** `supabase/schemas/money_kernel_v2/` (files `20_`–`30_`). Schema `money_kernel` is granted `USAGE` to `authenticated`; table writes are revoked.

## What “double-entry” means here

There is **no GL chart of accounts**. A posted `money_kernel.pays` row must have `pay_bundle_lines` in the same transaction:

| Kind | Lines |
| --- | --- |
| `deposit` | credit lot(s) only |
| `withdrawal` | debit lot(s) summing to `pays.amount` |
| `transfer` / `payment` | debit lot(s) summing to `pays.amount`; credits to destination lots |

`trg_pays_apply` is a **deferred** constraint trigger. `flush_deferred_pays()` runs at the end of write RPCs so the apply sees the lines.

```mermaid
flowchart LR
  RPC[public.rpc_*] --> Pay[money_kernel.pays]
  RPC --> Lines[pay_bundle_lines]
  Pay --> Apply[fn_pays_apply deferred]
  Lines --> Apply
  Apply --> Lot[cash_bundles.amount]
  Pay --> Settle[bill_settlements]
  Settle --> Bill[bills paid/due]
```

Immutability: posted pays cannot be edited (`fn_pays_guard_immutable`). Corrections are `rpc_void_pays` / `rpc_revert_pays` / `rpc_update_pays` (void + new pay). Bill amount identity: `paid + due + written_off = total` except voided.

Locks: apply `FOR UPDATE` on lots in id order (`fn_lock_cash_bundles` / apply loop). Concurrency script: `pnpm run test:money:concurrency`.

## Access

Write RPCs are `SECURITY DEFINER` and call `assert_kernel_money_access(p_tenant_id, action)`. Action maps to membership grants (`payments.collect_payment`, `allocate_payment`, `void`, `global_invoice.edit`).

Table RLS is **SELECT only**, keyed by `public.auth_tenant_id()` = JWT `request.jwt.claim.tenant_id`. There is **no** hook in `supabase/schemas/` that mints that claim. Direct PostgREST reads of kernel tables are likely empty in the app; balances should use `rpc_get_pot_balance(s)` / `rpc_query_bills`.

`GRANT SELECT ON ALL TABLES IN SCHEMA money_kernel TO authenticated` plus RLS. `invoice_no_counters` and `money_outbox` have RLS on and **no** SELECT policy (deny). `bill_kind_registry` SELECT is `USING (true)`.

## Dual books (critical)

Legacy `public.pays` / `public.bills` still exist (`supabase/schemas/bills_pays/02_tables.sql`). The payments list (`paysRepository.listPays`) reads **`public.pays`**. Kernel deposits write **`money_kernel.pays`**. Finance can show no cash-in while lots have money.

`cashbooks.available_balance` is never updated. Lot `amount` is the balance.

## Outbox / audit

`bill_events` is insert-only. `money_outbox` is filled from bill triggers. Nothing in `web/` or edge functions consumes `processed_at`. This is an event log, **not** a hash chain.

## Tests already in repo

| Suite | File |
| --- | --- |
| Schema guards | `supabase/tests/money_kernel_01_schema_guards.sql` |
| RLS | `money_kernel_02_security_rls.sql` |
| Lots | `money_kernel_03_cashbooks_lots.sql` |
| FX / revert | `money_kernel_04_fx_transfers_reverts.sql` |
| Allocations | `money_kernel_05_payments_allocations.sql` |
| Bills / CN | `money_kernel_06_bills_cn_writeoffs.sql` |
| Bill bundles | `money_kernel_07_bill_bundles.sql` |
| Reads | `money_kernel_08_reads.sql` |
| Idempotency | `money_kernel_09_idempotency_dates.sql` |
| Known bugs | `money_kernel_critical_bugs_regression.sql` |
| Concurrency | `scripts/test-money-kernel-concurrency.mjs` |

`pnpm run verify:money` runs **shipment** money goldens, not suites 01–09. `scripts/test-backend.mjs --module bills_pays` also skips `money_kernel_0*.sql`. Full `pnpm run backend:test` includes them if the DB is up.

## Rules that must stay true

1. Authenticated clients cannot INSERT/UPDATE/DELETE kernel tables.
2. Posted pays are immutable; void/revert restores lots.
3. Debit lines for withdrawal/transfer/payment sum to `pays.amount`.
4. Closed lots have `amount = 0`.
5. Idempotency key cannot reuse different payload (`request_hash`).
6. Bill identity constraint holds after pay/write-off.
7. Cross-tenant write denied (`money_kernel_02_security_rls.sql`).
8. Do not mix Koba/Thrift cash with these lots.

## Open gaps

Payments UI still reads `public.pays`. JWT tenant claim vs `p_tenant_id`. `EXECUTE` not revoked from `PUBLIC` on definer RPCs. Dead `available_balance`. Outbox unused. File `22_` still contains a pot-column `fn_pays_apply` body that `28_` replaces. Transfer credits can size from `exchange_rate` / `exact_to_amount` instead of the credit line amount. Verify script does not run kernel suites.
