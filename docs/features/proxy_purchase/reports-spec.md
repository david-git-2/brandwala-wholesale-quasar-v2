# Proxy Purchase — Reports Specification

This document defines the reporting suite for the `proxy_purchase` module, grounded in the current schema (`pp_order_lines`, `pp_shipment`, `pp_shipment_line`, `pp_uk_complaints`, `pp_bundle_boxes`, `pp_bundle_box_lines`, `pp_report_*_snapshot`) and `money_kernel.bills` kinds (`proxy_purchase_ap`, `proxy_purchase_cargo`, `proxy_purchase_ar`, `proxy_purchase_ar_cargo`).

---

## Part 1: List of Reports

| # | Report Name | Scope / Time Filter | Primary Question Answered | Currency | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | **Shipment P&L** | **Per Shipment** (no month/year split) | Did each shipment make or lose money after product, store extras, cargo, and transit/damage losses? | `BDT` (with source ccy drill-down) | **New** |
| 2 | **Store** | **Total Due** + **Paid by Month / Year** | How much is due vs paid per store (`store_host`) in a month/year, how much extras were recovered via AR, and what is the complaint/damage rate? | Source ccy + `BDT` | **Existing + Enhanced** (`pp_report_ap_bill_snapshot`) |
| 3 | **Cargo Due & Paid** | **Total Due** + **Paid by Month / Year** | How much total due do we owe each cargo partner, how much was paid in the selected month/year, and does AR cargo & weight cover AP cargo? | Cargo ccy + `BDT` + `kg` | **New** |
| 4 | **Supplier Due & Paid** | **Total Due** + **Paid by Month / Year** | How much total due do we owe each supplier (`pp_supplier_group_id`), and how much was paid in the selected month/year? | Source ccy | **New** |
| 5 | **Customer Billing & Statement Summary** | **Total Due** + **Paid by Month / Year** | What is total due per customer, and how much was billed/paid in the selected month/year (items, store extras, cargo, bundles)? | `BDT` + Source ccy | **Existing** (`pp_report_customer_snapshot`) |

### Global Filter Rules (Due vs Paid)
- **Shipment P&L:** Strictly **shipment-based** (`pp_shipment`). All revenue and costs belonging to a shipment are aggregated to that shipment regardless of when individual bills were paid.
- **All Other Reports (Store, Cargo Due & Paid, Supplier Due & Paid, Customer):**
  - **Due = Total Due:** Always shows the current total unpaid balance (`SUM(due_amount)` across all open, non-voided bills), **not** restricted by month or year.
  - **Paid = Month / Year Filtered:** Shows payments made within the selected **Month (`YYYY-MM`)** or **Year (`YYYY`)** based on actual payment date (with an "All time" option if needed).

---

## Part 2: Snapshot Tables Architecture (Cost & Query Optimization)

Live-joining `money_kernel.bills`, `bill_lines`, `payments`, `pp_order_lines`, and `pp_shipment_line` on every page load is expensive. Following the existing `pp_report_snapshot_meta` (`is_stale` + advisory lock + refresh) pattern, each new report should be backed by dedicated snapshot tables:

| Snapshot Table | Primary Key | What It Stores | Refresh / Cost Strategy |
| :--- | :--- | :--- | :--- |
| `pp_report_shipment_snapshot` | `(tenant_id, shipment_id)` | Precomputed `ar_items_bdt`, `ar_extras_bdt`, `ar_cargo_bdt`, `ap_items_bdt`, `ap_extras_bdt`, `ap_cargo_bdt`, `loss_damage_cost_bdt`, `net_profit_bdt`, `unbilled_potential_bdt`, `total_weight_kg`, `billed_weight_kg`. | Recomputed on `Refresh Report` when `is_stale = true` (or incrementally per `shipment_id`). |
| `pp_report_store_due_snapshot` | `(tenant_id, store_host, currency_code)` | Current `total_due`, `draft_amount`, `open_bill_count`, `unbilled_extras_remaining`. | Point-in-time balance per store & currency; 1 row per store/ccy. |
| `pp_report_store_monthly_snapshot` | `(tenant_id, store_host, currency_code, period_month)` | Monthly (`YYYY-MM-01`) `paid_amount`, `items_paid`, `extras_paid`, `extras_collected_ar`, `placed_qty`, `complaint_qty`, `damaged_qty`. | **Year filter** simply sums the 12 `period_month` rows for that year—no separate yearly table needed. |
| `pp_report_cargo_due_snapshot` | `(tenant_id, pp_cargo_group_id, currency_code)` | Current `total_due`, `draft_due`, `open_bill_count`, `missing_cargo_bill_shipments_count`. | Point-in-time balance per cargo partner & currency. |
| `pp_report_cargo_monthly_snapshot` | `(tenant_id, pp_cargo_group_id, currency_code, period_month)` | Monthly (`YYYY-MM-01`) `paid_amount`, `ap_cargo_bdt`, `ar_cargo_bdt`, `shipped_weight_kg`, `billed_weight_kg`. | Month filter reads 1 row; Year filter sums 12 rows. |
| `pp_report_supplier_due_snapshot` | `(tenant_id, pp_supplier_group_id, currency_code)` | Current `total_due`, `draft_amount`, `open_bill_count`, `unbilled_extras_remaining`. | Point-in-time balance per supplier & currency. |
| `pp_report_supplier_monthly_snapshot` | `(tenant_id, pp_supplier_group_id, currency_code, period_month)` | Monthly (`YYYY-MM-01`) `paid_amount`, `items_paid`, `extras_paid`, `extras_collected_ar`, `bill_count`. | Month filter reads 1 row; Year filter sums 12 rows. |

> **Why monthly granularity (`period_month`)?** Storing `YYYY-MM-01` buckets keeps table size tiny and serves **both** Month and Year filters from one table (`WHERE period_month = ...` vs `WHERE period_month >= 'YYYY-01-01' AND period_month < 'YYYY+1-01-01'`), while `*_due_snapshot` always holds the live **Total Due** without scanning historical months.

---

## Part 3: Detailed Report Specifications

### 1. Shipment P&L

#### Purpose
Provide an end-to-end financial Profit & Loss per `pp_shipment`, combining all revenue (`proxy_purchase_ar`, `proxy_purchase_ar_cargo`) and all costs (`proxy_purchase_ap`, `proxy_purchase_cargo`, plus loss/damage write-offs) in a single `BDT` view.

#### Data Sources
- **Snapshot:** `pp_report_shipment_snapshot` (populated from `pp_shipment`, `pp_shipment_line`, `pp_order_lines`, and `money_kernel.bills`).
- **Costs:** `proxy_purchase_ap` (item lines via `source_id = order_line_id::text`, plus `store_shipping_fee`, `store_tax_fee`, `store_other_fee`) and `proxy_purchase_cargo` (`pp_shipment.cargo_bill_id`).
- **Revenue:** `proxy_purchase_ar` (item lines + allocated `store_*_fee` via `meta->'ap_bill_allocations'`) and `proxy_purchase_ar_cargo`.

#### Formulas & Columns (per Shipment, in `BDT`)
- **Revenue (`BDT`):**
  - `AR Items BDT`: Sum of pro-rated `proxy_purchase_ar` item `line_total` for `order_line_id`s in the shipment.
  - `AR Store Extras BDT`: Sum of pro-rated `store_shipping_fee` + `store_tax_fee` + `store_other_fee` billed on `proxy_purchase_ar`.
  - `AR Cargo BDT`: Sum of `proxy_purchase_ar_cargo` attributed to this shipment.
  - `Total Revenue BDT` = `AR Items BDT + AR Store Extras BDT + AR Cargo BDT`.
- **Costs (`BDT`):**
  - `AP Items BDT`: Pro-rated `proxy_purchase_ap` item cost (fallback `web_purchase_price * qty` if AP bill is missing/draft) × FX rate.
  - `AP Store Extras BDT`: Pro-rated `store_*_fee` from `proxy_purchase_ap` × FX rate.
  - `AP Cargo BDT`: `proxy_purchase_cargo.total_amount` × FX rate.
  - `Total Cost BDT` = `AP Items BDT + AP Store Extras BDT + AP Cargo BDT`.
- **Profitability & Loss:**
  - `Net Profit / Loss BDT` = `Total Revenue BDT - Total Cost BDT`.
  - `Margin %` = `Net Profit BDT / NULLIF(Total Revenue BDT, 0) * 100`.
  - `Unbilled Potential BDT`: Estimated AR value of `local_received_qty` not yet AR-billed (prevents an in-progress shipment from looking like a loss before customer billing finishes).
  - `Loss / Damage Cost BDT`: AP cost of `(qty - local_received_qty)` lost or damaged in transit/warehouse.

#### Schema Gaps / Prerequisites
- `create_pp_ar_cargo_bill` currently stores `pp_customer_group_id`, `weight_kg`, `cargo_rate_per_kg`, and optional `bundle_id`, **not `pp_shipment_id`**. Capture `pp_shipment_id` (or derive via `pp_bundle_boxes` → `pp_bundle_box_lines` → `pp_shipment_line`) so AR cargo maps cleanly to a shipment.
- `proxy_purchase_ap` and `proxy_purchase_cargo` do not store a `BDT` settlement FX rate; add an optional settlement FX rate (or use payment conversion rate with a tenant fallback).

#### Corner Cases
1. **Order line split across multiple shipments (`pp_shipment_line`):** Pro-rate AP cost and AR revenue by `pp_shipment_line.qty / total_order_line_qty`; never join `bill_lines` on `order_line_id` without pro-rating or both shipments double-count.
2. **Store extras spanning multiple shipments:** Pro-rate `store_shipping_fee` / `store_tax_fee` / `store_other_fee` from a `proxy_purchase_ap` bill across shipments by shipped item value (or qty).
3. **Draft vs Confirmed AP / Cargo bills:** Auto-created `proxy_purchase_ap` bills start as `draft`. Show **Confirmed Cost** vs **Draft/Estimated Cost** separately; always exclude `voided`.
4. **Partial arrivals & transit loss:** Units where `local_received_qty < qty` have `0` AR revenue while still carrying 100% of AP item + AP cargo cost.
5. **Cancelled shipments with active cargo bills:** If `pp_shipment.status = 'cancelled'` but `cargo_bill_id` points to a non-voided `proxy_purchase_cargo` bill, keep it in the report so unrecovered cargo cost is visible.

---

### 2. Store

#### Purpose
Show **Total Due** per online store (`store_host`) alongside **Paid** (and extras recovery / complaint rate) for the selected **Month** or **Year**.

#### Data Sources
- `pp_report_store_due_snapshot` (total due across all open `proxy_purchase_ap` bills per `store_host` + `currency_code`).
- `pp_report_store_monthly_snapshot` (monthly `paid_amount`, `items_paid`, `extras_paid`, `extras_collected_ar`, `placed_qty`, `complaint_qty`, `damaged_qty`).

#### Columns & Metrics (grouped by `store_host` + `currency_code`)
- `Total Due` (unfiltered point-in-time balance across all open AP bills)
- `Paid (Month / Year)` (actual payments made in selected month/year)
- `Items Paid` & `Store Extras Paid` (`shipping + tax + other`) in selected period
- `Extras Collected (AR)` & `Net Extras Profit` (`AR Extras - AP Extras`)
- `Extras Recovery %` = `total_extras_collected_ar / NULLIF(total_extras_paid, 0) * 100`
- `Complaint / Damage Rate %` = `(complaint_qty + damaged_qty + lost_qty) / NULLIF(placed_qty, 0) * 100`

#### Corner Cases
1. **Cross-period payments:** A bill created in Nov and paid in Dec counts in **Dec Paid**; its unpaid balance stays in **Total Due** until paid.
2. **Multi-currency stores:** Always group by `(store_host, currency_code)` before summing.
3. **Unallocated store extras:** Store extras paid on AP not yet allocated to any `proxy_purchase_ar` bill should be shown as `Unbilled Extras Remaining`, not permanent loss.
4. **Unknown / normalized hostnames:** Normalize `www.example.com` and `example.com` consistently with `_pp_order_line_url_host`.

---

### 3. Cargo Due & Paid

#### Purpose
Show **Total Due** per cargo partner (`pp_cargo_group_id`) across all open `proxy_purchase_cargo` bills, and **Paid** (plus weight & cargo AR reconciliation) for the selected **Month** or **Year**.

#### Data Sources
- `pp_report_cargo_due_snapshot` (from `pp_people_group` `type = 'cargo'`, `pp_shipment`, and open `proxy_purchase_cargo` bills).
- `pp_report_cargo_monthly_snapshot` (monthly `paid_amount` by payment date, `ap_cargo_bdt`, `ar_cargo_bdt`, `shipped_weight_kg`, `billed_weight_kg`).

#### Columns & Metrics
- **Summary per Cargo Partner (grouped by `pp_cargo_group_id`, `currency_code`):**
  - `Total Due` (all unpaid `proxy_purchase_cargo` bills, unfiltered by month/year)
  - `Paid (Month / Year)` (payments made in selected month/year)
  - `Shipments Count` & `Total Weight (kg)` vs `Billed AR Weight (kg)`
  - `AP Cargo (BDT)` vs `AR Cargo Billed (BDT)` → `Cargo Net Margin (BDT)`
- **Per-Shipment Drill-Down:**
  - `Shipment Code`, `Status`, `Cargo Invoice No`, `Invoice Date`, `Total`, `Paid`, `Due`, `Weight Delta kg`.

#### Corner Cases
1. **Shipments without a cargo bill:** `in_flight` or `local_warehouse` shipments where `cargo_bill_id IS NULL` must appear in a `Missing Cargo Bill` alert so payables aren't understated.
2. **Cross-period payments:** Payment date determines which Month/Year `Paid` bucket receives the payment; `Total Due` always reflects current unpaid balance.
3. **Volumetric vs actual weight:** Highlight `Weight Delta kg` rather than treating volumetric differences as an error.
4. **Voided cargo bills:** Exclude `voided` bills; voided payments must decrement the corresponding `period_month` paid total on refresh.

---

### 4. Supplier Due & Paid

#### Purpose
Show **Total Due** per supplier (`pp_supplier_group_id`) across all open `proxy_purchase_ap` bills, and **Paid** (with extras recovery) for the selected **Month** or **Year**.

#### Data Sources
- `pp_report_supplier_due_snapshot` (from `pp_people_group` `type = 'supplier'` and open `proxy_purchase_ap` bills).
- `pp_report_supplier_monthly_snapshot` (monthly `paid_amount` by payment date, `items_paid`, `extras_paid`, `extras_collected_ar`, `bill_count`).

#### Columns & Metrics
- **Summary per Supplier (grouped by `pp_supplier_group_id`, `currency_code`):**
  - `Total Due` (all unpaid confirmed `proxy_purchase_ap` bills, unfiltered by month/year)
  - `Draft Amount` (separate column for unconfirmed auto-upserted `draft` AP bills)
  - `Paid (Month / Year)` (payments made in selected month/year)
  - `Items Paid` + `Extras Paid` (`shipping + tax + other`) in selected period
  - `Extras Collected (AR)` & `Net Extras Profit`
- **Bill Drill-Down:**
  - `Invoice No`, `Store Host`, `Invoice Date`, `Status`, `Total`, `Paid`, `Due`, `Customer Payment Status` (`customer_status_json`).

#### Corner Cases
1. **Supplier with multiple currencies:** Never sum `GBP` and `USD` bills into one total; group by `(pp_supplier_group_id, currency_code)`.
2. **Cross-period payments:** A bill invoiced in one month and paid in another appears in the **payment** month's `Paid` total while its remaining balance stays in **Total Due**.
3. **Auto-generated `draft` AP bills:** Keep `Draft Amount` separate from `Total Due` so unreviewed drafts don't distort confirmed payables.
4. **Supplier refunds / complaints after payment:** Track refund/credit adjustments so net payable and period paid aren't overstated.
5. **Voided bills:** Always exclude `status = 'voided'`.

---

### 5. Customer Billing & Statement Summary (Existing)

- Backed by `pp_report_customer_snapshot` via `get_pp_billing_reconciliation_report`.
- Tracks `items_count`, `items_source_cost`, `items_billed_source`, `items_billed_bdt`, `store_charges_billed_*`, `cargo_billed_bdt`, `total_billed_bdt`, `paid_bdt`, `due_bdt` (**Total Due**), `unbilled_store_charges_remaining`, `bills_json`, `bundles_json`, and `ap_breakdown_json`.
- Can be extended with a `pp_report_customer_monthly_snapshot` (`period_month`) if Month/Year filtering on `paid_bdt` is needed without scanning `money_kernel` payments.
