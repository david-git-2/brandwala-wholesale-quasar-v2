# App, Customer & Supplier Scope Billing & Profit Report Plan (Snapshot Architecture)

## Goal Description

Provide fast, precomputed visibility into proxy purchase billing, store shipping/tax/other recovery, cargo charges, and balances without running heavy joins on every page load:
1. **Snapshot Tables + Manual Refresh:** Store precomputed report data in 3 scoped snapshot tables (`pp_report_snapshot_meta`, `pp_report_customer_snapshot`, `pp_report_ap_bill_snapshot`) with a `refreshed_at` timestamp, `refreshed_by`, and `is_stale` flag.
2. **App Scope (Admin):**
   - A dedicated **Billing & Profit Report** page & route (`/app/proxy-purchase/billing-report`, `proxy-purchase-billing-report-page`) **plus** a **`Report`** tab in [ProxyPurchaseConfigPage.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/pages/ProxyPurchaseConfigPage.vue) sharing the same report panel, with a **Refresh Report** button, `Last updated` timestamp, stale-data indicator, top KPI strip, **By Customer** expandable table, and **By AP Store Bill** expandable table.
3. **Customer & Supplier Scope (Portal):**
   - Separate report page & route (`/:tenantSlug/proxy/report`, `proxy-report-page`) in [portalRoutes.ts](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/routes/portalRoutes.ts), with a **`Report`** button in the main header of [ProxyDashboardPage.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/pages/portal/ProxyDashboardPage.vue) for both **Customer** and **Supplier** roles.
   - Reads instantaneously from `pp_report_customer_snapshot` / `pp_report_ap_bill_snapshot` (omitting internal AP costs, profit %, and other customers/suppliers) and displays an **`As of: <refreshed_at>`** timestamp.

---

## User Review Required

> [!NOTE]
> **Confirmed Design Decisions:**
> - **Snapshot Architecture:** App, Customer, and Supplier views read from precomputed snapshot tables. Staff trigger recalculation on-demand via a **Refresh Report** button (`refresh_pp_billing_snapshots`), which stamps `refreshed_at` and clears `is_stale`.
> - **Customer Portal Visibility:** Customers only see **non-draft, non-voided** bills (`issued`, `partially_paid`, `paid`) via `_pp_resolve_proxy_customer_member(p_tenant_id)`. App Scope shows all non-voided bills.
> - **Local DB Rule:** Per your instruction, we will **not** run `pnpm run backend:reset` — we will add the SQL migration file and leave applying it to `backend:local` / `supabase migration up` as directed.

---

## Proposed Changes

### 1. Database Schema, RLS & RPCs (`supabase/schemas/proxy_purchase/` + migration)

#### [MODIFY] [02_tables.sql](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/supabase/schemas/proxy_purchase/02_tables.sql)
Add 3 snapshot tables:
1. **`public.pp_report_snapshot_meta`**:
   - `tenant_id` (`bigint` PK, FK `tenants.id`)
   - `kpis` (`jsonb` DEFAULT `'{}'::jsonb`)
   - `refreshed_at` (`timestamptz`)
   - `refreshed_by` (`uuid`)
   - `is_stale` (`boolean` DEFAULT `true`)
2. **`public.pp_report_customer_snapshot`**:
   - `tenant_id` (`bigint`), `pp_customer_group_id` (`bigint`) — PK `(tenant_id, pp_customer_group_id)`
   - `customer_name` (`text`), `items_count` (`int`)
   - `items_source_cost` (`numeric`), `items_billed_source` (`numeric`), `items_billed_bdt` (`numeric`)
   - `store_charges_billed_source` (`numeric`), `store_charges_billed_bdt` (`numeric`)
   - `cargo_billed_bdt` (`numeric`), `total_billed_bdt` (`numeric`), `paid_bdt` (`numeric`), `due_bdt` (`numeric`)
   - `unbilled_store_charges_remaining` (`numeric`)
   - `bills_json` (`jsonb` — customer-safe non-draft AR Item/Cargo bills + lines)
   - `bundles_json` (`jsonb` — customer Bill Bundles)
   - `ap_breakdown_json` (`jsonb` — App-only per-AP-bill breakdown)
   - `refreshed_at` (`timestamptz`)
3. **`public.pp_report_ap_bill_snapshot`** *(App Scope + Supplier Portal)*:
   - `tenant_id` (`bigint`), `ap_bill_id` (`bigint`) — PK `(tenant_id, ap_bill_id)`
   - `pp_supplier_group_id` (`bigint`), `invoice_no` (`text`), `store_host` (`text`), `currency_code` (`text`), `status` (`text`), `invoice_date` (`date`)
   - `items_paid` (`numeric`), `shipping_paid` (`numeric`), `tax_paid` (`numeric`), `other_paid` (`numeric`), `total_extras_paid` (`numeric`)
   - `total_amount` (`numeric`), `paid_amount` (`numeric`), `due_amount` (`numeric`)
   - `lines_json` (`jsonb` — supplier-safe AP bill lines: description, qty, unit_price, line_total, kind)
   - `total_extras_collected_ar` (`numeric`), `net_extras_profit` (`numeric`) *(App-only)*
   - `customer_status_json` (`jsonb`) *(App-only per-customer expected/billed/remaining)*
   - `refreshed_at` (`timestamptz`)

#### [MODIFY] [04_rls.sql](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/supabase/schemas/proxy_purchase/04_rls.sql)
- Enable RLS and add tenant-scoped `SELECT` policies (matching existing `pp_*` tables) for `pp_report_snapshot_meta`, `pp_report_customer_snapshot`, and `pp_report_ap_bill_snapshot`.

#### [MODIFY] [03_rpcs.sql](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/supabase/schemas/proxy_purchase/03_rpcs.sql)
#### [NEW] `supabase/migrations/20261130210000_pp_billing_reports.sql`

1. **`refresh_pp_billing_snapshots(p_tenant_id bigint)`** *(App Scope — `has_active_tenant_membership` + `assert_kernel_money_access(p_tenant_id, 'bills')`)*:
   - Acquires a transaction advisory lock (`pg_advisory_xact_lock`) per tenant to prevent concurrent duplicate refreshes.
   - Recomputes `kpis`, `pp_report_customer_snapshot`, and `pp_report_ap_bill_snapshot` from `money_kernel.bills`, `money_kernel.bill_lines`, `money_kernel.bill_bundles`, `pp_order_lines`, and `pp_people_group`.
   - Upserts all rows, deletes obsolete rows, sets `refreshed_at = now()`, `refreshed_by = auth.uid()`, `is_stale = false`.
   - Returns `{ refreshed_at, refreshed_by, customer_rows, ap_bill_rows }`.

2. **Stale Marker Helper (`_pp_mark_report_snapshot_stale(p_tenant_id bigint)`)**:
   - Lightweight `UPDATE public.pp_report_snapshot_meta SET is_stale = true WHERE tenant_id = p_tenant_id;` called at the end of `create_pp_ap_bill_from_lines`, `update_pp_ap_bill_draft`, `create_pp_ar_bill_from_lines`, `update_pp_ar_bill_draft`, `create_pp_cargo_bill_from_shipment`, `update_pp_cargo_bill_draft`, `create_pp_ar_cargo_bill`, `update_pp_ar_cargo_bill_draft`.

3. **`get_pp_billing_reconciliation_report(p_tenant_id bigint)`** *(App Scope — fast `SELECT` from the 3 snapshot tables)*:
   - Returns `{ meta: { refreshed_at, refreshed_by, is_stale }, kpis, by_customer, by_ap_bill }`.

4. **`get_pp_customer_billing_summary(p_tenant_id bigint)`** *(Customer Portal — resolves `_pp_resolve_proxy_customer_member(p_tenant_id)`)*:
   - Reads **only** that customer's row from `pp_report_customer_snapshot` (omitting `items_source_cost`, `unbilled_store_charges_remaining`, and `ap_breakdown_json`).
   - Returns `{ refreshed_at, summary, bills, bundles }`.

5. **`get_pp_supplier_billing_summary(p_tenant_id bigint)`** *(Supplier Portal — resolves `_pp_resolve_proxy_supplier_member(p_tenant_id)`)*:
   - Reads **only** that supplier's rows from `pp_report_ap_bill_snapshot` (omitting `total_extras_collected_ar`, `net_extras_profit`, and `customer_status_json`).
   - Computes supplier-level `summary` KPIs (grouped by currency: `items_paid`, `store_extras_paid`, `total_amount`, `paid_amount`, `due_amount`, `bill_count`) and `by_store` aggregates.
   - Returns `{ refreshed_at, summary, ap_bills, by_store }`.

---

### 2. Repository & Query Keys (`web/src/modules/proxy_purchase/`)

#### [MODIFY] [ppBillsRepository.ts](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/repositories/ppBillsRepository.ts)
- Add TypeScript types for snapshot report responses (`PpBillingReport`, `PpCustomerBillingSummary`, `PpSupplierBillingSummary`).
- Add `refreshBillingSnapshots(tenantId)`, `getBillingReconciliationReport(tenantId)`, `getCustomerBillingSummary(tenantId)`, and `getSupplierBillingSummary(tenantId)`.

#### [MODIFY] [ppPurchaseQueryKeys.ts](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/shared/queryKeys/ppPurchaseQueryKeys.ts)
- Add `billingReport(tenantId)`, `customerBillingSummary(tenantId)`, and `supplierBillingSummary(tenantId)` query keys.

---

### 3. App / Admin Scope UI (`web/src/modules/proxy_purchase/`)

#### [NEW] [ProxyPurchaseBillingReportPanel.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/components/ProxyPurchaseBillingReportPanel.vue)
- Header bar with **Last updated: `<refreshed_at>`**, **`New changes — click Refresh`** badge when `is_stale === true`, and **Refresh Report** button (`refreshBillingSnapshots` mutation).
- Client-side search & filter (`All` | `Has Unbilled Extras`) over the loaded snapshot.
- 4 KPI cards (`Paid to Stores`, `Billed to Customers`, `Store Extras Net`, `Total Due`).
- `q-tabs` switching between:
  - **By Customer** (`q-table` with expandable rows showing `ap_breakdown_json` & unbilled extras badge).
  - **By AP Store Bill** (`q-table` with expandable rows showing `customer_status_json`).

#### [NEW] [ProxyPurchaseBillingReportPage.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/pages/ProxyPurchaseBillingReportPage.vue)
- Standalone admin report page wrapping `<ProxyPurchaseBillingReportPanel />`.

#### [MODIFY] [routes/index.ts](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/routes/index.ts)
- Register `/app/proxy-purchase/billing-report` (`proxy-purchase-billing-report-page`).

#### [MODIFY] [ProxyPurchaseConfigPage.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/pages/ProxyPurchaseConfigPage.vue)
- Add `'report'` (`Report`) to `ConfigSection` and `menuItems`, rendering `<ProxyPurchaseBillingReportPanel />` when selected.

---

### 4. Customer & Supplier Scope UI (`web/src/modules/proxy_purchase/`)

#### [NEW] [PpCustomerBillingPanel.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/components/portal/PpCustomerBillingPanel.vue)
- Shows **`As of: <refreshed_at>`** timestamp, 4 summary cards (`Items Billed`, `Store Charges`, `Cargo Charges`, `Balance Due`), `View by: Bills | Bundles` toggle, and expandable bill/bundle rows.

#### [NEW] [PpSupplierBillingPanel.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/components/portal/PpSupplierBillingPanel.vue)
- Matches the App & Customer report pattern:
  - **`As of: <refreshed_at>`** timestamp + search/status filter (`All` | `Draft` | `Issued` | `Paid`).
  - 4 summary KPI cards (`Items Purchased`, `Store Charges (Ship/Tax/Other)`, `Total Billed`, `Paid / Due` — grouped by currency).
  - Toggle: `View by: AP Bills | By Store`.
  - **AP Bills** expandable table (`AP Bill`, `Store`, `Date`, `Items`, `Shipping`, `Tax / Other`, `Total`, `Paid / Due`, `Status`) — expanding a row (`▾`) reveals `lines_json` (item descriptions, qty, unit price, and store fee lines).
  - **By Store** summary table (`Store Host`, `AP Bills`, `Items Paid`, `Store Charges`, `Total`, `Paid / Due`).
  - Never exposes AR customer pricing, AR extras collected, or profit %.

#### [NEW] [ProxyReportPage.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/pages/portal/ProxyReportPage.vue)
- Dedicated portal report page with a **Back to Dashboard** button, rendering `<PpCustomerBillingPanel />` for customer role and `<PpSupplierBillingPanel />` for supplier role.

#### [MODIFY] [portalRoutes.ts](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/routes/portalRoutes.ts)
- Register `/:tenantSlug/proxy/report` (`proxy-report-page`).

#### [MODIFY] [ProxyDashboardPage.vue](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/web/src/modules/proxy_purchase/pages/portal/ProxyDashboardPage.vue)
- Add a **`Report`** button (`:to="{ name: 'proxy-report-page' }"`) in both the **Customer** header and **Supplier** header on the main dashboard page.

---

## Verification Plan

### Automated Tests
- `pnpm --dir web exec eslint ...` on all modified/created files.
- `pnpm --dir web type-check` (verify 0 new TypeScript errors in modified/created files).

### Manual Verification
1. **Refresh & Stamp:** Open **Billing report** -> click **Refresh Report** -> verify `refreshed_at` updates, `is_stale` clears, and KPIs / **By Customer** / **By AP Store Bill** match `TC-1`–`TC-7` from [test_cases.md](file:///Users/daviditc/.gemini/antigravity/brain/ae28eeff-8e23-449f-8395-83daad2a72d3/test_cases.md).
2. **Stale Flag:** Create/edit a draft AR bill -> return to **Billing report** -> verify `New changes — click Refresh` indicator appears.
3. **Customer Scope:** Log in as Customer B -> open **Billing & Charges** tab on `ProxyDashboardPage` -> verify `As of: <refreshed_at>` and only Customer B's non-draft AR Item Bills, Cargo Bills, and Bundles appear (no AP costs or profit %).
