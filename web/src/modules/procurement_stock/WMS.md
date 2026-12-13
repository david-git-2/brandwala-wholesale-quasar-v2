# Warehouse Management & Physical Counts

Keep system qty aligned with what is on the shelf: bins, warehouse list, movements, receive putaway, and cycle counts.

Commons: `.commons/modules/mod-45-warehouse-management-physical-counts.json` (module 45, milestone 12).

This is **not** Procurement & Purchase Stock (module 44: demand / PO / inbound shipment files) and **not** Global Stock Visibility (module 46: allocations / shop ATP). Do not mix `global_stocks` with `koba_*` or `thrift_*`.

## Who and where

- **Users:** Warehouse staff and inventory managers on the books tenant (`tenant_id`). Child shops use module `inventory` (Stock) to see what they can sell — not this hub.
- **Surface:** `/app` only.
- **Guards:** `global_stock` (warehouse list), `global_stock_location` (locations), `global_stock_movement` (movements), `global_shipment` (receive). There is **no** nav module key for physical counts yet.

Code root: `web/src/modules/procurement_stock/`. Schema stub: `supabase/schemas/wms/01_delivery_paper_physical_counts.sql` (tables live in public).

## Surfaces

| Screen | Path | Module key |
| --- | --- | --- |
| Warehouse (on-hand) | `/app/procurement/stock` | `global_stock` |
| Locations | `/app/procurement/locations` | `global_stock_location` |
| Movements | `/app/procurement/movements` | `global_stock_movement` |
| Receive shipment | `/app/procurement/shipment/:id/receive` | `global_shipment` |
| Physical counts | **none in UI** | RPCs exist; no page / store / repository |

Hub: Warehouse is a primary procurement link (`hubNavConfig.ts`). Locations and Movements sit under procurement **More** (`procurementHubConfig.ts`).

## Location tree

Table `stock_locations`. Hierarchy: warehouse or returns → zone → shelf → level → **bin**. Stock sits in **bins** (`is_pickable`). Constants: `constants/stockLocationHierarchy.ts`.

| Field | Meaning |
| --- | --- |
| `kind` | `warehouse` \| `returns` \| `zone` \| `shelf` \| `level` \| `bin` |
| `parent_location_id` | Tree parent |
| `is_active`, `is_default`, `is_pickable` | Ops flags |
| `code`, `name`, `sort_order` | Labels |

RPCs: `list_stock_locations`, `upsert_stock_location`, `set_default_stock_location`, `delete_stock_location` (`stockLocationRepository.ts`). UI: `StockLocationsPage.vue`.

Transfers must land on an **active leaf bin** of the same tenant. Inactive, non-leaf, and other-tenant bins are rejected (`create_and_post_stock_movement`).

## What sits on a shelf

Table `global_stocks` (books `tenant_id`):

| Field | Meaning |
| --- | --- |
| `quantity` | On-hand units |
| `location_id` | Bin (nullable until putaway) |
| `availability` | `sellable` \| `held` \| `unsellable` |
| `grade_tag_id` | Condition tag |
| `shipment_item_id` / `outcome_id` | How the lot was received |
| `product_id` | Catalog product when known |

Warehouse list: `WarehouseStockListPage.vue` + `useWarehouseStockInfiniteQuery.ts`. Search and chips for location, grade, shipment.

## Receive onto a bin

Receive screen posts outcomes with `post_shipment_outcome_stock` (`ReceiveShipmentPage.vue` → `globalShipmentStore.postOutcomeStock`). Location can be empty at post (`location_id: null` in tests); putaway later uses movements.

Shortage / damage / missing qty is recorded on shipment **outcomes**, not on a count session.

## Movements

Header `stock_movements` + lines `stock_movement_lines`. Draft until `post_stock_movement`. UI: `StockMovementsPage.vue`, dialogs `StockMovementFormDialog.vue` / `StockMoveGradeDialog.vue`.

Types (`stock_movement_type`):

| Type | Use |
| --- | --- |
| `receive_putaway` | After receive, onto a bin |
| `location_transfer` | Bin to bin |
| `availability_transfer` | sellable / held / unsellable |
| `grade_change` | Condition tag |
| `adjustment` | Qty fix (also used when a count posts a variance) |
| `return_inbound` | Customer / shop return in |
| `receive_rollback` | Undo receive |
| `issue_outbound` | Leave warehouse (sell / pick) |
| `vendor_return` | Send back to vendor |

Writes: `create_stock_movement` + `add_stock_movement_line` + `post_stock_movement`. One-shot helper: `create_and_post_stock_movement`. List: `list_stock_movements`. Detail still reads tables directly in `stockMovementRepository.getMovementDetail`.

Posted movements must not go negative on the source lot.

## Physical counts (backend only)

Count the bin, then approve a variance so `global_stocks.quantity` matches the shelf.

Tables:

- `stock_physical_counts` — `tenant_id`, optional `location_id`, `notes`, `status`, `submitted_at`, `approved_at`, `movement_id` (set when a variance posts)
- `stock_physical_count_lines` — `global_stock_id`, snapshot `system_qty`, `counted_qty`, optional `recount_qty`, `approved_qty`

```mermaid
stateDiagram-v2
  [*] --> draft
  draft --> counting: start / save lines
  counting --> pending_approval: submit
  pending_approval --> posted: approve
  draft --> cancelled
  counting --> cancelled
```

Enum `stock_physical_count_status`: `draft` \| `counting` \| `pending_approval` \| `posted` \| `cancelled`.

There is **no** `list_*` or `cancel_*` RPC in generated types. Writes:

| RPC | Args | Role |
| --- | --- | --- |
| `create_stock_physical_count` | `p_tenant_id`, optional `p_location_id`, `p_notes` | Open a session |
| `upsert_stock_physical_count_line` | `p_count_id`, `p_stock_id`, `p_counted_qty`, optional `p_recount_qty` | Qty ≥ 0 |
| `submit_stock_physical_count` | `p_count_id` | → `pending_approval` |
| `approve_stock_physical_count` | `p_count_id` | Post variance; idempotent block if already posted |

Approve rules (from `supabase/tests/wms_receiving_variance_physical_count_tracking_bug_hunt.sql`):

1. Effective qty is `recount_qty` when set, else `counted_qty`.
2. Variance vs `system_qty` posts an `adjustment` movement and updates `global_stocks.quantity`.
3. Zero variance: `movement_id` is null and `variance_lines` is 0.
4. Re-approve of a posted count must fail and must not change qty again.
5. Viewer members cannot create counts. Location must belong to the same tenant. Negative counted qty is rejected.

**Gap:** staff cannot run a count in the app. No route, no chip on warehouse search, no repository.

```mermaid
flowchart TB
  Rec[ReceiveShipmentPage] --> PostOut[post_shipment_outcome_stock]
  PostOut --> GS[(global_stocks)]
  Loc[StockLocationsPage] --> LocRPC[list/upsert/delete_stock_location]
  LocRPC --> Bins[(stock_locations)]
  GS --> List[WarehouseStockListPage]
  Mv[StockMovementsPage] --> MvRPC[create/add_line/post_stock_movement]
  MvRPC --> GS
  CountUI[No Vue yet] -.-> CountRPC[create/upsert/submit/approve_stock_physical_count]
  CountRPC --> GS
```

## Rules that must stay true

1. Scope is `tenant_id` (books). Never move or count another tenant’s bin or lot.
2. Stock lives in pickable **bins**, not in warehouse/zone/shelf/level rows.
3. Qty never goes negative on post.
4. Count approve is once per session.
5. Warehouse list (`global_stock`) is parent-books ops. Child-tenant **Stock** (`inventory`) is a different screen and must not write parent bins.
6. Do not use Koba/Thrift stock tables here.

## Open gaps (Commons tasks)

No count screen; receive always `location_id: null`; return-inbound can target a returns **root**; locations page does not reload on tenant change; movement detail reads tables; movements/stock pickers are first-page only.

## Tests already in repo

- Vitest: `pages/__tests__/ReceiveAndWarehousePages.spec.ts` (receive + locations).
- pgTAP: `supabase/tests/wms_receiving_variance_physical_count_tracking_bug_hunt.sql` (receive variance, transfers, counts T12–T17).
- Smoke: `supabase/tests/stock_spine_wms_smoke.sql` (`approve_stock_physical_count` exists).

Verify: `pnpm --filter web exec vitest run src/modules/procurement_stock/pages/__tests__/ReceiveAndWarehousePages.spec.ts` and `node scripts/test-backend.mjs --file supabase/tests/wms_receiving_variance_physical_count_tracking_bug_hunt.sql`.
