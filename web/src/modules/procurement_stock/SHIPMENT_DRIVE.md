# Shipment Document & Drive Sync

Keep shipment papers (Excel, pictures, public tracking) in one place. Commons promised **Google Drive** folders plus image cleanup. Drive edge functions are **not in this repo**.

Commons: `.commons/modules/mod-47-shipment-document-drive-sync.json` (module 47, milestone 12).

This is **not** shipment costing/AP (module 44) and **not** warehouse bins (45). Do not mix with Koba/Thrift stock tables. Thrift pictures use Cloudinary (`cloudinary-delete`); wholesale shipment lines store an **image URL** on the item.

## Who and where

- **Users:** Logistics and ops on `/app` (module `global_shipment`).
- **Public:** `/track/shipment/:token` (`PublicShipmentTrackingPage.vue`) — no login.
- **Code:** `web/src/modules/procurement_stock/` (Excel, markdown, tracking); `web/src/modules/shop_order/submodules/product_based_costing/utils/excelImageExport.ts` (Drive URL + image-proxy); `supabase/functions/image-proxy/`, `supabase/functions/cloudinary-delete/`.

## What exists today

| Paper | How | Notes |
| --- | --- | --- |
| Excel costing workbook | Download in browser | `buildShipmentExcelWorkbook.ts` via `useInboundShipmentActions.ts` |
| Markdown item table | Copy clipboard | `buildShipmentItemsMarkdown.ts` — includes **price, weight, cost** |
| Line pictures | `global_shipment_items.image_url` | Catalog/URL; Excel embeds via `fetchImageForExcel` |
| Google Drive file URLs | Rewrite to `lh3.googleusercontent.com` then `image-proxy` | `excelImageExport.ts` `getDriveFileId` / `toDirectGoogleImageUrl` |
| Public tracking | Token on `global_shipments.public_tracking_token` | RPCs `generate_shipment_tracking_token`, `revoke_shipment_tracking_token`, `get_shipment_public_status` |
| Thrift image delete | `cloudinary-delete` | Thrift folders / `shipment-{id}/` public ids only |

```mermaid
flowchart TB
  Line[Shipment lines] --> Excel[Excel download]
  Line --> Md[Markdown copy]
  Line -->|image_url Drive or http| Fetch[fetchImageForExcel]
  Fetch --> Proxy[image-proxy verify_jwt false]
  Fetch --> GDrive[lh3.googleusercontent.com]
  Token[generate_shipment_tracking_token] --> Public[/track/shipment/:token]
  ThriftPic[Thrift Cloudinary] --> Del[cloudinary-delete]
  DriveFn[drive-sync-shipment / drive-upload / drive-delete] -.-> Missing[not in supabase/functions]
```

## What Commons named but is missing

Skill and `test_coverage_report.md` still list `drive-sync-shipment`, `drive-upload`, `drive-delete`. There are **no** folders under `supabase/functions/` for them, and **no** `[functions.drive-*]` in `supabase/config.toml`. Google OAuth in config is **login**, not Drive API.

`cloudinary-delete` exists as code + Deno tests, but is **not** listed in `config.toml` (unlike `image-proxy` / `dispatch-notification`).

## Rules that must stay true

1. Public tracking must not show cost, supplier, or PII (`get_shipment_public_status` — covered in WMS pgTAP T18).
2. `image-proxy` must not fetch private/SSRF hosts (Deno tests already).
3. Cloudinary delete must only destroy **thrift** public ids, not arbitrary Cloudinary assets.
4. Excel/markdown are staff-only `/app` downloads — they may include cost; do not put cost on the public track page.
5. Books `tenant_id` on the shipment; do not mix Koba/Thrift files into wholesale Drive folders if Drive returns.

## Open gaps

Drive sync functions are gone. Excel still treats Drive links as pictures. Missing line image falls back to a **Unsplash** URL. Markdown copy includes landed cost. `cloudinary-delete` not in `config.toml`. Global search/Drive upload UI does not exist.

## Tests already in repo

- Deno: `supabase/functions/image-proxy/index.test.ts`, `supabase/functions/cloudinary-delete/index.test.ts`.
- pgTAP public tracking: `supabase/tests/wms_receiving_variance_physical_count_tracking_bug_hunt.sql` T18.
- Vitest: `pages/__tests__/PublicShipmentTrackingPage.spec.ts`.

Verify: `pnpm --filter web exec vitest run src/modules/procurement_stock/pages/__tests__/PublicShipmentTrackingPage.spec.ts` and Deno tests in those function folders.
