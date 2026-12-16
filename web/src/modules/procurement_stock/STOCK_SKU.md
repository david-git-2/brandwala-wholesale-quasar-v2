# Warehouse Stock Lot SKU (`global_stocks`)

This document defines the **Option 1** deterministic SKU format for warehouse stock lots in `public.global_stocks`. It does **not** depend on `products.product_code` or catalog metadata, so every stocked lot—including manual shipment items or future unlinked stock—always has a unique, scannable identifier.

---

## 1. Format

```text
<SHIPMENT>-<PRODUCT_OR_ITEM>-<CONDITION>-<STOCK_ID>
```

| Segment | Source | Fallback when `NULL` / `0` | Example |
| :--- | :--- | :--- | :--- |
| **Shipment** | `'S' \|\| global_shipment_items.shipment_id` | `S0` | `S104` / `S0` |
| **Product / Item** | `'P' \|\| global_shipment_items.product_id` | `'I' \|\| global_stocks.shipment_item_id`, else `X0` | `P552` / `I312` / `X0` |
| **Condition** | Short code from `tags` (`global_stocks.grade_tag_id`) | `G<grade_tag_id>`, else `STD` | `STD`, `BDM`, `BLS` |
| **Stock ID** | `global_stocks.id` | `0` | `891` |

### Examples

| Scenario | Generated SKU |
| :--- | :--- |
| Catalog product (`552`), Shipment `104`, Grade `Box Damage`, Stock `891` | `S104-P552-BDM-891` |
| Manual shipment item (`312`, no `product_id`), Shipment `104`, Standard, Stock `892` | `S104-I312-STD-892` |
| No shipment and no product/item, Standard, Stock `893` | `S0-X0-STD-893` |

### Condition Codes

| Grade (`tags.slug` / `tags.name`) | Code |
| :--- | :--- |
| `standard`, `std` | `STD` |
| `box_damage`, `box-damage`, `Box Damage` | `BDM` |
| `box_less`, `box-less`, `Box Less` | `BLS` |
| `damaged`, `damage` | `DMG` |
| `expired`, `expire` | `EXP` |
| `stolen` | `STL` |
| Any other grade tag | First 3 uppercase alphanumeric chars (e.g. `Clearance` → `CLE`), or `G<id>` |

---

## 2. Generator Functions

### SQL (Postgres / Supabase)
Defined in `supabase/migrations/20261216130000_global_stock_sku_generator.sql` and `supabase/schemas/public.sql`:

- `public.format_global_stock_condition_code(p_grade_slug, p_grade_name, p_grade_tag_id)` (`IMMUTABLE`)
- `public.format_global_stock_sku(p_stock_id, p_shipment_id, p_product_id, p_shipment_item_id, p_grade_slug, p_grade_name, p_grade_tag_id)` (`IMMUTABLE`)
- `public.get_global_stock_sku(p_stock_id)` (`STABLE SECURITY DEFINER`, enforces `_can_view_parent_warehouse_stock`)

**Use inside any SQL query or RPC:**
```sql
SELECT
  gs.id,
  public.format_global_stock_sku(
    gs.id,
    gsi.shipment_id,
    gsi.product_id,
    gs.shipment_item_id,
    t.slug,
    t.name,
    gs.grade_tag_id
  ) AS stock_sku
FROM public.global_stocks gs
LEFT JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
LEFT JOIN public.tags t ON t.id = gs.grade_tag_id;
```

**Call directly via Supabase RPC:**
```ts
const { data: sku } = await supabase.rpc('get_global_stock_sku', { p_stock_id: 891 });
```

### Frontend (TypeScript)
Defined in `web/src/modules/procurement_stock/utils/globalStockSku.ts`:

```ts
import { formatGlobalStockSku } from 'src/modules/procurement_stock/utils/globalStockSku';

const sku = formatGlobalStockSku(stockRow);
// e.g. 'S104-P552-BDM-891'
```

Both SQL and TypeScript implementations produce identical output for the same inputs.

---

## 3. Notes on Stock Movements & Scope
- **Lot-level identity:** Because `global_stocks` stores one row per `outcome_id × availability × location_id × grade_tag_id`, moving a partial quantity to a new bin or changing its grade creates/updates a separate `global_stocks` row with its own `id` and condition—so its generated SKU reflects the new lot/condition.
- **Separate models:** Do not use this generator for `koba_products` (already has `koba_products.sku`) or `thrift_stocks` (uses `thrift_barcodes` / garment attributes).
