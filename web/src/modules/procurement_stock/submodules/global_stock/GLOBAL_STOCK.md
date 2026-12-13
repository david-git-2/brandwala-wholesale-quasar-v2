# Global Stock Visibility

Show **how much a shop may sell** (allocated / ATP), not the whole warehouse pile. Sales, bills, and the shop stock tab must not oversell lots already held for another shop.

Commons: `.commons/modules/mod-46-global-stock-visibility.json` (module 46, milestone 12).

This is **not** Warehouse Management (module 45: bins, movements, counts) and **not** Procurement (module 44). Do not mix `global_stocks` with `koba_*` or `thrift_*`. Stock-backed shops sell from **`global_stock_allocations` only**.

## Who and where

- **Users:** Books ops (parent) who share lots to child shops; shop staff who list and sell; billing pickers.
- **Surface:** `/app` (and shop catalog reads ATP server-side).
- **Guards:** Parent warehouse list `global_stock`. Child-only module key `inventory` (“Stock”) has **no own route**. Shop stock tab lives under shop settings.

Code: `web/src/modules/procurement_stock/submodules/global_stock/` plus shop warehouse helpers under `web/src/modules/shop_order/`.

## Surfaces

| Screen | Path | What it shows |
| --- | --- | --- |
| Parent warehouse | `/app/procurement/stock` | On-hand lots (`list_global_stocks_cursor`) — **module 45 list**, not ATP |
| Child on same URL | `/app/procurement/stock` | Read-only, but `warehouseTenantId` is the **parent** id — full parent pile |
| Allocate UI | `/app/procurement/stock/allocate/*` | **Redirected** to warehouse list |
| Child Stock (`inventory`) | `/app/procurement/tenant-stock/*` | **Redirected** to warehouse list |
| Shop stock tab | Shop settings → `ShopWarehouseStockPage.vue` | `list_allocated_stock_for_shop` (ATP + listed flag) |
| Global search dialog | `GlobalStockSearchDialog` in `AppLayout.vue` | `search_stock_network` — `stockSearchDialogOpen` is never set true |
| Billing / demand pick | `NetworkStockSearchPanel`, `CatalogOrderBillStockDialog`, `ProcurementDemandStockPickDialog` | Network / ATP pick |

## How ATP is supposed to work

```mermaid
flowchart LR
  GS[(global_stocks qty)] --> Alloc[global_stock_allocations]
  Alloc --> ShopATP[list_allocated_stock_for_shop]
  ShopATP --> List[Shop listings / cart]
  GS --> WMS[Warehouse list module 45]
  Alloc --> Search[search_stock_network available_atp]
```

Table `global_stock_allocations`: books `tenant_id`, `child_tenant_id`, `stock_id`, `quantity`.

Writes: `upsert_global_stock_allocation`, `bulk_allocate_shipment_stock(p_tenant_id, p_shipment_id, p_child_tenant_id)` (json bulk variant is **retired**). List: `list_global_stock_allocations_paginated`. Check: `get_allocation_reconciliation(p_stock_id)` (allocated vs on-hand).

Shop sellable qty: RPC `list_allocated_stock_for_shop` / `list_listable_stock_for_shop`. Network search: `search_stock_network` + `count_search_stock_network` with `p_context_tenant_id`. Pick dialogs use `available_atp`.

Helper `stockNetworkAvailableQty` prefers `available_atp`, else allocated, else excellent qty.

## Rules that must stay true

1. A child shop sells only its allocation (ATP), never another shop’s share or the raw parent `global_stocks.quantity`.
2. Allocations cannot exceed on-hand (`get_allocation_reconciliation.is_reconciled`).
3. Scope is books `tenant_id`. Cross-tenant stock ids must fail.
4. Do not mix Koba/Thrift stock.
5. Parent warehouse list is for putaway/moves (45). Child **Stock** / shop tab is for ATP (46).

## Open gaps

Child warehouse view uses the parent tenant id, so shops see the whole pile. Allocate screens were removed. Client still selects `child_tenant_stock_allocations` (table does not exist). `deleteGlobalStock` deletes `global_stocks` by id. Shop stock query default limit 200, filters in the browser. Search dialog never opens. `mapStockNetworkToGlobalStockRow` drops `available_atp`.

## Tests already in repo

- Vitest: `web/src/modules/shop_order/pages/__tests__/shopOrderPagesF2.component.spec.ts` (`ShopWarehouseStockPage`).
- pgTAP: `supabase/tests/shop_warehouse_stock_pricing_visibility.sql`.

Verify: `pnpm --filter web exec vitest run src/modules/shop_order/pages/__tests__/shopOrderPagesF2.component.spec.ts` and `node scripts/test-backend.mjs --file supabase/tests/shop_warehouse_stock_pricing_visibility.sql`.
