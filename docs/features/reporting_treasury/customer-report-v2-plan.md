# Customer Report v2 — Snapshot Architecture, Data Mapping & Cleanup Plan

## 1. Goal

Replace repeated full-table aggregations on the Customers Report with a **summary-only snapshot table** (`public.customer_report_snapshots`), matching the `public.global_shipment_report_snapshots` pattern used in Shipment Report v2.

Key objectives:
1. **O(1) reads** for `CustomersReportPage` (list) and `CustomerReportDetailPage` (header, KPIs, payment mix, credit utilization).
2. **Switch from legacy tables to `money_kernel`** (`money_kernel.bills`, `money_kernel.pays`, `money_kernel.bill_settlements`) so payments and paid invoices are accurate.
3. **Retire legacy "Wallet" naming** in the UI in favor of **Store Credit** (backed by `public.cashbook_accounts` / `public.cashbook_entries`).
4. **Clean up dead/redundant RPCs** (`get_customer_dues_report` and legacy `public.pays` reads).

---

## 2. Database Table Structure

### `public.customer_report_snapshots`

One row per `customer_group_id` (~400 bytes/row, no bulky line items).

```sql
CREATE TABLE IF NOT EXISTS public.customer_report_snapshots (
  customer_group_id      bigint PRIMARY KEY REFERENCES public.customer_groups(id) ON DELETE CASCADE,
  tenant_id              bigint NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,

  -- Balances & Billing Totals (BDT)
  still_due              numeric(14,2) NOT NULL DEFAULT 0,
  overdue_amount         numeric(14,2) NOT NULL DEFAULT 0,
  open_bill_count        integer NOT NULL DEFAULT 0,
  overdue_bill_count     integer NOT NULL DEFAULT 0,
  paid_bill_count        integer NOT NULL DEFAULT 0,
  voided_bill_count      integer NOT NULL DEFAULT 0,
  total_billed           numeric(14,2) NOT NULL DEFAULT 0,
  collected_cash         numeric(14,2) NOT NULL DEFAULT 0,
  credit_applied         numeric(14,2) NOT NULL DEFAULT 0,
  settlement_writeoff    numeric(14,2) NOT NULL DEFAULT 0,
  store_credit_balance   numeric(15,4) NOT NULL DEFAULT 0,
  unallocated_payments   numeric(14,2) NOT NULL DEFAULT 0,

  -- Credit & Order Metrics
  credit_limit           numeric(14,2), -- NULL when no shop credit limit is configured
  total_orders           integer NOT NULL DEFAULT 0,
  avg_order_value        numeric(14,2) NOT NULL DEFAULT 0,
  last_order_date        date,
  avg_days_to_pay        numeric(6,1),
  on_time_pay_rate       numeric(5,2),

  -- Compact JSONB Breakdown
  payment_mix            jsonb NOT NULL DEFAULT '[]'::jsonb, -- [{ key, label, amount, pct }]

  -- Cache Control
  last_computed_at       timestamptz NOT NULL DEFAULT now(),
  is_stale               boolean NOT NULL DEFAULT false,
  computed_by            uuid
);

CREATE INDEX IF NOT EXISTS customer_report_snapshots_tenant_idx
  ON public.customer_report_snapshots (tenant_id, customer_group_id);

ALTER TABLE public.customer_report_snapshots ENABLE ROW LEVEL SECURITY;
```

### Staleness & Aging Design
* **Staleness triggers / hooks:** Mark `is_stale = true` on `customer_report_snapshots` whenever rows change for that customer in:
  * `money_kernel.bills`
  * `money_kernel.pays`
  * `money_kernel.bill_settlements`
  * `public.shop_orders`
  * `public.cashbook_entries` (`entity_type = 'customer'`)
* **Time-dependent Receivables Aging (`0–15d`, `16–30d`, `31–60d`, `60+d`):**
  * Aging buckets shift as calendar days pass even without new transactions.
  * **Recommended hybrid:** Compute the 4 aging buckets live in `get_customer_report_header` over open bills only (`status IN ('issued', 'partial') AND due_amount > 0`) — typically a handful of rows per customer — and auto-refresh the snapshot if `is_stale = true` or `last_computed_at::date < current_date`.

---

## 3. Data Extraction Mapping (Source of Truth)

Verified against local DB (`customer_group_id = 25` — *Anna Plaza Liton*, `tenant_id = 15`, `profile_id = 5`):

| Report Section | UI Field | Exact DB Source | Notes / Null Handling |
| :--- | :--- | :--- | :--- |
| **Header** | Group Name, Status, Created | `public.customer_groups` (`name`, `is_active`, `accent_color`, `created_at`) | — |
| | Phone, Email, Address | `public.profiles` (`phone_country_code`, `phone`, `email`, `address`) where `customer_group_id = :id` and `profile_type = 'customer'` | `email` and `address` can be `NULL` (as in Group 25); fall back to primary member email or hide empty lines. |
| | Health Pill | Derived from `overdue_amount`, `still_due`, `credit_limit` | `Overdue Hold` / `Credit Warning` / `Good Standing`. |
| **KPIs** | Still Due (AR) | `money_kernel.bills` (`SUM(due_amount)` where `status IN ('issued', 'partial') AND due_amount > 0 AND currency_code = 'BDT'`) | Filter `kind IN ('sales_invoice_wholesale', 'sales_invoice_retail', 'sales_invoice_dropship', 'proxy_purchase_ar', 'proxy_purchase_ar_cargo', 'debit_note')`. |
| | Total Billed | `money_kernel.bills` (`SUM(total_amount)` where `status IN ('issued', 'partial', 'paid', 'written_off')`) | Exclude `voided` from billed total; optionally show `voided_bill_count` as metadata. |
| | Cash Collected | `money_kernel.bill_settlements` JOIN `money_kernel.pays` (`SUM(allocated_amount)` where `settlement_kind = 'pay'` and `voided_at IS NULL`) | Group 25 has `৳1,442,470` here (`pays` #99 and #134), whereas `public.pays` has `0` rows. |
| | Write-off | `money_kernel.bills` (`SUM(written_off_amount)`) | — |
| | Store Credit Balance | `public.cashbook_accounts` (`available_balance` where `entity_type = 'customer' AND currency_code = 'BDT'`) | — |
| | Credit Applied | `public.cashbook_entries` (debit entries applied to bills) or `bill_settlements` store-credit settlements | Replaces legacy `"Wallet used"` / `"Wallet applied"` label. |
| | Unallocated Payments | `money_kernel.pays` (`SUM(unallocated_amount)` where `from_profile_id = ANY(profile_ids) AND voided_at IS NULL`) | Check `money_kernel.pays` instead of `public.pays`. |
| **Account Health** | Total Orders & Last Order | `public.shop_orders` (`COUNT(*)`, `MAX(created_at)::date`) | Group 25 has 3 orders. |
| | Avg Order Value (AOV) | `total_billed / NULLIF(paid_bill_count + open_bill_count, 0)` (or `shop_orders` COD avg) | Bill-based AOV is more reliable since `shop_orders.cod_collect_amount` can be `NULL`. |
| | Avg Days to Pay & On-Time % | `money_kernel.bill_settlements.created_at::date - kb.invoice_date` (and vs `kb.due_date`) | `kb.due_date` can be `NULL` (as in Group 25); only compute On-Time % when `due_date IS NOT NULL`. |
| | Credit Limit & Utilization | `SUM(shop_customer_group_access.credit_limit_amount)` | Can be `NULL` (as in Group 25); show `"No credit limit set"` when `NULL`. |
| **Breakdown** | Receivables Aging | `money_kernel.bills` (`due_amount` grouped by `current_date - coalesce(due_date, invoice_date)`) | Only over `status IN ('issued', 'partial') AND due_amount > 0`. |
| | Payment Mix | `money_kernel.pays` (`meta->>'method_code'`, e.g. `cash`, `bank`, `bkash`) + store credit applied | — |
| **Tab: Bills** | Invoice list | `money_kernel.bills` (statuses `issued`, `partial`, `paid`, `written_off`) | Remove `due_amount > 0` filter so paid bills appear. |
| **Tab: Orders** | Order list | `public.shop_orders` LEFT JOIN `public.shops` | Already working. |
| **Tab: Payments** | Payment list | `money_kernel.pays` where `from_profile_id = ANY(profile_ids)` (plus `bill_settlements` link) | Switch from `public.pays` to `money_kernel.pays`. |
| **Tab: Store Credit Ledger** | Ledger entries | `public.cashbook_entries` where `entity_type = 'customer' AND entity_id = ANY(profile_ids)` | Already working; UI renamed from `Wallet ledger` to `Store credit ledger`. |
| **Tab: Members & Shops** | Members & Shop Access | `public.customer_group_members`, `public.shop_customer_group_access` JOIN `public.shops` | Already working. |

---

## 4. RPCs to Build / Update

1. **`public.recalculate_customer_report_snapshot(p_tenant_id bigint, p_customer_group_id bigint) RETURNS jsonb`**
   * Computes all snapshot columns from `money_kernel.bills`, `money_kernel.pays`, `money_kernel.bill_settlements`, `public.shop_orders`, `public.cashbook_accounts`, and `public.shop_customer_group_access`.
   * Upserts into `public.customer_report_snapshots` with `is_stale = false, last_computed_at = now()`.
   * Returns `{ success: true, snapshot }`.
2. **`public.list_customers_report(p_tenant_id bigint, p_search text, p_limit integer, p_cursor text) RETURNS jsonb`** *(Update)*
   * Left-join `public.customer_report_snapshots` instead of calling `_customer_group_still_due_bdt(...)` per row.
   * Fallback to `_customer_group_still_due_bdt` only if snapshot row does not exist yet.
3. **`public.get_customer_report_header(p_tenant_id bigint, p_customer_group_id bigint) RETURNS jsonb`** *(Update)*
   * If snapshot is missing or `is_stale = true`, call `recalculate_customer_report_snapshot` inline (or return `is_stale` + trigger recalculation).
   * Return snapshot KPIs + live aging buckets (over open bills) + `members` + `shop_access`.
4. **`public.list_customer_report_section(p_tenant_id bigint, p_customer_group_id bigint, p_kind text, p_limit integer, p_cursor text) RETURNS jsonb`** *(Update)*
   * `p_kind = 'bills'`: query `money_kernel.bills` including `paid` and `written_off` (not just `due_amount > 0`).
   * `p_kind = 'payments'`: query `money_kernel.pays` (instead of `public.pays`), extracting `method` from `meta->>'method_code'` and `source` from `meta->>'source'`.

---

## 5. Deprecated & Redundant RPCs / Code to Clean Up

| Item | Location | Status | Action |
| :--- | :--- | :--- | :--- |
| `public.get_customer_dues_report(...)` | `supabase/schemas/public.sql` (L17874) | **Dead RPC** — no page routes to it (`TREASURY_REPORTING.md`). | Drop function in a cleanup migration and remove from `public.sql`. |
| `financeReportsRepository.getCustomerDuesReport` & CSV helper | `web/src/modules/finance/submodules/reporting_treasury/repositories/financeReportsRepository.ts` (L37, L91) | **Dead frontend wrapper** for `get_customer_dues_report`. | Remove unused method and `CustomerDuesReportPayload` type if unreferenced. |
| `public._customer_group_still_due_bdt(bigint, bigint)` | `supabase/schemas/reporting/01_customer_report_rpcs.sql` (L4) | **Redundant once snapshots exist** (per-row scalar subquery). | Keep only as fallback during rollout, then drop or inline into `recalculate_customer_report_snapshot`. |
| Legacy `public.pays` / `public.pay_allocations` reads | `01_customer_report_rpcs.sql` (L238–266, L393–426) | **Stale source** — misses `money_kernel.pays` settlements. | Replace with `money_kernel.pays` + `money_kernel.bill_settlements`. |
| Legacy `"Wallet"` UI labels | `CustomerReportDetailPage.vue` / `CustomerReportWireframeScaffold.vue` | **Done** — renamed to `"Store credit ledger"` / `"Credit applied"`. | Keep `wallet_applied` DB/TS key alias until RPCs return `credit_applied`, then clean up. |
