# Proxy Purchasing & Customer Request Fulfillment — Gap & Bug Audit (Temp)

**Date:** 2026-12-11  
**Milestone:** M-11 (`Proxy Purchasing & Customer Request Fulfillment` — `.commons/modules/mod-42`, `mod-43`, `mod-66`, `mod-67`, `mod-68`)  
**Sources Audited:**
- **Docs & Specs:** `docs/features/proxy_purchase/spec.md`, `docs/features/proxy_purchase/mvp.md`, `docs/fix/proxy-purchase-billing-flow-audit.md`, `.commons/milestones/m-11-proxy-purchasing-customer-request-fulfillment.json`, `.commons/modules/mod-{42,43,66,67,68}*.json`
- **Backend SQL:** `supabase/schemas/proxy_purchase/{02_tables.sql,03_rpcs.sql,04_rls.sql}`, `supabase/migrations/20261210*`–`20261211*` (plus referenced `20261130*`–`20261209*` migrations)
- **Frontend UI:** `web/src/modules/proxy_purchase/` (pages, components, composables, repositories, utils, guards, routes)

---

## 1. Executive Summary

Recent migrations (`20261210002000`–`20261211132000`) addressed several acute issues from the 2026-12-10 audit (`docs/fix/proxy-purchase-billing-flow-audit.md`), including clearing dangling `pp_order_lines.bill_id` on draft AP deletion, defaulting `p_profit_pct` from `pp_people_group.profit_rate` on `create_pp_ar_bill_from_lines`, auto-drafting Store AP bills on batch placement, adding placement sync triggers, and adding customer request progress summaries.

However, a full-stack audit of the current codebase reveals **critical unresolved and newly uncovered bugs**:
1. **Broken Staff Item Creation & Excel Import (`PGRST202`)**: `addLineForStaff` sends `p_tracking_ids: []` to `add_pp_order_line_staff`, which no longer accepts that parameter.
2. **Broken Customer & Supplier Portal Flows (`42501` & Margin Leak)**: Customer Portal's `"Bundles & Bills"` tab and Supplier Portal's `"UK Receiving"` tab call staff-only RPCs (`has_active_tenant_membership`), failing for real portal accounts; `bulk_place_pp_order_lines_supplier` also rejects external suppliers; Supplier Portal rows display customer `unit_price` and internal bill/customer IDs.
3. **Severe Schema Drift & Runtime SQL Crash**: `03_rpcs.sql` (`create_pp_ap_bill_from_lines`) references a non-existent `p_bill_id` parameter; `02_tables.sql` and `03_rpcs.sql` are missing multiple MVP 2/3 tables, columns, and RPCs that live in `supabase/migrations/`.
4. **Security & RLS Exposure**: Blanket `GRANT ALL ... TO anon` on tables/functions, unauthenticated `SECURITY DEFINER` helpers/report RPCs, `FOR ALL` RLS policies allowing read-only `viewer`s to mutate parcels/complaints/claims, and missing cross-tenant URL validation in `createProxyAccessGuard`.
5. **Financial, AP/AR, Cargo & Quantity Conservation Bugs**: Unbounded AP `p_quantities`, multi-batch `bill_id` overwrites, wrong `'void'` vs `'voided'` checks, AR billing still reading `unit_price` instead of `web_purchase_price`, AR over-billing returned/lost qty in `local_warehouse`, stubbed AP vendor credit notes, Cargo claim deductions corrupting `money_kernel.bills`, and missing report snapshot stale triggers.

---

## 2. Status of Previously Reported Gaps

### A. From `docs/fix/proxy-purchase-billing-flow-audit.md` (2026-12-10)

| # | Reported Issue | Current Status | Notes / Remaining Gap |
| :--- | :--- | :--- | :--- |
| 1 | Dangling `pp_order_lines.bill_id` on `delete_pp_ap_bill_draft` | **Partially Fixed** | `20261210002000` clears `bill_id` on draft delete, **but** `pp_order_lines.bill_id` still has no FK constraint, `void_pp_store_ap_bill` (`20261209231000`) does not clear `bill_id`, and multi-batch orders overwrite scalar `bill_id`. |
| 2 | Duplicate Store AP billing (`_pp_order_line_billed_qty`) | **Partially Fixed** | `20261210004000` adds `public.pp_purchase_batches`, **but** misses unqualified `'pp_purchase_batches'`, ignores soft-deleted batches, has no AP credit-note deduction, and `create_pp_ap_bill_from_lines` / `update_pp_ap_bill_draft` still do not cap `p_quantities` against billable qty. |
| 3 | Goods delivered without payment / Cargo AR / `delivered_qty` sync | **Partially Fixed** | `20261210002000` updates `pp_bundle_box_lines.delivered_qty`, **but** introduces a multi-box over-delivery bug and double-addition when `v_repair_lines = true`; settlement/Cargo AR gate is still absent. |
| 4 | Cargo weight & cost disconnect (AP vs Bundle vs AR Cargo) | **Open** | `create_pp_ar_cargo_bill` still accepts arbitrary `p_weight_kg` with no validation against `pp_bundle_boxes.weight_kg` or `pp_shipment.total_weight_kg`, and has no idempotency/duplicate guard. |
| 5 | Profit rate, fee markup, FX & cost-basis (`unit_price` vs `web_purchase_price`) | **Partially Fixed** | `20261210003000` defaults `p_profit_pct` in `create_pp_ar_bill_from_lines` when `NULL`, **but** `update_pp_ar_bill_draft` does not; AR still reads `unit_price` instead of `web_purchase_price`; 4dp vs 0dp rounding divergence remains. |
| 6 | Store extras missing on AP batches | **Open** | `pp_purchase_batches` still lacks fee reconciliation enforcement; `_pp_ap_bills_extras_summary` still filters `source_entity = 'public.pp_order_lines'` and misses all batch-sourced AP bills. |
| 7 | Stuck `placement_status` (`order_line_id = 4`) | **Partially Fixed** | `20261210105000` adds sync triggers + `pp_recompute_order_line_placement`, **but** omits `cancelled_qty`, `returned_to_uk_qty`, `cargo_handoff_lost_qty`, `flight_lost_qty`, and `local_lost_qty`, causing premature or stuck transitions. |
| 8 | Damaged goods with no claim/credit resolution | **Open** | No automatic or enforced link between `local_damaged_qty` and `pp_cargo_claims` / `pp_uk_complaints`. |
| 9 | Data hygiene, mixed AR `source_entity`, empty snapshots | **Open** | `create_pp_ar_bill_from_lines` still mixes `'public.pp_shipment_line'` and `'public.pp_order_lines'`; `update_pp_ar_bill_draft` drops shipment-line linkage. |

### B. From `docs/features/proxy_purchase/mvp.md`, `spec.md` & `.commons` (M-11)

- **`mvp.md` & `spec.md`:** MVP 1–4 checkboxes are mostly marked done, yet `ProxyPurchaseCreateApBillPage.vue` / `ProxyPurchaseEditApBillPage.vue` duplicate AP routes/pages still exist, `'GBP'` fallbacks remain, MVP 5 (Supplier Profit-Share) is unstarted, and `02_tables.sql` / `03_rpcs.sql` were not kept in sync with migrations.
- **`.commons` Open Feature/Bug Tasks (`mod-42`, `mod-43`, `mod-66`, `mod-67`, `mod-68`):**
  - **Mod-42:** Portal AR bill print preview (`#27`); search, status filters & cursor pagination on Customer Dashboard (`#28`).
  - **Mod-43:** Cursor pagination on Store AP & Customer AR lists (`#35`); Customer Group finance profile guardrail (`#36`).
  - **Mod-66:** Cursor pagination on internal & supplier order-line queues (`#31`); placement edit/cancel lock verification when AP bill is issued (`#34`).
  - **Mod-67:** Search, status filter & cursor pagination on Shipments list (`#39`).
  - **Mod-68:** Snapshot stale triggers on order lines/shipments/group rates (`#42`); auto-refresh stale snapshots for portals (`#43`); lock down snapshot refresh/stale-marking permissions (`#44`).

---

## 3. Newly Discovered & Confirmed Bugs

### Critical (P0 — Broken Flows, Security & Data Corruption)

#### 3.1 `add_pp_order_line_staff` Signature Mismatch (`PGRST202`) Breaks Staff "Add item" & "Import Excel"
- **Where:** `web/src/modules/proxy_purchase/repositories/ppPurchaseRequestRepository.ts:599-617` (`addLineForStaff`), `web/src/modules/proxy_purchase/utils/ppStaffOrderLineUpdate.ts:36-68` (`buildPpStaffOrderLineWrite`), `web/src/modules/proxy_purchase/components/PpAppEditOrderLineDialog.vue:735-748`, `web/src/modules/proxy_purchase/utils/ppOrderLineExcel.ts:394`, vs `supabase/migrations/20261207150100_pp_drop_line_uk_qty_rpcs.sql:545-565`.
- **Bug:** `20261207150100` recreated `add_pp_order_line_staff` with 15 parameters (removing `p_tracking_id`, `p_tracking_ids`, and `p_currency_code`). `buildPpStaffOrderLineWrite` always populates `tracking_ids: []`, and `addLineForStaff` sends `p_tracking_ids: payload.tracking_ids ?? undefined` (`[]`), causing PostgREST `PGRST202` on every staff `"Add item"` and `"Import Excel"` submit. `currency_code` on `PpStaffOrderLineWritePayload` is also silently dropped.

#### 3.2 Portal RPC Auth Rejections (`42501`) & Cross-Customer / Margin Leaks
- **Customer Portal `"Bundles & Bills"` (`ProxyDashboardPage.vue:501-511`):** Calls `ppBillsRepository.listArBills(tid, null, null, 'all')`. `list_pp_ar_bills` (`20261201140000:716,803-805`) requires `has_active_tenant_membership(p_tenant_id)` (`public.memberships`, not `pp_people_group_member`), failing with `42501` for proxy customers and returning **all customers' AR bills (including drafts)** for dual-role users.
- **Supplier Portal `"UK Receiving"` (`PpOriginParcelsPanel.vue:479-533,693-723`):** Calls `list_pp_people_groups`, `list_pp_origin_parcels`, `list_pp_uk_complaints`, `receive_pp_origin_parcel`, `flag_pp_uk_complaint`, and `update_pp_uk_complaint_return`. All require `has_active_tenant_membership` (`42501` for real suppliers) and omit supplier group scoping when `supplierGroupId` is `null`.
- **Supplier Bulk Placement (`03_rpcs.sql:3695-3737`, `bulk_place_pp_order_lines_supplier`):** Checks `has_active_tenant_membership(p_tenant_id)` at L3715 before `_pp_resolve_proxy_supplier_member`, blocking all external supplier portal users.
- **Supplier Margin & Internal ID Leak (`PpSupplierOrderLineRow.vue:174-179`, `list_pp_order_lines_for_supplier`, `_pp_order_line_to_json`):** Serializes and renders customer-facing `unit_price` (`custPriceLabel`), `customer_group_name`, `bill_id`, and `ar_bill_id` to UK suppliers.

#### 3.3 Severe Schema Drift & Runtime Crash in `supabase/schemas/proxy_purchase/`
- **`create_pp_ap_bill_from_lines` (`03_rpcs.sql:4430-4440,4545-4548`):** Signature has no `p_bill_id` parameter, yet L4547 calls `_pp_order_line_ap_billable_qty_for_update(p_tenant_id, v_line.id, p_bill_id)` (introduced by manual copy of `20261210002000` patch), causing runtime error `column "p_bill_id" does not exist` whenever `p_quantities` omits a line.
- **Missing definitions in `02_tables.sql` & `03_rpcs.sql`:** `02_tables.sql` omits `cancelled_qty`, `tracking_id`, `tracking_ids` on `pp_order_lines`, `purchase_batch_id` + MVP 3 split/loss columns on `pp_shipment_line`, and `CREATE TABLE` for `pp_purchase_batches`, `pp_origin_parcels`, `pp_origin_parcel_items`, `pp_uk_complaints`, and `pp_cargo_claims`. `03_rpcs.sql` reverts `set_pp_shipment_line_receive` to the 6-arg version and omits 15+ migration-only RPCs (`upsert_pp_order_line_purchase_batch`, `receive_pp_origin_parcel`, `resolve_pp_uk_complaint`, `void_pp_store_ap_bill`, `cancel_pp_shipment`, `record_pp_bd_warehouse_loss`, `create_pp_cargo_claim`, `apply_pp_cargo_claim_deduction`, etc.).

#### 3.4 Auth, RLS, Privilege Escalation & Cross-Tenant Guard Gaps
- **Blanket `GRANT ALL ... TO "anon"` (`04_rls.sql:29-167`, `02_tables.sql:504-505`):** Tables, sequences, and most RPCs are granted to `anon`.
- **Unauthenticated `SECURITY DEFINER` RPCs:**
  - `_pp_mark_report_snapshot_stale(p_tenant_id)` (`03_rpcs.sql:6979-6988`, `04_rls.sql:153`) — any `anon` or cross-tenant caller can mark any tenant's report stale.
  - `_pp_order_line_purchase_batches_json` (`03_rpcs.sql:2262-2348`), `_pp_bundle_billed_items_agg` (`03_rpcs.sql:8853-8892`), `_pp_ap_bills_extras_summary` (`03_rpcs.sql:4281-4360`, missing `REVOKE ALL FROM PUBLIC`) — leak purchase prices, tracking numbers, fees, and billed quantities across tenants.
  - `pp_recompute_order_line_placement` (`03_rpcs.sql:502-616`, `20261209150000:256`) — mutates line `placement_status`/`status` across tenants.
- **Overly Permissive RLS & Missing Role Checks:**
  - `pp_origin_parcels`, `pp_origin_parcel_items`, `pp_uk_complaints`, and `pp_cargo_claims` have `FOR ALL`/`INSERT`/`UPDATE` policies gated only by `has_active_tenant_membership(tenant_id)`, allowing read-only `viewer`s to bypass RPCs via PostgREST.
  - Mutating financial/ops RPCs (`create_pp_people_group_member` — privilege escalation to portal `admin`, `update_pp_order_line_staff`, `save_pp_bundle_box_lines`, `handover_pp_bundle_box`, `cancel_pp_order_line_unplaced_qty`, `resolve_pp_uk_complaint`, `create_pp_ap_vendor_credit_note`, `create_pp_cargo_claim`, `apply_pp_cargo_claim_deduction`, `settle_pp_cargo_claim_debit`, `record_pp_bd_warehouse_loss`) check only `has_active_tenant_membership`, not staff/money permissions.
  - `list_pp_ar_credit_notes` (`03_rpcs.sql:9473-9505`) lacks `pb.kind = 'proxy_purchase_ar'` and `assert_kernel_money_access`.
- **Portal Suspension & Multi-Group Resolution Bypass (`03_rpcs.sql:1789-1838`):** `_pp_resolve_proxy_customer_member` and `_pp_resolve_proxy_supplier_member` do not check `g.is_active`, `t.is_active`, or `tenant_modules('proxy_purchase').is_active` (checked only at login). Customer resolver also ignores selected group/member and always picks `ORDER BY g.id ASC, m.id ASC LIMIT 1`.
- **Frontend Route & Cache Leaks:**
  - `createProxyAccessGuard.ts:20-29` lacks the tenant-slug mismatch check present in `createProxySelectGroupGuard` (`lines 41-44`) and lacks `requiredModule: 'proxy_purchase'`.
  - `tenantRouteContext.ts:322-366` and `accessGuard.ts:118` fall back to unprefixed `/proxy/login`, `/proxy/select-group`, `/proxy`, which 404 (`portalRoutes.ts` requires `/:tenantSlug/proxy/...`).
  - `routes/index.ts:5-163` (`proxyPurchaseGuard`) has no `requiredAction` checks on Config, Shipments, AP/AR Bills, or Billing Reports.
  - `ppPurchaseQueryKeys.ts:7-8,13-14,74-77` omits `customerGroupId`/`memberId` from portal keys and `queryClient.ts` never clears proxy caches on group/account switch.

---

### High (P1 — Billing, Financial & Cargo Integrity)

#### 3.5 Store AP Billing & Multi-Batch Corruption
- **Unbounded `p_quantities`:** `create_pp_ap_bill_from_lines` (`03_rpcs.sql:4545`) and `update_pp_ap_bill_draft` (`5916`) trust caller `p_quantities` without checking `<= billable_qty`.
- **Multi-Batch Overwrite of Scalar `pp_order_lines.bill_id`:** `create_pp_ap_bill_from_lines` (`4650-4659`) and `update_pp_ap_bill_draft` (`5972-5981`) do `ORDER BY b.id DESC LIMIT 1` and overwrite `l.bill_id` (plus `l.placed_qty`), breaking `update_pp_ap_bill_draft` and `get_pp_ap_bill` (`5686: WHERE l.bill_id = p_bill_id`) for earlier bills on the same line.
- **Wrong `'void'` Status Checks & Un-cleared `bill_id`:** `delete_pp_order_line_purchase_batch` (`20261209230000:71`) and `_pp_order_line_purchase_batches_json` (`03_rpcs.sql:2301,2309`) filter `'void'` instead of `'voided'`; `void_pp_store_ap_bill` (`20261209231000`) leaves `pp_order_lines.bill_id` populated.
- **Billable Qty & Credit Note Gaps:** `_pp_order_line_ap_billable_qty` (`03_rpcs.sql:465-482`) does not subtract `uk_lost_qty`; `_pp_order_line_billed_qty` (`20261210004000`) misses unqualified `'pp_purchase_batches'`, drops soft-deleted batches, and subtracts `0` for AP credit notes; `create_pp_ap_vendor_credit_note` (`20261201223000:62-123`) is a stub that creates no `money_kernel` credit note.
- **Auto-Draft AP Gaps (`_pp_auto_upsert_draft_ap_bill_for_order_host`, `03_rpcs.sql:7146-7225`):** Excludes Batch #2 if Batch #1 was billed at `pp_order_lines` level; trigger (`7336-7340`) does not fire on `deleted_at`; `_pp_sync_web_price_to_line_and_draft_ap_bill` (`20261204230000:38-44`) matches `bl.meta->>'pp_order_line_id'`, corrupting Batch #1's price when Batch #2 changes.
- **Unrestricted PUBLIC Execute:** `_pp_auto_upsert_draft_ap_bill_for_order` (`20261210003000`) was not revoked from `PUBLIC` (unlike `_host` in `20261210110000`).

#### 3.6 Store AR Billing, Math Drift, Extras & Delivery/Credit-Note Bugs
- **Wrong Cost Basis & Over-Billing in `local_warehouse`:** `create_pp_ar_bill_from_lines` (`03_rpcs.sql:4970`) and `update_pp_ar_bill_draft` (`6406`) read `v_line.unit_price` instead of `pp_purchase_batches.web_purchase_price`. `_pp_order_line_local_warehouse_qty` (`444-447`) and `create_pp_ar_bill_from_lines` (`5000-5004`) use `GREATEST(sl.local_received_qty, sl.cargo_received_qty, sl.qty) - sl.local_lost_qty - sl.local_damaged_qty`, ignoring `returned_to_uk_qty`, `cargo_handoff_lost_qty`, and `flight_lost_qty`.
- **`update_pp_ar_bill_draft` Gaps (`03_rpcs.sql:6367-6439`):** Does not default `p_profit_pct` from `pp_people_group.profit_rate` (NULL produces NULL totals), lacks `BDT` `v_rate := 1` clamp and negative bounds, drops `pp_shipment_line` linkage (`source_entity = 'public.pp_order_lines'`), and uses `COALESCE(NULLIF(btrim(p_note), ''), v_bill.note)` (cannot clear notes; same in `update_pp_ap_bill_draft`).
- **Frontend Math & Extras Allocation Drift:** `ppArBillMath.ts:25-35,49-51,78-79` and `ProxyPurchaseArBillsPage.vue:1127-1135` omit the server's 4-decimal `round(unit_bdt, 4)` intermediate rounding (1 BDT drift) and use `Math.max(computed, fromRpc)` for `ppArBillableQty`. `PpArStoreExtrasCard.vue:220-230` dumps 100% of edited fees onto `list[0].ap_bill_id` in `'proportional'` mode. `_pp_ap_bills_extras_summary` (`03_rpcs.sql:4299,4326`) filters `bl.source_entity = 'public.pp_order_lines'`, omitting all batch-sourced AP bills.
- **AR Credit Note, Void & Delivery Sync Bugs:**
  - `create_pp_ar_credit_note` (`03_rpcs.sql:8684-8764`): Issuing an unattributed partial credit (`source_entity = NULL`) does not reduce per-line remainders, causing a subsequent full-remaining credit to fail (`credit note total exceeds remaining creditable total`).
  - `void_pp_ar_bill` (`8526-8538`): Unlinks `open` bundle items but does not reverse `pp_order_lines.delivered_qty` or `pp_bundle_box_lines`.
  - `mark_pp_ar_bill_delivered` (`8320-8447`): `v_repair_lines = true` re-adds `v_add` to already-delivered lines on the same bill; caps `delivered_qty` at `needed_qty - cancelled_qty` (ignoring UK/transit/BD losses); and updates **every** `pp_bundle_box_lines` row matching `order_line_id` across all boxes, over-delivering split-box items.

#### 3.7 Cargo AP, Cargo AR, Cargo Claims & Missing Profile Links
- **Cargo AP (`03_rpcs.sql:5226-5284`):** Deterministic `idempotency_key` (`pp-cargo-ship-<tid>-<sid>`) + un-cleared `pp_shipment.cargo_bill_id` permanently blocks creating a new Cargo AP bill after voiding.
- **Cargo AR (`03_rpcs.sql:6629-6767`):** No weight reconciliation vs `pp_bundle_boxes.weight_kg` / `pp_shipment.total_weight_kg`, no `p_request_nonce` / `idempotency_key`, and no duplicate-bill guard per `p_bundle_id`. Also `update_pp_ar_cargo_bill_draft`, `create_pp_cargo_bill_from_shipment`, and `update_pp_cargo_bill_draft` lack `p_request_nonce`.
- **Cargo Claims (`20261201232000`, `20261201237000`):** `create_pp_cargo_claim` does not cap `p_qty` against lost/damaged qty. `apply_pp_cargo_claim_deduction` directly mutates `money_kernel.bills.due_amount`/`total_amount` without updating `status` or `bill_lines`, allows `draft` bills and mismatched counterparties/kinds, and crashes on partially settled bills (`22_money_kernel_triggers.sql:310-311`). `settle_pp_cargo_claim_debit` zeroes `excess_debit_amount` with no ledger document.
- **Missing Customer Profile Guardrail:** `pp_people_group.profile_id` is nullable (`02_tables.sql:8`). `ProxyPurchaseArBillsPage.vue:53-65,1180-1211,1987-1995,2349-2357` lets operators click `"New bundle"`, `"Create draft AR bill"`, and `"Create AR Cargo Bill"` when `customerProfileId == null` and fail server-side.

---

### Medium (P2 — Quantity Conservation, State Machine, Reports & UI/Cache)

#### 3.8 Quantity Conservation & State Machine Gaps
- `update_pp_order_line_staff` (`03_rpcs.sql:3366-3510`) allows shrinking `needed_qty` below `placed_qty`/`delivered_qty` and setting arbitrary manual stage buckets.
- `cancel_pp_order_line_unplaced_qty` (`20261201222000:76-138`) lacks `deleted_at IS NULL` + `FOR UPDATE`, counts soft-deleted batches, and never updates status to `'cancelled'`; `_pp_enforce_purchase_batch_qty_conservation` and `_pp_order_line_allocatable_qty` ignore `cancelled_qty`.
- `receive_pp_origin_parcel` (`20261207150000:221-305`) does not validate batch tenant/line or cap `received_qty <= placed_qty`; `mark_pp_batch_parcel_lost` (`308-387`) does not block already-`'lost'` parcels (double-incrementing `uk_lost_qty`); `unreceive_pp_origin_parcel` (`20261207151000:3-85`) checks shipped qty at line level instead of batch level; `resolve_pp_uk_complaint` (`20261201222000:362-445`) lacks `FOR UPDATE`.
- `_pp_order_line_shipped_qty` (`03_rpcs.sql:375-386`) counts `'cancelled'` shipments; `set_pp_shipment_line_qty` (`988-1048`) and `add_pp_shipment_lines` (`1457-1482`) ignore `uk_ready_qty` and `returned_to_uk_qty`, and pin multi-batch lines to the first batch; `remove_pp_shipment_line` (`1502-1557`) lacks draft guard and can violate `local_damaged_qty` check constraints.
- `record_pp_bd_warehouse_loss` (`20261209230000:88-156`) subtracts `SUM(packed_qty)` across the whole `order_line_id` instead of per shipment/line; `save_pp_bundle_box_lines` (`03_rpcs.sql:9291-9374`) lacks conservation/tenant/customer checks and crashes if shrinking `packed_qty` below `delivered_qty`.

#### 3.9 Report Snapshots & Triggers (`03_rpcs.sql:6979-8270`)
- **Missing Stale Triggers:** Only `money_kernel.bills` and `bill_bundles` mark `pp_report_snapshot_meta.is_stale = true`; mutations to `pp_order_lines`, `pp_purchase_batches`, `pp_people_group`, `bill_lines`, and `bill_bundle_items` do not.
- **Snapshot Math Bugs:** `ap_cust_lines` (`7480`) filters `bl.source_entity = 'public.pp_order_lines'` (dropping batch-sourced AP bills); `order_line_stats` (`7658`) mixes currencies and ignores batches/cancellations/UK losses; `ar_bills` (`7685`) omits `credit_note` bills; `get_pp_supplier_billing_summary` (`8188-8252`) includes `'draft'` AP bills.
- **Portal Stale Blindness:** `get_pp_customer_billing_summary` and `get_pp_supplier_billing_summary` do not return `is_stale` or auto-refresh stale snapshots; `PpCustomerBillingPanel.vue` and `PpSupplierBillingPanel.vue` show no stale warning.

#### 3.10 Frontend UI, Cache & Dead-Code Bugs
- **Bundle Status Check (`ProxyPurchaseArBillsPage.vue:2226,2331`):** Reads `bundleDetail.value?.status` (always `undefined`) instead of `bundleDetail.value?.bundle.status`, treating closed/rolled-over bundles as `'open'`.
- **Packing Draft Wipe (`PpBundlePackingCard.vue:270-277,458,505-509`):** Saving `weight_kg` wipes unsaved `qtyDrafts`; handover failure leaves partial saved box lines without cache invalidation.
- **Duplicate/Dead Pages & Components:** `ProxyPurchaseCreateApBillPage.vue` (unused), `ProxyPurchaseEditApBillPage.vue` (still routed and linked from `ProxyPurchaseBillsPanel.vue:170-175`, with broken qty prefill and `null` web prices), `PpCreateCargoBillDialog.vue` (unused), `PpCustomerDraftOrderLinesList.vue` (unused), and hardcoded `'GBP'` fallbacks/currency lists.
- **Other UI/Cache Bugs:**
  - `ProxyPurchaseStoreApBillPage.vue:340`: binds `placed_qty` directly to `line` instead of `qtyDrafts`.
  - `ProxyPurchaseStoreApBillCreatePage.vue:359`: filters `placement_statuses: ['processing']` only.
  - `PpAppOrderLineRow.vue:650-669`: `saveWebPrice` overwrites all batches on a line with the same price.
  - `ProxyPurchaseShipmentsPage.vue`: missing UI for `returned_to_uk_qty`/`cargo_handoff_lost_qty`/`liability_party`/`claim_amount`; `dialogCargoDebitBalance` falls back to wrong cargo group during load; `saveBillMutation` applies claims non-atomically.
  - `PpOriginParcelsPanel.vue:735-748`: `onConfirmParcelLost` only flags `targets[0]`.
  - `PpUkComplaintDrawer.vue:209-221,267-278`: `loadComplaints` lacks `catch`; `issueCreditNote` lacks confirmation.
  - `tenantId` (`selectedTenant.id` vs `parent_id ?? id`) mismatch in `usePpPeopleGroupsQuery.ts`, `usePpShipmentMutations.ts`, `usePpPeopleMutations.ts`.
  - Missing Vue Query invalidations in `ProxyPurchaseArBillsPage.vue`, `ProxyPurchaseShipmentsPage.vue`, `PpUkComplaintDrawer.vue`, `ProxyPurchaseEditArBillPage.vue`, `usePpStaffOrderLineMutations.ts`.
  - Missing search, filters, and cursor pagination across order lines, requests, shipments, AP/AR bills (hard-capped at 100–200), and customer dashboard.

---

## 4. Recommended Fix Order

1. **Immediate Unblockers (P0):**
   - Fix `add_pp_order_line_staff` / `addLineForStaff` parameter mismatch (`PGRST202` on Add Item & Excel Import).
   - Fix `create_pp_ap_bill_from_lines` (`p_bill_id` crash) and reconcile `supabase/schemas/proxy_purchase/` with applied migrations.
   - Fix Customer Portal (`list_pp_ar_bills` / `ProxyDashboardPage.vue`) and Supplier Portal (`PpOriginParcelsPanel.vue`, `bulk_place_pp_order_lines_supplier`) `42501` auth failures, and strip `unit_price` / internal bill IDs from supplier responses.
2. **Security & Access Control (P0):**
   - Revoke `anon` grants on `pp_*` tables/RPCs; lock down `_pp_mark_report_snapshot_stale` and internal `SECURITY DEFINER` helpers; replace `FOR ALL` RLS policies with role-checked RPCs; enforce `g.is_active` / `t.is_active` / `tenant_modules` in portal resolvers; add tenant-slug + module checks to `createProxyAccessGuard.ts` and fix `/proxy/*` fallback routes.
3. **Financial & Quantity Integrity (P1):**
   - Fix AP multi-batch `bill_id` / `p_quantities` caps / `'voided'` checks / vendor credit notes; fix AR `web_purchase_price` cost basis, `local_warehouse` loss exclusion, `update_pp_ar_bill_draft`, `ppArBillMath.ts` 4dp rounding, `PpArStoreExtrasCard.vue` allocation, and `mark_pp_ar_bill_delivered` multi-box sync; fix Cargo claim deduction spine mutation and Cargo AR weight/idempotency; enforce customer `profile_id` guardrail.
4. **Reports, Cleanup & Pagination (P2):**
   - Add snapshot stale triggers on `pp_order_lines`, `pp_purchase_batches`, `pp_people_group`, `bill_lines`, `bill_bundle_items`, fix batch-sourced AP & credit-note snapshot math, and surface stale/auto-refresh on portals.
   - Remove legacy `ProxyPurchaseCreateApBillPage.vue` / `ProxyPurchaseEditApBillPage.vue` and unused components, fix `bundleDetail.value?.bundle.status` and packing/shipment UI bugs, and implement cursor pagination + search/filters per `.commons` M-11 tasks.
