# Order & PBC Package Weight Prefill from Shipment Lines + Last 8 History Check

## Overview

Currently, **Shop Orders** and **Product-Based Costing (PBC)** prefill both `product_weight` and `package_weight` from `public.products`. Because `products.package_weight` holds a single mutable catalog value (and is overwritten whenever a global shipment line updates weights via `trg_global_shipment_items_sync_catalog_weights`), package weight estimates can drift from actual recent shipments.

This spec keeps `product_weight` sourced from `public.products`, while changing **`package_weight`** to be prefilled from the **average of the last 8 shipment lines + a percentage buffer**, and adds a **Last 8 Shipment Line Items** verification button in both **Order** and **PBC** UIs.

---

## Current State (Codebase Baseline)

| Area | Current Table / Column | Current Source / Behavior |
| :--- | :--- | :--- |
| **PBC Lines** | `public.product_based_costing_items` (`product_weight`, `package_weight`) | Inserted directly via PostgREST in [`productBasedCostingRepository.ts`](../../web/src/modules/shop_order/submodules/product_based_costing/repositories/productBasedCostingRepository.ts) (no add-to-file RPC). Prefilled from `product.product_weight \|\| 0` and `product.package_weight \|\| 0` in [`AddCostingItemsPanel.vue`](../../web/src/modules/shop_order/submodules/product_based_costing/components/AddCostingItemsPanel.vue) and [`AddProductCartPanel.vue`](../../web/src/modules/shop_order/submodules/product_based_costing/components/AddProductCartPanel.vue). Backlog RPCs (`add_pbc_backlog_to_costing_file`, `add_pbc_backlog_to_file`) also copy from `product_based_costing_backlog_items` (seeded from `products`). |
| **Order Lines** | `public.shop_order_items` (only `weight_kg` exists today; no `product_weight_gm` / `package_weight_gm`) | [`get_shop_order_for_staff`](../../supabase/schemas/public.sql) reads `p.product_weight` (`weight_gm`) and `p.package_weight` (`package_weight_gm`) from `public.products`. Editing weights in `update_catalog_order_item_for_staff`, `bulk_update_catalog_order_items_for_staff`, `staff_price_shop_order`, and [`shopOrderRepository.ts`](../../web/src/modules/shop_order/repositories/shopOrderRepository.ts) (`updateCatalogOrderItem`) writes directly back to `public.products`. |
| **Shipment Lines** | `public.global_shipment_items` (`product_weight`, `package_weight`, `ordered_quantity`, `product_id`, `shipment_id`, `created_at`) | Stores per-line weights on each shipment. Joined to `public.global_shipments` (`name`, `tenant_id` [books/parent tenant], `status`, `received_date`, `created_at`). |

---

## Requirements

### 1. Weight Sources on Item Add
When adding an item to an **Order** (`shop_order_items`) or **PBC file** (`product_based_costing_items`):
- **`product_weight`:** Continues to prefill from `public.products.product_weight`.
- **`package_weight`:** Do **not** prefill from `public.products.package_weight`; instead, compute it from the last 8 shipment lines + percentage buffer (see §2).
- **Order lines:** Store `product_weight_gm` and `package_weight_gm` directly on `public.shop_order_items` (and keep `weight_kg` synced as `(coalesce(product_weight_gm, 0) + coalesce(package_weight_gm, 0)) / 1000.0`) so each order line owns its own weight snapshot instead of mutating/reading `public.products`.
- **Copy/Clone Flows Preserved:** Copying an existing PBC file or copying a Catalog Order to PBC ([`useProductBasedCostingFileMutations.ts`](../../web/src/modules/shop_order/submodules/product_based_costing/composables/useProductBasedCostingFileMutations.ts), [`mapCatalogOrderToPbcCreate.ts`](../../web/src/modules/shop_order/utils/mapCatalogOrderToPbcCreate.ts)) passes explicit line weights and must preserve those copied values rather than overwriting them with the shipment prefill.

### 2. Prefill `package_weight` from Last 8 Shipment Lines + 10% Buffer
When an item with a `product_id` is added to an **Order** or **PBC file**:
1. Resolve the operating/books tenant via `public.resolve_books_tenant_id(p_tenant_id)` (since `shop_orders.tenant_id` and `product_based_costing_files.tenant_id` may be child/desk tenants, whereas `global_shipments.tenant_id` is the parent/books tenant).
2. Query `public.global_shipment_items` (`gsi`) joined with `public.global_shipments` (`gs`) where `gs.tenant_id = v_books_tenant_id`, `gsi.product_id = p_product_id`, `gs.status <> 'cancelled'`, and `coalesce(gsi.package_weight, 0) > 0`.
3. Take the **last 8** matching shipment lines with deterministic tie-breaking (`ORDER BY gsi.created_at DESC, gsi.id DESC LIMIT 8`).
4. Compute `AVG(gsi.package_weight)` across those up to 8 rows.
5. Add a **10% buffer** (`ROUND(avg_package_weight * 1.10, 0)`) to `package_weight` only (`product_weight` still comes from `public.products`), rounded to integer grams to match the UI gram inputs.
6. Write the resulting `package_weight` onto the newly created `shop_order_items` / `product_based_costing_items` row.
7. **If no shipment lines exist** for that `product_id`: leave `package_weight` / `package_weight_gm` as `NULL` (do not fall back to `products.package_weight`). Note: in [`catalogPricingUtils.ts`](../../web/src/modules/shop_order/utils/catalogPricingUtils.ts), `getPackageWeightGm` continues to fall back to `order.package_weight_kg * 1000` only if an order-level default is set, otherwise `0`.

*(When pulling a PBC item into a **Global Shipment** via `add_child_line_to_parent_shipment` for `source_type = 'costing_item'`—and similarly for `source_type = 'shop_order_item'`—`product_weight` comes from `public.products` / `shop_order_items.product_weight_gm`, and `package_weight` uses the **raw average** (`p_buffer_pct := 0`, `ROUND(..., 0)`) of the last 8 shipment lines with **no buffer**.)*

### 3. "Last 8 Shipment Line Items" Verification Button
In both the **Order** and **PBC** item weight UIs, add a compact action button **inside the `package_weight` cell** (and in the edit dialog's package weight field), hidden/disabled when `product_id` is `null` (manual/unlinked items):
- **Trigger:** Icon button (e.g., `ph ph-clock-counter-clockwise` or `ph ph-scales`) in:
  - **Order:** [`CatalogOrderItemsTable.vue`](../../web/src/modules/shop_order/components/CatalogOrderItemsTable.vue) (`package_weight_gm` cell — widen column from `56px` to accommodate input + icon) and [`CatalogOrderItemEditDialog.vue`](../../web/src/modules/shop_order/components/CatalogOrderItemEditDialog.vue)
  - **PBC:** [`ProductBasedCostingFileDetailsPage.vue`](../../web/src/modules/shop_order/submodules/product_based_costing/pages/ProductBasedCostingFileDetailsPage.vue) (`package_weight` cell — widen column from `56px` to accommodate input + icon)
- **Popover / Dialog Content:**
  - Lists the **last 8** `global_shipment_items` for that `product_id` (`ORDER BY gsi.created_at DESC, gsi.id DESC LIMIT 8`).
  - Columns per row:
    - Shipment name (`gs.name`) & date (`gs.received_date ?? gs.created_at`)
    - Shipment status (`gs.status`)
    - `product_weight` (gm), `package_weight` (gm), per-unit `total_weight` (`product_weight + package_weight` in gm), and `ordered_quantity`
  - Summary footer:
    - Computed raw average `package_weight` and `+10%` buffered `package_weight` (rounded to integer gm)
  - **Actions:**
    - One-click **"Apply"** on any of the 8 rows (copies that row's `package_weight`) or **"Apply Avg + 10%"**
    - Editable `package_weight` input inside the dialog so the user can adjust before applying.
    - **Apply behavior:** In table inline cells (Order & PBC), applying immediately persists the new `package_weight` and triggers offer price recalculation (matching `@blur` save behavior). In `CatalogOrderItemEditDialog.vue`, applying updates `form.package_weight_gm` and runs `recalculateOffer()` in the dialog draft until the user clicks Save.

---

## Proposed Backend Changes (`supabase/`)

### 1. Schema & Backfill: Add Line-Level Weight Columns to `shop_order_items`
In `public.shop_order_items`:
- Add `product_weight_gm numeric(12,3)` (nullable)
- Add `package_weight_gm numeric(12,3)` (nullable)
- **Backfill existing rows:** Populate `product_weight_gm` and `package_weight_gm` on existing `shop_order_items` from `public.products` (`p.product_weight`, `p.package_weight`) in the migration so existing/in-flight orders do not lose weights when `get_shop_order_for_staff` stops reading `products`.
- Update [`get_shop_order_for_staff`](../../supabase/schemas/public.sql) to return `soi.product_weight_gm` and `soi.package_weight_gm` (and stop falling back to `p.product_weight` / `p.package_weight`).
- Update all order item write paths to persist `product_weight_gm`, `package_weight_gm`, and synced `weight_kg` on `shop_order_items` instead of mutating `public.products`:
  - `update_catalog_order_item_for_staff`
  - `bulk_update_catalog_order_items_for_staff`
  - `staff_price_shop_order`
  - [`shopOrderRepository.ts`](../../web/src/modules/shop_order/repositories/shopOrderRepository.ts) (`updateCatalogOrderItem` fallback)
  - Allow explicit `0` or `NULL` updates on `shop_order_items` (remove the `> 0` guard that currently ignores `0` when writing to `products`).

### 2. Shared Helper Function: `compute_product_shipment_package_weight_prefill`
Create a Postgres function `compute_product_shipment_package_weight_prefill(p_tenant_id bigint, p_product_id bigint, p_buffer_pct numeric DEFAULT 10, p_limit integer DEFAULT 8)`:
- Resolves `v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id)`.
- Queries the last `p_limit` (8) rows from `global_shipment_items gsi` joined with `global_shipments gs` where `gs.tenant_id = v_books_tenant_id`, `gsi.product_id = p_product_id`, `gs.status <> 'cancelled'`, and `coalesce(gsi.package_weight, 0) > 0`, ordered by `gsi.created_at DESC, gsi.id DESC`.
- Computes `ROUND(AVG(gsi.package_weight) * (1 + coalesce(p_buffer_pct, 0) / 100.0), 0)` and returns it (or `NULL` if no rows exist).
- Used for `package_weight` / `package_weight_gm` when inserting:
  - **Orders (`shop_order_items`):** Cart submission / catalog order creation RPCs (with `p_buffer_pct := 10`; `product_weight_gm` from `products.product_weight`; `weight_kg` synced; gift items excluded/left `NULL`).
  - **PBC (`product_based_costing_items`):** Add a `BEFORE INSERT` trigger on `product_based_costing_items` that prefills `package_weight := compute_product_shipment_package_weight_prefill(v_file_tenant_id, NEW.product_id, 10, 8)` **only when `NEW.product_id IS NOT NULL` and `NEW.package_weight IS NULL`**. That way, adding items from the catalog panels (passing `package_weight: null`) gets the shipment prefill automatically, while file-copy / order-to-PBC copy (which pass explicit `package_weight` values) preserve their copied weights. Also update `add_pbc_backlog_to_costing_file` / `add_pbc_backlog_to_file` to pass `NULL` (or prefill) instead of `v_backlog.package_weight`.
  - **Global Shipments (`add_child_line_to_parent_shipment`):** For `source_type = 'costing_item'` (and `'shop_order_item'`), use `compute_product_shipment_package_weight_prefill(v_shipment.tenant_id, v_product_id, 0, 8)` (raw average, no buffer, `coalesce(..., 0)` since `global_shipment_items.package_weight` is `NOT NULL`), while `product_weight` continues to come from `public.products.product_weight`.

### 3. History RPC: `list_product_recent_shipment_weights`
Create a read RPC `list_product_recent_shipment_weights(p_tenant_id bigint, p_product_id bigint, p_limit integer DEFAULT 8)`:
- Resolves `v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id)`.
- Enforces tenant access supporting both books-tenant managers and child-tenant Order/PBC staff (`user_can_manage_books_tenant(v_books_tenant_id) OR is_tenant_staff(p_tenant_id) OR can_staff_access_costing_file(p_tenant_id)`).
- Returns the last `p_limit` (8) `global_shipment_items` rows for `p_product_id` ordered by `gsi.created_at DESC, gsi.id DESC`:
  - `shipment_item_id`, `shipment_id`, `shipment_name`, `shipment_status`, `received_date`, `created_at`
  - `ordered_quantity`, `product_weight`, `package_weight`, `total_weight` (`coalesce(gsi.product_weight, 0) + coalesce(gsi.package_weight, 0)`)

---

## Proposed Frontend Changes (`web/src/modules/`)

1. **Shared Weight History Dialog/Popover Component**
   - Create a reusable component (e.g., `ProductShipmentWeightHistoryDialog.vue`) that calls `list_product_recent_shipment_weights` on open (lazy-loaded on click, cached with TanStack Query).
   - Displays the last 8 shipment lines, the computed raw average + `+10%` buffered value, an editable `package_weight` input, and emits `@apply(packageWeight: number)`.
2. **PBC (`shop_order/submodules/product_based_costing/`)**
   - Keep `product_weight` prefilled from `products.product_weight`, and change `package_weight: product.package_weight || 0` to `package_weight: null` in [`AddCostingItemsPanel.vue`](../../web/src/modules/shop_order/submodules/product_based_costing/components/AddCostingItemsPanel.vue) and [`AddProductCartPanel.vue`](../../web/src/modules/shop_order/submodules/product_based_costing/components/AddProductCartPanel.vue) so the backend trigger prefills from the last 8 shipment lines + `10%` buffer (and leaves it `null` when no shipment lines exist).
   - Review [`ProductBasedCostingItemAddDialog.vue`](../../web/src/modules/shop_order/submodules/product_based_costing/components/ProductBasedCostingItemAddDialog.vue) `runAIFill` (`+ 20` heuristic) so manual AI-fill behavior is intentional and documented.
   - Add the Last 8 Weight History button inside the `package_weight` cell in [`ProductBasedCostingFileDetailsPage.vue`](../../web/src/modules/shop_order/submodules/product_based_costing/pages/ProductBasedCostingFileDetailsPage.vue) (widen column beyond `56px`, hide when `product_id` is null, and save + recalculate on `@apply`).
3. **Shop Order (`shop_order/`)**
   - Update [`staffShopOrderDetailMapper.ts`](../../web/src/modules/shop_order/utils/staffShopOrderDetailMapper.ts), [`staffShopOrderDetail.ts`](../../web/src/modules/shop_order/types/staffShopOrderDetail.ts), and [`shopOrderRepository.ts`](../../web/src/modules/shop_order/repositories/shopOrderRepository.ts) to read/write `shop_order_items.product_weight_gm` and `shop_order_items.package_weight_gm` instead of `products`.
   - Add the Last 8 Weight History button inside the `package_weight_gm` cell in [`CatalogOrderItemsTable.vue`](../../web/src/modules/shop_order/components/CatalogOrderItemsTable.vue) (widen column beyond `56px`, hide when `product_id` is null, and save + recalculate on `@apply`) and next to `package_weight_gm` in [`CatalogOrderItemEditDialog.vue`](../../web/src/modules/shop_order/components/CatalogOrderItemEditDialog.vue) (updates `form.package_weight_gm` + `recalculateOffer()`).

---

## Test Suite

### 1. Backend pgTAP Tests (`supabase/tests/`)
Add a dedicated pgTAP suite (e.g., `supabase/tests/order_pbc_shipment_weight_prefill.sql`) covering:
- **`compute_product_shipment_package_weight_prefill`:**
  - Averages up to the last 8 `global_shipment_items` ordered by `gsi.created_at DESC, gsi.id DESC` (deterministic tie-break when timestamps match) and applies `ROUND(AVG(...) * (1 + p_buffer_pct / 100.0), 0)`.
  - Excludes `global_shipments.status = 'cancelled'`, `coalesce(gsi.package_weight, 0) <= 0`, and rows older than the last 8.
  - Returns `NULL` when no matching shipment lines exist (verifying it does **not** fall back to `products.package_weight`).
  - Resolves child/desk `tenant_id` to the parent/books tenant via `resolve_books_tenant_id(p_tenant_id)`.
  - Returns raw rounded average when `p_buffer_pct := 0`.
- **`list_product_recent_shipment_weights`:**
  - Returns up to 8 rows with `shipment_item_id`, `shipment_id`, `shipment_name`, `shipment_status`, `received_date`, `created_at`, `ordered_quantity`, `product_weight`, `package_weight`, and per-unit `total_weight` (`product_weight + package_weight`).
  - Permits both books-tenant managers (`user_can_manage_books_tenant`) and child-tenant Order/PBC staff (`is_tenant_staff` / `can_staff_access_costing_file`), and rejects unauthorized or cross-tenant callers.
- **PBC Insert Trigger & Backlog RPCs:**
  - Inserting a `product_based_costing_items` row with `product_id IS NOT NULL` and `package_weight IS NULL` prefills `package_weight` with `+10%` buffer from the last 8 shipment lines, while leaving `product_weight` from `products`.
  - Inserting with an explicit `package_weight` (file copy / catalog-order-to-PBC copy) preserves the explicit value without overwriting.
  - `add_pbc_backlog_to_costing_file` and `add_pbc_backlog_to_file` prefill `package_weight` from shipment history instead of `v_backlog.package_weight`.
- **Shop Order Schema, Backfill, Creation & Updates:**
  - Migration backfill populates `product_weight_gm` and `package_weight_gm` on existing `shop_order_items` rows.
  - Catalog order / cart submission RPCs prefill `package_weight_gm` (`+10%`), `product_weight_gm` (`products.product_weight`), and synced `weight_kg` (excluding gift items).
  - `get_shop_order_for_staff` returns `soi.product_weight_gm` and `soi.package_weight_gm` (and `NULL` when unset, rather than `products.package_weight`).
  - `update_catalog_order_item_for_staff`, `bulk_update_catalog_order_items_for_staff`, and `staff_price_shop_order` persist `product_weight_gm`, `package_weight_gm`, and synced `weight_kg` on `shop_order_items` (including explicit `0` / `NULL`) and do **not** mutate `public.products`.
- **`add_child_line_to_parent_shipment`:**
  - `source_type = 'costing_item'` and `'shop_order_item'` pull `product_weight` from `products` / `shop_order_items` and `package_weight` from `compute_product_shipment_package_weight_prefill(..., 0, 8)` (raw average, no buffer, `coalesce(..., 0)`).

### 2. Frontend Vitest Tests (`web/src/modules/shop_order/`)
- **Shared `ProductShipmentWeightHistoryDialog.vue`:**
  - Lazy-loads `list_product_recent_shipment_weights` only when opened and caches via TanStack Query.
  - Renders the 8 shipment lines, raw average, and `+10%` buffered summary.
  - Emits `@apply` with the selected row's `package_weight`, **"Apply Avg + 10%"**, or the user-edited `package_weight` input.
- **PBC (`submodules/product_based_costing/`):**
  - `AddCostingItemsPanel.vue` and `AddProductCartPanel.vue` pass `package_weight: null` (not `product.package_weight || 0`) while keeping `product_weight: product.product_weight || 0`.
  - `ProductBasedCostingFileDetailsPage.vue` renders the Last 8 button inside the `package_weight` cell only when `product_id != null`, and `@apply` persists the weight and recalculates offer/cargo cost.
- **Shop Order (`shop_order/`):**
  - `staffShopOrderDetailMapper.ts` maps line-level `product_weight_gm` and `package_weight_gm` from `get_shop_order_for_staff`, and `catalogPricingUtils.ts` handles `null` vs `0` vs `order.package_weight_kg` fallback.
  - `shopOrderRepository.ts` (`updateCatalogOrderItem`) writes weight updates to `shop_order_items` without mutating `products`.
  - `CatalogOrderItemsTable.vue` renders the Last 8 button in the `package_weight_gm` cell (hidden when `product_id == null`), and `@apply` immediately saves and recalculates offer price.
  - `CatalogOrderItemEditDialog.vue` renders the Last 8 button next to `package_weight_gm`, and `@apply` updates `form.package_weight_gm` and calls `recalculateOffer()` without saving until Save is clicked.

---

## Confirmed Decisions

1. **Buffer formula:** **+10%** percentage buffer applied to **`package_weight` only** (`product_weight` continues to come from `public.products`), rounded to integer grams (`ROUND(..., 0)`).
2. **Button placement:** Inside the **`package_weight`** cell in both Order and PBC tables (plus the Order edit dialog), hidden when `product_id` is null.
3. **Average window:** **Last 8** non-zero `global_shipment_items` for the product (`ORDER BY gsi.created_at DESC, gsi.id DESC LIMIT 8`), scoped to `resolve_books_tenant_id(p_tenant_id)`.
4. **Global Shipment pull (`add_child_line_to_parent_shipment`):** `product_weight` comes from `public.products`, and `package_weight` uses the **raw average** of the last 8 `global_shipment_items` (no buffer).
