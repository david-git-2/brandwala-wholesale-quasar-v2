# Preorder-Z (`preorder-z`)

## Overview

**Preorder-Z** is the modernized pre-order costing feature modeled after the Proxy Purchase UX (`Tf*` design-system components, streamlined triage and line-level operations) while retaining the existing pre-order costing domain model and weight-aware pricing calculations.

- **Calculation engine preserved:** [`costingCalculations.ts`](../../web/src/modules/preorder_costing_file/utils/costingCalculations.ts) (product weight + package weight, tiered cargo rates, FX conversion, admin/customer profit rates, and `roundBdtUpToZeroOrFive` rounding).
- **Schema lineage:** Modeled after `public.costing_files` and `public.costing_file_items` in [`supabase/schemas/costing/02_tables.sql`](../../supabase/schemas/costing/02_tables.sql) (and enums in [`01_types.sql`](../../supabase/schemas/costing/01_types.sql)), renamed for the new feature as `public.preorder_z_files` and `public.preorder_z_file_items`.
- **Viewer dropped:** `costing_file_viewers` and the `viewer` role are **not** carried over into Preorder-Z.

---

## Scope, Groups & Roles (Proxy-Purchase Pattern)

Preorder-Z drops the `viewer` role and adopts a dedicated external portal scope alongside the internal `/app` desk, with **Customer** and **Supplier** groups modeled after `proxy_purchase` ([`createProxyAccessGuard.ts`](../../web/src/modules/proxy_purchase/guards/createProxyAccessGuard.ts), [`portalRoutes.ts`](../../web/src/modules/proxy_purchase/routes/portalRoutes.ts)):

### Scopes
- **Internal Desk (`app` scope):** `/app/preorder-z` — internal admin & staff operations (`admin`, `owner`, `manager`, `staff`).
- **Dedicated Portal (`preorder_z` scope — separate `AuthScope`):**
  - `/:tenantSlug/preorder-z/login` — portal login
  - `/:tenantSlug/preorder-z/select-group` — group picker when a user belongs to multiple customer/supplier groups
  - `/:tenantSlug/preorder-z` — portal home (customer or supplier view)

### Portal Groups & Roles
Instead of `viewer` grants (`costing_file_viewers`) or `/shop/.../costing` access, external users belong to a **group** typed as either `customer` or `supplier`:
- **Customer group:** `preorder_z_customer_admin`, `preorder_z_customer_staff` (mirrors `proxy_customer_admin` / `proxy_customer_staff`)
- **Supplier group:** `preorder_z_supplier_admin`, `preorder_z_supplier_staff` (mirrors `proxy_supplier_admin` / `proxy_supplier_staff`)

> Note: `preorder_z_files` currently carries `customer_group_id` (`public.customer_groups`) from the legacy schema; supporting separate Customer & Supplier groups in Preorder-Z will either link to dedicated `preorder_z_groups` / `preorder_z_group_members` tables (like `pp_groups` / `pp_group_members`) or add a supplier group reference on `preorder_z_files` / `preorder_z_file_items`.

---

## Enums

- **`public.preorder_z_file_status`** *(from `costing_file_status`)*
  - `'draft' | 'customer_submitted' | 'in_review' | 'priced' | 'offered' | 'accepted' | 'po_placed' | 'cancelled' | 'completed'`
- **`public.preorder_z_file_item_status`** *(from `costing_file_item_status`)*
  - `'pending' | 'accepted' | 'rejected'`

---

## Tables

### 1. `public.preorder_z_files` *(renamed from `costing_files`)*

Header and file-level pricing configuration for a Preorder-Z costing file.

| Column | Type | Nullable | Default | Notes |
| --- | --- | --- | --- | --- |
| `id` | `bigint` | No | `nextval('preorder_z_files_id_seq')` | Primary key |
| `name` | `text` | No | — | Must not be blank |
| `cargo_rate_1kg` | `numeric(12,2)` | Yes | — | `>= 0` |
| `cargo_rate_2kg` | `numeric(12,2)` | Yes | — | `>= 0` |
| `conversion_rate` | `numeric(12,2)` | Yes | — | `>= 0` |
| `admin_profit_rate` | `numeric(12,2)` | Yes | — | `>= 0` |
| `status` | `public.preorder_z_file_status` | No | `'draft'` | File workflow status |
| `market` | `text` | Yes | — | Market identifier |
| `customer_group_id` | `bigint` | No | — | FK → `public.customer_groups(id)` (`ON DELETE CASCADE`) |
| `tenant_id` | `bigint` | No | — | FK → `public.tenants(id)` (`ON DELETE CASCADE`) |
| `default_shipment_id` | `bigint` | Yes | — | FK → `public.shipments(id)` (`ON DELETE SET NULL`) |
| `created_by_email` | `text` | No | `current_user_email()` | Creator email |
| `created_at` | `timestamptz` | No | `now()` | Created timestamp |
| `updated_at` | `timestamptz` | No | `now()` | Updated timestamp |

**Indexes:**
- `preorder_z_files_pkey` (`id`)
- `preorder_z_files_customer_group_id_idx` (`customer_group_id`)
- `preorder_z_files_status_idx` (`status`)
- `preorder_z_files_tenant_id_idx` (`tenant_id`)

---

### 2. `public.preorder_z_file_items` *(renamed from `costing_file_items`)*

Line items belonging to a Preorder-Z file, including per-item weights and GBP/BDT costing values.

| Column | Type | Nullable | Default | Notes |
| --- | --- | --- | --- | --- |
| `id` | `bigint` | No | `nextval('preorder_z_file_items_id_seq')` | Primary key |
| `preorder_z_file_id` | `bigint` | No | — | FK → `public.preorder_z_files(id)` (`ON DELETE CASCADE`) |
| `name` | `text` | Yes | — | Item name |
| `image_url` | `text` | Yes | — | Product image URL |
| `website_url` | `text` | No | — | Source URL; must not be blank |
| `quantity` | `integer` | No | — | `> 0` |
| `item_type` | `text` | Yes | — | If set, must not be blank |
| `size` | `text` | Yes | — | Variant size |
| `color` | `text` | Yes | — | Variant color |
| `extra_information_1` | `text` | Yes | — | Additional item note 1 |
| `extra_information_2` | `text` | Yes | — | Additional item note 2 |
| `product_weight` | `integer` | Yes | — | `>= 0` (grams) |
| `package_weight` | `integer` | Yes | — | `>= 0` (grams) |
| `price_in_web_gbp` | `numeric(12,2)` | Yes | — | `>= 0` |
| `delivery_price_gbp` | `numeric(12,2)` | Yes | — | `>= 0` |
| `auxiliary_price_gbp` | `numeric(12,2)` | Yes | — | `>= 0` |
| `item_price_gbp` | `numeric(12,2)` | Yes | — | `>= 0` |
| `cargo_rate` | `numeric(12,2)` | Yes | — | `>= 0` |
| `cargo_rate_is_manual` | `boolean` | No | `false` | Manual cargo rate override flag |
| `costing_price_gbp` | `numeric(12,2)` | Yes | — | `>= 0` |
| `costing_price_bdt` | `integer` | Yes | — | `>= 0` |
| `offer_price_bdt` | `integer` | Yes | — | `>= 0` |
| `offer_price_override_bdt` | `integer` | Yes | — | `>= 0` |
| `customer_profit_rate` | `numeric(12,2)` | Yes | — | `>= 0` |
| `status` | `public.preorder_z_file_item_status` | No | `'pending'` | Line item status |
| `assigned_shipment_id` | `bigint` | Yes | — | FK → `public.shipments(id)` (`ON DELETE SET NULL`) |
| `created_by_email` | `text` | No | `current_user_email()` | Creator email |
| `created_at` | `timestamptz` | No | `now()` | Created timestamp |
| `updated_at` | `timestamptz` | No | `now()` | Updated timestamp |

**Indexes:**
- `preorder_z_file_items_pkey` (`id`)
- `preorder_z_file_items_file_id_idx` (`preorder_z_file_id`)
- `preorder_z_file_items_status_idx` (`status`)
