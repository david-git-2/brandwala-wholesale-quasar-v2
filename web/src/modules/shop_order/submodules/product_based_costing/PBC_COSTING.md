# Product-Based Landed Costing (PBC)

Internal staff tool to price a **catalog product** preorder: pick SKUs, apply cargo £/kg and FX, then an offer in BDT.

This is **not** Preorder Costing Files (website-link files, module 40) and **not** Preorder-Z (module 69). Commons: `.commons/modules/mod-41-product-based-landed-costing.json`.

## Who and where

- **Users:** Tenant admin and staff with module `product_based_costing`.
- **Surface:** `/app` only. There is no shop customer desk.
- **Routes** (`routes/index.ts`):
  - List: `/app/product-based-costing`
  - File: `/app/product-based-costing/:id`
  - Add from catalog: `/app/product-based-costing/:id/add-product-cart`
  - Preview (still requires app login): `/app/product-based-costing/:id/preview`

Code root: `web/src/modules/shop_order/submodules/product_based_costing/`.

## What a file holds

Table `product_based_costing_files`:

| Field | Meaning |
| --- | --- |
| `tenant_id` | Books tenant |
| `name`, `order_for`, `note` | Labels |
| `customer_group_id` | Who the quote is for |
| `vendor_id` / `vendor_code`, `market_code` | Catalog scope |
| `cargo_rate_kg_gbp` | Freight £ per kg |
| `conversion_rate` | FX into sell currency (usually GBP→BDT) |
| `profit_rate` | % on landed cost (mode 1) |
| `vat_rate` | % used in VAT-then-profit mode |
| `offer_pricing_mode` | `landed_cost_plus` (default) or `gbp_vat_then_profit` |
| `buy_currency_*`, `sell_currency_*` | Buy vs sell money |
| `default_shipment_id` | Optional default shipment |
| `status` | Workflow (below) |

Lines: `product_based_costing_items` — `product_id` (from catalog) or `input_type = manual`. Quantity must be > 0 when set; `price_gbp` ≥ 0. `is_offer_price_manual` locks that line’s offer.

## File status

```mermaid
stateDiagram-v2
  [*] --> pending
  pending --> offered: send offer
  offered --> confirmed: confirm order
  confirmed --> procuring: start procurement
  procuring --> dispatch: mark dispatch
  dispatch --> delivered: mark delivered
  delivered --> closed: close
  pending --> cancelled
```

Rates (cargo, FX, profit, VAT, mode) are editable only while **`pending`**.

Legacy status names still map in `normalizePbcFileStatus`: `placing_order` → procuring, `packed` / `ready_for_shipment` → dispatch, `invoicing` → delivered, `completed` → closed.

## How offer price is calculated

BDT offers round **up to 0 or 5**. GBP to 2 decimals. Weight = product grams + package grams.

UI: `utils/pricing.ts` (`calculateOfferPriceBdt`).  
DB: `pbc_calculated_offer_price_bdt(...)`. Recalc RPC `recalculate_product_based_costing_file_offer_prices` uses the SQL function and **skips** locked lines.

### Mode `landed_cost_plus` (default)

```
unit_gbp     = web_£ + (weight_g / 1000) × cargo_£_per_kg
cost_bdt     = ceil(round(unit_gbp, 2) × FX)
offer_bdt    = round_0_or_5( cost_bdt × (1 + profit_% / 100) )
```

Example (also in Vitest): web £20, 600 g, cargo £10/kg, FX 150, profit 12% → cargo £6 → unit £26 → cost 3900 BDT → offer **4370**.

### Mode `gbp_vat_then_profit`

**Must be the same in the UI and in SQL.** Today they disagree (Commons task 78):

| Layer | What it does | Example (web £20, VAT 20%, cargo £10, 600 g, FX 150, profit 10%) |
| --- | --- | --- |
| UI `pricing.ts` | VAT on web £, **then cargo**, then FX, then profit on BDT | **4950** |
| SQL `pbc_calculated_offer_price_bdt` | VAT **and profit in GBP**, then FX, **no cargo** | **3960** |

Until task 78 ships, Recalculate can overwrite the grid with the SQL number. Do not treat either figure as final product truth until that task picks one formula.

### Locked lines

If `is_offer_price_manual` is true, keep stored `offer_price`. Recalc does not touch those rows.

## Reads vs writes

| Action | How |
| --- | --- |
| List files | RPC `list_product_based_costing_files` |
| File + first items + summary | RPC `get_product_based_costing_file_details_bundle` |
| Summary only | RPC `get_product_based_costing_file_summary` |
| Create / update / delete file | Direct `product_based_costing_files` (RLS `can_manage_costing`) |
| Recalc offers | RPC `recalculate_product_based_costing_file_offer_prices` (`can_manage_costing_item`) |
| Reorder lines | RPC `update_product_based_costing_items_order` |

## Rules that must stay true

1. Scope is the books tenant. Do not mix Koba/Thrift stock into these lines.
2. Auto offers match UI **and** SQL for **both** modes (after task 78).
3. Locked offers stay until unlocked.
4. Preview is **staff print/preview** today (login required), not a public customer link.
5. Quantity > 0 and web price ≥ 0 when set.
6. BDT round up to 0 or 5.

## Tests

- `utils/__tests__/pricingAndSummary.spec.ts`
- `pages/__tests__/productBasedCostingPreviewVisibility.ui.spec.ts`
- `supabase/tests/costing_preorder_and_pbc_bug_hunt.sql` (T09 landed_cost_plus)

## Related Commons tasks

78 VAT/SQL mismatch · 79 file create/delete auth · 80 qty/price guards · 81 preview vs share · 82 split huge pages · 83 parity tests.
