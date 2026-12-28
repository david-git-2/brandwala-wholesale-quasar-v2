# PBC Vendor Shipping, Tax & Other Charges Distribution

**Status:** Approved Spec (Gap-Checked & Ready for Implementation)  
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
| `vendor_charges_distributed_total` | `numeric(12,2)` | `NULL` | Snapshot of `shipping + tax + other` used when distribution was last run |
| `vendor_charges_distributed_qty` | `numeric(12,3)` | `NULL` | Snapshot of `total_quantity` used when distribution was last run |
| `vendor_charges_distributed_at` | `timestamptz` | `NULL` | Timestamp when charges were last distributed |

> **Why `vendor_charges_distributed_total`?** If staff distribute £30 across 10 units and later edit Shipping so the total becomes £50 *without* clicking **Distribute Charges** again, storing the distributed total prevents the report from falsely claiming £50 was distributed and lets the UI warn that charges changed since the last distribution.

### 2.2 Item-Level Field (`public.product_based_costing_items`)
| Column | Type | Default | Purpose |
| :--- | :--- | :--- | :--- |
| `net_price_gbp` | `numeric(12,4)` | `NULL` | Stored unit price after distributed charges (`price_gbp + charge_per_unit`); falls back to `price_gbp` when `NULL` |

> **Precision:** Stored at `numeric(12,4)` so uneven splits (e.g. `£10 / 3 = £3.3333/unit`) do not lose precision before adding cargo cost; displayed at 2 decimals in the UI (`formatMoney`), and `round(net_price_gbp + cargo_cost_gbp, 2)` is used for `unit_cost_bdt` so SQL and TypeScript stay 100% identical.

### 2.3 Distribution RPC (`distribute_pbc_vendor_charges(p_file_id bigint)`)
When staff trigger **Distribute Charges**:
1. Validate `can_manage_costing_item(p_file_id)` and `offer_pricing_mode = 'landed_cost_plus'`.
2. Compute:
   - `total_vendor_charges = coalesce(vendor_shipping_charge, 0) + coalesce(vendor_tax_charge, 0) + coalesce(vendor_other_charge, 0)`
   - `total_quantity = sum(greatest(coalesce(item.quantity, 0), 0))` across all items in the file
3. **If `total_vendor_charges = 0`:**
   - Reset `net_price_gbp = price_gbp` for all items.
   - Clear `vendor_charges_distributed_total = NULL`, `vendor_charges_distributed_qty = NULL`, `vendor_charges_distributed_at = NULL`.
   - Recalculate unlocked `offer_price` using `price_gbp`.
4. **If `total_vendor_charges > 0`:**
   - Require `total_quantity > 0` (otherwise raise clear validation error).
   - `charge_per_unit = total_vendor_charges / total_quantity`
   - Update every item in the file: `net_price_gbp = coalesce(price_gbp, 0) + charge_per_unit`
   - Save snapshot on file:
     - `vendor_charges_distributed_total = total_vendor_charges`
     - `vendor_charges_distributed_qty = total_quantity`
     - `vendor_charges_distributed_at = now()`
   - Recalculate `offer_price` for all unlocked items (`is_offer_price_manual is not true`) using `net_price_gbp`.

### 2.4 Downstream Calculations (Using `net_price_gbp` Instead of `price_gbp`)
In `landed_cost_plus` mode, every calculation that currently reads `price_gbp` reads `effective_buy_price = coalesce(net_price_gbp, price_gbp, 0)` instead:
- **Total Purchase Price (GBP):** `effective_buy_price * quantity`
- **Landed Cost (GBP):** `effective_buy_price + ((product_weight + package_weight) / 1000) * cargo_rate`
- **Landed Cost (BDT):** `ceil(round(unit_total_cost_gbp, 2) * conversion_rate - 1e-9)`
- **Offer Price (BDT):** `round_bdt_up_to_zero_or_five(unit_cost_bdt * (1 + profit_rate / 100))`
- **Locked lines (`is_offer_price_manual = true`):** Keep their manual `offer_price` on recalculation.

In `gbp_vat_then_profit` mode:
- `pbc_calculated_offer_price_bdt` and `pricing.ts` continue to use base `price_gbp` (never `net_price_gbp`).

---

## 3. UI & UX Specification

### 3.1 Mode Restriction
- Only shown/enabled when `offer_pricing_mode === 'landed_cost_plus'` (Cost + Profit mode).
- Hidden/unavailable in `gbp_vat_then_profit` mode.

### 3.2 Vendor Charges Controls & Distribution Report
- Inputs for **Shipping**, **Tax**, and **Other Charges** in buy currency (`GBP`), prefilled with `0`, in `ProductBasedCostingSettingsDrawer.vue` (**Rates** tab).
- **"Distribute Charges"** action button saves the 3 charge inputs and calls `distribute_pbc_vendor_charges(fileId)`.
- **Distribution Report:**
  - When `vendor_charges_distributed_qty > 0` and `vendor_charges_distributed_total > 0`:
    Displays snapshot: *"Distributed £X.XX across **N units** (+£Y.YY/unit)"* (using `vendor_charges_distributed_total` and `vendor_charges_distributed_qty`).
- **Drift Warnings (No Auto-Reapply):**
  - **Quantity drift:** If `vendor_charges_distributed_qty != null` and current `total_quantity !== vendor_charges_distributed_qty` (e.g. item added, edited, or deleted):
    - **Do not** auto-reapply or overwrite existing `net_price_gbp` (newly added items have `net_price_gbp = NULL`, falling back to `price_gbp`).
    - Show warning: *"Total quantity changed from N to M units since charges were distributed. Re-distribute charges if needed."*
  - **Charge drift:** If `vendor_charges_distributed_total != null` and current `(shipping + tax + other) !== vendor_charges_distributed_total`:
    - Show warning: *"Charges changed from £A to £B since last distribution. Click Distribute Charges to update item prices."*

### 3.3 Table Column (`ProductBasedCostingFileDetailsPage.vue`)
- Add a **read-only** column immediately to the right of **`Price (GBP)/Unit`**:
  - Header label: **`Net Price ({buy})/Unit`**
  - Value: `coalesce(net_price_gbp, price_gbp, 0)`, formatted to 2 decimals.
  - Only shown in `landed_cost_plus` mode (mirroring how `priceGbpWithVat` is mode-gated).
  - Added to column selector options (`useProductBasedCostingFileDetailsState.ts`).

### 3.4 Downstream Surfaces
- **File Summary / Totals (`get_product_based_costing_file_summary`, `usePbcFileSummaryMetrics.ts`, `CostingTotalsSummaryCards.vue`):** Read `coalesce(net_price_gbp, price_gbp, 0)` in `landed_cost_plus` mode and surface `vendor_shipping_charge`, `vendor_tax_charge`, `vendor_other_charge`, and `vendor_charges_distributed_qty`.
- **Shared Preview (`ProductBasedCostingSharedPreviewPage.vue`) & Excel Export (`buildCostingExcelWorkbook.ts`):** Read `coalesce(net_price_gbp, price_gbp, 0)` in `landed_cost_plus` mode and include `Net Price ({buy})/Unit`.

---

## 4. Edge Cases & Code Alignment

1. **Zero total quantity (`total_quantity = 0`):** Block distribution when `total_vendor_charges > 0` with a clear validation message.
2. **Negative charges:** Rejected (`>= 0`) in UI and DB `CHECK` constraint.
3. **Editing base `price_gbp` after distribution (single cell or bulk paste):**
   - If `vendor_charges_distributed_qty > 0` and `vendor_charges_distributed_total > 0`:
     Keep `net_price_gbp` in sync for that row using the stored snapshot rate (`new_net_price_gbp = new_price_gbp + (vendor_charges_distributed_total / vendor_charges_distributed_qty)`), without changing `vendor_charges_distributed_qty`.
   - Otherwise leave `net_price_gbp` as `NULL` (so it falls back to `new_price_gbp`).
4. **Adding a new item after distribution:** New item has `net_price_gbp = NULL` (falls back to `price_gbp`) and triggers the quantity drift warning until staff re-distribute.
5. **Copying a file (`useCopyProductBasedCostingFileMutation`):** Copy the 3 charge fields, `vendor_charges_distributed_*` snapshot fields, and each item's `net_price_gbp` so the copied file stays consistent with its copied `offer_price` values.
6. **Existing local migration cleanup:** Before implementing, replace/update the earlier draft migration `supabase/migrations/20261228210000_pbc_vendor_charges_distribution.sql` (which used `distribute_vendor_charges` instead of `vendor_charges_distributed_*` and `net_price_gbp`).

---

## 5. Implementation Phases

### Phase 1: Database Schema & Pricing RPCs
- **Goal:** Store vendor charges, distribution snapshot, and `net_price_gbp`, and make all SQL pricing/summary functions use `net_price_gbp` in `landed_cost_plus` mode.
- **Tasks:**
  1. Replace/update `supabase/migrations/20261228210000_pbc_vendor_charges_distribution.sql` and sync `supabase/schemas/public.sql`:
     - Add `vendor_shipping_charge`, `vendor_tax_charge`, `vendor_other_charge`, `vendor_charges_distributed_total`, `vendor_charges_distributed_qty`, `vendor_charges_distributed_at` to `product_based_costing_files`.
     - Add `net_price_gbp` (`numeric(12,4)`) to `product_based_costing_items`.
  2. Create `distribute_pbc_vendor_charges(p_file_id bigint)` RPC (with `landed_cost_plus` check, zero-charge reset, snapshot update, and unlocked `offer_price` recalculation).
  3. Update `recalculate_product_based_costing_file_offer_prices`, `get_product_based_costing_file_summary`, and `create_product_based_costing_file_for_tenant` to use `coalesce(net_price_gbp, price_gbp, 0)` in `landed_cost_plus` mode and return the new file/summary fields.
  4. Add pgTAP tests covering distribution, zero-charge reset, locked lines, `total_quantity = 0` error, and `gbp_vat_then_profit` isolation.
- **Done when:** Local migration applies cleanly and pgTAP tests pass.

### Phase 2: Frontend Types, Pricing Utilities & Repository
- **Goal:** Mirror the backend schema and `net_price_gbp` calculations in TypeScript.
- **Tasks:**
  1. Update `types/index.ts` (and regenerate/update `database.types.ts`) with the new file and item fields.
  2. Update `productBasedCostingRepository.ts` (create/update payloads + `distributePbcVendorCharges(fileId)` RPC call) and `useProductBasedCostingFileMutations.ts` (including file copy).
  3. Update `utils/pricing.ts` and `composables/usePbcFileSummaryMetrics.ts` to resolve effective buy price as `coalesce(net_price_gbp, price_gbp, 0)` in `landed_cost_plus` mode.
  4. Add/update Vitest unit tests in `utils/__tests__/pricingAndSummary.spec.ts`.
- **Done when:** Vitest pricing/summary specs pass.

### Phase 3: UI — Vendor Charges, Drift Warnings & `Net Price` Column
- **Goal:** Expose the charges inputs, distribution action, drift reports, and read-only `Net Price ({buy})/Unit` cell on `ProductBasedCostingFileDetailsPage`.
- **Tasks:**
  1. Add i18n keys (`en-US` and `bn`) for `Net Price ({buy})/Unit`, Shipping/Tax/Other inputs, Distribute button, distribution report, and drift warnings.
  2. Update `ProductBasedCostingSettingsDrawer.vue` (**Rates** tab, `landed_cost_plus` only):
     - Add Shipping, Tax, and Other Charges inputs (prefilled `0`, `buyMark` prefix).
     - Add **Distribute Charges** button, distribution snapshot report, and quantity/charge drift warnings.
  3. Update `useProductBasedCostingFileDetailsState.ts` and `ProductBasedCostingFileDetailsPage.vue`:
     - Add read-only `Net Price ({buy})/Unit` column immediately to the right of `Price (GBP)/Unit` (visible in `landed_cost_plus` mode).
     - Switch `tableRows` and unit breakdown tooltips to use `coalesce(net_price_gbp, price_gbp, 0)` in `landed_cost_plus` mode.
     - Keep `net_price_gbp` in sync when `price_gbp` is edited (single or bulk paste) after distribution.
- **Done when:** Staff can enter charges, distribute, see `Net Price (GBP)/Unit` update, and see drift warnings when quantities or charges change.

### Phase 4: Summary, Shared Preview, Excel Export & Verification
- **Goal:** Ensure all downstream views and exports stay consistent and all checks pass.
- **Tasks:**
  1. Update `CostingTotalsSummaryCards.vue` / `mapPbcSummaryToCostingTotals.ts` to show vendor charges breakdown when `> 0`.
  2. Update `ProductBasedCostingSharedPreviewPage.vue` and `utils/buildCostingExcelWorkbook.ts` to use `coalesce(net_price_gbp, price_gbp, 0)` in `landed_cost_plus` mode and include `Net Price ({buy})/Unit`.
  3. Run `pnpm run frontend:check` (`vue-tsc` + `eslint`), `pnpm run frontend:test`, and `pnpm run backend:test`.
- **Done when:** Typecheck, lint, frontend tests, and backend tests are all green.

