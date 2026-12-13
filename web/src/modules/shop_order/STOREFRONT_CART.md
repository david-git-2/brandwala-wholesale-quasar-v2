# Role-Scoped Storefront & Cart Checkout

Signed-in **buyer group members** browse a shop, add to a cart, and place an order. What they see and may do comes from that group’s shop access flags. Qty must not exceed ATP on stock shops.

Commons: `.commons/modules/mod-49-role-scoped-storefront-cart-checkout.json` (module 49, milestone 13).

This is **not** customer group desk (module 48), **not** PBC add-to-file cart, **not** Koba/Thrift shops.

## Who and where

- **Users:** Shop roles `customer_admin` / `customer_manager` / `customer_staff` (`createShopAccessGuard`). Must have a `customer_group_id`.
- **Surface:** `/shop/:tenantSlug/...` (`shop` scope) for buyers. **`/app` does not use staff cart RPCs** — see below.

| Shop type (DB) | URL segment | Cart / checkout |
| --- | --- | --- |
| `vendor_catalog` | `catalog` | Cart → **Place order** (`submit_shop_order_from_cart`) |
| `fixed_price` | `stock` | Same; optional delivery on `ShopCheckoutPage` if reached |
| `dropship` | `dropship` | Place-order wizard + `submit_dropship_order_from_cart` |

Routes: `web/src/modules/shop_order/routes/shopRoutes.ts`. Guards: `shop_storefront`, `shop_cart`, `shop_order_mgmt`.

## Cart data

`shop_carts` (tenant, shop, customer group, status `active`/`converted`/`abandoned`) + `shop_cart_items` (product, listing, optional `global_stock_id` / allocation, qty, sell/list/min prices).

Customer RPCs (only path used from `web/` via `shopCartRepository.ts`): `get_or_create_shop_cart`, `add_to_shop_cart`, `update_shop_cart_item_qty`, `remove_shop_cart_item`, `update_shop_cart_item_price`, `update_shop_cart_charges`, `submit_shop_order_from_cart`, `submit_dropship_order_from_cart`, `get_shop_permissions_for_customer`. Dropship delivery address prefs: `update_shop_cart_delivery_details` (`dropshipCartRepository.ts`).

## Staff cart RPCs (SQL only, dropship on behalf)

For future **staff placing dropship orders for a chosen customer group** (not buyer self-serve). **No `web/src` caller** — grep `staff_*shop_cart` under `web/` (except generated types) stays empty.

| RPC | Role |
| --- | --- |
| `staff_get_or_create_shop_cart` | Cart for `(shop_id, customer_group_id)` |
| `staff_add_to_shop_cart` | Dropship lines only |
| `staff_update_shop_cart_item_qty` / `staff_update_shop_cart_item_price` / `staff_remove_shop_cart_item` | Mutate that group’s cart |
| `staff_submit_dropship_order_from_cart` | Checkout |

Guards: `assert_staff_can_place_dropship_order_on_behalf` → tenant `shop_order_mgmt` **edit** (or owner/manager) and group in books tenant scope. **`p_customer_group_id` is required** on every staff cart RPC so staff cannot piggyback customer `add_to_shop_cart` for another group.

Execute: **authenticated / service_role only** (not `anon`). Tests: `supabase/tests/shop_staff_cart_rpc_security.sql`.

```mermaid
flowchart LR
  Browse[browse_shop_catalog_for_customer] --> Add[add_to_shop_cart]
  Add --> Cart[(shop_carts)]
  Cart --> Qty[update_shop_cart_item_qty]
  Cart --> Cat[submit_shop_order_from_cart]
  Cart --> Ds[submit_dropship_order_from_cart]
  Flags[get_shop_permissions_for_customer] --> Browse
  Flags --> Add
```

## Role flags

From `shop_customer_group_access` (module 48): `can_browse`, `can_add_to_cart`, `can_place_order`, `can_see_buy_price` / sell / resell min, `can_view_quantity`, `can_negotiate`. Product detail disables Add when `!can_add_to_cart` or ATP 0. Cart **Place order** does not check `can_place_order` in UI (`useShopCartPageLogic`).

Catalog vs stock vs dropship **display** prices: `cartPriceUtils` (buy vs sell; dropship buyer subtotal vs resell).

## Stock

Stock/dropship lines should pin a lot (`global_stock_id`). SQL `add_to_shop_cart` does `coalesce(p_global_stock_id, p_global_stock_allocation_id)` — allocation id and stock id are mixed. Client `shopCartRepository.addToCart` passes the same mix. Cart lines include `available_units` from `get_or_create_shop_cart`; the qty stepper caps at ATP (Vitest TC-QTY-05). Save/submit still reject oversell if ATP drops (`shop_cart_checkout_invariants.sql`).

## Rules that must stay true

1. Only that group’s cart; another group cannot submit this cart (TC-CNV-05b).
2. Hidden listings cannot be added (pgTAP T15).
3. Qty ≤ 0 rejected. Replay of a converted cart rejected. Empty cart rejected.
4. Dropship cannot sell below min sell (currency id must not bypass).
5. Do not mix Koba/Thrift carts.

## Open gaps

Qty UI ignores ATP. Stock vs allocation ids mixed. Place order ignores `can_place_order`. Credit limit not applied on submit. Staff cart RPCs documented SQL-only (no `/app` UI yet).

## Tests already in repo

- Vitest: `web/src/modules/shop_order/__tests__/cartQuantityAndPricing.spec.ts`, `shopCartPageLogic.spec.ts`.
- pgTAP: `supabase/tests/shop_cart_checkout_invariants.sql`, `shop_staff_cart_rpc_security.sql`, `shop_b2_order_checkout_dropship_bug_hunt.sql`, T15 in `shop_warehouse_stock_pricing_visibility.sql`.

Verify: `pnpm --filter web exec vitest run src/modules/shop_order/__tests__` and `node scripts/test-backend.mjs --file supabase/tests/shop_cart_checkout_invariants.sql`.
