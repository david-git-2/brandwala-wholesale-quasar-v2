# Customer Accounts & Pricing Groups

A **customer** here is a **buyer group** (company), not one person. Staff create the group, members log in, the group gets shop access, credit, and (intended) a price tier.

Commons: `.commons/modules/mod-48-customer-accounts-pricing-groups.json` (module 48, milestone 13).

This is **not** storefront cart/checkout (module 49), **not** vendor accounts (35), **not** recipient/end-customer delivery profiles except as a sibling tab.

## Who and where

- **Users:** Sales / customer ops (`admin` on the books tenant for create/delete). Shop staff with `shop_permissions` set group access per shop.
- **Surface:** `/app` only for the desk. Shop catalog uses the signed-in `customer_group_id`.

| Screen | Path | Guard |
| --- | --- | --- |
| Customers + recipients | `/app/customers` | `customer` or `recipient_profile` |
| People hub (legacy list) | `/app/people?tab=customer` | people |
| Shop access / price flags | `/app/shop/shops/:shopId/access` | `shop_permissions` |
| Create group | `CreateCustomerDialog.vue` | parent books admin (`useCanAdministerCustomerGroup`) |

Code: `web/src/modules/people/submodules/customer/`. Shop matrix: `web/src/modules/shop_order/pages/admin/ShopAccessMatrixPage.vue`.

## What a customer group holds

Table `customer_groups`: `tenant_id` (books), `name`, `is_active`, `accent_color`, `deleted_at`.

Members: `customer_group_members` (email, role `admin`/`manager`/`staff`, `tenant_role_id`).

Billing identity lives on `profiles` linked by `customer_group_id`. Create uses RPC `create_customer_account` (group name + phone). List: `list_customer_accounts` / `list_customer_accounts_paginated`. Money snapshot: `get_customer_account_summary_for_staff` (due, wallet, shop access rows).

Shop link:

- `shop_customer_group_access` — on/off, browse/cart/order, which prices they may **see**, `credit_limit_*`, **`price_tier_code`**
- `customer_group_shop_profiles` — default flags for a group
- Listing hide per group: `list_shop_listing_group_visibility` / `set_shop_listing_group_visibility`

```mermaid
flowchart TB
  Desk[/app/customers] --> CG[(customer_groups)]
  CG --> Mem[(customer_group_members)]
  CG --> Prof[(profiles)]
  CG --> Access[(shop_customer_group_access)]
  Access --> Catalog[browse_shop_catalog_for_customer]
  Access -.-> Tier[price_tier_code unused in catalog]
```

## Pricing groups today

Staff set **price tier code** on the access matrix (`upsert_shop_customer_group_access`). Catalog browse/get-product/cart use `resolve_shop_customer_tier_sell_amount`: optional per-listing row in `shop_listing_tier_prices`, else codes like `tier1` / `minimum` use the listing floor (`minimum_sell_price_amount`), else the list sell.

Credit limit is stored on the same access row. Enforcement at checkout is module 49.

## Rules that must stay true

1. Groups belong to the books `tenant_id`. Cross-tenant group ids must fail (pgTAP T12 on listing visibility).
2. Only parent books admin creates/deletes groups and toggles active (`useCanAdministerCustomerGroup`).
3. Inactive / no-access groups cannot browse that shop.
4. Catalog hide per listing is per **group**, not per member (`set_shop_listing_group_visibility`).
5. Do not mix with Koba/Thrift customer tables.

## Open gaps

Edit group/members/profiles via table writes. `price_tier_code` is saved and ignored. Customer list cache never refreshes. Duplicate-name check loads every account. Access matrix lists `customer_groups` directly.

## Tests already in repo

- Vitest: `components/__tests__/CreateCustomerDialog.ui.spec.ts`, `__tests__/customerRepository.spec.ts`, `shopOrderPagesF2.component.spec.ts` (access matrix).
- pgTAP: `supabase/tests/shop_warehouse_stock_pricing_visibility.sql` (access + listing visibility + browse).

Verify: `pnpm --filter web exec vitest run src/modules/people/submodules/customer` and `node scripts/test-backend.mjs --file supabase/tests/shop_warehouse_stock_pricing_visibility.sql`.
