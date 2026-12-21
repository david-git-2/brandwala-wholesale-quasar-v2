# Shipment Report v2 — Test Cases & Corner Cases

> **Scope:** Covers all functional, mathematical, date/aging, snapshot-caching, security, and UI corner cases for [shipment-report-v2-plan.md](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/docs/features/shipment-report-v2-plan.md) and [ShipmentReportWireframeScaffold.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/finance/submodules/reporting_treasury/components/shipmentReport/ShipmentReportWireframeScaffold.vue).

---

## 1. Accounting & Math Corner Cases

| ID | Scenario | Corner Case / Edge Condition | Expected Result |
|---|---|---|---|
| **TC-SR-01** | Mature shipment (`SHP-0046` baseline) | `sold_qty < arrived_qty` (`1709 / 1770`), `vendor_credit_bdt > 0` | `net_cost_bdt = gross_cost_bdt - vendor_credit_bdt`; `net_cash_profit_bdt = total_sell_bdt - net_cost_bdt`; `Goods/pc + Flight/pc - Credits/pc = Landed/pc` |
| **TC-SR-02** | Early-stage shipment (`28% sold`) | `total_sell_bdt < net_cost_bdt` while `avg_sell > landed_pc` | `Net Cash Position` is negative (`Recovering Cost` pill), waterfall `Net Cash` bar renders below `৳0` baseline, while `Avg Profit / pc` & `Sold Unit Profit` remain positive |
| **TC-SR-03** | Zero sales (`0% sold`) | `sold_qty = 0`, `total_sell_bdt = 0` | No division-by-zero (`NaN` / `Infinity`) in `avg_sell`, `cashMarginPct`, `unitMarginPct`, or `spreadPct`; waterfall renders `0` baseline cleanly |
| **TC-SR-04** | Zero arrived (`0 pcs`) | Draft / cancelled shipment with `arrived_qty = 0` | Per-piece metrics guard against `/ 0` and show `৳0.00` |
| **TC-SR-05** | Receive loss (`lost_qty > 0`) | `should_arrive > arrived_qty`, `lost_qty = should_arrive - arrived_qty` | `arrived_qty + lost_qty = should_arrive`; `sold_qty + warehouse_remaining <= arrived_qty` |
| **TC-SR-06** | Vendor credits exceed gross/freight | Large post-invoice credit note (`vendor_credit_bdt >= freight_cost_bdt`) | `net_cost_bdt` never breaks unit spread bar (`netGoods = max(unitGoods - unitCredits, 0)`), `spreadPct` sums to `100%` |
| **TC-SR-07** | Partial customer collections (`due > 0`) | `unpaid_total_bdt > 0` (`collectedPct < 100`) | KPI shows warning `৳X due →`; clicking it switches to `Sales & SKUs` tab with `Has Due` filter active |
| **TC-SR-08** | Loss-making SKU (`margin < 0`) | Item sold below landed cost | Row profit renders negative (`text-negative`), appears under `Loss / Low` filter, and reconciles in `<tfoot>` totals |

---

## 2. Dates & Aging Corner Cases

| ID | Scenario | Corner Case / Edge Condition | Expected Result |
|---|---|---|---|
| **TC-SR-09** | Standard international timeline | `flight_boarded_date` + `received_date` + `bill_date` populated | Transit = `received_date - flight_boarded_date`; `days_on_floor = current_date - received_date` |
| **TC-SR-10** | Closed shipment (`is_closed = true`) | `closed_at` is set | `days_on_floor` freezes at `closed_at::date - received_date` and stops incrementing daily |
| **TC-SR-11** | Legacy `received_date IS NULL` | Existing shipment (e.g. Shipment 46) with `received_date = null` | UI/RPC handles `null` gracefully (shows `—` or falls back only if configured) without crashing date math |
| **TC-SR-12** | Aging stock threshold (`>= 45d`) | `days_on_floor >= 45` and `warehouse_remaining > 0` | Header shows `Xd Aging Stock` warning pill; `Warehouse` tab highlights age in warning color |
| **TC-SR-13** | Closed or 0-stock aging | `days_on_floor >= 45` but `warehouse_remaining = 0` | `Aging Stock` warning pill is **hidden** (no unsold stock left) |
| **TC-SR-14** | `Dates` tab inline adjustment | User edits `flight_boarded_date`, `received_date`, or a bill's `bill_date` | Rejects `received_date < flight_boarded_date`; valid save updates source row and marks snapshot `is_stale = true` |

---

## 3. Snapshot Cache (`global_shipment_report_snapshots`) & Security

| ID | Scenario | Corner Case / Edge Condition | Expected Result |
|---|---|---|---|
| **TC-SR-15** | Cache hit (warm snapshot) | Row exists with `is_stale = false` | Served directly from `global_shipment_report_snapshots` without running 817-line aggregation |
| **TC-SR-16** | Cache miss (first open) | No row in `global_shipment_report_snapshots` | Computes once, inserts snapshot with `last_computed_at = now()`, returns summary |
| **TC-SR-17** | Targeted invalidation | Linked `bill_line`, `bill_settlement`, `global_stock`, or `global_shipments` date/cost changes | Sets `is_stale = true` only for the affected `shipment_id` (other shipments untouched) |
| **TC-SR-18** | Manual `Recalculate` button | User clicks `Recalculate` | Calls `recalculate_shipment_report_snapshot`, updates `last_computed_at`, resets `is_stale = false` |
| **TC-SR-19** | Unauthorized / cross-tenant access | Caller lacks `reporting_treasury:view` / `global_shipment:view` or queries another tenant's `shipment_id` | Raises `Not authorized` / `shipment not found` (RLS & RPC guard enforced) |

---

## 4. UI, Tabs, Filtering & Export Corner Cases

| ID | Scenario | Corner Case / Edge Condition | Expected Result |
|---|---|---|---|
| **TC-SR-20** | Tab switching (`TfDrawerSectionTabs`) | Click tab OR click waterfall bar (`Sales`, `Goods`, `Flight`, `Credits`) OR donut slice | Active tab updates with semantic `activeColor`, active ring highlights on waterfall bar |
| **TC-SR-21** | Search & sort in `Sales & SKUs` | Case-insensitive search + column sort (`asc`/`desc`) + `Has Due` / `Loss / Low` filters | `<tfoot>` totals dynamically recalculate to match only the filtered rows |
| **TC-SR-22** | CSV export escaping | Item name contains commas, quotes (`"`), or BDT symbols | Properly RFC-4180 quoted (`"..."`, `""` for embedded quotes) and downloads `<CODE>-<section>.csv` |
| **TC-SR-23** | `Mark Clearance` toggle | User flags/unflags a remaining SKU in `Warehouse` tab | Updates row button state (`Flagged` / `warning` color) without mutating other SKUs |
