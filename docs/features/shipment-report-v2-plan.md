# Shipment Report v2 — Full Implementation & Caching Plan

> **Scope:** Plan to wire the redesigned Shipment Report UI ([ShipmentReportWireframeScaffold.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/finance/submodules/reporting_treasury/components/shipmentReport/ShipmentReportWireframeScaffold.vue)) to live data, resolve minor data gaps, and eliminate repeated heavy DB recomputation.

---

## 1. Current Baseline (Verified on Local Docker DB)

Tested against **Shipment 46 (`SHP-0046` — `Shiplu Shipment 24`, `tenant_id = 15`)** via `public.get_tenant_shipment_report_detail(15, 46)`:

| Metric | Observed Value |
|---|---|
| RPC size | 817 lines of PL/pgSQL |
| Execution time (single shipment) | **130.4 ms** |
| JSON payload size | **31 kB** |
| Returned counts | `45` `pnl.items`, `44` `sell_lines`, `2` `ap_bills`, `2` `customer_bills`, `2` `cost_buckets`, `1` `vendor_credit_notes` |
| Local DB table sizes | `global_shipments` (19), `global_shipment_items` (384), `global_shipment_item_outcomes` (460), `global_stocks` (65), `money_kernel.bills` (36), `money_kernel.bill_lines` (231), `money_kernel.bill_settlements` (7), `money_kernel.pays` (21) |

### Why Pulling Every Time Is Costly
* Every call runs live joins and aggregations across 10+ tables (`global_shipments`, `global_shipment_items`, `global_shipment_item_outcomes`, `global_stocks`, `money_kernel.bills`, `money_kernel.bill_lines`, `money_kernel.bill_settlements`, `money_kernel.pays`, `profiles`, `vendors`).
* [useShipmentReportDetail.ts](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/finance/submodules/reporting_treasury/composables/useShipmentReportDetail.ts) currently sets `staleTime: 1000 * 30` (30 seconds), so every revisit or refresh recomputes the full payload—even for closed or 100%-sold shipments whose numbers never change.

---

## 2. Data Mapping (UI → DB) & Gaps to Close

### Already 100% Available in `get_tenant_shipment_report_detail`
| UI Section | UI Field | DB Source (`get_tenant_shipment_report_detail`) |
|---|---|---|
| **Header** | Name, Code, Status, Vendor | `header.shipment_name`, `header.shipment_no`, `header.vendor_name`, `global_shipments.status` |
| **FX Rates** | Blended / Product / Freight rate | `exchange_rates.blended_rate`, `product_rate`, `freight_rate`, `cargo_foreign_per_kg` |
| **KPIs** | Net Spent, Gross, Credits | `profit_matrix.net_cost_bdt`, `total_cost_bdt`, `vendor_credit_bdt` |
| **KPIs** | Total Earned, Collected %, Due | `profit_matrix.total_sell_bdt`, `unpaid_total_bdt`, `unpaid_customers` |
| **KPIs** | Net Cash Position, Cost Recovery %, Sold Unit Profit, Projected Final Profit | Computed from `profit_matrix.net_profit_loss_bdt`, `total_sell_bdt`, `net_cost_bdt`, `qty_summary.sold`, `qty_summary.warehouse_remaining`, `qty_summary.arrived` |
| **Per-Piece Strip & Spread** | Goods/pc, Flight/pc, Credits/pc, Landed/pc, Avg Sell, Avg Profit | Computed from `cost_buckets` (`material`, `freight`), `vendor_credit_bdt`, `net_cost_bdt`, `total_sell_bdt`, `qty_summary.arrived`, `qty_summary.sold` |
| **Waterfall Chart** | Sales, Goods, Flight, Credits, Net Cash | `total_sell_bdt`, `cost_buckets`, `vendor_credit_bdt`, `net_profit_loss_bdt` (supports negative baseline for early-stage shipments) |
| **Inventory Donut** | Sold, In Warehouse (`warehouse_value_bdt`), Lost at Receive | `qty_summary.sold`, `warehouse_remaining`, `warehouse_value_bdt`, `loss_at_shipment` |
| **Tab: Sales & SKUs** | SKU rows, Sold/Total, Revenue, Profit, Margin, Has Due filter | `pnl.items` + `sell_lines` + `unpaid_customers` |
| **Tab: Goods** | AP bills, PO ref, Foreign (GBP), BDT | `ap_bills` (`ap_kind = 'material'`) + `cost_buckets` |
| **Tab: Flight** | Freight/Clearance bills, Basis, Amount | `ap_bills` (`ap_kind = 'freight'`) + `cost_buckets` |
| **Tab: Credits** | Credit Note #, Reason, Parent Bill, Amount | `vendor_credit_notes` |
| **Tab: Warehouse** | Remaining SKUs, Qty, Landed/pc, Cost Value | `pnl.items` where `inbound_qty - sold_qty > 0` |
| **Tab: Dates** | Shipment milestones (`flight_boarded_date`, `received_date`, `closed_at`) + linked bill dates | `global_shipments` + `ap_bills` / `vendor_credit_notes` / `customer_bills` |

### Minor Gaps to Resolve
1. **Shipment & Bill Dates (Finalized Scope):**
   * **Bill date on every shipment-related bill:** `bill_date` (or `invoice_date`) on all `ap_bills` (Goods & Flight), `vendor_credit_notes`, and `customer_bills`. Earliest goods bill date serves as the purchase reference.
   * **Cargo boarded to flight date (`flight_boarded_date`):** New `date` on `global_shipments` for when cargo was boarded/loaded onto the flight.
   * **Received date (`received_date`):** Already exists on `global_shipments` (currently `null` on Shipment 46); populate on receive. Used for flight/transit duration (`received_date - flight_boarded_date`) and `days_on_floor = COALESCE(closed_at::date, current_date) - received_date`.
   * **Close date (`closed_at`):** Keep/record `closed_at` on `global_shipments` when `is_closed` is set to `true` so `days_on_floor` freezes on close.
   * **Timestamps:** Keep `global_shipments` audit timestamps (`created_at`, `updated_at`), but do not use item-level outcome timestamps (`global_shipment_item_outcomes.created_at`) for reporting.
2. **`Dates` Tab in Shipment Details:**
   * Add a **`Dates`** tab to `TfDrawerSectionTabs` in the shipment details view listing all shipment milestone dates (`flight_boarded_date`, `received_date`, `closed_at`, plus read-only `created_at` / `updated_at`) and linked bill dates (`Goods`, `Flight`, `Credits`, `Sales`), allowing authorized users to view and adjust dates inline (updating `global_shipments` / bill dates and marking `shipment_report_snapshots.is_stale = true`).
3. **Route Label (`UK → BD`):**
   * `global_shipments.type` stores `'international'`. Display `International` or derive origin country from `vendors` if needed.
4. **`Mark Clearance` Action (Warehouse Tab):**
   * Currently UI-only in the wireframe. Either add a clearance flag/price column on `global_stocks` (or `global_shipment_items`) or link to the existing pricing/stock adjustment flow.

---

## 3. Data Model & Caching Architecture (`public.global_shipment_report_snapshots`)

### Core Principle: Store Only Computed Summary, Not Raw Line Items
* **Why:** Storing only the heavy computed summary (~300–500 bytes/row) keeps DB storage tiny (~2 MB for 1,000 shipments), drops report opens from **~130 ms+ to ~1–2 ms**, and powers fast Shipments List sorting/filtering without JSON parsing.
* **Detail Tabs (`Sales & SKUs`, `Goods`, `Flight`, `Credits`, `Warehouse`, `Dates`):** Loaded on demand from existing indexed source tables when the user opens a tab.
* **User Control (`last_computed_at` + `Recalculate`):** The UI displays `Last updated: <time>` and a **Recalculate** button so users can recompute on demand; otherwise reads are served directly from `global_shipment_report_snapshots`.

### Proposed Schema: `public.global_shipment_report_snapshots`
```sql
CREATE TABLE public.global_shipment_report_snapshots (
  shipment_id           bigint PRIMARY KEY REFERENCES public.global_shipments(id) ON DELETE CASCADE,
  tenant_id             bigint NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,

  -- Quantities
  should_arrive         integer NOT NULL DEFAULT 0,
  arrived_qty           integer NOT NULL DEFAULT 0,
  sold_qty              integer NOT NULL DEFAULT 0,
  warehouse_remaining   integer NOT NULL DEFAULT 0,
  warehouse_stalled     integer NOT NULL DEFAULT 0,
  lost_qty              integer NOT NULL DEFAULT 0,
  warehouse_value_bdt   numeric(18,4) NOT NULL DEFAULT 0,

  -- Costs, Credits & Sales (BDT)
  goods_cost_bdt        numeric(18,4) NOT NULL DEFAULT 0,
  freight_cost_bdt      numeric(18,4) NOT NULL DEFAULT 0,
  gross_cost_bdt        numeric(18,4) NOT NULL DEFAULT 0,
  vendor_credit_bdt     numeric(18,4) NOT NULL DEFAULT 0,
  vendor_credit_count   integer NOT NULL DEFAULT 0,
  net_cost_bdt          numeric(18,4) NOT NULL DEFAULT 0,
  total_sell_bdt        numeric(18,4) NOT NULL DEFAULT 0,
  unpaid_total_bdt      numeric(18,4) NOT NULL DEFAULT 0,
  sold_cogs_bdt         numeric(18,4) NOT NULL DEFAULT 0,
  net_cash_profit_bdt   numeric(18,4) NOT NULL DEFAULT 0,

  -- FX & Foreign Amounts
  foreign_currency      text,
  goods_foreign_amount  numeric(18,4) DEFAULT 0,
  freight_foreign_amount numeric(18,4) DEFAULT 0,
  product_fx_rate       numeric(14,6),
  freight_fx_rate       numeric(14,6),
  blended_fx_rate       numeric(14,6),
  cargo_foreign_per_kg  numeric(14,6),
  cost_by_currency      jsonb NOT NULL DEFAULT '[]'::jsonb,

  -- Cache Control
  last_computed_at      timestamptz NOT NULL DEFAULT now(),
  is_stale              boolean NOT NULL DEFAULT false,
  computed_by           uuid
);

CREATE INDEX global_shipment_report_snapshots_tenant_idx
  ON public.global_shipment_report_snapshots (tenant_id, shipment_id);
```

### Implementation Phases
1. **Phase 1 — DB Schema & RPCs:**
   * Add `flight_boarded_date` (`date`) and `closed_at` (`timestamptz`) to `global_shipments` (keep `received_date`, `created_at`, `updated_at`).
   * Create `public.global_shipment_report_snapshots` with RLS scoped by `tenant_id`.
   * Create `recalculate_shipment_report_snapshot(p_tenant_id, p_shipment_id)` to compute and upsert the summary row, updating `last_computed_at = now()` and `is_stale = false`.
   * Update `get_tenant_shipment_report_detail` (or split into summary + per-tab RPCs) to serve from `global_shipment_report_snapshots` (computing on first miss if no snapshot row exists).
   * Add lightweight invalidation (`is_stale = true`) on linked `bill_lines`, `bill_settlements`, `global_shipment_item_outcomes`, `global_stocks`, and `global_shipments` date/cost edits.
2. **Phase 2 — Frontend Wiring & `Dates` Tab:**
   * Replace current detail view in [ShipmentReportDetailPage.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/finance/submodules/reporting_treasury/pages/ShipmentReportDetailPage.vue) with the new layout using `TfDrawerSectionTabs` (colored via `activeColor`) and `TfBtn`.
   * Add `Last updated` timestamp + **Recalculate** button in the header.
   * Add the **`Dates`** tab to inspect and adjust `flight_boarded_date`, `received_date`, `closed_at`, and linked bill dates.
   * Tune TanStack Query `staleTime` in [useShipmentReportDetail.ts](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/finance/submodules/reporting_treasury/composables/useShipmentReportDetail.ts) (`5 min` active, `Infinity` when `is_closed = true`).

---

## 4. Verification Checklist
* [ ] Reconcile Shipment 46 (`SHP-0046`) `global_shipment_report_snapshots` values against all KPIs, waterfall bars, donut, and tab `<tfoot>` totals.
* [ ] Test both an **early-stage** shipment (negative `Net Cash Position`, positive unit margin) and a **mature/closed** shipment.
* [ ] Verify **Recalculate** button updates `last_computed_at` and clears `is_stale`.
* [ ] Verify **`Dates`** tab updates `global_shipments` / bill dates and refreshes `days_on_floor` & transit duration.
* [ ] Confirm `eslint` and `vue-tsc --noEmit` pass with 0 errors.
