# Customer Report v2 — Test Cases & Edge Cases

Companion test plan to [customer-report-v2-plan.md](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/docs/features/reporting_treasury/customer-report-v2-plan.md), grounded in local DB Group `25` (*Anna Plaza Liton*) and the Customer Report v2 scaffold.

---

## 1. Backend / SQL & Snapshot RPC Test Cases

### 1.1 Kernel Payments & Paid Bills (Group 25 Baseline)
* **TC-BE-01 — Kernel settlements when `public.pays` is empty:**
  * **Setup:** Customer has 2 `paid` `sales_invoice_wholesale` bills in `money_kernel.bills` (`৳1,435,270` + `৳7,200`) settled via `money_kernel.bill_settlements` + `money_kernel.pays`, and `0` rows in legacy `public.pays`.
  * **Expected:** `collected_cash = 1442470.00`, `total_billed = 1442470.00`, `still_due = 0.00`, `paid_bill_count = 2`. `list_customer_report_section('payments')` returns both kernel payments with `method = 'cash'`, `source = 'bill_pay'`.
* **TC-BE-02 — `paid` bills visible & `voided` bills excluded:**
  * **Setup:** Customer has 2 `paid` bills (`৳1,442,470`) and 4 `voided` bills (`৳2,947,560`).
  * **Expected:** `total_billed` equals `1442470.00` (excludes voided); `voided_bill_count = 4`; `list_customer_report_section('bills')` includes both `paid` bills (`due_amount = 0`) and excludes `voided` bills.

### 1.2 Null & Missing Optional Fields
* **TC-BE-03 — Null profile contact & shop credit limits:**
  * **Setup:** `profiles.email = NULL`, `profiles.address = NULL`, `shop_customer_group_access.credit_limit_amount = NULL` on all shops, `shop_orders.cod_collect_amount = NULL`, `money_kernel.bills.due_date = NULL`, `0` `cashbook_entries`.
  * **Expected:** `get_customer_report_header` succeeds with `credit_limit = NULL`, `store_credit_balance = 0`, `on_time_pay_rate = NULL` (not `0` or divide-by-zero), and aging buckets all `0`.

### 1.3 Multi-Profile & Soft-Deleted Profiles
* **TC-BE-04 — Multiple customer profiles in one group:**
  * **Setup:** Group has 2 active `profile_type = 'customer'` profiles and 1 soft-deleted profile (`deleted_at IS NOT NULL`) with a historical bill.
  * **Expected:** Snapshot aggregates bills, payments, and cashbook entries across the 2 active customer profiles only; soft-deleted profile is excluded.

### 1.4 Receivables Aging & Calendar Drift
* **TC-BE-05 — Aging bucket boundaries:**
  * **Setup:** Open bills (`status IN ('issued', 'partial')`, `due_amount > 0`) with `due_date` at `current_date - 5d` (Current), `20d` (`16–30d`), `45d` (`31–60d`), `75d` (`60+d`), plus 1 `paid` bill at `90d` and 1 `issued` bill with `due_date = NULL` and `invoice_date = current_date - 20d`.
  * **Expected:** Aging buckets sum to `still_due`; `paid` bill is excluded; `due_date = NULL` falls back to `invoice_date` (`16–30d` bucket).
* **TC-BE-06 — Stale-on-date-rollover:**
  * **Setup:** Snapshot has `last_computed_at = yesterday` and `is_stale = false`.
  * **Expected:** `get_customer_report_header` detects date rollover and refreshes aging / `avg_days_to_pay` / `overdue_amount`.

### 1.5 Store Credit, Unallocated Payments & Voided Payments
* **TC-BE-07 — Store credit vs. cash vs. unallocated payment:**
  * **Setup:** Customer has `৳25,000` in `cashbook_accounts.available_balance`, `৳18,000` debit in `cashbook_entries` applied to a bill, and a `৳78,500` posted payment in `money_kernel.pays` where `৳60,000` is allocated to a bill and `৳18,500` is `unallocated_amount`.
  * **Expected:** `collected_cash` counts only the `৳60,000` cash allocated (or total cash received per spec, without double-counting `store_credit_balance`), `credit_applied = 18000`, `store_credit_balance = 25000`, `unallocated_payments = 18500`.
* **TC-BE-08 — Voided payment & write-off:**
  * **Setup:** 1 payment has `voided_at IS NOT NULL`; 1 bill has `written_off_amount = 15000`, `status = 'written_off'`.
  * **Expected:** Voided payment is excluded from `collected_cash`, `unallocated_payments`, and `payment_mix`; `settlement_writeoff = 15000`; `still_due` excludes the written-off bill.

### 1.6 Snapshot Staleness, Idempotency & Security
* **TC-BE-09 — Staleness trigger propagation:**
  * **Setup:** Clean snapshot (`is_stale = false`), then insert/update a row in `money_kernel.bills`, `money_kernel.pays`, `money_kernel.bill_settlements`, `public.shop_orders`, or `public.cashbook_entries`.
  * **Expected:** Corresponding `customer_report_snapshots.is_stale` flips to `true`.
* **TC-BE-10 — Recalculate idempotency:**
  * **Setup:** Call `recalculate_customer_report_snapshot(tenant_id, group_id)` twice in a row with no underlying changes.
  * **Expected:** Identical numeric fields and `payment_mix`; `is_stale = false`.
* **TC-BE-11 — Tenant isolation & RBAC:**
  * **Setup:** User without `reporting_treasury.view` calls any report RPC; or authorized user in Tenant A requests `customer_group_id` belonging to Tenant B.
  * **Expected:** Unauthorized user gets `{ success: false, error: 'Not authorized' }`; cross-tenant request gets `{ success: false, error: 'customer group not found' }`.
* **TC-BE-12 — Cursor pagination integrity:**
  * **Setup:** Customer with >30 bills/orders/payments/ledger entries; fetch `p_limit = 10` across all pages using `next_cursor`.
  * **Expected:** Total unique IDs equal exact DB count; zero duplicates and zero skipped rows.
* **TC-BE-13 — Deposits section, Payment Mix & date separation (`record_date` vs `paid_date`):**
  * **Setup:** Customer has `kind = 'deposit'` rows (`to_profile_id = profile_id`) with `payment_date = 2026-12-18`, cash `meta.paid_on = 2026-11-04`, cheque `meta.cheque_date = 2026-10-15` (`bd_bank_id = 12`), plus 1 reverted deposit (`meta.reverted_at` set) and 2 `kind = 'payment'` (`bill_pay`) settlements.
  * **Expected:** `list_customer_report_section('deposits')` excludes the reverted deposit and `bill_pay` settlements, returns `record_date = 2026-12-18` for all rows, `paid_date = 2026-11-04` (cash) / `2026-10-15` (cheque), joins `bank_name` & `deposit_to`, and `payment_mix` reflects the deposits (Cheque vs Cash).

---

## 2. Frontend / UI Edge-Case Test Cases

* **TC-FE-01 — Division-by-zero & null-limit guards:**
  * `total_billed = 0` → collection rate displays `0%` (never `NaN%`).
  * `credit_limit = null` or `0` → displays `"No credit limit set"` instead of `Infinity%` or crashing `q-linear-progress`.
  * `still_due > credit_limit` → progress bar caps at `1.0` (`100%`) with `negative` color, and `Available credit` shows negative amount in `text-negative`.
* **TC-FE-02 — Empty tab & filtered-empty states:**
  * Customer with `0` ledger entries (`Store Credit Ledger (0)`) or a search query with no matches renders clean empty table state without console errors.
* **TC-FE-03 — `TfDrawerSectionTabs` & filter isolation:**
  * Switching between `Bills`, `Orders`, `Payments`, `Store Credit Ledger`, and `Members & Shops` updates the table and preserves tab counts; typing in the filter input only filters the active tab's rows and does not alter header KPIs.
* **TC-FE-04 — `Wireframe` / `Current` toggle:**
  * Toggling between `Wireframe` and `Current` on `CustomerReportDetailPage` keeps route params intact and suppresses loading/error banners from live queries while `Wireframe` is active.
* **TC-FE-05 — Deposits date separation, Order Amount & Shop Name columns:**
  * **Deposits** tab displays `Record Date` and `Paid / Cheque Date` as separate columns (cash `paid_on` does not override `record_date`), alongside `Bank`, `Cheque #`, and `Deposited To`.
  * **Orders** tab displays `Amount` (not `COD`), and **Members & Shops** displays `Shop Name` and `Tenant`.
