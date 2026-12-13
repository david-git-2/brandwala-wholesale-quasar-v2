# Shop unit-price extra-charge engine (Brand Factory first)

## What I want

I do **not** want pallet / extra charges as a separate line on the customer shop order.

I want those costs **folded into the unit price** so the shop already shows an **inflated sell price**. The customer only sees one number.

The engine must also **work out what % to add**, and that % must **depend on the product’s own price** so cheap items are not inflated too much.

It must be **optional**: on or off in **store (shop) settings**, not on the vendor. When that store **uses a vendor**, the engine runs on **that vendor’s products** listed in the store (start with Brand Factory, vendor id 22, code BF).

---

## Why

Brand Factory:

- Minimum order about **£5,000**
- Pallet delivery (from supplier, not in OrderLink data):
  - up to 5 pallets → **£85** / pallet
  - up to 10 pallets → **£65** / pallet
  - up to 20 pallets → **£50** / pallet
- A mixed £5k order is about **2 pallets** → still the **£85** band
- Catalog has `list_price` (case £ from BF) and often `palletQty` (cases per pallet)

If we add £85 equally onto every case, water and cheap drinks jump a lot; expensive chocolate barely moves. That is unfair in the shop. So we need a **price-aware %**, not a raw £ dump on every SKU.

---

## What the customer sees vs what we keep

| Layer | Meaning | Shop customer |
| --- | --- | --- |
| BF / `list_price` | True supplier invoice (case) | Hidden |
| Extra (pallet + later charges) | Our cost to land the goods | Hidden (baked in) |
| Shop `sell_price` | Inflated unit/case they buy | **This is what we show** |
| Min sell | Floor after inflate | Used as a clamp, not a second fee |

Do **not** overwrite `list_price` on scrape. Staff still see the BF price as cost.

---

## Engine (settings) — stored on the **store**, applied per **vendor**

Settings live on the **shop / store** (same place as `shop_pricing_rules`: `shop_id` + `tenant_id`). They do **not** live on `vendors`.

When the store **uses a vendor** (listings whose `product.vendor_id` is that vendor), **apply** the store’s engine to those SKUs only. Same BF catalog in two stores can inflate differently.

Toggle **enabled** on the store.

Inputs (on the store; may be a matrix **keyed by vendor** the store uses, still owned by the store):

1. **Planned pallet count** for costing (not the shop cart). Example: **2** for a first BF load.
2. **Pallet rate table**: 5 → £85, 10 → £65, 20 → £50. Planned 2 pallets uses **£85**.
3. **Minimum sell** (margin % and/or £ floor).
4. **Price-aware matrix**: how hard we inflate cheap vs dear SKUs.
5. **Enabled**: if off, that store’s listings keep the current shop markup only.

**Do not** recompute unit price from the customer’s cart. Pallet £ is a **purchase-order** cost. Live cart mix would make prices jump as they add lines. Bake using the **planned band**.

Shop already has `shop_pricing_rules` (one % per shop) and PBC cargo **£/kg**. Those are the wrong shape for BF pallets. This engine is **store extra-charge → listing sell price for the vendors that store sells**. If cargo is also applied on a costing file, do not add pallet twice.

---

## How the % is calculated

### 1. Pool we need to recover

For the planned load:

- Goods ≈ £5,000 (MOV) **or** planned pallets × typical £/pallet from the catalog
- Freight = planned pallets × rate  
  Example: **2 × £85 = £170**

Target recovery:

```
needed_extra_£ = pallet_freight  (+ later: other extras)
```

A naive flat % on the whole catalog:

```
base_% = needed_extra_£ ÷ planned_goods_£
```

Example: £170 / £5,000 = **3.4%** on every SKU. Simple, but cheap bulky lines and dear lines get the same %. That may still punch cheap units too hard in pence terms, or not enough on bulky pallets.

### 2. Start from true pallet share (optional input)

Where `palletQty` exists:

```
raw_extra_per_case = pallet_rate ÷ palletQty
raw_% = raw_extra_per_case ÷ list_price
```

Example 7UP ~£8.04/case, 120 cases/pallet, £85:

- extra = £85 / 120 = **£0.71/case**
- raw % ≈ **8.8%**

Lilly O’Brien ~£145/case, 100 cases/pallet:

- extra = £85 / 100 = **£0.85/case**
- raw % ≈ **0.6%**

Cheap SKUs get a **large %**. That is the problem.

### 3. Permanent Hybrid Formula (zero-loss on Mixed, Drinks, and Dear baskets)

Simulations across all **13,697** Brand Factory SKUs showed that a tight `4%` cap causes **46%–96% loss rates** on mixed/drinks orders, while pure `rate ÷ palletQty` without a floor loses on small **1–2 pallet** confectionery orders due to `ceil(pallets)` supplier billing.

The permanent fix combines **true SKU pallet share** with a **minimum floor %** and **partial-pallet rounding buffer**:

```
# 1. Estimate true pallet cost per case (+15% buffer for ceil(pallets) rounding)
if palletQty > 0:
    pallet_extra_case = (pallet_rate ÷ palletQty) × 1.15
else:
    # ~48% of BF SKUs have palletQty = 0; infer from category median pallet value (£)
    est_pallet_qty    = max(1, cat_median_pallet_value ÷ list_price)
    pallet_extra_case = (pallet_rate ÷ est_pallet_qty) × 1.15

# 2. Apply minimum floor % (default 3.5%) so low-pallet-count orders still cover ceil(pallets)
extra_case    = max(list_price × min_floor_%, pallet_extra_case)
inflated_case = list_price + extra_case
after_markup  = inflated_case × (1 + shop_markup_%)   # if shop markup is also applied
final_case    = max(after_markup, min_sell_case)
shop_unit     = final_case ÷ units_per_case
```

**Why this works permanently:**
- **Bulky / Drinks SKUs** pay their true pallet share (`(£85 ÷ palletQty) × 1.15`), so drinks-heavy orders never under-recover.
- **Dear / Confectionery SKUs** pay the `3.5%` floor, covering `ceil(pallets)` rounding on 1–2 pallet orders without overcharging.
- **Missing `palletQty` (~48% of SKUs)** uses the category's median pallet value (`£`) rather than skipping or using a blind flat rate.
- **Closed-loop auto-calibration (optional)**: track `actual_freight_£ ÷ actual_goods_£` on completed POs and adjust `min_floor_%` / `buffer` automatically if the store's order mix shifts.
- **Customer UI unchanged**: `sell_price` is pre-computed per listing; customers still see only one inflated price and no separate pallet line.

**Verified 500-basket simulation result (uncapped £5,000–£8,000+ orders, `floor = 3.5%`, `buffer = 1.15x`):**
- Mixed: **0% loss** (avg +£100.52, worst +£2.11)
- Drinks-heavy: **0% loss** (avg +£135.57, worst +£8.08)
- Chocolates & Sweets: **0% loss** (avg +£86.69, worst +£4.47)
- Dear (`≥£25`): **0% loss** (avg +£157.30, worst +£27.06)
- Cheap (`<£15`): **24% loss** (down from 100%, avg +£47.55)

---

## Matrix (on the **store**, rows per **vendor** the store uses)

Owned by the shop. One row per vendor the store sells (e.g. shop X × vendor BF). Do not put this on the vendor record.

| Input | Example (this store × BF) |
| --- | --- |
| Shop / store | shop_id |
| Vendor to apply | 22 / BF |
| Enabled | on/off |
| Planned pallets | 2 (sets band rate `≤5 → £85`; SKU `palletQty` handles actual pallet density) |
| Rate bands | ≤5 → 85, ≤10 → 65, ≤20 → 50 |
| MOV | 5000 GBP |
| Min floor % | 3.5% default (covers `ceil(pallets)` rounding on 1–2 pallet dear/confectionery orders) |
| Rounding buffer | +15% (`1.15x` on `pallet_rate ÷ palletQty`) |
| Max extra % (optional cap) | Uncapped by default (or ≥15% if capped; never 4% on bulky `DRINKS`) |
| Markup after extra | optional shop margin on top of inflated cost |
| Min sell | floor |

Later rows can be **by category** (e.g. DRINKS vs CHOCOLATES vs Other) if one global curve is still too harsh on water.

---

## Output

Write the result to **this store’s** product listing `sell_price` (and min sell), only for products of vendors the store has enabled in the matrix. Customer sees inflated unit/case only.

Staff / PO still use BF `list_price`. Other stores are unchanged.

Re-run the engine when: scrape updates prices, or **this store’s** settings (pallets / bands / caps) change. Price-locked listings stay untouched (same idea as current `bulk_apply_shop_markup`).

---

## Out of scope for v1

- Charging pallet as a checkout line
- Using the shop cart to pick £85 vs £65 vs £50
- Inflating `list_price` in `products`
- Full 13k auto-import until we choose categories
- Skin care (BF has no real skincare category)

---

## Success

- Shop price &gt; BF price, no separate freight line
- Cheap SKUs do not get ~9%+ jumps from raw pallet maths
- Dear SKUs still contribute so we can recover ~£170 on a 2-pallet / £5k plan
- This store’s engine off (or that vendor row off) → this store’s listings unchanged by the engine; the vendor catalog is untouched
