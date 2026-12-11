# TradeFlow BD — One-Shot Test Coverage Plan

> **Scope Note:** `koba` and `thrift` modules are excluded from this plan. Each group below is scoped so it can be implemented and verified in a single focused pass.

## 1. Current Testing Snapshot

| Layer | Runner / Location | Current Coverage | Notable Gaps |
| :--- | :--- | :--- | :--- |
| **Backend SQL / RPC** | `pnpm run backend:test` (`supabase/tests/*.sql`) | **54 SQL test files** — strong coverage on `money_kernel_v2`, `bills_pays`, `shipment` costing, `proxy_purchase` (`pp_00`–`pp_06`), and `auth_login_membership_security.sql`. | Zero SQL tests for `investor_capital`, `preorder_costing_file`, `product_based_costing`, `tasks`, `comments`, `notifications`, and `shop_order` storefront/checkout. |
| **Backend Edge Functions** | `supabase/functions/*` | **0 automated tests** for `cloudinary-delete`, `dispatch-notification`, `drive-delete`, `drive-sync-shipment`, `drive-upload`, `image-proxy`. | Auth/CORS, webhook payloads, and external API failure handling are untested. |
| **Frontend Unit / Component** | `pnpm --filter web test` (`vitest`, `environment: 'node'`) | **36 test files** (including 5 `thrift` files) — focused on pure math/utils in `proxy_purchase` (13), `procurement_stock` (8), `shared/shipment-engine` (3), `bills_pays` (2), `workspace/auth` (2), `reporting_treasury` (1), `shop_order` Excel (1), `currency` (1). | **0 component tests** (`@vue/test-utils` / `jsdom` not configured) and **0 composable/store/repository tests** outside `useShipmentReportView.goldenS54.test.ts`. |
| **End-to-End (E2E)** | None in `web/` | **0 E2E tests** (`.venv/bin/playwright` is only for Python scrapers). | No browser-level verification of auth flows, multi-step forms, checkout, or print previews. |

---

## 2. Backend — One-Shot Groups (SQL / pgTAP & Edge Functions)

**Runner:** `pnpm run backend:test` (for `supabase/tests/*.sql`)

### Group B1 — Multi-Tenant RLS & Access Control (Priority 1)
- **Baseline:** `auth_login_membership_security.sql`
- **Targets:** Tenant-scoped tables & RPCs for `shop_order`, `investor_capital`, `preorder_costing_file`, `tasks`
- **One-Shot Checklist:**
  - Verify RLS policies block cross-tenant `SELECT`, `INSERT`, `UPDATE`, `DELETE` for every tenant-scoped table in scope.
  - Verify cross-tenant RPC calls reject unauthorized tenant IDs.
  - Verify role-based access boundaries (`admin`, `customer`, `investor`, `superadmin`).

### Group B2 — Shop Order, Checkout & Dropship Fulfillment (Priority 1)
- **Baseline:** `golden_dropship_mgmt_payment_received.sql`
- **Targets:** `supabase/schemas/shop/`
- **One-Shot Checklist:**
  - Stock availability validation, cart-to-order conversion, and duplicate order submission (idempotency).
  - Order-to-AR-bill creation, status transitions (`pending` → `processing` → `ready_for_pickup` → `completed` / `cancelled`), and stock reservation/release on cancellation.
  - Dropship partial/full return finalization, COD settlement reconciliation, and dropshipper commission/payout RPCs.

### Group B3 — Investor Capital & Investor Portal RLS (Priority 1)
- **Baseline:** 0 tests
- **Targets:** Investor capital ledger, shipment allocations, and portal RPCs
- **One-Shot Checklist:**
  - Deposit/withdrawal validation, balance invariants, and linkage to `money_kernel_v2`.
  - Allocation percentage/amount caps (cannot exceed 100% or shipment cost) and profit/loss distribution math on shipment close.
  - RLS isolation ensuring an investor can only read their own allocations, ledger, and profit reports.

### Group B4 — Procurement & Warehouse Stock (WMS) (Priority 1)
- **Baseline:** Backend costing/AP tests
- **Targets:** `supabase/schemas/wms/`
- **One-Shot Checklist:**
  - Partial receiving, damaged/shortage variance recording, and location-to-location transfers.
  - Prevent negative stock on movement.
  - Public shipment tracking token/RPC exposes only safe milestones without leaking supplier, cost, or customer PII.

### Group B5 — Preorder & Product-Based Costing SQL (Priority 2)
- **Baseline:** 0 tests
- **Targets:** `supabase/schemas/costing/`
- **One-Shot Checklist:**
  - Landed cost per unit, FX rate application, weight/volume freight allocation, margin/markup rules, and currency rounding.
  - Role-scoped and shared-preview token access enforcement (expiry and permission checks).

### Group B6 — Reporting & Treasury SQL (Priority 2)
- **Baseline:** `shipment_s45_report_golden.sql`, `shipment_s54_report_golden.sql`
- **Targets:** `supabase/schemas/reporting/`
- **One-Shot Checklist:**
  - Date-range boundary handling (`+06:00` vs UTC) and voided/reversed invoice exclusion.
  - Cash-In, Invoice Book, and Month Snapshot totals matching `bills_pays` ledger.
  - COGS vs. revenue attribution when shipments have partial sales or credit notes.

### Group B7 — Tasks, Comments & Notifications SQL (Priority 2)
- **Baseline:** 0 tests
- **Targets:** `tasks`, `comments`, `notifications` schemas/RPCs
- **One-Shot Checklist:**
  - Profile-specific task visibility and assignment permissions.
  - Entity-scoped comment CRUD and RLS isolation.
  - Notification preference opt-out enforcement and unread count updates.

### Group B8 — Supabase Edge Functions (Priority 3)
- **Baseline:** 0 tests
- **Targets:** `supabase/functions/*` (`cloudinary-delete`, `drive-delete`, `drive-upload`, `drive-sync-shipment`, `image-proxy`, `dispatch-notification`)
- **One-Shot Checklist:**
  - JWT/auth verification, missing param `400` responses, and upstream `4xx`/`5xx` error handling for Cloudinary and Drive functions.
  - URL allowlist / SSRF protection, content-type validation, and timeout handling for `image-proxy`.
  - Opt-out enforcement and dispatch payload formatting for `dispatch-notification`.

---

## 3. Frontend — One-Shot Groups (Vitest Unit & Component)

**Runner:** `pnpm --filter web test`

### Group F0 — Enable Frontend Component Testing (Prerequisite)
- **Targets:** `web/vitest.config.ts`, `web/package.json`
- **One-Shot Checklist:**
  - Install and configure `@vue/test-utils` and `jsdom` (or `happy-dom`) so composables, Pinia stores, and Vue pages can be mounted in Vitest.
  - Add one smoke component test to verify the setup passes alongside existing `environment: 'node'` specs.

### Group F1 — Auth, Route Guards & Group Selection (Priority 1)
- **Baseline:** `authSecurityAndFreshness.spec.ts`, `loginOgMeta.spec.ts`
- **Targets:** `web/src/modules/tenant/submodules/access_control/`, `web/src/modules/tenant/submodules/membership/`, `web/src/modules/workspace/submodules/auth/`, `web/src/router/`
- **One-Shot Checklist:**
  - `shopCustomerDashboardGuard.ts` & `AccessControlRoleGrantsPage.vue` permission matrix enforcement (`admin`, `customer`, `investor`, `superadmin`).
  - `OAuthCallback.vue`, `ShopCustomerGroupSelectPage.vue`, and `ProxySelectGroupPage.vue` session hydration, missing/expired token redirect, and multi-tenant group switching.

### Group F2 — Shop Order, Checkout & Dropship UI (Priority 1)
- **Baseline:** `fillWtsOrderExcel.spec.ts`
- **Targets:** `web/src/modules/shop_order/`
- **One-Shot Checklist:**
  - Cart & checkout (`ShopCartPage.vue`, `ShopCheckoutPage.vue`, `ShopDropshipPlaceOrderPage.vue`): quantity clamping, promo/tier calculation, duplicate submit prevention.
  - Manual & catalog orders (`ManualCatalogOrderPage.vue`, `ManualDropshipOrderPage.vue`, `CatalogOrderCreateBillPage.vue`, `CancelledShopOrdersPage.vue`).
  - Dropship & stock/pricing (`DropshipManagementPage.vue`, `DropshipReturnFinalizePage.vue`, `DropshipFinanceHubPage.vue`, `ShopWarehouseStockPage.vue`, `ShopPricingPage.vue`, `ShopAccessMatrixPage.vue`).

### Group F3 — Investor Capital & Investor Portal UI (Priority 1)
- **Baseline:** 0 tests
- **Targets:** `web/src/modules/people/submodules/investor_capital/`, `web/src/modules/people/submodules/investor_portal/`
- **One-Shot Checklist:**
  - Capital ledger & investment forms (`CapitalLedgerPage.vue`, `InvestorDetailInvestmentPage.vue`).
  - Shipment allocations (`ShipmentAllocationsPage.vue`, `ShipmentAllocationDetailsPage.vue`, `ShipmentInvestorInvestmentPage.vue`).
  - Portal views (`InvestorPortfolioPage.vue`, `InvestorProfitReportPage.vue`, `InvestorActivityPage.vue`).

### Group F4 — Bills, Payments & Cashbook UI (Priority 1)
- **Baseline:** `apPayoutFx.test.ts`, `billAdjustmentParentLines.test.ts`
- **Targets:** `web/src/modules/finance/submodules/bills_pays/`, `web/src/modules/people/`
- **One-Shot Checklist:**
  - Bill & credit note composition (`BillAdjustmentComposePage.vue`, `BillVendorRefundPage.vue`): line totals, credit note over-application prevention, rounding.
  - Payment allocation & collection (`BillPayPage.vue`, `CollectPayPage.vue`): multi-bill splitting, partial payments, FX preview matching `money_kernel_v2`.
  - Profile cashbook (`ProfileCashDepositPage.vue`, `ProfileCashWithdrawPage.vue`, `executeProfileCashMovement.ts`, `profileDepositPartialError.ts`).

### Group F5 — Procurement & WMS UI (Priority 1)
- **Baseline:** 8 unit tests (weight balance, batch code expiry, cost buckets)
- **Targets:** `web/src/modules/procurement_stock/`
- **One-Shot Checklist:**
  - Receiving & putaway (`ReceiveShipmentPage.vue`, `StockMovementsPage.vue`, `StockLocationsPage.vue`).
  - Procurement demand (`ProcurementDemandPage.vue`, `ProcurementDemandBuyDocumentPage.vue`).
  - Public tracking (`PublicShipmentTrackingPage.vue`): safe milestone rendering without PII/cost leakage.

### Group F6 — Preorder & Product-Based Costing UI (Priority 2)
- **Baseline:** 0 tests
- **Targets:** `web/src/modules/preorder_costing_file/`, `web/src/modules/shop_order/submodules/product_based_costing/`
- **One-Shot Checklist:**
  - Costing calculation unit tests (landed cost, FX, freight allocation, margin/markup, rounding).
  - Role-scoped visibility (`AdminCostingFilePage.vue`, `StaffCostingFilePage.vue`, `CustomerCostingFilePage.vue`, `ViewerCostingFilePage.vue`, `ProductBasedCostingSharedPreviewPage.vue`).

### Group F7 — Reporting & Treasury UI (Priority 2)
- **Baseline:** `useShipmentReportView.goldenS54.test.ts`
- **Targets:** `web/src/modules/finance/submodules/reporting_treasury/`
- **One-Shot Checklist:**
  - `CashInReportPage.vue`, `InvoiceBookReportPage.vue`, `MonthSnapshotReportPage.vue` filter/date-boundary and total formatting.
  - `CustomersReportPage.vue` and `ShipmentProfitReportPage.vue` COGS/revenue rendering.

### Group F8 — Proxy Purchase Workflows & Portal UI (Priority 2)
- **Baseline:** 13 math/util specs
- **Targets:** `web/src/modules/proxy_purchase/`
- **One-Shot Checklist:**
  - `ProxyPurchaseRequestCreatePage.vue` URL/item parsing, validation, and submission flow.
  - `ProxyPurchaseOrderDetailsPage.vue`, `ProxyPurchaseEditApBillPage.vue`, `ProxyPurchaseEditArBillPage.vue` UI sync after partial billing.

### Group F9 — Supporting Modules: People, Products, Tasks, Comments, Notifications & Tenant Settings (Priority 3)
- **Baseline:** 0 tests
- **Targets:** `web/src/modules/people/`, `web/src/modules/shop_order/submodules/products/`, `web/src/modules/tasks/`, `web/src/modules/comments/`, `web/src/modules/workspace/submodules/notifications/`, `web/src/modules/tenant/`
- **One-Shot Checklist:**
  - People & product CRUD validation (`ProductDetailsPage.vue`, duplicate phone/code checks).
  - `TasksPage.vue`, `CommentPanel.vue`, `NotificationInboxPage.vue`, `NotificationPreferencesPage.vue`.
  - Global reference & tenant preferences (`AdminTenantPreferencesPage.vue`, currency/market/UOM uniqueness).

---

## 4. End-to-End (E2E) — One-Shot Groups (Playwright)

**Target:** `web/` Playwright suite against local Supabase (currently 0 E2E tests in `web/`)

### Group E1 — Playwright Setup & Core Smoke Journeys (4 Flows)
- **One-Shot Checklist:**
  - Set up Playwright config and auth helper in `web/`.
  - **Journey 1 (Procurement & WMS):** Admin login → Create shipment → Receive stock.
  - **Journey 2 (Finance & Cashbook):** Admin → Create wholesale/shop bill → Record payment in Cashbook.
  - **Journey 3 (Storefront & Orders):** Customer login → Storefront checkout → Order status tracking.
  - **Journey 4 (Investor Portal):** Investor portal login → Verify portfolio & profit report isolation.

### Group E2 — Extended E2E Flows
- **One-Shot Checklist:**
  - OAuth callback & multi-tenant customer group switching.
  - Dropship order handoff → return finalization → COD settlement.
  - Role-scoped costing previews & print previews.
