# Multi-Currency Wallets

A wallet is **cash on lots** for one profile (customer, vendor, courier, company): one location, one currency, one books rate. Top-up, withdraw, transfer, and bill pay must move those lots (Money Kernel, module 51). This module is the **cashbook desk** and any shop wallet the buyer can see.

Commons: `.commons/modules/mod-53-multi-currency-wallets.json` (module 53, milestone 14).

This is **not** bill compose (52), **not** kernel apply internals (51), **not** Koba/Thrift tills. `supabase/schemas/wallet/` is empty (SQL still in `public.sql` / `bills_pays`).

## Who and where

- **Staff:** `cashbook` on `/app/cashbook` (`CashbookPage.vue`, party, points, deposit, withdraw).
- **Writers:** `executeProfileCashMovement` → `rpc_deposit` / `rpc_withdraw` (`web/src/modules/people/utils/executeProfileCashMovement.ts`).
- **Buyer (intended):** `get_my_dropship_wallet_summary` / `list_my_dropship_wallet_ledger` — repository exists; **no Vue page calls** `useDropshipperWalletQuery`.

## Two (three) books

| Store | What | Used by |
| --- | --- | --- |
| `money_kernel.cash_bundles` | Lot `amount` (truth for kernel RPCs) | Deposit/withdraw/pay |
| `public.cashbook_accounts` + `cashbook_point_pots` | `available_balance` / per-currency `amount` | Cashbook list, points UI table writes |
| `public.cashbook_entries` (old universal wallet ledger) | credit/debit history | `list_cashbook_ledger_for_staff` |

Kernel also has `cashbooks.available_balance` unused (module 51). Pending/locked columns exist on `cashbook_accounts` and dropship wallet RPC; lots do not have pending/locked.

```mermaid
flowchart LR
  Deposit[rpc_deposit] --> Lot[cash_bundles.amount]
  DeskList[list_cashbook_entities_for_staff BDT] --> Acc[cashbook_accounts]
  PointsUI[insert cashbook_point_pots] --> Pots[cashbook_point_pots.amount]
  Lot -.-> Acc
```

## Rules that must stay true

1. Spendable cash is lot `amount` ≥ 0; closed lots are zero.
2. Deposit/withdraw go through kernel RPCs, not pot UPDATE.
3. FX transfer uses `rpc_transfer_same_profile` with a books rate, not a silent mix of USD into a BDT total.
4. Books `tenant_id` isolation.
5. Do not mix Koba/Thrift wallets.

## Open gaps

Party list always requests **BDT** (`cashbookRepository.listEntities`). Points UI inserts `cashbook_point_pots` by id with amount 0. Multi-line deposit is a client loop (`ProfileDepositPartialError`). Dropship wallet RPCs unused; ledger capped at 50. Staff list GRANT includes `anon` in `public.sql`.

## Tests already in repo

- Vitest: `web/src/modules/people/__tests__/profileCashbookMovement.spec.ts`.
- pgTAP: `supabase/tests/money_kernel_03_cashbooks_lots.sql`, `bills_pays_bp16_ledger_pots.sql`, `bills_pays_bp16_fx_pots.sql`, `bills_pays_bp15_transfer.sql`, `bills_pays_composition_allocation_cashbook_bug_hunt.sql`.

Verify: `pnpm --filter web exec vitest run src/modules/people/__tests__/profileCashbookMovement.spec.ts` and `node scripts/test-backend.mjs --file supabase/tests/money_kernel_03_cashbooks_lots.sql`.
