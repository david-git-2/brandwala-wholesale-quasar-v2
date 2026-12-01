# Proxy Purchase — MVP Roadmap

> **Source of truth:** [case-study.md](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/docs/features/proxy_purchase/case-study.md)
> **Purpose:** Break the full Proxy Purchase system into deliverable MVPs. Detailed engineering/product tasks will be added under each MVP later.

---

## Overview

| MVP | Name | Core Outcome |
| :--- | :--- | :--- |
| **MVP 1** | **Core Happy-Path Order-to-Delivery** | Customer sends order → Brandwala/Supplier places order → receives from store → sends via cargo → Brandwala packs, bills, and delivers. **No refunds, complaints, claims, rollovers, or profit-share stubs.** |
| **MVP 2** | **UK Exceptions, Complaints & Store AP Reconciliations** | Post-submit/post-checkout cancellations, missing/damaged/wrong/lost UK parcels, replacements, `liability_party`, and AP Vendor Credit Notes / draft updates. |
| **MVP 3** | **Cargo Exceptions, Transit Claims & BD Warehouse Loss** | Flight cancellation, airport short-receive splits (`returned_to_uk_qty` vs. handoff loss), in-flight/arrival damage, Cargo AP Claim Deductions & debit offsets, and BD warehouse loss guards. |
| **MVP 4** | **Flexible AR Billing, Bundle Rollovers & AR Corrections** | Staggered/partial packing & split AR bills, safe partially-paid Bundle Rollovers (`rolled_over`), voiding unpaid AR bills, and AR Credit Notes. |
| **MVP 5** | **Supplier Profit-Share Settlement (`BDT`)** | Order closure detection, whole-profit pool calculation (item markup + shared-order fee surplus), and `BDT` Supplier Profit-Share AP Bills + credit offsets. |

---

## Implemented Stubs & Gap Analysis (Current Codebase)

Before starting MVP 1, the following existing stubs and misalignments in `supabase/` and `web/src/modules/proxy_purchase/` must be cleaned or refactored:

| Area | Current Implementation / Stub | Gap vs. Case Study & MVP 1 |
| :--- | :--- | :--- |
| **Order & Batch Model** | `pp_order_lines` holds single-value supplier, order number, price, currency, `bill_id`, `ar_bill_id`, `shipment_id`, plus `uk_refund_qty`, `uk_lost_qty`, `local_lost_qty`, `local_damaged_qty`. | Needs `pp_purchase_batches` so 1 order line can split across multiple orders/suppliers/currencies/prices (Case 3, 4). Legacy single `bill_id`/`ar_bill_id` and refund/loss fields must not drive MVP 1 logic. |
| **UK Parcel Receiving** | Single `received_qty` column on `pp_order_lines`. | Needs `pp_origin_parcels` + `pp_origin_parcel_items` (`item_condition = 'good'`) so 1 order can arrive across multiple boxes and feed `uk_ready_qty` (Cases 7–10). |
| **AP Billable Qty** | `_pp_order_line_ap_billable_qty` falls back to `needed_qty` when `placed_qty` is `0`/`NULL` (`20261201132000_pp_ap_billable_qty_fallback_needed.sql`). | Violates Case 2: AP billable qty must strictly use `placed_qty` (`0` if not checked out yet, no fallback to `needed_qty`). |
| **AP Grouping & Idempotency** | `create_pp_ap_bill_from_lines` / `list_pp_ap_bills` do not consistently scope by `(pp_supplier_group_id, store_host, origin_order_number)` and use `md5(line_ids)` for `idempotency_key` (`03_rpcs.sql`). | Must group by `(pp_supplier_group_id, store_host, origin_order_number)` (Case 26) and use a client-generated UUID nonce for `idempotency_key`. |
| **AR Billable Qty & Price** | `_pp_order_line_ar_billable_qty` includes manual `local_warehouse_qty` (`20261201150000`); `ppArBillMath.ts` and `create_pp_ar_bill_from_lines` read `unit_price` (estimate) and use `md5(...)` idempotency. | Must be driven by BD packing (`bill_bundle_shipment_lines.packed_qty`), read `web_purchase_price` (actual checkout price, Case 4), and use a client-nonce `idempotency_key`. |
| **BD Packing & Bundles** | `money_kernel.bill_bundles` + `create_pp_ar_cargo_bill` exist, but there is no `bill_bundle_shipment_lines` packing manifest. | Needs `bill_bundle_shipment_lines` (`packed_qty`, `item_weight_kg`) + bundle weighing (`bundle_weight_kg`) before Store AR + Bundle Cargo AR creation and `delivered_qty` handover (Case 21). |
| **UI Stubs & Hardcoded `GBP`** | `PpAppOrderLineRow.vue` exposes editable `uk_refund_qty`, `uk_lost_qty`, `local_lost_qty`, `local_damaged_qty`; `ppOrderLineCurrencies.ts`, `ppBillsRepository.ts`, `PpCreateCargoBillDialog.vue`, `ProxyPurchaseShipmentsPage.vue`, `ProxyPurchaseArBillsPage.vue`, and AP pages hardcode `'GBP'` fallbacks; duplicate AP pages exist (`ProxyPurchaseCreateApBillPage.vue` / `ProxyPurchaseEditApBillPage.vue` vs. `ProxyPurchaseStoreApBillPage.vue` / `ProxyPurchaseStoreApBillCreatePage.vue`). | Hide/remove refund/loss/damage stubs from MVP 1 UI; remove hardcoded `'GBP'` fallbacks in favor of dynamic batch/bill `currency_code`; consolidate duplicate AP bill routes/pages. |

---

## MVP 1 — Core Happy-Path Order-to-Delivery

**Goal:** Ship the complete end-to-end happy path so a customer can request items, Brandwala and UK Suppliers can buy and receive them from the store, ship them via Cargo to BD, and Brandwala can pack, bill, and deliver them to the customer.

### Included Scope
1. **People & Config (Minimal):**
   - Manage Customers, UK Purchasing Suppliers, and Cargo Companies (external entity, 0 system inputs).
   - Brandwala can act on behalf of Customers and UK Suppliers.
2. **Customer Sends Order (Request):**
   - Customer (or Brandwala) creates a purchase request (`draft` → `requested`) with product URL, `needed_qty`, estimated `unit_price`, and store currency.
   - Brandwala can also bulk-import order lines via Excel (`.xlsx`, `PpImportOrderLinesExcelDialog.vue`) including optional/nullable `tracking_url` and `tracking_id`.
   - Customer can cancel items **only while in `draft` mode**.
3. **We Place Order (Item Enrichment, Cart Prep & Checkout):**
   - Brandwala enriches customer-submitted lines (`image_url`, `product_name`, estimated `unit_price`, `currency_code`) and prepares store carts (`cart_qty`, `is_added_to_cart`).
   - UK Supplier (or Brandwala on behalf of supplier) confirms order placement (`origin_order_number`, `placed_qty`, actual `web_purchase_price`, actual store shipping/tax/other fees, selectable store currency) and adds optional/nullable tracking URLs (`tracking_url` / `tracking_urls[]`) and tracking IDs (`tracking_id` / `tracking_ids[]`, auto-synced with the tracking/parcel table).
   - Brandwala creates **Store AP Bills** (source currency, payee = UK Supplier) grouped by `(supplier, store_host, origin_order_number)` using actual `web_purchase_price` and 1st-bill store fees.
4. **Get From the Website (UK Parcel Receiving — Good Items Only):**
   - UK Supplier (or Brandwala on behalf of supplier) marks/records incoming store parcels (`pp_origin_parcels` / `pp_origin_parcel_items` with `item_condition = 'good'`, linked to synced tracking IDs).
   - Supports 1 order = 1 box or multiple boxes arriving separately (items become cargo-ready as soon as their box is recorded).
5. **Cargo Sends (UK → BD Flight — Full Delivery Only):**
   - UK Supplier (or Brandwala on behalf of supplier) manifests their own UK-received (`uk_ready_qty`) items onto a `pp_shipment` flight for direct handover to the Cargo Company (supports multiple suppliers on one flight, or items split across flights).
   - Brandwala manages the `pp_shipment` lifecycle (`draft` → `cargo_warehouse` → `in_flight` → `local_warehouse` → `delivered`), records check-in (`cargo_received_qty`) and BD arrival (`local_received_qty`), and creates the **Cargo AP Bill** per flight (selectable currency, payee = Cargo Company).
6. **We Deliver (Customer Bundle First → AR Bills & Handover):**
   - BD staff creates the **Customer Bundle** first (`bill_bundles`), packs arrived items (`bill_bundle_shipment_lines`, `packed_qty`), and weighs the bundle (`bundle_weight_kg`).
   - Based on the bundle's packed items, Brandwala creates separate **Store AR Bills (`BDT`)** per `(customer, supplier, store_host, origin_order_number)` (dynamic currency conversion from `web_purchase_price`, profit %, 1st-bill store extras) and the **Bundle Cargo AR Bill (`BDT`)** (`bundle_weight_kg × rate_per_kg × exchange_rate`).
   - Bundle staples Store AR Bills + Bundle Cargo AR Bill; Brandwala records handover (`delivered_qty`) and customer payments on underlying AR `bills`.

### Explicitly Excluded from MVP 1 (No Stubs)
- No post-submit or post-checkout cancellations.
- No UK complaints (`missing`, `damaged`, `wrong_item`, `parcel_lost`), returns, replacements, or `refunded_amount` overrides.
- No AP Vendor Credit Notes or AR Credit Notes.
- No flight cancellations, airport short-receive splits, transit loss/damage, Cargo AP Claim Deductions, or BD warehouse loss.
- No Bundle Rollovers.
- No Supplier Profit-Share AP Bills.

### Case Study Coverage
- **Cases 1, 2, 3, 4, 6** (Request, partial buy, multi-order/supplier/currency, actual checkout price, cart vs. placed)
- **Cases 7, 8, 9, 10** (1-box & multi-box UK receiving)
- **Cases 15, 16** (Multi-supplier direct handover, split across flights)
- **Case 21** (Pack & weigh before handover)
- **Cases 26, 29** (Store AP grouping & actual store fees)
- **Cases 32, 33, 37, 38** (Dynamic multi-currency AR math, 1st-bill store extras, Cargo AP vs. Bundle Cargo AR, multi-store/supplier bundle)

### Tasks

#### 1. Cleanup & Stub Removal (Backend + UI)
- [x] **1.1 Clean Backend Billing & Quantity Stubs**
  - [x] Remove `needed_qty` fallback in `_pp_order_line_ap_billable_qty` so unplaced lines (`placed_qty` `0`/`NULL`) have `0` AP billable qty.
  - [x] Remove manual `local_warehouse_qty` override from `_pp_order_line_ar_billable_qty` (will be driven by `packed_qty`).
  - [x] Replace `md5(...)` idempotency keys in `create_pp_ap_bill_from_lines` and `create_pp_ar_bill_from_lines` with client-provided UUID request nonces.
  - [x] Stop writing legacy `pp_order_lines.bill_id`, `pp_order_lines.ar_bill_id`, and `pp_order_lines.shipment_id` in billing/shipment RPCs.
- [x] **1.2 Clean UI Exception Stubs & Duplicate Pages**
  - [x] Remove/hide `uk_refund_qty`, `uk_lost_qty`, `local_lost_qty`, and `local_damaged_qty` inputs from `PpAppOrderLineRow.vue`, `ppStaffOrderLineUpdate.ts`, `ppOrderLineQuantityStatus.ts`, and `ProxyPurchaseShipmentsPage.vue` (`local_damaged_qty`) for MVP 1.
  - [x] Consolidate duplicate AP bill routes/pages (`ProxyPurchaseCreateApBillPage.vue` & `ProxyPurchaseEditApBillPage.vue` vs. `ProxyPurchaseStoreApBillPage.vue` & `ProxyPurchaseStoreApBillCreatePage.vue`) into a single Store AP flow.
  - [x] Remove hardcoded `'GBP'` currency fallbacks across `ppOrderLineCurrencies.ts`, `ppBillsRepository.ts`, `PpCreateCargoBillDialog.vue`, `ProxyPurchaseShipmentsPage.vue`, `ProxyPurchaseArBillsPage.vue`, and Store AP pages; read dynamic `currency_code` from batch/order/bill.

#### 2. Backend Schema & RPCs (MVP 1)
- [x] **2.1 Purchase Batches (`pp_purchase_batches`) & Tracking Sync**
  - [x] Create `pp_purchase_batches` table (`order_line_id`, `pp_supplier_group_id`, `origin_order_number`, `currency_code`, `placed_qty`, `web_purchase_price`, store fee metadata) with conservation constraint `Σ placed_qty ≤ needed_qty`.
  - [x] Update supplier checkout RPCs (`update_pp_order_line_supplier`, `bulk_place_pp_order_lines_supplier`) and Brandwala on-behalf-of RPCs to create/update `pp_purchase_batches` and sync tracking IDs (auto-add newly entered tracking IDs and auto-remove unreceived rows when a tracking ID is removed).
  - [x] Support nullable `tracking_id` / `tracking_ids[]` alongside nullable `tracking_url` / `tracking_urls[]` on `pp_order_lines`, `_pp_order_line_to_json`, `add_pp_order_line_staff`, and `update_pp_order_line_staff` (syncing `tracking_ids` to `pp_origin_parcels.tracking_number`, falling back to `tracking_urls` when `tracking_ids` is empty).
- [x] **2.2 UK Parcel Receiving (`pp_origin_parcels` & `pp_origin_parcel_items`)**
  - [x] Create `pp_origin_parcels` (with `tracking_number` pre-populated/synced from order confirmation) and `pp_origin_parcel_items` (`parcel_id`, `purchase_batch_id`, `received_qty`, `item_condition = 'good'`) supporting 1 order → N boxes.
  - [x] Add supplier and Brandwala (on-behalf-of) RPCs to mark incoming boxes received in the UK warehouse and compute `uk_good_received` and `uk_ready_qty = uk_good_received − Σ shipment_line.qty`.
- [x] **2.3 Cargo Manifest & Flight Lifecycle (`pp_shipment` & `pp_shipment_line`)**
  - [x] Link `pp_shipment_line` to `purchase_batch_id` (preserving `pp_supplier_group_id` isolation on manifest RPCs) and enforce `qty ≤ uk_ready_qty`.
  - [x] Update flight status transitions (`draft` → `cargo_warehouse` → `in_flight` → `local_warehouse` → `delivered`) and check-in / BD arrival RPCs (`cargo_received_qty`, `local_received_qty`).
  - [x] Verify Cargo AP Bill RPCs (`create_pp_cargo_bill_from_shipment`, `update_pp_cargo_bill_draft`, `delete_pp_cargo_bill_draft`) support selectable currency per flight.
- [x] **2.4 Store AP Bills (Source Currency)**
  - [x] Update `create_pp_ap_bill_from_lines`, `update_pp_ap_bill_draft`, and `list_pp_ap_bills` to link `bill_lines` to `pp_purchase_batches` (`source_entity = 'pp_purchase_batches'`), group strictly by `(pp_supplier_group_id, store_host, origin_order_number)`, use `web_purchase_price`, and include 1st-bill store extras once per group.
- [x] **2.5 BD Packing, Bundles, Store AR (`BDT`) & Bundle Cargo AR (`BDT`)**
  - [x] Create `bill_bundle_shipment_lines` (`bundle_id`, `shipment_line_id`, `packed_qty`, `item_weight_kg`) enforcing `Σ packed_qty ≤ local_received_qty`.
  - [x] Add BD packing & weighing RPCs (`pack_pp_bundle_lines`, `set_pp_bundle_weight`, `handover_pp_bundle` setting `delivered_qty ≤ packed_qty`).
  - [x] Update `create_pp_ar_bill_from_lines` and `get_pp_ar_ap_extras_summary` to link `bill_lines` to `pp_shipment_line`, read `pp_purchase_batches.web_purchase_price` (no fallback to `unit_price`), cap at `packed_qty − ar_billed_qty`, apply dynamic `exchange_rate` + profit % (rounding 4 dp → whole Taka per line), and pre-fill store extras once per `(customer, supplier, store_host, origin_order_number)`.
  - [x] Verify `create_pp_ar_cargo_bill` computes `round(bundle_weight_kg × rate_per_kg × exchange_rate, 0)` in `BDT` and staples to the customer's `bill_bundle`.

#### 3. UI — End-to-End MVP 1 Flows
- [x] **3.1 Customer Portal (`ProxyPurchaseRequestCreatePage.vue`, `ProxyDashboardPage.vue`)**
  - [x] Ensure customers can create `draft` requests, edit/cancel items only in `draft`, submit (`requested`), and view order progress + bundles/AR bills.
- [x] **3.2 Brandwala Item Enrichment, Cart Prep & On-Behalf-Of Actions (`ProxyPurchaseHomePage.vue`)**
  - [x] Support Tenant App enrichment of customer-submitted lines (`image_url`, `product_name`, estimated `unit_price`, `currency_code`), recording cart prep (`cart_qty`, `is_added_to_cart`), Brandwala acting on behalf of customers/suppliers, and viewing batch-level split placements (`pp_purchase_batches`).
  - [x] Support bulk Excel import (`PpImportOrderLinesExcelDialog.vue`, `ppOrderLineExcel.ts`) as part of MVP 1, including optional/nullable `tracking_url` and `tracking_id` columns.
- [x] **3.3 UK Supplier Portal & Tenant On-Behalf-Of (Order Placement, Tracking, UK Receiving & Cargo Handover)**
  - [x] Update checkout confirmation UI (for supplier and Brandwala on-behalf-of) to record `origin_order_number`, `placed_qty`, `web_purchase_price`, currency, store fees, and add/remove nullable tracking URLs and tracking IDs (`PpAppOrderLineRow.vue`, `PpAppEditOrderLineDialog.vue`, `PpSupplierOrderLineRow.vue`, auto-syncing the tracking/parcel table) into `pp_purchase_batches`.
  - [x] Build UK Parcel Receiving UI (`pp_origin_parcels` / `pp_origin_parcel_items` — `good` items only, using synced tracking IDs) scoped to the supplier's own orders (with Brandwala on-behalf-of support).
  - [x] Update Cargo Handover UI so each supplier (or Brandwala on-behalf-of) only sees/manifests their own `uk_ready_qty` stock onto a `pp_shipment` flight.
- [x] **3.4 Store AP Bills UI (`ProxyPurchaseStoreApBillPage.vue`, `ProxyPurchaseStoreApBillCreatePage.vue`)**
  - [x] Group Store AP bills by `(supplier, store_host, origin_order_number)`, show dynamic source currency, `web_purchase_price`, and 1st-bill store fees.
- [x] **3.5 Shipments & Cargo AP UI (`ProxyPurchaseShipmentsPage.vue`, `PpCreateCargoBillDialog.vue`)**
  - [x] Support multi-supplier flight manifests, Brandwala check-in (`cargo_received_qty`) & BD arrival (`local_received_qty`), and Cargo AP Bill creation in selectable currency.
- [x] **3.6 Customer Bundle First → Store AR Bills, Bundle Cargo AR & Handover UI (`ProxyPurchaseArBillsPage.vue`, `PpBillBundlePanel.vue`, `ppArBillMath.ts`)**
  - [x] Build Customer Bundle creation, BD packing & weighing UI first (`bill_bundles`, `bill_bundle_shipment_lines`, `packed_qty` from `local_received_qty`, `bundle_weight_kg`) before generating AR bills.
  - [x] Based on the bundle's packed items, generate separate **Store AR Bills (`BDT`)** per `(customer, supplier, store_host, origin_order_number)` and add the **Bundle Cargo AR Bill (`BDT`)** to the bundle; update `ppArBillMath.ts` and AR live preview to read `web_purchase_price` + batch `currency_code` (matching server rounding) and cap at `packed_qty − ar_billed_qty`.
  - [x] Wire Bundle handover (`delivered_qty`) and customer payment recording on underlying AR `bills`.

#### 4. Verification
- [ ] **4.1 Run Typecheck, Lint & Local Supabase Migration Check**
  - [ ] Run `vue-tsc` and ESLint on `web/src/modules/proxy_purchase/`.
  - [ ] Apply incremental local migrations (`supabase migration up`) and verify schema + RPCs (never reset the local DB).
- [ ] **4.2 End-to-End MVP 1 Happy-Path Smoke Test**
  - [ ] Verify: Customer request (`draft` → `requested`) → Brandwala adds image/name/price & cart prep → Supplier/Tenant confirms `placed_qty`, Order IDs & tracking IDs (`GBP` & `USD`) → Store AP Bills → UK multi-box receiving → Multi-supplier Flight + Cargo AP Bill → BD arrival (`local_received_qty`) → Create Customer Bundle (pack & weigh) → Separate Store AR Bills (`BDT`) per `(customer, supplier, store, order_id)` + Bundle Cargo AR Bill (`BDT`) → Customer Bundle handover & payment.

---

## MVP 2 — UK Exceptions, Complaints & Store AP Reconciliations

**Goal:** Handle everything that can go wrong between order placement and UK parcel receiving, plus Store AP adjustments so suppliers are never overpaid or underpaid.

### Included Scope
1. **Post-Submit & Post-Checkout Cancellations:**
   - Brandwala cancels unplaced qty (`cancelled_qty`) after request submission.
   - Post-checkout pre-shipment store cancellation (`store_cancelled_post_checkout`, `parcel_id = NULL`).
2. **UK Complaints & Replacements:**
   - UK Supplier flags `missing`, `damaged`, `wrong_item`, and `parcel_lost` (`pp_uk_complaints`), and enters `return_tracking_number` / comments.
   - Replacement flow (`item_condition = 'good'`) without double-counting `uk_good_received`.
   - Brandwala resolves complaints (`replaced`, `refunded`, `written_off`), sets `liability_party` (`store`, `uk_supplier`, `brandwala`), and applies exact `refunded_amount` overrides (e.g., promo splits).
3. **Store AP Reconciliations:**
   - Update `draft` Store AP Bills in place (`syncApBillDraftFromOrder`).
   - Issue **AP Vendor Credit Notes** (`money_kernel`) when refunds/supplier-liable losses occur on `posted`/`paid` Store AP Bills.
   - Supplemental Store AP Bills for late-billed lines and safe void/re-create of unpaid Store AP Bills.
4. **Per-Stage Quantity Breakdown UI:**
   - Display derived per-stage and terminal quantity buckets summing to `needed_qty`.

### Case Study Coverage
- **Case 5** (Post-submit & post-checkout cancellations)
- **Cases 11, 12, 13, 14** (Missing, damaged/wrong + replacement, UK courier loss, complaint resolutions & promo refunds)
- **Case 22** (Per-stage quantity breakdown)
- **Cases 27, 28, 30** (Draft AP update, post-posting AP Vendor Credit Notes, voiding Store AP)

### Tasks
*(To be added later.)*

---

## MVP 3 — Cargo Exceptions, Transit Claims & BD Warehouse Loss

**Goal:** Handle flight cancellations, airport short-receives, in-flight/arrival damage or loss, Cargo AP claim deductions, and BD warehouse losses without misbilling customers.

### Included Scope
1. **Flight Cancellation & Short-Receive Splits:**
   - Brandwala cancels `draft` or pre-check-in `cargo_warehouse` flights (returning items to each supplier's `uk_ready_qty`).
   - Immutable `manifested_qty` after `draft` and airport short-receive splits (`returned_to_uk_qty` vs. `cargo_handoff_lost_qty`).
2. **In-Flight & Arrival Loss/Damage:**
   - Record `flight_lost_qty` and `local_damaged_qty` on arrival in BD.
   - Ensure damaged/lost units are excluded from `local_received_qty` and never AR-billed to customers.
3. **Cargo AP Claim Deductions & Debit Offsets:**
   - Brandwala enters Cargo Claim amounts (`liability_party = 'cargo_company'`) against the flight's Cargo AP Bill.
   - Excess claim over open Cargo AP remains as an open Cargo Company debit balance that auto-offsets future Cargo AP Bills (or is collected as a receivable).
4. **BD Warehouse Loss (`local_lost_qty`):**
   - Record BD warehouse losses (`liability_party = 'brandwala'`) strictly from unpacked `bd_warehouse_qty` (blocked if already packed or AR-billed).

### Case Study Coverage
- **Cases 17, 18, 19, 20** (Immutable manifest, airport short-receive split, in-flight damage/loss & Cargo AP Claim Deductions, flight cancel)
- **Cases 24, 25, 34** (Broken on arrival in BD, BD warehouse loss guard, damaged/lost excluded from AR)

### Tasks
*(To be added later.)*

---

## MVP 4 — Flexible AR Billing, Bundle Rollovers & AR Corrections

**Goal:** Support staggered deliveries, partial packing, multi-bundle rollovers for unpaid balances, and safe AR bill corrections.

### Included Scope
1. **Staggered Packing & Split AR Bills:**
   - Partial packing from the same flight (`bd_warehouse_qty` remainder) and staggered delivery across multiple flights.
   - Multiple non-colliding Store AR Bills for the same order/line using client-nonce idempotency.
2. **Customer Bundle Rollovers (`rolled_over`):**
   - Lock fully paid AR bills inside closed `rolled_over` bundles.
   - Roll over only unpaid or partially paid bills (`due_amount > 0`) into the customer's next Bundle without double-counting already-paid amounts.
3. **AR Bill Voiding & AR Credit Notes:**
   - Void unpaid Store AR Bills (restoring `Avail` qty and 1st-bill store extras if applicable).
   - Issue **AR Credit Notes** for paid or partially paid AR bills (required before unpacking/marking BD loss on billed items).

### Case Study Coverage
- **Cases 23, 31** (Partial packing from same flight, packing-driven split AR bills)
- **Cases 35, 36** (Bundle rollover with partially-paid bills, voiding AR bills & AR Credit Notes)

### Tasks
*(To be added later.)*

---

## MVP 5 — Supplier Profit-Share Settlement (`BDT`)

**Goal:** Settle each UK Supplier's configurable share of the net `BDT` profit once a store order is closed.

### Included Scope
1. **Order Closure Detection:**
   - Detect when a store order `(pp_supplier_group_id, store_host, origin_order_number)` is closed (every `placed_qty` unit is AR-billed, refunded, or written off).
2. **Whole-Profit Pool Calculation (`BDT`):**
   - Compute `Order Profit (BDT)` = item markup profit + shared-order store shipping/fee surplus, excluding refunded/lost units.
   - Apply per-supplier `profit_share_pct` (default `50%`, editable per supplier; floor at `0`).
3. **Supplier Profit-Share AP Bills & Offsets:**
   - Generate `BDT` Supplier Profit-Share AP Bills payable to the UK Supplier.
   - Void or offset (via AP Vendor Credit Note) if a linked Store AR Bill is voided or credited.

### Case Study Coverage
- **Case 39** (Whole-profit pool & Supplier Profit-Share AP Bill in `BDT`)

### Tasks
*(To be added later.)*
