# PBC Vendor Shipping, Tax & Other Charges Distribution

**Status:** Approved Spec (Ready for Implementation)  
**Module:** Product-Based Landed Costing (`product_based_costing`)  
**Primary Page:** `ProductBasedCostingFileDetailsPage.vue`  
**Applicable Mode:** `landed_cost_plus` (Cost + Profit mode only; not available in `gbp_vat_then_profit` mode)

---

## 1. Overview

Allow staff to enter file-level vendor **Shipping**, **Tax**, and **Other Charges** (each prefilled with `0` in the file's buy currency, default `GBP`), explicitly distribute their sum equally per unit across the file's current total quantity, and store the resulting per-unit price in a **new read-only item-level field/cell (`Net Price ({buy})/Unit`) placed immediately to the right of `Price (GBP)/Unit`**.

All downstream calculations (total purchase price, landed cost, FX conversion, offer price, profit, summary, preview, and export) use this **new field** in place of `price_gbp`, while everything else in the costing formula remains unchanged.

---

## 2. Core Formula & Data Model

### 2.1 File-Level Fields (`public.product_based_costing_files`)
| Column | Type | Default | Purpose |
| :--- | :--- | :--- | :--- |
| `vendor_shipping_charge` | `numeric(12,2)` | `0` (`NOT NULL`, `>= 0`) | Vendor shipping charge in buy currency (`GBP`) |
| `vendor_tax_charge` | `numeric(12,2)` | `0` (`NOT NULL`, `>= 0`) | Vendor tax charge in buy currency (`GBP`) |
| `vendor_other_charge` | `numeric(12,2)` | `0` (`NOT NULL`, `>= 0`) | Vendor other charges in buy currency (`GBP`) |
| `vendor_charges_distributed_qty` | `numeric(12,3)` | `NULL` | Snapshot of `total_quantity` used when distribution was last run |
| `vendor_charges_distributed_at` | `timestamptz` | `NULL` | Timestamp when charges were last distributed |

### 2.2 Item-Level Field (`public.product_based_costing_items`)
| Column | Type | Default | Purpose |
| :--- | :--- | :--- | :--- |
| `net_price_gbp` | `numeric(12,4)` | `NULL` | Stored unit price after distributed charges (`price_gbp + charge_per_unit`); falls back to `price_gbp` when `NULL` / not distributed |

### 2.3 Distribution Calculation
When staff trigger **Distribute Charges**:
- `total_vendor_charges = coalesce(vendor_shipping_charge, 0) + coalesce(vendor_tax_charge, 0) + coalesce(vendor_other_charge, 0)`
- `total_quantity = sum(greatest(coalesce(item.quantity, 0), 0))` across all items in the file (must be `> 0` if `total_vendor_charges > 0`)
- `charge_per_unit = total_quantity > 0 ? total_vendor_charges / total_quantity : 0`
- For each item in the file:
  `net_price_gbp = coalesce(price_gbp, 0) + charge_per_unit`
- Save snapshot on file:
  - `vendor_charges_distributed_qty = total_quantity`
  - `vendor_charges_distributed_at = now()`
- Recalculate `offer_price` for all unlocked items (`is_offer_price_manual is not true`) using `net_price_gbp`.

### 2.4 Downstream Calculations (Using `net_price_gbp` Instead of `price_gbp`)
Every calculation that currently reads `price_gbp` reads `coalesce(net_price_gbp, price_gbp, 0)` instead:
- **Total Purchase Price (GBP):** `effective_net_price_gbp * quantity`
- **Landed Cost (GBP):** `effective_net_price_gbp + ((product_weight + package_weight) / 1000) * cargo_rate`
- **Landed Cost (BDT):** `ceil(round(unit_total_cost_gbp, 2) * conversion_rate - 1e-9)`
- **Offer Price (BDT):** `round_bdt_up_to_zero_or_five(unit_cost_bdt * (1 + profit_rate / 100))`
- **Locked lines (`is_offer_price_manual = true`):** Keep their manual `offer_price` on recalculation.

---

## 3. UI & UX Specification

### 3.1 Mode Restriction
- Only shown/enabled when `offer_pricing_mode === 'landed_cost_plus'` (Cost + Profit mode).
- Hidden/unavailable in `gbp_vat_then_profit` mode.

### 3.2 Vendor Charges Controls & Distribution Report
- Inputs for **Shipping**, **Tax**, and **Other Charges** in buy currency (`GBP`), prefilled with `0`.
- **"Distribute Charges"** action button to apply `(shipping + tax + other) / total_quantity` into every item's `net_price_gbp` and recalculate unlocked `offer_price`.
- **Distribution Report:**
  - Displays the last distribution snapshot: e.g. *"Distributed £X.XX across **N units** (+£Y.YY/unit)"* (using `vendor_charges_distributed_qty`).
- **Quantity Drift Warning (No Auto-Reapply):**
  - If an item's `quantity` is later added, edited, or deleted so that current `total_quantity !== vendor_charges_distributed_qty`:
    - **Do not** auto-reapply or overwrite `net_price_gbp`.
    - Show a clear warning message/banner: e.g. *"Total quantity changed from N to M units since charges were distributed. Re-distribute charges if needed."*

### 3.3 Table Column (`ProductBasedCostingFileDetailsPage.vue`)
- Add a **read-only** column immediately to the right of **`Price (GBP)/Unit`**:
  - Header label: **`Net Price ({buy})/Unit`**
  - Value: `net_price_gbp` (or `price_gbp` if not yet distributed), formatted to 2 decimals.
  - Added to column selector options (`useProductBasedCostingFileDetailsState.ts`).

### 3.4 Downstream Surfaces
- **File Summary / Totals, Shared Preview, and Excel Export:** Read `coalesce(net_price_gbp, price_gbp, 0)` for unit purchase/landed cost calculations and include the `Net Price ({buy})/Unit` column where applicable.

---

## 4. Edge Cases

- **Zero total quantity (`total_quantity = 0`):** Block distribution when `total_vendor_charges > 0` with a clear validation message; if charges are `0`, `net_price_gbp = price_gbp`.
- **Negative charges:** Rejected (`>= 0`) in UI and DB `CHECK` constraint.
- **Editing base `price_gbp` after distribution:** Updating an item's `price_gbp` should keep `net_price_gbp` consistent (e.g., if `vendor_charges_distributed_qty > 0`, either add the existing per-unit charge for that row or prompt/recompute using the stored `vendor_charges_distributed_qty` snapshot without changing the distributed qty).
- **Locked manual offer prices (`is_offer_price_manual = true`):** Landed cost reflects `net_price_gbp`, while `offer_price` remains locked.
