# Wholesale & Dropship Order Management

After checkout (module 49), **staff** move the order through confirm → pack → dispatch. **Buyers** see their history on the shop. Catalog (wholesale) and dropship use the same `shop_orders` table but different screens and RPCs.

Commons: `.commons/modules/mod-50-wholesale-dropship-order-management.json` (module 50, milestone 13).

This is **not** cart checkout (49), **not** PBC files, **not** Koba/Thrift orders.

## Who and where

- **Staff:** `shop_order_mgmt` on `/app/shop/...`.
- **Buyers:** same shop roles as module 49, on `/shop/:tenantSlug/:shopType/orders`.

| Screen | Path | Code |
| --- | --- | --- |
| Staff list | `/app/shop/orders` | `ShopOrdersPage.vue` + `useShopOrdersStaffPageQuery` |
| Cancelled list | `/app/shop/orders/cancelled` | `CancelledShopOrdersPage.vue` |
| Staff detail host | `/app/shop/orders/:id` | `ShopOrderDetailHostPage.vue` |
| Catalog / wholesale detail | (host) | `StaffOrderDetailPage.vue` |
| Dropship V2 | (host) | `DropshipOrderDetailV2Page.vue` + processing / ready pages |
| Dropship ops | `/app/shop/dropship-management` | dropship management pages |
| Buyer list | `/shop/:tenantSlug/:shopType/orders` | `CustomerOrdersPage.vue` |
| Buyer detail | `.../orders/:id` | `CustomerOrderDetailPage.vue` |

## Status

Enum `shop_order_status` mixes catalog, dropship, and leftover preorder values (`draft`, `submitted`, `confirmed`, `processing`, `ready_for_pickup`, `shipped`, `delivered`, `cancelled`, `returned`, `resell_discount_requested`, `priced` / `negotiating` / `costing_pending`, …).

Dropship UI views (`useDropshipOrderStatusRedirect.ts`):

- `confirmed` → V2 confirmed page
- `processing` → processing page
- `ready_for_pickup` / `shipped` / `delivered` / `payment_received` / `reseller_paid` → ready page
- `resell_discount_requested` → **staff catalog** page
- anything else (`packed`, `cancelled`, `submitted`, …) → still the **confirmed** V2 page (no dedicated view)

```mermaid
stateDiagram-v2
  [*] --> confirmed: submit dropship cart
  confirmed --> processing: advance_dropship_order_status
  processing --> ready_for_pickup: advance
  ready_for_pickup --> shipped
  shipped --> delivered
  confirmed --> cancelled: cancel_shop_order_dropship
  processing --> cancelled: cancel_shop_order_dropship
  ready_for_pickup --> cancelled: cancel_shop_order_dropship
```

Staff can also set **any** string via `update_shop_order_status_for_staff` (`StaffOrderDetailPage` status override). That path does **not** run dropship cancel stock release.

## Data / RPCs

`shop_orders` + `shop_order_items`. Flags: `hidden_from_customer`, `shop_type_snapshot`, `is_prepaid_snapshot`.

| Actor | List | Detail | Status |
| --- | --- | --- | --- |
| Staff | `list_shop_orders_staff_page` | `get_shop_order_for_staff` / `get_dropship_order_detail_v2` | `update_shop_order_status_for_staff`, `advance_dropship_order_status` |
| Buyer | `list_customer_shop_orders` | `get_customer_shop_order` | catalog counter/confirm RPCs |
| Dropship cancel | — | — | `cancel_shop_order_dropship` only |

Unused leftover: `useStaffOrdersQuery` → `list_shop_orders_for_staff` (list pages do not call it).

## Rules that must stay true

1. Buyer list/detail only that group’s orders; `hidden_from_customer` stays off the shop list (`update_shop_order_hidden_from_customer_for_staff`).
2. Dropship cancel restores reserved / held stock (`shop_manual_catalog_dropship_orders.sql` T9–T10, B2 T13).
3. Dropship advance cannot skip guards (`confirmed` → `processing` → `ready_for_pickup`).
4. Delete staff bulk only cancelled rows (`delete_shop_orders_for_staff`).
5. Do not mix Koba/Thrift orders.

## Open gaps

Buyer My Orders is capped at 20 with no offset. Dropship statuses without a V2 view still render the confirmed page. Status override can jump to `cancelled` without `cancel_shop_order_dropship`. Catalog has no dedicated cancel RPC. Dual staff list RPCs.

## Tests already in repo

- pgTAP: `supabase/tests/shop_manual_catalog_dropship_orders.sql`, `shop_b2_order_checkout_dropship_bug_hunt.sql`, B1 `get_customer_shop_order` tenant check.
- Vitest: `web/src/modules/shop_order/pages/__tests__/shopOrderPagesF2.component.spec.ts`.

Verify: `node scripts/test-backend.mjs --file supabase/tests/shop_manual_catalog_dropship_orders.sql` and `pnpm --filter web exec vitest run src/modules/shop_order/pages/__tests__/shopOrderPagesF2.component.spec.ts`.
