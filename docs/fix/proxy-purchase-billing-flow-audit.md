# Proxy Purchase Full-Flow & Billing Audit Report

**Audit Date:** 2026-12-10  
**Environment:** Local Docker (`supabase_db_brandwala-wholesale-quasar`, `tenant_id = 15` / `BW`)  
**Scope:** End-to-end business & accounting review of `pp_*` operational tables, `money_kernel` bills/bundles, and `supabase/schemas/proxy_purchase/` RPCs.

---

## 1. Ledger & Operational Snapshot

All proxy purchase records in the local database belong to `tenant_id = 15` (`BW`, `profile_id = 73`), with:
- **Customer:** `Akash` (`pp_people_group.id = 1`, `profile_id = 579`, `profit_rate = 8`)
- **Supplier:** `David S` (`pp_people_group.id = 2`, `profile_id = 580`)
- **Cargo Partner:** `CW` (`pp_people_group.id = 3`, `profile_id = 581`)

### Bills Summary (`money_kernel.bills`)

| Bill ID | Invoice No | Kind | Status | Currency | Total | Paid | Due | Notes / Key Metadata |
|---:|---|---|---|---|---:|---:|---:|---|
| `1` | `AP-PC-20261209-00001` | `proxy_purchase_cargo` | `draft` | GBP | £25.00 | £0.00 | £25.00 | `PPS-261209-0001` (`12.000 kg`) |
| `2` | `AP-PC-20261209-00002` | `proxy_purchase_cargo` | `draft` | GBP | £46.00 | £0.00 | £46.00 | `PPS-261209-0002` (`25.000 kg`) |
| `3` | `AR-PP-20261209-00001` | `proxy_purchase_ar` | `issued` | BDT | ৳7,365.00 | ৳0.00 | ৳7,365.00 | `adidas.co.uk` / `AUK9CR63549`, `profit_pct: 5`, `rate: 167`, `delivered` |
| `4` | `AR-PP-20261209-00002` | `proxy_purchase_ar` | `issued` | BDT | ৳4,042.00 | ৳0.00 | ৳4,042.00 | `marksandspencer.com` / `301-0068097-7192732`, `profit_pct: 5`, `rate: 166`, `delivered` |
| `5` | `AP-PP-20261209-00001` | `proxy_purchase_ap` | `draft` | GBP | £42.00 | £0.00 | £42.00 | `adidas.co.uk` / `AUK9CR63549` (2 lines) |
| `6` | `AP-PP-20261209-00002` | `proxy_purchase_ap` | `draft` | GBP | £213.40 | £0.00 | £213.40 | `smiggle.co.uk` / `91194302` (21 lines) |
| `5200` | `AR-PC-20261210-00001` | `proxy_purchase_ar_cargo` | `draft` | BDT | ৳11,122.00 | ৳0.00 | ৳11,122.00 | `10 kg` @ `£6.70/kg × 166`, linked to `BND-000001` |

### Operational Volume
- **Purchase Requests:** 8 (`PPR-261202-0001` .. `PPR-261204-0003`, all `requested`)
- **Order Lines:** 44 (1 `requested`, 40 `processing`, 3 `done`)
- **Purchase Batches:** 43 across 11 origin orders
- **Origin Parcels:** 43 (25 `received`, 18 `pending`)
- **Shipments:** 2 (`PPS-261209-0001`, `PPS-261209-0002`, both `local_warehouse`)
- **AR Bundles & Boxes:** 1 bundle (`BND-000001`, `open`), 1 box (`box_no = 1`, `10.000 kg`, 3 lines)
- **Settlements & Claims:** 0 rows in `money_kernel.bill_settlements`, 0 in `pp_cargo_claims`, 0 in `pp_uk_complaints`

---

## 2. Critical Financial & Data Integrity Issues

### Issue 1: 20 Order Lines Have Dangling `bill_id` References (Missing Store AP Bills)
- **Severity:** Critical
- **Observed Data:**
  - Out of 43 placed `pp_order_lines`, **20 lines** across **9 origin orders** (`FETE37`, `301-0068097-7192732`, `806545888`, `93414935610`, `7N7M 2LSW`, `GB57437`, `123123`, `UK18066`, `UK306988458`) reference `bill_id` values (`8, 10, 12, 13, 14, 17, 18, 19, 20`) that **do not exist** in `money_kernel.bills`.
  - Only Bills `5` and `6` exist in `money_kernel.bills`.
- **Root Cause:**
  1. `pp_order_lines.bill_id` in `supabase/schemas/proxy_purchase/02_tables.sql` has no foreign key constraint to `money_kernel.bills(id)`.
  2. `delete_pp_ap_bill_draft` in `supabase/schemas/proxy_purchase/03_rpcs.sql` deletes from `pp_report_ap_bill_snapshot`, `money_kernel.bill_lines`, and `money_kernel.bills`, but **does not clear `pp_order_lines.bill_id = NULL`**.
- **Business Impact:** 9 of 11 supplier orders have no AP liability recorded in the ledger, breaking supplier payables and AP-to-AR cost reconciliation.

### Issue 2: Duplicate Store AP Billing Vulnerability (`_pp_order_line_billed_qty`)
- **Severity:** Critical
- **Observed Data:**
  - Order Lines `1`, `2` (already on Bill `5`) and `6..26` (already on Bill `6`) still return their full `placed_qty` when calling `public._pp_order_line_ap_billable_qty(15, id)`.
- **Root Cause:**
  - `create_pp_ap_bill_from_lines` creates `money_kernel.bill_lines` with `source_entity = 'public.pp_purchase_batches'` and `source_id = <batch_id>`.
  - However, `_pp_order_line_billed_qty` in `supabase/schemas/proxy_purchase/03_rpcs.sql` only sums `bill_lines` where `source_entity = 'public.pp_order_lines'` (or `public.pp_shipment_line` for `proxy_purchase_ar`). It **never checks `public.pp_purchase_batches` for `proxy_purchase_ap`**.
- **Business Impact:** Staff can create duplicate `proxy_purchase_ap` bills for already-billed purchase batches.

### Issue 3: Goods Delivered Without Payment, Without Cargo AR Issuance, and Without Supplier AP
- **Severity:** Critical
- **Observed Data:**
  - `AR-PP-20261209-00001` (Bill `3`, ৳7,365.00, lines 1 & 2) and `AR-PP-20261209-00002` (Bill `4`, ৳4,042.00, line 5) both have `meta.fulfillment_status = 'delivered'` and their `pp_order_lines` are `status = 'done'`, `placement_status = 'delivered'`.
  - **৳0.00 has been paid** on any bill (`paid_amount = 0` across all 7 bills; `0` rows in `bill_settlements`). Total uncollected AR for Akash is **৳22,529.00** (৳11,407.00 items + ৳11,122.00 cargo).
  - Bill `5200` (`AR-PC-20261210-00001`, ৳11,122.00) is still **`draft`**, and `BND-000001` is still **`open`**, even though all 3 items in Box 1 have already been delivered.
  - Bill `4` (`AR-PP-20261209-00002`, M&S `line_id = 5`) was billed and delivered **without an existing Store AP bill** (`bill_id = 13` missing) and with `"ap_bill_allocations": []` on its £3.99 store shipping fee.
  - All 3 rows in `pp_bundle_box_lines` (`order_line_id = 1, 2, 5`) still have `delivered_qty = 0`.
- **Root Cause:**
  - `mark_pp_ar_bill_delivered` in `supabase/schemas/proxy_purchase/03_rpcs.sql` only blocks `draft` and `voided` bills. It does not check settlement/payment status, does not check bundle AR Cargo status, and does not update `pp_bundle_box_lines.delivered_qty`.
- **Business Impact:** Revenue leakage / uncollected credit exposure after physical handover, plus desynchronized box-level delivery records.

---

## 3. Full-Flow Business & Operational Gaps

### Issue 4: Cargo Weight & Cost Disconnect (AP vs. Bundle vs. AR Cargo)
- **Severity:** High
- **Observed Data:**
  - **Cargo AP:** Shipment 1 (`12.000 kg`, £25.00, `draft`) + Shipment 2 (`25.000 kg`, £46.00, `draft`) = **37.000 kg** / **£71.00**.
  - **Bundle & Box:** `BND-000001.meta.weight_kg` = **40.000 kg**, while `pp_bundle_boxes` (`box_no = 1`) = **10.000 kg**.
  - **AR Cargo:** Bill `5200` (`AR-PC-20261210-00001`, `draft`) bills **10 kg** @ £6.70/kg × 166 = **৳11,122.00** (note also `invoice_no` date `20261210` vs. `invoice_date` `2026-12-09`).
- **Root Cause:** `create_pp_ar_cargo_bill` accepts `p_weight_kg` as a free-form caller parameter without validating or reconciling against `pp_bundle_boxes.weight_kg`, `bill_bundles.meta.weight_kg`, or `pp_shipment.total_weight_kg`.
- **Business Impact:** Risk of under-charging customers for freight weight and losing visibility into freight margin.

### Issue 5: Profit Rate, Fee Markup, FX Rate, & Cost-Basis Inconsistencies
- **Severity:** High
- **Observed Data:**
  - **Profit Rate Mismatch:** `pp_people_group` specifies `profit_rate = 8` (8%) for `Akash`, but both AR bills (`Bill 3` and `Bill 4`) were created with `profit_pct = 5` (5%).
  - **Inconsistent Fee Markup:** `apply_profit_on_fees` is `false` on Bill `3` and `true` on Bill `4` (applying 5% profit to the £3.99 M&S shipping fee).
  - **Same-Day FX Drift:** `books_exchange_rate` shifted from `167` (Bill `3`, 07:20 UTC) to `166` (Bill `4`, 07:48 UTC and Bill `5200`, 18:04 UTC) on the same day for the same customer.
  - **BDT Rounding Drift:** Rounding `line_total` to whole BDT creates `quantity × unit_price ≠ line_total` variance on Bill `3` (`7364.70` vs `7365.00`) and Bill `4` (`4042.017` vs `4042.00`).
- **Root Cause:**
  - `create_pp_ar_bill_from_lines` accepts `p_profit_pct` directly from the caller instead of defaulting/enforcing `pp_people_group.profit_rate`.
  - `create_pp_ar_bill_from_lines` also reads `v_line.unit_price` (quoted order line price) rather than `pp_purchase_batches.web_purchase_price` (actual checkout cost). While both match across the current 43 batches, any future checkout price variance will distort AR billing and margin.

### Issue 6: Store Extras Missing on AP Batches
- **Severity:** Medium
- **Observed Data:**
  - All 43 rows in `pp_purchase_batches` have `store_delivery_charge = 0`, `store_tax_amount = 0`, `store_other_fee = 0`.
  - Yet Bill `4` (`AR-PP-20261209-00002`, M&S `301-0068097-7192732`) billed the customer **£3.99** (`৳695.00`) for `Store shipping fee` with `"ap_bill_allocations": []`.
- **Business Impact:** `get_pp_ar_ap_extras_summary` and `pp_report_ap_bill_snapshot` cannot reconcile extras collected from customers against extras paid to stores.

### Issue 7: Stuck Order Line Status (`order_line_id = 4`)
- **Severity:** Medium
- **Observed Data:**
  - `pp_order_lines.id = 4` (`Metallic leather sandals`, £35.99) has `pp_origin_parcels.status = 'received'` (`id = 39`) and `pp_shipment_line` (`shipment_id = 1`, status `local_warehouse`) with `local_received_qty = 1`, yet `pp_order_lines.placement_status` remains **`order_placed`** (and `status = 'processing'`).
- **Business Impact:** Operational stage filters show the item as still awaiting arrival even though it is physically in Bangladesh (`_pp_order_line_ar_billable_qty(15, 4)` returns `1`).

### Issue 8: Damaged Goods With No Claim or Credit Resolution (`order_line_id = 26`)
- **Severity:** Medium
- **Observed Data:**
  - `pp_shipment_line.id = 5` (Shipment `2`, `order_line_id = 26`, `Aspire 4 In 1 Containers`) has `qty = 3`, `cargo_received_qty = 3`, `local_received_qty = 2`, **`local_damaged_qty = 1`**.
  - `pp_cargo_claims` has **0 rows** and `pp_uk_complaints` has **0 rows**.
- **Business Impact:** Damaged inventory is recorded on the shipment line without an active cargo claim, supplier complaint, or financial write-off/refund.

### Issue 9: Minor Data Hygiene & Reporting Gaps
- **Parcel `allocated_qty = 0`:** `pp_origin_parcels` IDs `1` and `3` (`order_line_id = 1, 2`) have `status = 'received'` and are already delivered, but `allocated_qty = 0` (all other parcels have `allocated_qty = placed_qty`).
- **Inconsistent AR Line Lineage:** Bill `3` sets `bill_lines.source_entity = 'public.pp_shipment_line'`, while Bill `4` sets `source_entity = 'public.pp_order_lines'` with no `pp_shipment_line_id` in metadata.
- **Empty Reporting Snapshots:** `pp_report_snapshot_meta`, `pp_report_ap_bill_snapshot`, and `pp_report_customer_snapshot` all have **0 rows**.
- **Incomplete Counterparty Profiles:** `profiles` `579` (`Akash`), `580` (`David S`), and `581` (`CW`) have `NULL` email and phone; `David S` and `CW` also carry `profit_rate = 8` in `pp_people_group`.

---

## 4. Recommended Action Plan

1. **Fix AP Bill Deletion & Double-Billing Guard (Critical)**
   - Update `delete_pp_ap_bill_draft` to clear `pp_order_lines.bill_id = NULL` (and add a FK or cleanup trigger).
   - Update `_pp_order_line_billed_qty` to include `bl.source_entity = 'public.pp_purchase_batches'` when `p_kind = 'proxy_purchase_ap'`.
   - Clean up the 20 dangling `pp_order_lines.bill_id` values in local DB and recreate/link the missing Store AP bills.
2. **Enforce Delivery, Box Sync, & Settlement Gates (High)**
   - Update `mark_pp_ar_bill_delivered` to sync `pp_bundle_box_lines.delivered_qty`.
   - Add a policy guard (or explicit override) before allowing delivery when AR bills are unpaid or the bundle's `proxy_purchase_ar_cargo` bill is still `draft`.
3. **Standardize Pricing, FX, & Cargo Weight Reconciliation (Medium)**
   - Default `p_profit_pct` from `pp_people_group.profit_rate` and source AR unit price from `pp_purchase_batches.web_purchase_price` (with fallback to `pp_order_lines.unit_price`).
   - Reconcile `create_pp_ar_cargo_bill` weight against `pp_bundle_boxes.weight_kg` and `pp_shipment.total_weight_kg`.
4. **Local Data Cleanup (Low)**
   - Recompute placement status for `order_line_id = 4` (`local_warehouse`).
   - Record the £3.99 M&S shipping charge on its AP batch/bill so `ap_bill_allocations` reconciles.
   - Log a `pp_cargo_claims` entry (or write-off) for the 1 damaged unit on `order_line_id = 26`.
   - Issue/settle the draft AP, Cargo AP, and AR Cargo bills and run `refresh_pp_billing_snapshots(15)`.
