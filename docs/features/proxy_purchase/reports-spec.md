# Proxy Purchase — Reports Specification

This document defines the reporting suite for the `proxy_purchase` module, grounded in the current schema (`pp_order_lines`, `pp_shipment`, `pp_shipment_line`, `pp_uk_complaints`, `pp_bundle_boxes`, `pp_bundle_box_lines`, `pp_report_*_snapshot`) and `money_kernel.bills` kinds (`proxy_purchase_ap`, `proxy_purchase_cargo`, `proxy_purchase_ar`, `proxy_purchase_ar_cargo`).

---

## Part 1: List of Reports

| # | Report Name | Primary Question Answered | Currency | Status |
| :--- | :--- | :--- | :--- | :--- |
| 1 | **Shipment Profit & Loss (P&L) Report** | Did each shipment make or lose money after product, store extras, cargo, and transit losses? | `BDT` (with source ccy drill-down) | **New (Required)** |
| 2 | **Cargo & Weight Reconciliation Report** | Does total customer-billed cargo weight & revenue cover the cargo partner's AP bill and actual shipment weight? | `BDT` + `kg` + Cargo ccy | **New** |
| 3 | **True Unified BDT Profit & FX Margin Report** | What is our true net profit in `BDT` across item markup, profit %, store extras, cargo, and FX spread? | `BDT` | **New (Enhances existing)** |
| 4 | **Loss, Damage & UK Complaint Impact Report** | How much money is lost or stuck in damaged, missing-in-transit, or UK-complained items vs recovered via refunds? | `BDT` + Source ccy | **New** |
| 5 | **Unbilled Capital & Pipeline WIP Report** | How much cash is currently tied up in purchased/in-transit/warehouse items and store extras not yet billed to customers? | Source ccy + est. `BDT` | **New** |
| 6 | **AR / AP Aging & Cash Collection Report** | Who owes us money (customers) and whom do we owe (suppliers, cargo partners), and how overdue is each bill? | `BDT` (AR) / Source ccy (AP) | **New** |
| 7 | **Supplier & Store Performance Report** | Which stores and suppliers have the highest spend, unrecovered extras, complaint rates, and longest lead times? | Source ccy + days | **New** |
| 8 | **Customer Billing & Statement Summary** | What has been billed, paid, and left due per customer (with AR bills & bundles)? | `BDT` + Source ccy | **Existing** (`pp_report_customer_snapshot`) |
| 9 | **Store AP Bill & Extras Recovery Report** | What did we pay per store AP bill (items + shipping/tax/other) and how much extras were recovered via AR? | Source ccy | **Existing** (`pp_report_ap_bill_snapshot`) |

---

## Part 2: Detailed Report Specifications

### 1. Shipment Profit & Loss (P&L) Report

#### Purpose
Provide an end-to-end financial P&L per `pp_shipment`, combining all revenue (`proxy_purchase_ar`, `proxy_purchase_ar_cargo`) and all costs (`proxy_purchase_ap`, `proxy_purchase_cargo`, plus loss/damage write-offs) in a single `BDT` view.

#### Data Sources
- **Shipment:** `pp_shipment` (`id`, `shipment_code`, `name`, `status`, `total_weight_kg`, `pp_cargo_group_id`, `cargo_bill_id`).
- **Shipment Lines:** `pp_shipment_line` (`shipment_id`, `order_line_id`, `qty`, `cargo_received_qty`, `local_received_qty`, `local_damaged_qty`).
- **Order Lines:** `pp_order_lines` (`unit_price`, `web_purchase_price`, `placed_qty`, `currency_code`).
- **Costs:**
  - `money_kernel.bills` where `kind = 'proxy_purchase_ap'` (item lines via `source_id = order_line_id::text`, plus `store_shipping_fee`, `store_tax_fee`, `store_other_fee`).
  - `money_kernel.bills` where `kind = 'proxy_purchase_cargo'` linked via `pp_shipment.cargo_bill_id`.
- **Revenue:**
  - `money_kernel.bills` where `kind = 'proxy_purchase_ar'` (item lines via `source_id = order_line_id::text`, plus allocated `store_*_fee` via `meta->'ap_bill_allocations'`).
  - `money_kernel.bills` where `kind = 'proxy_purchase_ar_cargo'`.

#### Formulas & Columns (per Shipment, in `BDT`)
- **Revenue (`BDT`)**
  - `AR Items BDT`: Sum of pro-rated `proxy_purchase_ar` item `line_total` for `order_line_id`s in the shipment.
  - `AR Store Extras BDT`: Sum of pro-rated `store_shipping_fee` + `store_tax_fee` + `store_other_fee` billed on `proxy_purchase_ar`.
  - `AR Cargo BDT`: Sum of `proxy_purchase_ar_cargo` attributed to this shipment.
  - `Total Revenue BDT` = `AR Items BDT + AR Store Extras BDT + AR Cargo BDT`.
- **Costs (`BDT`)**
  - `AP Items BDT`: Pro-rated `proxy_purchase_ap` item cost (or fallback `web_purchase_price * qty` if AP bill is missing/draft) × FX rate.
  - `AP Store Extras BDT`: Pro-rated `store_*_fee` from `proxy_purchase_ap` × FX rate.
  - `AP Cargo BDT`: `proxy_purchase_cargo.total_amount` × FX rate.
  - `Total Cost BDT` = `AP Items BDT + AP Store Extras BDT + AP Cargo BDT`.
- **Profitability**
  - `Gross Margin BDT` = `Total Revenue BDT - Total Cost BDT`.
  - `Margin %` = `Gross Margin BDT / NULLIF(Total Revenue BDT, 0) * 100`.
  - `Unbilled Potential BDT`: Estimated AR value of `local_received_qty` not yet AR-billed (so an in-progress shipment isn't misread as a loss before customer billing finishes).
  - `Loss / Damage Cost BDT`: Cost of `(qty - local_received_qty)` that was lost or damaged in transit/warehouse.

#### Schema Gap / Prerequisite
- `create_pp_ar_cargo_bill` currently stores `pp_customer_group_id`, `weight_kg`, `cargo_rate_per_kg`, and optional `bundle_id`, **not `pp_shipment_id`**.
- **Required fix:** Capture `pp_shipment_id` (or derive it via `pp_bundle_boxes` → `pp_bundle_box_lines` → `pp_shipment_line`) on `proxy_purchase_ar_cargo` bills. Until then, AR cargo can only be estimated per shipment via weight/qty allocation.

#### Corner Cases
1. **Order line split across multiple shipments (`pp_shipment_line`):** Never join `bill_lines` on `order_line_id` without pro-rating by `pp_shipment_line.qty / total_order_line_shipped_or_placed_qty`; otherwise revenue and AP cost are double-counted on every shipment.
2. **Store extras spanning multiple shipments:** A single `proxy_purchase_ap` bill (grouped by supplier + store + `origin_order_number`) holds store shipping/tax/other fees. Pro-rate those fees across shipments by shipped item value (or qty) belonging to that AP bill.
3. **Draft vs Confirmed AP / Cargo Bills:** Auto-created `proxy_purchase_ap` bills start as `draft`. Excluding `draft` bills inflates profit; show **Confirmed Cost** and **Draft/Estimated Cost** separately, and always exclude `voided`.
4. **Partial arrivals & transit loss:** If `local_received_qty < qty`, the missing/damaged units generate `0` AR revenue while still carrying full AP item + AP cargo cost.
5. **Cancelled shipments with active cargo bills:** If `pp_shipment.status = 'cancelled'` but `cargo_bill_id` points to a non-voided `proxy_purchase_cargo` bill, keep it in the report so the unrecovered cargo cost is visible.

---

### 2. Cargo & Weight Reconciliation Report

#### Purpose
Verify that freight charged to customers (`proxy_purchase_ar_cargo`) covers freight paid to cargo partners (`proxy_purchase_cargo`), and detect unbilled weight or tare/volumetric discrepancies.

#### Data Sources
- `pp_shipment` (`total_weight_kg`, `pp_cargo_group_id`, `cargo_bill_id`).
- `pp_bundle_boxes` (`weight_kg`) & `pp_bundle_box_lines`.
- `money_kernel.bills` (`kind = 'proxy_purchase_cargo'` and `kind = 'proxy_purchase_ar_cargo'`).

#### Columns & Metrics
- Per Shipment & Cargo Partner:
  - `Shipment Weight (kg)` (`pp_shipment.total_weight_kg`)
  - `Boxed Weight (kg)` (`SUM(pp_bundle_boxes.weight_kg)`)
  - `Billed AR Weight (kg)` (`SUM(proxy_purchase_ar_cargo.meta->>'weight_kg')`)
  - `Unbilled Weight Delta (kg)` = `Shipment Weight - Billed AR Weight`
  - `AP Cargo Cost` (source ccy + `BDT`), `AR Cargo Billed (BDT)`, `Cargo Net Margin (BDT)`
  - `Effective Cost / kg (BDT)` vs `Effective Revenue / kg (BDT)`

#### Corner Cases
1. **Volumetric vs actual weight:** Cargo partners may bill volumetric weight while customers are billed actual box weight (or vice versa), creating expected weight deltas that should be flagged rather than hidden.
2. **Missing `total_weight_kg` or missing `cargo_bill_id`:** Shipments in `in_flight` or `local_warehouse` without a `cargo_bill_id` must be flagged as `Missing AP Cargo Bill`.
3. **Zero-weight or unboxed shipments:** Weight delta calculation must handle `NULL` `total_weight_kg` gracefully.

---

### 3. True Unified BDT Profit & FX Margin Report

#### Purpose
Convert all AP and AR flows into `BDT` to show true net profit and separate **operational markup** from **FX spread**.

#### Data Sources
- `proxy_purchase_ap` & `proxy_purchase_cargo` (`currency_code`, `total_amount`, `paid_amount`, payment FX/settlement rates).
- `proxy_purchase_ar` & `proxy_purchase_ar_cargo` (`books_exchange_rate`, `profit_pct`, `line_total`).
- `pp_order_lines` (`unit_price` vs `web_purchase_price`).

#### Columns & Metrics (in `BDT`)
- `Price Variance Gain/Loss`: `(unit_price - web_purchase_price) × qty × FX` (when actual web purchase price is lower/higher than customer-quoted `unit_price`).
- `Profit % Markup`: `profit_pct` margin billed on `proxy_purchase_ar`.
- `Store Extras Net`: `AR Extras Collected (BDT) - AP Extras Paid (BDT)`.
- `Cargo Net`: `AR Cargo Billed (BDT) - AP Cargo Paid (BDT)`.
- `FX Spread Gain/Loss`: `(AR books_exchange_rate - Actual AP Settlement FX Rate) × Source Amount`.
- `True Net Profit (BDT)` = Sum of all components above minus unrecovered write-offs.

#### Schema Gap / Prerequisite
- `proxy_purchase_ap` and `proxy_purchase_cargo` bills do not currently store a `BDT` settlement/books FX rate. Add an optional `settlement_exchange_rate` (or read from actual `money_kernel` payment/treasury conversion) with a tenant-level fallback rate.

#### Corner Cases
1. **Unpaid AP bills:** Use a current/reference FX rate for unrealized AP liabilities and mark as `Unrealized FX`.
2. **Mixed currencies in one period:** Never sum `GBP` and `USD` AP totals before converting each to `BDT`.

---

### 4. Loss, Damage & UK Complaint Impact Report

#### Purpose
Quantify the financial cost of damaged, lost, and complained items across the fulfillment pipeline and track how much was recovered from suppliers vs absorbed as a loss.

#### Data Sources
- `pp_uk_complaints` (open complaints, refunded qty, lost qty).
- `pp_order_lines` (`placed_qty`, `local_lost_qty`, `local_damaged_qty`, `web_purchase_price`, `unit_price`).
- `pp_shipment_line` (`qty`, `cargo_received_qty`, `local_received_qty`, `local_damaged_qty`).

#### Columns & Metrics
- **Stage Breakdown (Qty & Cost in `BDT`):**
  - `UK / Pre-Cargo Loss`: `pp_uk_complaints` lost/open qty + `qty - cargo_received_qty`.
  - `In-Flight Loss`: `cargo_received_qty - (local_received_qty + local_damaged_qty)`.
  - `Local Warehouse Damage`: `local_damaged_qty`.
- **Financials:**
  - `Gross Cost at Risk (BDT)` (AP item cost + proportional AP cargo cost).
  - `Supplier Refunds Recovered (BDT)`.
  - `Net Unrecovered Loss (BDT)`.

#### Corner Cases
1. **Complaint resolved after AP bill is paid:** If a supplier refunds after `proxy_purchase_ap` is finalized, the refund credit must offset the loss rather than leaving the AP bill overstated.
2. **Partial line damage:** A line with `qty = 5`, `local_received_qty = 4`, `local_damaged_qty = 1` has 4 AR-billable units and 1 loss unit—never mark the whole line as lost.

---

### 5. Unbilled Capital & Pipeline WIP Report

#### Purpose
Show working capital currently tied up in items and store extras that have been paid (or committed on AP) but not yet billed to customers on AR.

#### Data Sources
- `pp_order_lines` (`placed_qty`, `in_flight_qty`, `local_warehouse_qty`, `delivered_qty`, `web_purchase_price`, `unit_price`).
- `pp_report_customer_snapshot` (`unbilled_store_charges_remaining`).
- `proxy_purchase_ap` & `proxy_purchase_ar` billed quantities (`_pp_order_line_billed_qty`).

#### Columns & Metrics
- Group by Pipeline Stage (`order_placed`, `cargo_warehouse`, `in_flight`, `local_warehouse`) and by Customer:
  - `Unbilled Qty` (`GREATEST(0, placed_qty - ar_billed_qty - lost_damaged_qty)`).
  - `Tied-Up Item Cost` (source ccy + est. `BDT`).
  - `Unbilled Store Extras Remaining`.
  - `Days Since Placed / Arrived` (aging of stuck WIP).

#### Corner Cases
1. **Cancelled/lost units:** Subtract `local_lost_qty`, `local_damaged_qty`, and UK-refunded qty so dead stock isn't counted as billable WIP.
2. **Delivered without AR bill (if any override exists):** Flag immediately as `Action Required`.

---

### 6. AR / AP Aging & Cash Collection Report

#### Purpose
Track receivables (`due_amount` on `proxy_purchase_ar` and `proxy_purchase_ar_cargo`) and payables (`due_amount` on `proxy_purchase_ap` and `proxy_purchase_cargo`) by age so accrual profit is reconciled with actual cash flow.

#### Data Sources
- `money_kernel.bills` (`kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo', 'proxy_purchase_ap', 'proxy_purchase_cargo')`, `status NOT IN ('voided', 'draft')`, `invoice_date`, `total_amount`, `paid_amount`, `due_amount`).
- `money_kernel.bill_bundles` (for bundled customer AR bills).

#### Columns & Metrics
- Aging buckets based on `CURRENT_DATE - invoice_date`: `0–7d`, `8–15d`, `16–30d`, `31+d`.
- Split into:
  - **AR Aging (by Customer & Bundle)** in `BDT`.
  - **AP Aging (by Supplier & Cargo Partner)** in source currency + est. `BDT`.

#### Corner Cases
1. **Voided-and-reissued AR bills (`void_pp_ar_bill`):** Must exclude `voided` bills and use the reissued bill's `invoice_date` / `due_amount`.
2. **Partially paid bundles:** Ensure `paid_amount` / `due_amount` at the bill level reflects bundle-level payments accurately.

---

### 7. Supplier & Store Performance Report

#### Purpose
Evaluate suppliers (`pp_supplier_group_id`) and stores (`store_host`) on cost efficiency, extras recovery, defect/complaint rate, and fulfillment speed.

#### Data Sources
- `pp_order_lines` (`pp_supplier_group_id`, `url` host, `created_at`, `added_to_cart_at`, `placed_qty`).
- `pp_uk_complaints` & `pp_shipment_line` (`local_damaged_qty`).
- `pp_report_ap_bill_snapshot` (`items_paid`, `total_extras_paid`, `net_extras_profit`).

#### Columns & Metrics
- Per Supplier / Store Host:
  - `Order Lines & Units Placed`
  - `Total Spend` (by currency)
  - `Extras Ratio %` (`total_extras_paid / items_paid`) & `Extras Recovery %` (`total_extras_collected_ar / total_extras_paid`)
  - `Complaint / Damage Rate %` (`(complaint_qty + damaged_qty) / placed_qty`)
  - `Avg Lead Time (Days)` (order placed → `local_warehouse`)

#### Corner Cases
1. **Multi-store orders under one supplier:** Group both by `pp_supplier_group_id` and by `(pp_supplier_group_id, store_host)` so one problematic store doesn't skew a supplier's overall metrics.
2. **Draft AP bills:** Exclude `draft` AP bills from spend/extras recovery ratios, or clearly separate committed vs draft spend.

---

### 8 & 9. Existing Reports (Implemented)

- **Customer Billing & Statement Summary** (`pp_report_customer_snapshot`): Tracks `items_count`, `items_source_cost`, `items_billed_source`, `items_billed_bdt`, `store_charges_billed_*`, `cargo_billed_bdt`, `total_billed_bdt`, `paid_bdt`, `due_bdt`, `unbilled_store_charges_remaining`, `bills_json`, `bundles_json`, `ap_breakdown_json`.
- **Store AP Bill & Extras Recovery Report** (`pp_report_ap_bill_snapshot`): Tracks `items_paid`, `shipping_paid`, `tax_paid`, `other_paid`, `total_extras_paid`, `total_extras_collected_ar`, `net_extras_profit`, `paid_amount`, `due_amount`, `customer_status_json`.
