# Global Shipments & Shipment ID 46 — Analysis & Test Cases

> **Scope:** Sections 1–3 cover the concrete Docker DB analysis and baseline test cases (`TC-01`–`TC-09`) for **Shipment ID 46 (`Shiplu Shipment 24`)**. Section 4 covers **general Global Shipment test cases (`TC-10`–`TC-23`)** derived from the SQL & frontend implementations (`07_shipment_cost_lock.sql`, `07_shipment_landed_fx_kernel.sql`, `08_shipment_landed_cost_stamp.sql`, `23_vendor_credit_refund.sql`, `_stock_spine_receive_shipment_outcomes`, `revise_global_shipment_costs`, `apply_shipment_outcome_vendor_discount`, `apply_global_shipment_purchase_balance`, `shipmentUpdateApSync.ts`).

## 1. Docker Database Snapshot Summary

Analyzed against local Docker Postgres (`supabase_db_brandwala-wholesale-quasar`, `public` & `money_kernel` schemas).

| Entity / Table | Key Facts Observed |
| :--- | :--- |
| `public.global_shipments` (`id = 46`) | `tenant_id = 15`, `name = 'Shiplu Shipment 24'`, `type = 'international'`, `status = 'received'`, `vendor_id = 3` (`Price Check` / `PC`), `cargo_company_id = 6` (`Cargo Warehouse` / `CW`), `received_weight = 429`, `total_weight_kg = 429`, `stock_ready = true`, `inventory_added = true`, `costs_locked = false`, `is_closed = false`, `is_archived = false`, `created_at = 2026-11-29 12:57:26+00`, `updated_at = 2026-11-29 13:50:01+00` |
| `global_shipments.buckets` | `[{"bucket": "material", "bill_id": 4, "currency_code": "GBP"}, {"bucket": "freight", "bill_id": 5, "currency_code": "GBP"}]` |
| `public.global_shipment_sections` | 1 section (`id = 51`, `title = 'Section 1'`, `vendor_id = 3`, `sort_order = 0`) |
| `public.global_shipment_boxes` | `0` rows |
| `public.global_shipment_items` | `45` rows (`id` `1034`–`1078`), all `add_method = 'manual'`, `section_id = 51`, `vendor_id = 3`. `sum(ordered_quantity) = 1770`, `sum(received_quantity) = 1770`, `sum(ordered_quantity * purchase_price) = 4831.14 GBP`, `sum(received_quantity * landed_cost_bdt) = 1,316,177.81 BDT` |
| Weights (`global_shipment_items`) | Product weight = `337.9740 kg`, package weight = `91.0260 kg`, total = `429.0000 kg` (exact match to `received_weight = 429`) |
| `public.global_shipment_item_outcomes` | `90` rows total: `45` `sellable / general` (`sum(quantity) = 1770`, `sum(quantity * cost) = 1,293,161.81 BDT`) + `45` `sellable / ordered` (`quantity = 1` each, `45` total, `cost = NULL`) |
| `public.global_stocks` | `45` rows, all `availability = 'sellable'`, `is_usable = true`, `is_archived = false`, `sum(quantity) = 1770`, 1 `location_id`, 1 `stock_type_id`, linked to the 45 `general` outcomes |
| `public.stock_movements` / `stock_movement_lines` | 1 posted movement (`id = 78`, `movement_no = 'RP-20261129-000077'`, `movement_type = 'receive_putaway'`, `is_posted = true`, `reference_type = 'global_shipment'`, `reference_id = '46'`), `45` lines totaling `1770` units |
| Downstream / auxiliary tables | `0` rows in `shop_product_listings`, `shop_order_items`, `shop_stock_reservations`, `shop_order_item_stock_picks`, `stock_physical_count_lines`, `sales_return_items`, `global_shipment_outcome_vendor_credits`, `batch_code_lists`, `shipment_investments`, `product_based_costing_files`, `product_based_costing_items` |

---

## 2. Key Anomalies & Edge Cases Identified

1. **Dangling / Colliding `buckets` Bill IDs (`bill_id` 4 & 5)**
   - `global_shipments.buckets` references `bill_id: 4` (`material`) and `bill_id: 5` (`freight`).
   - In `money_kernel.bills` (and `public.bills` view), `id = 4` is `AR-PP-20261209-00002` (`kind = 'proxy_purchase_ar'`, `4042.00 BDT`) and `id = 5` is `AP-PP-20261209-00001` (`kind = 'proxy_purchase_ap'`, `42.00 GBP`). Neither belongs to shipment 46, and `money_kernel.bill_lines` has `0` rows with `shipment_id = 46`.
2. **Zeroed Live FX & Freight Inputs with `costs_locked = false`**
   - Calling `public._global_shipment_landed_fx_inputs(46)` returns `0` for `material.bdt_paid`, `freight.bdt_paid`, `freight_bdt`, `freight_bdt_per_kg`, and `goods_bdt`, and `1` for `conversion_rate`, `product_conversion_rate`, `cargo_conversion_rate`, and `blended_rate`.
   - Because `costs_locked = false`, updating `product_weight`, `package_weight`, `purchase_price`, or `ordered_quantity` on any item triggers `trg_global_shipment_items_restamp_landed_cost()` -> `stamp_global_shipment_landed_costs(46)`, which would overwrite `landed_cost_bdt` from `1,316,177.81 BDT` down to `4,831.14 BDT`.
3. **`landed_cost_bdt` vs `outcomes.cost` Valuation Drift (`23,016.00 BDT`)**
   - `global_shipment_items.landed_cost_bdt` sums to `1,316,177.81 BDT` (implied FX `≈ 173.2797 BDT/GBP`, implied freight `≈ 1,116.6419 BDT/kg`).
   - `global_shipment_item_outcomes.cost` (`reason = 'general'`) sums to `1,293,161.81 BDT` (implied FX `≈ 167.9510 BDT/GBP`, implied freight `≈ 1,123.00 BDT/kg`).
4. **Zero-Price Item & `ordered` vs `general` Outcome Price Mismatches**
   - Item `1074` (`Vaseline Lip Care Stick Aloe 4.8G`, qty `72`, weight `35.014 g/unit`) has `purchase_price = 0`; its `landed_cost_bdt = 39.0981` and `outcome.cost = 39.3207` are purely freight-derived.
   - Five items (`1038`, `1043`, `1057`, `1067`, `1074`) have different `purchase_price` values on `reason = 'ordered'` vs `reason = 'general'` / `global_shipment_items`:
     - `1038`: item/general `17.50` vs ordered `16.75`
     - `1043`: item/general `2.60` vs ordered `2.75`
     - `1057`: item/general `1.30` vs ordered `2.40`
     - `1067`: item/general `2.12` vs ordered `2.00`
     - `1074`: item/general `0.00` vs ordered `0.82`

---

## 3. Test Cases

### TC-01: Shipment Header, Party & Weight Reconciliation
- **Objective:** Verify shipment `46` header metadata, vendor/cargo references, and total weight consistency.
- **Preconditions:** Shipment `id = 46` exists in `global_shipments` with `tenant_id = 15`.
- **Steps:**
  1. Fetch shipment `46` in Shipment Detail UI / API (`global_shipments` + `global_shipment_sections`).
  2. Sum `(product_weight + package_weight) * received_quantity / 1000.0` across all 45 `global_shipment_items`.
- **Expected Result:**
  - `status = 'received'`, `stock_ready = true`, `inventory_added = true`.
  - Vendor resolves to `Price Check` (`id = 3`); cargo company resolves to `Cargo Warehouse` (`id = 6`).
  - Product weight (`337.9740 kg`) + package weight (`91.0260 kg`) = `429.0000 kg`, matching `received_weight = 429` and `total_weight_kg = 429`.

### TC-02: Item, Outcome & Putaway Stock Quantity Conservation
- **Objective:** Verify no units were lost or duplicated across ordering, receiving, outcomes, `global_stocks`, and `stock_movements`.
- **Preconditions:** Shipment `46` is in `received` status with `inventory_added = true`.
- **Steps:**
  1. Compare `ordered_quantity` and `received_quantity` per item (`45` rows).
  2. Compare `received_quantity` against `global_shipment_item_outcomes` (`reason = 'general'`), `global_stocks.quantity`, and `stock_movement_lines.quantity` (`RP-20261129-000077`).
- **Expected Result:**
  - Every item has `ordered_quantity = received_quantity`; total = `1770`.
  - `45` `general` outcomes total `1770` units.
  - `45` `global_stocks` rows total `1770` units (`availability = 'sellable'`, `is_usable = true`, `is_archived = false`).
  - `1` posted `receive_putaway` movement (`id = 78`) has `45` lines totaling `1770` units.

### TC-03: Zero-Price Item Freight-Only Costing (`id = 1074`)
- **Objective:** Verify items with `purchase_price = 0` are handled without division-by-zero or nulling out landed/stock cost.
- **Preconditions:** Item `1074` (`Vaseline Lip Care Stick Aloe 4.8G`) has `purchase_price = 0`, `ordered_quantity = 72`, `product_weight = 5`, `package_weight = 30.014`.
- **Steps:**
  1. Inspect `landed_cost_bdt` and `outcome.cost` for item `1074`.
  2. Run `stamp_global_shipment_landed_costs` on a cloned/test shipment containing a `purchase_price = 0` item with non-zero weight and non-zero freight rate.
- **Expected Result:**
  - `purchase_price = 0` is accepted (`>= 0` constraint) and goods cost component = `0`.
  - Freight cost component is still allocated by weight (`35.014 g`), producing positive `landed_cost_bdt` (`39.0981`) and `outcome.cost` (`39.3207`).

### TC-04: `ordered` vs `general` Outcome Price & Quantity Semantics
- **Objective:** Verify UI/reports do not confuse `reason = 'ordered'` placeholder rows with `reason = 'general'` stock-bearing outcomes.
- **Preconditions:** Shipment `46` has `45` `ordered` outcomes (`quantity = 1`, `cost = NULL`) and `45` `general` outcomes (`quantity = received_quantity`, `cost` populated), with 5 items having different `purchase_price` between the two (`1038`, `1043`, `1057`, `1067`, `1074`).
- **Steps:**
  1. Open Shipment `46` Outcomes / Receiving / Stock Valuation views.
  2. Verify which outcome rows feed `global_stocks` and total shipment GBP/BDT valuation.
- **Expected Result:**
  - `global_stocks.outcome_id` links exclusively to `reason = 'general'` rows (`1770` units).
  - Total GBP value uses `general` / `global_shipment_items.purchase_price` (`4831.14 GBP`), not the stale `ordered` outcome prices.
  - `ordered` rows (`quantity = 1`, `cost = NULL`) are never double-counted in stock quantity or inventory valuation.

### TC-05: Landed Cost vs Outcome Cost Consistency Check
- **Objective:** Detect and explain/reconcile the `23,016.00 BDT` gap between `global_shipment_items.landed_cost_bdt` (`1,316,177.81 BDT`) and `global_shipment_item_outcomes.cost` (`1,293,161.81 BDT`).
- **Preconditions:** Shipment `46` has both `landed_cost_bdt` and `general` `outcome.cost` populated.
- **Steps:**
  1. Query `sum(received_quantity * landed_cost_bdt)` vs `sum(o.quantity * o.cost)` for shipment `46`.
  2. Check which value is displayed in Shipment Costing UI vs Wholesale/Inventory COGS.
- **Expected Result:**
  - Any cost-reconciliation report flags the `23,016.00 BDT` divergence between item `landed_cost_bdt` (stamped at `~173.28` FX / `~1116.64` freight/kg) and `outcome.cost` (stamped at `~167.95` FX / `1123.00` freight/kg).
  - Restamping or locking costs brings both into sync once valid AP bills are linked.

### TC-06: `buckets` Bill Linkage & `money_kernel.bills` Integrity
- **Objective:** Verify the UI and backend handle stale/dangling `global_shipments.buckets` bill IDs safely without displaying unrelated bills.
- **Preconditions:** Shipment `46` has `buckets` pointing to `bill_id` `4` and `5`, while `money_kernel.bills` `4` and `5` are `proxy_purchase_ar` / `proxy_purchase_ap` bills unrelated to shipment `46`.
- **Steps:**
  1. Open Shipment `46` AP Bills / Bucket Summary panel.
  2. Call shipment bucket read RPCs for `shipment_id = 46`.
- **Expected Result:**
  - Unrelated `proxy_purchase_*` bills (`id = 4, 5`) must **not** be rendered as shipment `46`'s material/freight bills or included in its AP/paid totals.
  - Missing/orphaned bucket references are surfaced as unlinked/missing rather than silently misattributing `4042.00 BDT` AR or `42.00 GBP` AP to shipment `46`.

### TC-07: Cost Lock & Restamp Guardrail on Item Edit
- **Objective:** Prevent `stamp_global_shipment_landed_costs(46)` from wiping `landed_cost_bdt` to `1.0` FX / `0` freight when AP bucket inputs are missing.
- **Preconditions:** `costs_locked = false` on shipment `46`, and `_global_shipment_landed_fx_inputs(46)` returns `conversion_rate = 1`, `freight_bdt = 0`.
- **Steps:**
  1. Edit `package_weight` or `purchase_price` on an item in shipment `46` (or test in a rolled-back transaction).
  2. Observe `trg_global_shipment_items_restamp_landed_cost()` -> `stamp_global_shipment_landed_costs(46)`.
- **Expected Result:**
  - **Current risk (bug reproduction):** Because `costs_locked = false` and FX inputs are `0`/`1`, restamping overwrites `landed_cost_bdt` from `1,316,177.81 BDT` to `4,831.14 BDT` (`purchase_price * 1`).
  - **Expected safe behavior:** Either `costs_locked = true` blocks restamping on received/stocked shipments, or restamp refuses to overwrite existing `landed_cost_bdt` when no valid shipment AP bills/rates exist.

### TC-08: Putaway Stock & Downstream Wholesale Availability
- **Objective:** Verify all `45` `global_stocks` rows from shipment `46` are ready for wholesale listing, reservation, and order picking.
- **Preconditions:** `stock_ready = true`, `inventory_added = true`, `0` existing `shop_product_listings` / `shop_order_items` / `shop_stock_reservations`.
- **Steps:**
  1. List/reserve stock from one `global_stocks` row of shipment `46` (e.g., item `1034`, qty `36`) in a test order.
  2. Pick and check remaining available quantity.
- **Expected Result:**
  - All `1770` units across `45` SKUs are selectable as `sellable` stock.
  - Reserving/picking decrements available quantity cleanly without affecting `RP-20261129-000077` audit history.

### TC-09: Pre-Close / Archive / Vendor Credit Boundary Checks
- **Objective:** Verify closure and credit workflows on shipment `46` (`is_closed = false`, `is_archived = false`, `0` vendor credits).
- **Preconditions:** Shipment `46` has `status = 'received'`, `costs_locked = false`, `buckets` unlinked in `money_kernel.bills`.
- **Steps:**
  1. Attempt to close (`is_closed = true`) or lock costs (`costs_locked = true`) on shipment `46`.
  2. Attempt to create a vendor credit against a `general` outcome.
- **Expected Result:**
  - Closing/locking should validate AP bill linkage (flagging the stale `buckets` `4`/`5` mismatch if unlinked).
  - Creating a `global_shipment_outcome_vendor_credits` row references a valid `outcome_id` without violating `ON DELETE RESTRICT` on `global_shipment_item_outcomes`.

---

## 4. General Global Shipment Test Cases (Implementation-Derived)

### TC-10: Local / Domestic Shipment Costing (`type IN ('local', 'domestic')`)
- **Source:** `stamp_global_shipment_landed_costs`, `_stamp_global_shipment_outcome_costs`
- **Objective:** Verify local/domestic shipments skip FX conversion and secondary buckets (`customs`, `handling`, `finance`, `other`).
- **Preconditions:** A `global_shipments` row with `type = 'local'` (or `'domestic'`), items in BDT `purchase_price`, and an optional `freight` cost entry.
- **Steps:**
  1. Run `stamp_global_shipment_landed_costs(p_shipment_id)`.
- **Expected Result:**
  - `landed_cost_bdt = round(purchase_price + (line_freight / ordered_quantity), 4)` with no FX multiplication.
  - `freight` is allocated by `(unit_kg * ordered_quantity / kg_basis) * freight_bdt`; `surplus`, `customs`, `handling`, `finance`, and `other` are `0`.
  - `_stamp_global_shipment_outcome_costs` does not multiply by `blended_rate`.

### TC-11: Material Surplus Allocation & Zero-Goods Guard
- **Source:** `stamp_global_shipment_landed_costs` (`v_surplus`)
- **Objective:** Verify excess material payment (`v_material_bdt > v_total_line_goods`) is distributed proportionally by line goods value, and test the all-zero-price edge case.
- **Preconditions:**
  - Case A: `material.bdt_paid > sum(purchase_price * prod_rate * ordered_quantity)` with at least one item having `purchase_price > 0`.
  - Case B: All items have `purchase_price = 0` (`v_total_line_goods = 0`) while `material.bdt_paid > 0`.
- **Steps:**
  1. Stamp landed costs for Case A and Case B.
- **Expected Result:**
  - Case A: `v_surplus = v_material_bdt - v_total_line_goods` is allocated per unit as `(line_goods_bdt / v_total_line_goods) * v_surplus / ordered_quantity`.
  - Case B: `v_total_line_goods = 0` prevents division-by-zero (`v_surplus_per_unit = 0`), though `v_material_bdt` remains unallocated (known edge case to flag in validation).

### TC-12: Zero-Weight Items & Freight Remainder Allocation
- **Source:** `stamp_global_shipment_landed_costs` (`v_freight_remainder`, `v_zero_weight_qty`)
- **Objective:** Verify how freight is allocated when some or all items have `0` weight, or when `kg_basis > pack_kg`.
- **Preconditions:**
  - Case A: Mix of weighted items (`unit_kg > 0`) and zero-weight items (`unit_kg = 0`), with `v_freight_bdt > v_freight_assigned`.
  - Case B: All items have `unit_kg > 0`, but `received_weight > pack_kg` so `v_freight_bdt_per_kg` leaves a positive `v_freight_remainder`.
- **Steps:**
  1. Run `stamp_global_shipment_landed_costs(p_shipment_id)`.
- **Expected Result:**
  - Case A: Weighted items receive `round(unit_kg * freight_per_kg * ordered_quantity, 2) / ordered_quantity`; `v_freight_remainder` is split equally per unit across `v_zero_weight_qty`.
  - Case B: `v_zero_weight_qty = 0`, so `v_freight_remainder` is not redistributed onto weighted items (known rounding/weight-gap behavior).

### TC-13: Multi-Bucket Cost Allocation Bases
- **Source:** `stamp_global_shipment_landed_costs`
- **Objective:** Verify each of the 6 cost buckets uses its exact allocation formula when all 6 buckets have paid AP bills.
- **Preconditions:** International shipment with paid AP bills in `material`, `freight`, `customs`, `handling`, `finance`, and `other`.
- **Steps:**
  1. Run `stamp_global_shipment_landed_costs(p_shipment_id)` and inspect each item's `landed_cost_bdt`.
- **Expected Result:**
  - `material`: `purchase_price * product_conversion_rate + surplus_per_unit`
  - `freight`: allocated by weight (`(product_weight + package_weight) * ordered_quantity`)
  - `customs`: allocated by CIF share (`(unit_cif / total_cif) * customs_bdt`)
  - `handling` & `other`: flat per unit (`bucket_bdt / sum(ordered_quantity)`)
  - `finance`: allocated by goods value (`((goods_incl_surplus * ordered_quantity) / total_goods_bdt) * finance_bdt / ordered_quantity`)

### TC-14: Item `landed_cost_bdt` vs Outcome `cost` Formula Divergence
- **Source:** `stamp_global_shipment_landed_costs` vs `_stamp_global_shipment_outcome_costs`
- **Objective:** Verify behavior when `product_conversion_rate != cargo_conversion_rate` or when `customs`/`handling`/`finance`/`other` buckets are non-zero.
- **Preconditions:** International shipment where material FX rate (e.g. `168`) differs from freight FX rate (e.g. `172`), or with customs/handling costs > `0`.
- **Steps:**
  1. Run `stamp_global_shipment_landed_costs(p_shipment_id)` (which calls `_stamp_global_shipment_outcome_costs`).
  2. Compare `global_shipment_items.landed_cost_bdt` with `global_shipment_item_outcomes.cost`.
- **Expected Result:**
  - `landed_cost_bdt` reflects per-bucket FX rates and all 6 buckets.
  - `outcomes.cost` uses `blended_rate * (purchase_price + cargo_foreign_share / ordered_quantity)`, omitting non-material/freight buckets and blending FX rates—confirming whether downstream COGS expects `landed_cost_bdt` or `outcomes.cost`.

### TC-15: Cost Lock Preconditions & Post-Lock Immutability
- **Source:** `lock_global_shipment_costs`, `trg_global_shipment_items_restamp_landed_cost`
- **Objective:** Verify `lock_global_shipment_costs` enforces lifecycle guards, issues AP drafts, and freezes landed cost restamping.
- **Preconditions:** Shipments in `draft`, `cancelled`, `in_transit` (unposted stock), and `received` (posted stock, `costs_locked = false`).
- **Steps:**
  1. Call `lock_global_shipment_costs` on `draft`, `cancelled`, and unposted `in_transit` shipments.
  2. Call `lock_global_shipment_costs` on posted `received` shipment.
  3. Call `lock_global_shipment_costs` a second time, or edit an item's `purchase_price` / `package_weight`, or call `revise_global_shipment_costs`.
- **Expected Result:**
  - Step 1 raises `'Set shipment to in transit or received before locking costs'` or `'shipment stock is not posted; receive before locking costs'`.
  - Step 2 sets `costs_locked = true`, `costs_locked_at`, `costs_locked_by`, and calls `issue_shipment_ap_drafts_v2(p_shipment_id)`.
  - Step 3 raises `'shipment costs are already locked'` / `'shipment costs are locked'`, and `trg_global_shipment_items_restamp_landed_cost` skips restamping.

### TC-16: Post-Finalize / Pre-Lock Cost Revision (`revise_global_shipment_costs`)
- **Source:** `revise_global_shipment_costs`
- **Objective:** Verify cost entries can be replaced and landed costs re-stamped after stock posting as long as `costs_locked = false`.
- **Preconditions:** Shipment with `global_shipment_stock_is_posted = true` and `costs_locked = false`.
- **Steps:**
  1. Call `revise_global_shipment_costs(p_shipment_id, '[]'::jsonb)` (empty array).
  2. Call `revise_global_shipment_costs` on an unposted shipment.
  3. Call `revise_global_shipment_costs` with updated `material` / `freight` entries on the posted, unlocked shipment.
- **Expected Result:**
  - Step 1 raises `'p_entries must be a non-empty array'`.
  - Step 2 raises `'shipment not finalized; use upsert_global_shipment_cost_entry'`.
  - Step 3 replaces `global_shipment_cost_entries` and re-stamps `landed_cost_bdt` and `outcomes.cost` without altering wallet or invoice lines.

### TC-17: Frontend AP Sync Trigger Filtering (`shouldSyncShipmentApBills`)
- **Source:** `web/src/modules/procurement_stock/utils/shipmentUpdateApSync.ts`
- **Objective:** Verify weight-only and workflow-only shipment header updates do not trigger unnecessary AP bill syncing.
- **Preconditions:** Shipment update payloads with varying field sets.
- **Steps:**
  1. Save weight-only payload (`{ received_weight, total_weight_kg }`).
  2. Save workflow-only payload (`{ status: 'received', stock_ready: true, is_archived: false }`).
  3. Save `{ status: 'cancelled' }` or `{ vendor_id: 3 }` or `{ buckets: [...] }`.
- **Expected Result:**
  - Steps 1 & 2 return `shouldSyncShipmentApBills = false` (no legacy/kernel AP draft minting).
  - Step 3 returns `shouldSyncShipmentApBills = true` and triggers AP bill sync.

### TC-18: Idempotent & Incremental Stock Putaway (`post_shipment_outcome_stock`)
- **Source:** `_stock_spine_receive_shipment_outcomes`, `post_shipment_outcome_stock`, `finalize_global_shipment`
- **Objective:** Verify re-running putaway only posts unposted `sellable` delta (`outcome.quantity - sum(global_stocks.quantity)`).
- **Preconditions:** Shipment with `sellable` outcomes already partially or fully posted to `global_stocks`.
- **Steps:**
  1. Call `post_shipment_outcome_stock(p_shipment_id)` when all `sellable` outcomes are already fully posted (`v_delta = 0`).
  2. Increase a `general` outcome's `quantity` (or add a new `sellable` split outcome) and call `post_shipment_outcome_stock(p_shipment_id)` again.
- **Expected Result:**
  - Step 1 skips already-posted rows (`v_delta <= 0`) and creates no duplicate stock.
  - Step 2 posts only the `v_delta` difference to `global_stocks` and `stock_movement_lines`.

### TC-19: Mixed Outcomes & Blocked Shipment Statuses on Putaway
- **Source:** `_stock_spine_receive_shipment_outcomes`
- **Objective:** Verify `unsellable` and `ordered` outcomes never enter `global_stocks`, and `cancelled`/`is_closed` shipments cannot post stock.
- **Preconditions:**
  - Case A: Shipment with `sellable / general`, `unsellable / damaged`, and `sellable / ordered` outcomes.
  - Case B: Shipment with `status = 'cancelled'` or `is_closed = true`.
- **Steps:**
  1. Run `post_shipment_outcome_stock` for Case A and Case B.
- **Expected Result:**
  - Case A: Only `sellable` outcomes with `reason <> 'ordered'` create `global_stocks` rows; `unsellable` and `ordered` rows are skipped.
  - Case B: Raises `'shipment is cancelled'` or closed-shipment error.

### TC-20: Duplicate Product Conflict Detection Within Section
- **Source:** `global_shipment_item_conflicts_in_section`
- **Objective:** Verify duplicate `product_id` is blocked within the same `section_id` but allowed across different sections.
- **Preconditions:** Shipment with `Section 1` (`id = 51`) containing `product_id = 148`, and a second section `Section 2`.
- **Steps:**
  1. Check `global_shipment_item_conflicts_in_section` for `product_id = 148` in `Section 1` (with `exclude_item_id = NULL` and with `exclude_item_id = <existing_item_id>`).
  2. Check `global_shipment_item_conflicts_in_section` for `product_id = 148` in `Section 2`.
- **Expected Result:**
  - Step 1 returns `true` when `exclude_item_id` is `NULL` (conflict) and `false` when editing the existing item itself.
  - Step 2 returns `false` (same product allowed in a different section).

### TC-21: Outcome Vendor Discount Guards & Credit Calculation
- **Source:** `apply_shipment_outcome_vendor_discount`
- **Objective:** Verify guardrails and credit math when negotiating a vendor discount on a received outcome.
- **Preconditions:** Shipment with `sellable / general` outcome (`qty = 24`, `purchase_price = 7.60`) and `sellable / ordered` outcome.
- **Steps:**
  1. Call `apply_shipment_outcome_vendor_discount` targeting the `ordered` outcome.
  2. Call with `p_quantity = 0`, `p_quantity > v_src.quantity`, or `p_new_purchase_price < 0`.
  3. Call on the `sellable / general` outcome with `p_quantity = 10`, `p_new_purchase_price = 6.50`.
- **Expected Result:**
  - Step 1 raises `'cannot credit ordered row'`.
  - Step 2 raises `'quantity must be at least 1'`, `'quantity ... exceeds split qty ...'`, or `'purchase price must be >= 0'`.
  - Step 3 inserts `global_shipment_outcome_vendor_credits` with `credit_amount = round((7.60 - 6.50) * 10, 4) = 11.0000`.

### TC-22: Vendor Credit Cash Refund (`post_vendor_credit_refund`)
- **Source:** `supabase/schemas/bills_pays/23_vendor_credit_refund.sql`
- **Objective:** Verify vendor AP credit note refunds validate bill kind/status, cash location, and settle via `money_kernel`.
- **Preconditions:** Issued AP `credit_note` in `money_kernel.bills` with `to_profile_id` set, plus a `draft` credit note and an AR credit note.
- **Steps:**
  1. Call `post_vendor_credit_refund` without `cash_location_id`/`cashbook_point_id`, or with `amount <= 0`, or on a `draft`/AR credit note.
  2. Call `post_vendor_credit_refund` on the issued AP `credit_note` with valid cash location and positive refund amount.
- **Expected Result:**
  - Step 1 raises `'Choose a receive location for the refund'`, `'Refund amount must be greater than zero'`, `'Credit note must be issued'`, or `'Vendor refund applies only to AP credit notes'`.
  - Step 2 creates a kernel deposit (`money_kernel.pays`) and `money_kernel.bill_settlements` row reducing the credit note due balance.

### TC-23: Purchase Price Balance Preconditions & Row Ownership
- **Source:** `apply_global_shipment_purchase_balance`
- **Objective:** Verify bulk purchase price balancing requires a saved `material` cost entry and rejects foreign `item_id`s.
- **Preconditions:** Shipment `A` with items and saved `material` cost entry (`amount > 0`), and shipment `B` with no `material` cost entry.
- **Steps:**
  1. Call `apply_global_shipment_purchase_balance` on shipment `B` (no `material` cost entry).
  2. Call on shipment `A` with an `item_id` belonging to shipment `B`.
  3. Call on shipment `A` with valid `p_adjustments`.
- **Expected Result:**
  - Step 1 raises `'Product cost entry amount must be saved before applying purchase price balance.'`.
  - Step 2 raises `'One or more adjustment rows do not belong to this shipment.'`.
  - Step 3 updates `global_shipment_items.purchase_price` for all matched rows.
