# Investor Capital Administration

Staff record **outside money** in the books company, put it on **import batches**, and later show **profit share**. This spec is **as-built plus questions**. Do not treat the questions as decided product.

Commons: `.commons/modules/mod-55-investor-capital-administration.json` (module 55, milestone 15).

**Not this module:** Investor login portal (56). Money Kernel cash lots (51) — capital RPCs today write the **old** `record_ledger_transaction` / `cashbook_entries` path, not `rpc_deposit`. Koba/Thrift.

## Who and where (as-built)

| Screen | Path | Guard |
| --- | --- | --- |
| Investor list | `/app/capital/investors` | `investor_profiles` |
| Person / cash / shipments | `/app/capital/investors/:id/…` | same |
| Company ledger | `/app/capital/ledger` | `investor_capital_ledger` |
| Batch shares | `/app/capital/shipments` | `investor_shipment_share` |

Code: `web/src/modules/people/submodules/investor_capital/`. People live in `public.investors` (not `profiles` with type investor). Cash: `record_investor_capital_in` / `record_investor_withdrawal_paid` / `record_investor_capital_adjustment`. Batches: `shipment_investments` (`cost_share_pct`, `allocated_cost`, `computed_profit`, `profit_status`).

```mermaid
flowchart LR
  CashIn[capital_in] --> TenantCash[old ledger: tenant credit]
  CashIn --> Liability[old ledger: investor credit]
  Share[cost_share_pct on shipment] --> Batch[shipment_investments]
  Refresh[refresh_shipment_investor_profits] --> Profit[computed_profit]
  Withdraw[withdrawal_paid] --> CashOut[old ledger debit]
```

## What the code does today

1. **Capital in** credits the **company** cash ledger and the **investor** liability for the same amount (`exchange_rate` fixed at 1). Currency comes from `investors.currency_code` (often BDT).
2. **Withdrawal paid** is a separate RPC (payout of cash / profit — ⚠️ verify: same RPC for returning capital vs paying profit).
3. **Adjustment** is a third type with no extra legal meaning in the UI.
4. **Batch share** is a **percent of cost** (0–100, sum ≤ 100). Remainder is implied company share. The share editor does **not** type a BDT `invested_amount`.
5. **Profit** on a row: `computed_profit` + `profit_status` (`open` / `partial` / `realized`) after `refresh_shipment_investor_profits`. `actual_profit` exists on the table; UI is percent-first.
6. List of investors is capped at **1000**. Activity rows from the wallet RPC are mapped through a **hash of UUID → number** for Vue keys (not a stable database id).
7. Cross-tenant: B1 tests deny Tenant B calling `record_investor_capital_in` / metrics for Tenant A.

Balances on the list: `available_balance`, `total_capital_in`, `total_withdrawn`, `total_invested_active`, realized / unrealized profit (`InvestorBalance`). How those numbers are derived vs kernel lots is **not** settled — see questions.

## Research questions (discuss with stakeholders)

Use these in a workshop. Record answers in this file before building more screens or kernel wiring.

### A. What is an “investor” in the business?

1. Are they **equity partners** (own a % of the company), **deal partners** (only this shipment), **lenders** (must be repaid), or mixed?
2. Can the same person be a **customer / vendor and an investor**? One `investors` row vs one `profiles` row?
3. Who may see amounts: only books admins, or child warehouse staff?

### B. What is capital in vs a wallet deposit?

4. When money arrives, is it **company cash to spend on stock**, or **held in trust** until allocated to a batch?
5. Must capital in hit **Money Kernel lots** (same till as module 53) so cash-in reports include it?
6. Multi-currency: may an investor inject **USD** while books are **BDT**? Who takes FX?

### C. How does a shipment allocation work?

7. Is share **% of landed cost**, **% of profit**, **fixed BDT**, or **% of selling**?
8. Must `%` across investors be **100%**, or may the company keep the remainder (as the UI remainder column suggests)?
9. Does allocating a batch **lock** `available_balance` (cannot withdraw that cash)?
10. If shipment cost changes after share is set, do we **recompute** `allocated_cost` automatically?
11. One investor on **many batches** at once — is that required from day one?

### D. Profit and payout

12. What is “profit” on a batch: invoice margin, shipment report KPI, or a number staff type?
13. When is profit **realized** — goods sold, cash collected, or period close?
14. Is **withdrawal paid** returning capital, paying profit, or both? Separate buttons?
15. Loss on a batch: does the investor **lose capital**, share loss, or is loss 100% company?

### E. Legal and ops

16. Need a **written agreement** (rate, duration) stored on the investor, or only notes?
17. Bangladesh reporting: any **withholding / documents** before payout?
18. Portal (module 56): what may the investor see **before** we freeze the admin rules?

### F. What “done” might mean (draft — confirm)

- Staff can add an investor and record capital in / payout with a date and method.
- Staff can split a shipment’s cost % across investors; remainder is the company.
- Totals on the person match the ledger they just posted.
- Other companies cannot post this book’s capital (B1).

Stop here until A–E are answered. Then add Commons tasks.

## Tests already in repo

- Vitest: `web/src/modules/people/submodules/investor_capital/__tests__/investorCapitalStoreAndRepo.spec.ts`, `pages/__tests__/investorCapitalPages.ui.spec.ts`.
- pgTAP: `supabase/tests/b1_multi_tenant_rls_access_control.sql` (investor RPC isolation).

Verify: `pnpm --filter web exec vitest run src/modules/people/submodules/investor_capital`.
