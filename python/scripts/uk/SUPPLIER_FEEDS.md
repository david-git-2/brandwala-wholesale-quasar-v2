# UK / specialty supplier feeds

Index of scrape, Excel, and sync scripts under `python/scripts/uk/` (plus related uploaders).  
Books tenant defaults to `PY_PRODUCTS_TENANT_ID` / `PY_PRODUCTS_PARENT_TENANT_ID` (often **15** in prod). Vendor ids below are **prod defaults** — do not assume they match local.

## Feed map

| Feed | Vendor code (prod) | How data arrives | Scrape / export | Sync into DB | Refresh log `source` |
| --- | --- | --- | --- | --- | --- |
| Wholesale Trading Supplies | WTS (id 4) | Website scrape + Excel | `export_wts_data.py`, `export_wts_excel.py` | `sync_wts_products_to_supabase.py` | `wts` scrape, `wts`/`wts_excel` upload |
| PriceCheck | PC | Playwright scrape + Excel | `export_pricecheck_scraper.py`, `export_pc_*.py` | `sync_scraped_pc_to_supabase.py`, `sync_pc_products_to_supabase.py` | `pc_pricecheck` scrape, `pc` upload |
| ELF International | ELF (id 5) | Website + Excel | `export_elf_data.py`, `export_elf_excel.py` | `sync_elf_excel_to_supabase.py` | `elf` |
| Koba reseller | KOBA_RETAIL | WooCommerce store API | `export_koba_retail_data.py` | writes `koba_products` (not `products`) | `koba_retail` |
| Koba wholesale | KOBA_WHOLESALE | WooCommerce store API | `export_koba_wholesale_data.py` | writes `koba_products` | `koba_wholesale` |
| **Brand Factory (new)** | **BF (id 22)** | **OrderLink JSON API** | **`scrape_brandfactory.py`** | **`sync_bf_products_to_supabase.py` → `products`** | **not logged yet** |
| Lavishta (BD, specialty) | — | WooCommerce store API | `python/scripts/bd/scrape_lavishta.py` | CSV only (`web/public/bd/`) | none |

Shared helpers: `product_sync_lib.py` (REST upsert, vendor/market scope), `catalog_refresh_lib.py` (log rows).  
Excel upload UIs: `python/wts_uploader/`, `python/pc_uploader/`, `python/elf_uploader/`.  
Batch / expiry helper (not a supplier scrape): `python/check_fresh/`.

Shop UI maps log sources in `web/src/modules/shop_order/utils/catalogRefreshByVendor.ts` (BF is missing there).

## Brand Factory (new)

Password-gated OrderLink catalog: `https://orderlink.brandfactory.co.uk/c/<token>`.

1. `scrape_brandfactory.py` — POST `/enter` with `BF_PASSWORD`, page `/products`, write `python/data/uk/out/bf_data.json`.
2. `sync_bf_products_to_supabase.py` — upsert into `public.products` for vendor **22 / BF**, market **GB**. Match key is `(barcode, product_code)`. Full run sets **all** scoped rows `is_available=false` then turns scrape hits back on (`--limit` scrape uses `--no-scope-reset`).
3. Category snapshot: `bf_categories.md` (~13,697 SKUs).

**Not implemented yet**

- `catalog_refresh_log` / shop “last refresh” for BF.
- Persist `palletQty` / cases-per-pallet (needed by the shop extra-charge engine). `products` has no pallet column.
- Shop unit-price extra-charge engine (pallet £ folded into listing `sell_price`). Specs:
  - Operator: `bf_shop_price_engine.md`
  - Stakeholder: `bf_shop_price_engine_stakeholder.md`

Do not put the OrderLink catalog token in source. Use `BF_ORDERLINK_URL` + `BF_PASSWORD` in `.env`.

## Shared pitfalls (all UK `products` syncs)

- `products.source` may only be `website` or `excel`. BF currently writes `orderlink` (will fail the check).
- Scope reset (`is_available=false` for the whole vendor) runs **before** updates. A failed mid-sync leaves the catalog looking empty.
- Vendor ids and tenant 15 are hardcoded fallbacks. Wrong env → write to the wrong company or vendor.
- Koba must stay on `koba_products`. Do not mix with `products` / `global_stocks`.
