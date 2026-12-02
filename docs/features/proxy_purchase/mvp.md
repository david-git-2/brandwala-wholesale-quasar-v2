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

#### 4. User Manual & Operating Guide (MVP 1)
- [x] **4.1 In-App Plain-English User Manual — Core Happy Path (`ProxyPurchaseManualPage.vue`, `ProxyPurchaseHomePage.vue`)**
  - [x] Add a **Manual** button on the Order Line page (`ProxyPurchaseHomePage.vue`) that opens the full-page user manual (`ProxyPurchaseManualPage.vue`) in a new tab.
  - [x] Redesign `ProxyPurchaseManualPage.vue` as a **two-column master-detail manual** (left = chapters + indented sub-topics, right = selected chapter with Previous/Next buttons), using flat grey/soft-colored boxes (no `<q-card>`, no left pipe lines), larger readable typography, and plain 15-year-old-friendly English (zero database jargon).
  - [x] Document **Welcome & Core Roles** (**App Tenant**, **Supplier**, **Customer**, **Cargo**) and **Steps 1–8**: Creating a Request (Customer Draft/Submit, App Tenant on-behalf-of, Excel `.xlsx` import), Item Details/Supplier/Cart, Placing the Order (`Order #` & `Processing`), Store AP Bills (`Supplier + Store + Order #` grouping, `Shipping fee`/`Tax fee`/`Other fee`), Cargo Flights & Cargo AP Bills, Local Warehouse & Customer Bundles (pack & weigh), and Customer AR Bills & Delivery (including once-per-`Order #` store charges across split shipments).
  - [x] Add an **`ENG` / `বাংলা` (Bangla) translator toggle** (`TfSegmented`) in the `ProxyPurchaseManualPage.vue` header backed by `proxyPurchaseManualCopy.ts`, translating the manual title, TOC, Welcome & Core Roles, Chapters 1–9, and Previous/Next navigation into Bangla with `.locale-bn` typography.

#### 5. Verification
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

### UI / UX Design Principles (MVP 2)
- **Role-Scoped Clarity:** UK Suppliers see only their own orders/parcels and can flag `missing` / `damaged` / `wrong_item` / `parcel_lost` + enter `return_tracking_number` and comments, with **no** resolution or AP/Credit Note controls. Brandwala owns all complaint resolutions, `liability_party`, `refunded_amount` overrides, and Store AP reconciliations.
- **No Manual Derived Boxes:** Replace flat manual exception/stage numbers on the order-line row with a scannable **Per-Stage Quantity Breakdown** (active stage pills + terminal badges + hover/click §3.4 breakdown popover summing to `needed_qty`).
- **Inline Complaint Guardrails:** Saving `damaged` or `wrong_item` in UK parcel receiving auto-opens a complaint in one step; open complaints visibly block cargo allocation (`uk_ready_qty` excludes them).
- **Live AP Impact Preview on Resolution:** When Brandwala resolves a complaint (`refunded` or `uk_supplier` write-off), the resolution drawer previews whether a `draft` Store AP Bill will update in place or whether a `posted`/`paid` Store AP Bill requires an **AP Vendor Credit Note**.

### Tasks

#### 1. Backend Schema & RPCs (MVP 2)
- [x] **1.1 Post-Submit & Post-Checkout Cancellations (Case 5)**
  - [x] Add/enforce `cancelled_qty` on `pp_order_lines` with conservation rule `needed_qty = Σ batch.placed_qty + unplaced_open_qty + cancelled_qty`.
  - [x] Add Brandwala-only RPC to cancel `unplaced_open_qty` after request submission (`status <> 'draft'`), keeping customer cancellation strictly locked to `draft`.
  - [x] Support `store_cancelled_post_checkout` (`parcel_id IS NULL`, `liability_party = 'store'`) in `pp_uk_complaints` so pre-shipment store cancellations reduce AP obligation without fake parcel records.
- [x] **1.2 UK Complaints & Parcel Condition Tracking (`pp_uk_complaints` & `pp_origin_parcels` — Cases 11–14)**
  - [x] Extend `pp_origin_parcel_items.item_condition` (`'good' | 'damaged' | 'wrong_item'`) and `pp_origin_parcels.status` (`'lost'`), ensuring `uk_good_received` strictly sums `WHERE item_condition = 'good'`.
  - [x] Create `pp_uk_complaints` table (`purchase_batch_id`, `parcel_id` nullable, `issue_type` in `'missing' | 'damaged' | 'wrong_item' | 'parcel_lost' | 'store_cancelled_post_checkout'`, `qty`, `comment`, `return_tracking_number`, `return_status`, `status` `'open' | 'resolved'`, `resolution` `'replaced' | 'refunded' | 'written_off'`, `liability_party` `'store' | 'uk_supplier' | 'brandwala'`, `refunded_amount` 4 dp source currency, `resolved_by`, `resolved_at`).
  - [x] Auto-open a `pp_uk_complaints` row whenever a supplier (or Brandwala on-behalf-of) saves `damaged` or `wrong_item` parcel items, and add RPCs for flagging `missing` items, flagging `parcel_lost`, and updating `return_tracking_number` / `return_status` (supplier-scoped by `pp_supplier_group_id`).
  - [x] Add Brandwala-only complaint resolution RPC (`replaced` | `refunded` | `written_off`) enforcing batch conservation `placed_qty = uk_pending_qty + uk_good_received + open_complaint_qty + uk_refund_qty + uk_lost_qty` (never allowing `uk_pending_qty < 0`), supporting exact `refunded_amount` overrides (promo splits), and supporting replacement `good` parcel arrival without double-counting.
- [x] **1.3 Store AP Reconciliations & AP Vendor Credit Notes (`money_kernel` / `bills_pays` — Cases 27, 28, 30)**
  - [x] Add `syncApBillDraftFromOrder` RPC to update an existing `draft` Store AP Bill in place (adding newly placed batch lines or reducing/removing `uk_refund_qty` / `uk_lost_qty` where applicable).
  - [x] Allow supplemental Store AP Bills for `(pp_supplier_group_id, store_host, origin_order_number)` when an earlier bill is already `posted`/`paid` and remaining `ap_billable_qty > 0`, capped by `placed_qty − uk_refund_qty − (ap_billed_qty − ap_credited_qty)`.
  - [x] Add **AP Vendor Credit Note** RPC (using `bills_pays` `credit_note` / `post_vendor_credit_refund`) linked to `pp_uk_complaints` for `refunded_amount` in source currency when the linked Store AP Bill is `posted`/`paid` (`liability_party IN ('store', 'uk_supplier')`), ensuring `ap_billable_qty` never goes negative or re-opens refunded units.
  - [x] Enforce Store AP Bill voiding guard (`paid_amount = 0` only) so voided bills immediately restore `ap_billable_qty` and 1st-bill store extras, while `paid`/partially paid bills require an AP Vendor Credit Note.
- [x] **1.4 Derived Per-Stage Quantity Breakdown (Case 22)**
  - [x] Add server-side derived breakdown computation (in `_pp_order_line_to_json` or dedicated RPC) returning `delivered`, `packed`, `bd_warehouse`, `in_flight`, `cargo_pending`, `uk_ready`, `uk_pending`, `open_complaint`, `unplaced_open`, and terminal buckets (`cancelled`, `uk_refund`, `uk_lost`, `cargo_lost`, `local_damaged`, `local_lost`) guaranteed to sum to `needed_qty`.

#### 2. UI / UX — MVP 2 Flows
- [x] **2.1 Order Line Main UI — Stage Breakdown, Cancellations & Batch Split View (`PpAppOrderLineRow.vue`, `ProxyPurchaseHomePage.vue`)**
  - [x] Upgrade the `QUANTITY` column to show the **Per-Stage Quantity Breakdown** (clean stage pills + terminal badges + §3.4 breakdown popover summing to `needed_qty`), replacing flat manual inputs.
  - [x] Add Brandwala **Cancel Unplaced Qty** action (`cancelled_qty`) on submitted lines (`unplaced_open_qty > 0`) and **Post-Checkout Store Cancel** (`store_cancelled_post_checkout`) on purchase batches.
  - [x] Display an `Open Complaint` badge on lines/batches with `open_complaint_qty > 0` that opens the complaint resolution drawer directly.
- [x] **2.2 UK Supplier Portal & Brandwala On-Behalf-Of — Condition Receiving, Flags & Returns**
  - [x] Update UK Parcel Receiving UI (`pp_origin_parcels` / `pp_origin_parcel_items`) with per-item condition selector (`Good`, `Damaged`, `Wrong Item`) and inline comment prompt when `Damaged`/`Wrong Item` is chosen.
  - [x] Add **Flag Missing Item** and **Mark Parcel Lost** (`parcel_lost`) actions with required comment, and visually mark blocked items as unavailable for cargo (`uk_ready_qty` excluded).
  - [x] Add **Return Tracking & Comments** editor (`return_tracking_number`, `return_status`) on supplier-visible complaints, hiding all resolution and AP credit controls from suppliers.
- [x] **2.3 Brandwala Complaint Resolution Queue & Drawer**
  - [x] Build a filterable UK Complaints view/drawer (filter by status `open`/`resolved`, `issue_type`, supplier, store, order ID).
  - [x] Build the Resolution form supporting `Replaced`, `Refunded` (pre-filled `qty × web_purchase_price` with editable `refunded_amount` override), and `Written Off` (`liability_party` selector), with a **Live AP Impact Preview** (draft in-place update vs. AP Vendor Credit Note).
- [x] **2.4 Store AP Bills Reconciliation UI (`ProxyPurchaseStoreApBillPage.vue`, `ProxyPurchaseStoreApBillCreatePage.vue`)**
  - [x] Add **Update Draft from Order** (`syncApBillDraftFromOrder`) button on `draft` Store AP Bills and support creating supplemental Store AP Bills when late lines exist after a bill is `posted`.
  - [x] Add **AP Vendor Credit Notes** list/badge & creation flow linked to resolved complaints, and disable/tooltip-guard **Void** on `paid`/partially paid bills.

#### 3. User Manual & Operating Guide (MVP 2)
- [x] **3.1 In-App User Manual — Step 5: Receiving Boxes & Store Problems (`ProxyPurchaseManualPage.vue`)**
  - [x] Document UK Parcel condition checking (`Good`, `Damaged`, `Wrong Item`), **Flag Missing Item**, **Mark Parcel Lost**, **Supplier ↔ Store** communication (**Return tracking #** & comments), and **App Tenant** resolution in **UK Complaints** (`Replaced`, `Refunded`, `Written Off`) plus Store AP draft updates / **AP Vendor Credit Notes** in plain English.

#### 4. Verification (MVP 2)
- [x] **3.1 Typecheck, Lint & Local Supabase Migration Check**
  - [x] Run `vue-tsc` and ESLint on `web/src/modules/proxy_purchase/`.
  - [x] Apply incremental local migrations (`supabase migration up`) and verify schema + RPCs (never reset the local DB).
- [ ] **3.2 End-to-End MVP 2 Smoke Test**
  - [ ] Verify: Brandwala unplaced cancel & post-checkout store cancel (Case 5) → Supplier flags `missing`, `damaged`/`wrong_item` + replacement without double-counting, and `parcel_lost` (Cases 11–14) → Brandwala resolves with promo `refunded_amount` override & `liability_party` → `draft` Store AP updates in place (Case 27), `posted` Store AP issues AP Vendor Credit Note (Case 28), unpaid Store AP voids & re-creates cleanly (Case 30) → Order-line Per-Stage Breakdown sums to `needed_qty` (Case 22).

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

#### 1. Backend Schema & RPCs (MVP 3)
- [x] **1.1 Flight Manifest Immutability, Cancellation & Airport Short-Receive Splits (Cases 17, 18, 20)**
  - [x] Keep `pp_shipment_line.qty` immutable as `manifested_qty` once `pp_shipment.status <> 'draft'` (block `set_pp_shipment_line_qty`, `add_pp_shipment_lines`, and `remove_pp_shipment_line` after `draft`).
  - [x] Extend `pp_shipment_line` with `returned_to_uk_qty` and `cargo_handoff_lost_qty` (non-negative), updating `pp_shipment_line_receive_ladder` to enforce `cargo_received_qty + returned_to_uk_qty + cargo_handoff_lost_qty <= qty` and requiring `=` before transitioning `pp_shipment.status` from `cargo_warehouse` to `in_flight`.
  - [x] Feed `returned_to_uk_qty` back into the supplier's `uk_ready_qty` pool, and require `liability_party = 'cargo_company'` + `claim_amount` when `cargo_handoff_lost_qty > 0`.
  - [x] Add/update `cancel_pp_shipment` RPC: allowed only when `status IN ('draft', 'cargo_warehouse')`, all lines have `cargo_received_qty = 0`, and no non-voided Cargo AP Bill exists; ensure allocation queries ignore `pp_shipment.status = 'cancelled'` so items immediately return to `uk_ready_qty`.
- [x] **1.2 In-Flight & BD Arrival Loss/Damage & BD Warehouse Loss (Cases 19, 24, 25, 34)**
  - [x] Extend `pp_shipment_line` with `flight_lost_qty` and `local_lost_qty` (non-negative), updating `pp_shipment_line_receive_ladder` to enforce `local_received_qty + local_damaged_qty + flight_lost_qty <= cargo_received_qty` (and `=` before moving `pp_shipment.status` to `delivered`).
  - [x] Exclude `local_damaged_qty` and `flight_lost_qty` from `local_received_qty` and AR billing (`packed_qty` capped by `local_received_qty - local_lost_qty`, `ar_billable_qty = packed_qty - ar_billed_qty`).
  - [x] Add RPC to record BD warehouse loss (`local_lost_qty`, `liability_party = 'brandwala'`) strictly from unpacked stock (`local_lost_qty + delta <= local_received_qty - SUM(packed_qty)` in `bill_bundle_shipment_lines`), blocking if already packed or AR-billed.
  - [x] Replace the `0` placeholders for `cargo_lost` (`cargo_handoff_lost_qty + flight_lost_qty`), `local_damaged`, and `local_lost` in the derived stage breakdown so all buckets continue to sum to `needed_qty`.
- [x] **1.3 Cargo AP Claim Deductions & Debit Offsets (`pp_cargo_claims` / `money_kernel` — Cases 18, 19, 24)**
  - [x] Create `pp_cargo_claims` table (`pp_shipment_id`, `pp_shipment_line_id`, `pp_cargo_group_id`, `claim_type` in `'airport_handoff_lost' | 'flight_lost' | 'local_damaged'`, `qty`, `claim_amount` in Cargo AP Bill currency, `liability_party = 'cargo_company'`, `cargo_bill_id`, `status`).
  - [x] Add RPC to apply Cargo Claim deductions against the flight's Cargo AP Bill in `money_kernel` / `bills_pays`, capping bill payable at `0` (never negative).
  - [x] Track any excess claim over open Cargo AP as an open Cargo Company (`pp_cargo_group_id`) debit balance that auto-offsets future Cargo AP Bills (or can be settled as a receivable).

#### 2. UI / UX — MVP 3 Flows
- [x] **2.1 Flight Manifest, Cancellation & Airport Short-Receive UI (`ProxyPurchaseShipmentsPage.vue`)**
  - [x] Lock manifest `qty` editing once a flight leaves `draft` and display immutable `Manifested Qty`.
  - [x] Add **Cancel Flight** action on `draft` / pre-check-in `cargo_warehouse` flights with guard messaging if `cargo_received_qty > 0` or an active Cargo AP Bill exists.
  - [x] Add Airport Check-In / Short-Receive Split controls (`cargo_received_qty`, `returned_to_uk_qty`, `cargo_handoff_lost_qty`), requiring `claim_amount` when `cargo_handoff_lost_qty > 0` and validating sum `= qty` before moving to `in_flight`.
- [x] **2.2 BD Arrival Inspection & BD Warehouse Loss UI (`ProxyPurchaseShipmentsPage.vue`, `ProxyPurchaseArBillsPage.vue`, `PpOrderLineStageBreakdown.vue`)**
  - [x] Update BD Arrival receiving UI to capture `local_received_qty`, `local_damaged_qty`, and `flight_lost_qty` (with `claim_amount` prompt when damaged/lost `> 0`, enforcing sum `= cargo_received_qty` before closing).
  - [x] Add **Mark BD Warehouse Lost** (`local_lost_qty`) action on unpacked `bd_warehouse_qty`, guarding against packed or AR-billed items.
  - [x] Ensure AR `Avail` and `PpOrderLineStageBreakdown.vue` reflect `cargo_lost`, `local_damaged`, and `local_lost` and never allow AR billing of damaged/lost units.
- [x] **2.3 Cargo AP Claim Deductions & Debit Balance UI (`ProxyPurchaseEditApBillPage.vue`, `ProxyPurchaseShipmentsPage.vue`)**
  - [x] Display linked Cargo Claims on the flight and Cargo AP Bill, showing applied deduction vs. excess open Cargo Company debit balance.
  - [x] Surface and auto-apply available Cargo Company debit balance when creating/updating subsequent Cargo AP Bills.

#### 3. User Manual & Operating Guide (MVP 3)
- [x] **3.1 In-App User Manual — Step 6: Cargo Flights, Shipments & Cargo Bills (`ProxyPurchaseManualPage.vue`)**
  - [x] Document **UK Ready** flight eligibility, **Create shipment** → **Add item**, locking after **Draft** / **Cancel Flight**, Airport Check-In (`Cargo`, `Return UK`, `Handoff Lost`), BD Arrival (`BD Warehouse`, `BD Damaged`, `Flight Lost`), **Total weight** (`Save weight`), **Add cargo AP bill**, and **Cargo Claims** deductions in plain English.

#### 4. Verification (MVP 3)
- [ ] **3.1 Typecheck, Lint & Local Supabase Migration Check**
  - [ ] Run `vue-tsc` and ESLint on `web/src/modules/proxy_purchase/`.
  - [x] Apply incremental local migrations (`supabase migration up`, never resetting the local DB) and verify schema + RPCs.
- [x] **3.2 End-to-End MVP 3 Smoke Test**
  - [x] Verify: Flight cancel returns `uk_ready_qty` and blocks after check-in or active Cargo AP Bill (Case 20) → Immutable `manifested_qty` + airport short-receive split (`returned_to_uk_qty` vs. `cargo_handoff_lost_qty` + claim) (Cases 17, 18) → BD arrival `local_damaged_qty` & `flight_lost_qty` excluded from `local_received_qty` and AR `Avail` (Cases 19, 24, 34) → Cargo AP Claim Deduction caps bill at `0` and carries excess debit balance onto next Cargo AP Bill (Case 19) → BD warehouse `local_lost_qty` blocked on packed/AR-billed items (Case 25) → Order-line Per-Stage Breakdown sums to `needed_qty`.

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

#### 1. Backend Schema & RPCs (MVP 4)
- [x] **1.1 Staggered Packing & Non-Colliding Split Store AR Bills (Cases 23, 31)**
  - [x] Enforce partial packing conservation (`Σ packed_qty + local_lost_qty ≤ local_received_qty` and `ar_billable_qty = packed_qty − ar_billed_qty`), keeping remaining `bd_warehouse_qty` available for subsequent flights/bundles.
  - [x] Ensure `create_pp_ar_bill_from_lines` uses a client-nonce `idempotency_key` (never hashing `(line_ids, qty, profit, rate, fees)`) and links `bill_lines.source_id` → `pp_shipment_line.id` so split AR bills for the same order/line never collide or overwrite earlier bills.
  - [x] Ensure `existing_group_ar_bill_count` (`pp_ar_bill_group_key`) and `ar_billed_qty` exclude `status = 'voided'` so voiding a 1st AR bill restores `Avail` and 1st-bill store extras.
- [x] **1.2 Customer Bundle Rollovers (`money_kernel.bill_bundles` — Case 35)**
  - [x] Extend `money_kernel.bill_bundles.status` check constraint to allow `'rolled_over'` and update `rpc_add_bills_to_bundle` active-bundle guard to `bb2.status NOT IN ('voided', 'rolled_over')`.
  - [x] Add `rpc_rollover_bill_bundle` RPC: marks the source bundle `status = 'rolled_over'` (locking fully paid bills with `due_amount = 0` inside it), creates or targets the customer's next `open` bundle, and staples only unpaid or partially paid bills (`due_amount > 0`).
  - [x] Ensure bundle summaries (`rpc_get_bill_bundle` / `rpc_list_bill_bundles`) aggregate `due_amount` of active bills so partially paid rolled-over bills never double-count already-paid amounts.
- [x] **1.3 AR Bill Voiding & AR Credit Notes (`money_kernel` / `bills_pays` — Cases 25, 36)**
  - [x] Add/verify Store AR Bill voiding (`paid_amount = 0` only): sets `status = 'voided'`, unlinks the bill from any `open` bundle, restores `ar_billable_qty` (`Avail`), and restores 1st-bill store extras if it was the only active bill in the group.
  - [x] Block voiding on `paid` or partially paid AR bills (`paid_amount > 0`), requiring an **AR Credit Note** (`kind = 'credit_note'`, `parent_bill_id`) settled via `rpc_apply_document_settlement`.
  - [x] Ensure unpacking (`bill_bundle_shipment_lines`) stays blocked while `ar_billed_qty > packed_qty − unpack_qty` and unblocks once the AR bill is voided or credited (allowing subsequent `local_lost_qty` write-off).

#### 2. UI / UX — MVP 4 Flows
- [x] **2.1 Staggered Packing & Split AR Billing UI (`PpBundlePackingCard.vue`, `ProxyPurchaseArBillsPage.vue`, `ProxyPurchaseEditArBillPage.vue`)**
  - [x] Support partial packing from `bd_warehouse_qty` in `PpBundlePackingCard.vue` with live remaining `BD Warehouse` stock and unpack guard messaging when `ar_billed_qty > packed_qty − unpack_qty`.
  - [x] Generate a fresh client-nonce `idempotency_key` per submit in `ProxyPurchaseArBillsPage.vue` / `ppBillsRepository.ts` so creating a 2nd split Store AR Bill with identical parameters creates a distinct bill.
- [x] **2.2 Customer Bundle Rollover UI (`PpBillBundlePanel.vue`)**
  - [x] Add **Roll Over Unpaid Bills** action on bundles with `due_amount > 0`, previewing which paid bills stay locked in the `rolled_over` bundle vs. which `due_amount > 0` bills move into the new `open` bundle.
  - [x] Display the `'rolled_over'` status badge and show per-bill and bundle `Total`, `Paid`, and `Due` without double-counting prior payments.
- [x] **2.3 AR Bill Voiding & AR Credit Note UI (`ProxyPurchaseEditArBillPage.vue`, `ProxyPurchaseArBillsPage.vue`)**
  - [x] Add **Void AR Bill** action on unpaid Store AR Bills (`paid_amount = 0`), disabling/tooltip-guarding **Void** when `paid_amount > 0` and directing staff to **Issue AR Credit Note**.
  - [x] Add **Issue AR Credit Note** flow on `issued`/`partial`/`paid` Store AR Bills and display linked AR Credit Notes on the bill and bundle views.
- [x] **2.4 Dedicated Inline Excel-Style Cells for Quantities, Order # & Tracking (`PpAppOrderLineList.vue`, `PpAppOrderLineRow.vue`, `ProxyPurchaseManualPage.vue`)**
  - [x] Replace the read-only combined `Quantity` cell with dedicated inline `excel-cell-input` columns for **Need** (`needed_qty`), **Cart** (`cart_qty`), and **Ordered** (`placed_qty`) alongside a dedicated **Stages** (`PpOrderLineStageBreakdown.vue`) column, saving on blur / Enter.
  - [x] Keep **Order #** (`origin_order_number`) and **Tracking** (`tracking_ids` / `tracking_urls`) as dedicated inline Excel-style cells and update `ProxyPurchaseManualPage.vue` Quick-Reference docs accordingly.

#### 3. User Manual & Operating Guide (MVP 4)
- [ ] **3.1 In-App User Manual — Split Orders, Staggered AR, Bundle Rollovers & AR Corrections (`ProxyPurchaseManualPage.vue`, `proxyPurchaseManualCopy.ts`)**
  - [ ] Document **Split Orders / Batches** (splitting 1 requested line across multiple Suppliers, Store Order #s, or currencies), partial packing from BD Warehouse, split Store AR Bills across flights, **Customer Bundle Rollovers** (locking fully paid bills & rolling over unpaid/partially paid balances), voiding unpaid AR bills, and issuing **AR Credit Notes** in plain English (zero database jargon), and translate the new content to **Bangla (`bn`)** in `proxyPurchaseManualCopy.ts`.
- [ ] **3.2 Rewrite Order Lines Quick Reference in Plain English & Same Box UI (`ProxyPurchaseManualPage.vue`, `proxyPurchaseManualCopy.ts`)**
  - [ ] Rewrite **Chapter 9 (`9. Order Lines Quick Reference`)** — stage badges, inline Excel-style edits, Edit drawer, and unplaced/post-checkout cancellations — in the same 15-year-old-friendly plain English and flat grey/colored box UI (removing remaining database/code terms like `needed_qty`, `placed_qty`, `draft`, `web_purchase_price`), and update its **Bangla (`bn`)** translation in `proxyPurchaseManualCopy.ts`.

#### 4. Verification (MVP 4)
- [ ] **4.1 Typecheck, Lint & Local Supabase Migration Check**
  - [ ] Run `vue-tsc` and ESLint on `web/src/modules/proxy_purchase/`.
  - [x] Apply incremental local migrations (`supabase migration up`, never resetting the local DB) and verify schema + RPCs.
- [x] **4.2 End-to-End MVP 4 Smoke Test**
  - [x] Verify: Partial packing preserves remaining `bd_warehouse_qty` (Case 23) → Two identical-parameter split Store AR Bills from Flight 1 & Flight 2 create two distinct bills without collision (Case 31) → Bundle rollover locks fully paid bill in `rolled_over` bundle and carries only `due_amount > 0` bills to new bundle without double-counting (Case 35) → Unpaid AR bill void restores `Avail` + 1st-bill store extras + unlinks from `open` bundle, while paid/partial AR bill blocks void and settles via AR Credit Note (Case 36) → Unpack + BD warehouse `local_lost_qty` succeeds after AR void/credit (Case 25).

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

#### 1. Backend Schema & RPCs (MVP 5)
- [ ] **1.1 Supplier Profit-Share Config (`pp_people_group`)**
  - [ ] Add `profit_share_pct` (`numeric(5,2)`, default `50.00`, check `0..100`) to `public.pp_people_group` for `type = 'supplier'`.
  - [ ] Update `list_pp_people_groups`, `create_pp_people_group`, and add/update supplier config RPCs to read and edit `profit_share_pct`.
- [ ] **1.2 Order Closure Detection & Whole-Profit Pool Calculation (Case 39)**
  - [ ] Add RPC/query to detect closed store orders grouped by `(pp_supplier_group_id, store_host, origin_order_number)` where every `placed_qty` unit is accounted for (`ar_billed_qty` + refunded/written-off units).
  - [ ] Compute `Order Profit (BDT)` = `(Store AR Items BDT − Actual Store AP Items Cost in BDT) + (Store AR Store Fees BDT − Actual Store AP Store Fees in BDT)`, converting AP costs/fees at the Store AR Bill's `exchange_rate` (or configured settlement rate) and excluding refunded/lost units.
  - [ ] Compute `Supplier Profit-Share (BDT)` = `max(0, Order Profit BDT) × profit_share_pct` (generating no bill when `Order Profit ≤ 0`).
- [ ] **1.3 Supplier Profit-Share AP Bill (`BDT`) Generation & AR Void/Credit Offset**
  - [ ] Add RPC to generate a `BDT` **Supplier Profit-Share AP Bill** payable to `pp_supplier_group_id` with idempotency protection so a closed store order cannot be double-settled.
  - [ ] Link Store AR Bills / store order keys to the generated Profit-Share AP Bill so voiding or issuing an **AR Credit Note** on a linked Store AR Bill voids an unpaid Profit-Share AP Bill or creates an offsetting **AP Vendor Credit Note** (`kind = 'credit_note'`).

#### 2. UI / UX — MVP 5 Flows
- [ ] **2.1 Supplier Profit-Share % Config (`ProxyPeopleGroupsPanel.vue`, `PpPeopleGroupDrawer.vue`)**
  - [ ] Display and allow editing `profit_share_pct` (default `50%`) on UK Supplier records in `ProxyPeopleGroupsPanel.vue` / `PpPeopleGroupDrawer.vue`.
- [ ] **2.2 Closed Orders & Profit-Share Settlement UI (`ProxyPurchaseBillsPanel.vue`, `ProxyPurchaseBillingReportPanel.vue`, `ProxyPurchaseEditApBillPage.vue`)**
  - [ ] Show closed store orders eligible for profit-share settlement with breakdown of `Store AR BDT`, `Actual Store AP BDT`, `Order Profit (BDT)`, `profit_share_pct`, and `Supplier Profit-Share (BDT)` (and indicate `No Payout` when `Order Profit ≤ 0`).
  - [ ] Add action to generate the `BDT` **Supplier Profit-Share AP Bill**, view it in `ProxyPurchaseBillsPanel.vue` / `ProxyPurchaseEditApBillPage.vue`, and surface linked AP Vendor Credit Note offsets if a Store AR Bill is later voided or credited.

#### 3. User Manual & Operating Guide (MVP 5)
- [ ] **3.1 In-App User Manual — Supplier Profit-Share Settlement (`ProxyPurchaseManualPage.vue`, `proxyPurchaseManualCopy.ts`)**
  - [ ] Document in plain English (zero database jargon) how closed store orders are detected, how the `BDT` profit pool and Supplier profit-share percentage work, how Supplier Profit-Share AP Bills (`BDT`) are created, and what happens if a linked Store AR Bill is voided or credited, and translate the new section to **Bangla (`bn`)** in `proxyPurchaseManualCopy.ts`.

#### 4. Verification (MVP 5)
- [ ] **4.1 Typecheck, Lint & Local Supabase Migration Check**
  - [ ] Run `vue-tsc` and ESLint on `web/src/modules/proxy_purchase/`.
  - [ ] Apply incremental local migrations (`supabase migration up`, never resetting the local DB) and verify schema + RPCs.
- [ ] **4.2 End-to-End MVP 5 Smoke Test**
  - [ ] Verify: Store order closes only when all `placed_qty` units are AR-billed, refunded, or written off → `Order Profit (BDT)` includes item markup + store fee surplus and excludes lost/refunded units → `Supplier Profit-Share AP Bill (BDT)` uses supplier `profit_share_pct` (`50%` / `40%`) and skips when `Order Profit ≤ 0` → Voiding/crediting a linked Store AR Bill voids or offsets the Profit-Share AP Bill (Case 39).
