# Investor Portal

Outside investors sign in on a **separate surface** (`/investor`) and see **their** money and batch shares. They must not see other investors, staff bills, or shop stock. This spec is **as-built plus questions**. Answers should match Investor Capital admin (`INVESTOR_CAPITAL.md`, module 55) before we add work.

Commons: `.commons/modules/mod-56-investor-portal.json` (module 56, milestone 15).

**Not this module:** Admin capital screens (55). Shop `/shop` buyers. Money Kernel lots (51) — totals today come from **old wallet flow** + `cashbook_accounts`, not `rpc_deposit`.

## Who and where (as-built)

- **Users:** Auth email that matches an **active** `memberships` row with `investor_id` on that tenant. Role in the app is `investor_portal`. Tenant module `investor_portal` must be on.
- **Login:** `/investor/login` (`InvestorLoginPage.vue` + `AuthLoginPanel` scope `investor`). Needs a **tenant slug** (route or entry context). Guard: `createInvestorAccessGuard`.
- **After login:** `/investor` dashboard (`InvestorPortfolioPage.vue`), `/investor/shipments` (`InvestorAllocationsPage.vue`).
- **Redirects:** `/investor/profit` and `/investor/activity` go to the dashboard. `InvestorProfitReportPage.vue` and `InvestorActivityPage.vue` still exist in code (Vitest mounts them) but are **not routed**.

Bootstrap: `get_investor_bootstrap_context(p_tenant_id)` — membership email = current user, investor row active. Portfolio: `get_investor_portfolio_summary(p_investor_id)` allowed if `auth_investor_id()` = that id **or** staff can manage books.

```mermaid
flowchart LR
  Login[investor login + tenant] --> Membership[memberships.investor_id]
  Membership --> Summary[get_investor_portfolio_summary]
  Summary --> Cards[deposits withdrawals deployed available profit]
  Membership --> Alloc[list_investor_allocations]
```

## What the investor sees today

Dashboard cards from `balances`: deposits, withdrawals, deployed (`sum allocated_cost` on **active** shares), available (`cashbook available − deployed`), realized / unrealized profit, **withdrawable = realized_profit − withdrawals**. Banner: withdrawable is from **realized profit**; payout is **ask an admin** (no pay button).

Shipments table: cost share %, allocated cost, computed profit, profit status. List RPC default **50** rows. Capital report RPC exists (`get_investor_capital_report`) for the unused profit page.

Numbers follow admin capital (old ledger), **not** kernel lots. If staff post kernel cash only, the portal can disagree with the till.

## Research questions (discuss with stakeholders)

Workshop after (or with) module 55. Write answers here before new screens.

### A. Who may log in?

1. One email = one investor on **one** company, or one person in **several** books (picker)?
2. Who creates the login — staff invite, or the investor already has a staff/shop account?
3. Inactive investor: hard deny (today) or read-only history?
4. May a **staff** user also open `/investor` for themselves?

### B. What is safe to show?

5. Cost **%** and **allocated BDT** — is that confidential vs other partners?
6. **Computed profit** before cash is collected — show, hide, or show only `realized`?
7. Shipment **name / status** — enough, or also SKUs and customer names (likely **no**)?
8. Must they **never** see other investors’ % on the same batch (today they only get their rows — confirm that is the rule)?

### C. Money and payout

9. Should portal totals match **kernel lots** once admin capital moves to kernel (55 / Q5)?
10. Is **withdrawable** only realized profit (as the banner), leftover **unallocated capital**, or both?
11. Self-serve **payout request**, or always WhatsApp / admin (as-built)?
12. Multi-currency: one number, or per-currency like cashbook?

### D. Screens we already wrote but hid

13. Bring back **activity** (capital in/out) and **profit date range**, or keep one dashboard?
14. If profit range returns: who owns the dates — investor or locked to calendar month?

### E. Trust and language

15. Bangla UI required on `/investor`?
16. PDF / statement for the period, or on-screen only?
17. What do we tell them when a batch is **loss** (55 / Q15)?

### F. Draft “done” (confirm after workshop)

- Investor signs in only to their company and only their rows.
- They see capital in/out and batch % / profit the admin already posted.
- They cannot pay themselves or open `/app`.
- Staff of another company cannot call their summary (same idea as B1 on admin RPCs).

Stop until A–E (and 55) are answered. Then add Commons tasks.

## Tests already in repo

- Vitest: `web/src/modules/people/submodules/investor_portal/__tests__/investorPortalStoreAndGuard.spec.ts`, `pages/__tests__/investorPortalPages.ui.spec.ts`.
- Guard tests in `tenantAccessControlAndGuards.spec.ts`.
- pgTAP: investor role denied on **admin** capital RPCs in `b1_multi_tenant_rls_access_control.sql` (not a full portal suite).

Verify: `pnpm --filter web exec vitest run src/modules/people/submodules/investor_portal`.
