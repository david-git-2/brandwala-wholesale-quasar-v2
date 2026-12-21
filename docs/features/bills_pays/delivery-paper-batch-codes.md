# Delivery Paper Preview & Batch Codes

## Overview
Add a dedicated **Delivery Paper Preview** page for standard AR bills where staff can review the delivery note, view pre-filled batch codes per line item, modify or add batch codes, and download the **Delivery Note PDF**.

- **Entry point:** Clicking **Delivery Paper** on `BillDetailPage.vue` navigates to the preview page instead of immediately downloading the PDF.
- **Route:** `/app/bills/:billId/delivery-paper` (`app-bill-delivery-paper-page`)
- **Component:** `web/src/modules/finance/submodules/bills_pays/pages/BillDeliveryPaperPreviewPage.vue`

---

## 1. Page Layout & Toolbar
- **Toolbar:**
  - **Back** button (returns to `BillDetailPage.vue`)
  - **Letterhead brand** selector (reusing `billsRepository.listBillBrands` and `channel_meta.print` via `parseBillPrintMeta`)
  - **Download PDF** button (calls `downloadBillDeliveryNotePdf` with the current line items and batch codes)
- **Preview Sheet:**
  - Header: `DELIVERY NOTE`, linked `Invoice: <invoice_no>`, `Date: <invoice_date>`
  - `Deliver to`: recipient name, phone, and delivery address
  - Line-items table: **SL**, **Image**, **Item**, **Batch Code(s)**, **Qty**, **Check**
  - Summary: **Total qty** and sign-off lines (`Prepared / Dispatched by`, `Received by`)

---

## 2. Batch Code Sources & Precedence
Batch codes in the system currently exist in two places:
- **Product catalog:** `products.batch_code_manufacture_date` (linked via `bill_lines.product_id`; `get_bill_detail_bundle` exposes `product_id` on `billLines`)
- **Shipment batch lists:** `batch_code_items` / `batch_code_lists` (linked via `shipment_id` / `sku`)
- **Note:** `get_bill_detail_bundle` does not currently return `batch_code_manufacture_date`, so pre-fill will either query `products` / `batch_code_items` on the preview page or extend `get_bill_detail_bundle`.

### Resolution Order (per bill line)
1. **Saved bill-level batch codes** (if previously edited/added on this delivery paper)
2. **Product / Shipment defaults** (`products.batch_code_manufacture_date` or matching `batch_code_items`)
3. Empty (staff can add one or more batch codes manually)

---

## 3. Persistence (`money_kernel.bills.meta` / `bill.channel_meta`)
To allow modifying or adding batch codes per delivery without mutating the master product or shipment catalog, save them on **`money_kernel.bills.meta`** (returned to the frontend as `bill.channel_meta`) under a `delivery_note` key — mirroring how `patch_bill_print_from_desk` stores `meta.print`:

```json
{
  "print": {
    "invoice_brand_id": 1,
    "term_ids": [2, 3]
  },
  "delivery_note": {
    "line_batches": {
      "101": ["B-2401", "B-2402"],
      "102": ["B-2409"]
    }
  }
}
```
*(Keys inside `line_batches` are `bill_line.id` as strings, and values are arrays of batch code strings.)*

- **Read path:** `get_bill_detail_bundle` already returns `bill.channel_meta`, so no read-path changes are needed.
- **Write path:** Add a small RPC `patch_bill_delivery_note_from_desk(p_tenant_id, p_bill_id, p_line_batches jsonb)` that validates tenant/permission and calls `public._kernel_patch_bill_header(p_bill_id, NULL, jsonb_build_object('delivery_note', jsonb_build_object('line_batches', p_line_batches)), NULL)` so `meta.print` and other keys are preserved.

---

## 4. Editing & Adding Batch Codes in the UI
- **Multi-value input per row:** Use a compact `q-select` (`multiple`, `use-chips`, `use-input`, `new-value-mode="add-unique"`) or inline editable input so a line can hold one or multiple batch codes (e.g. split across two batches).
- **Suggestions:** Populate dropdown options from `batch_code_items` matching the line's `shipment_id` / `product_id` / barcode for one-click selection, while still allowing free-text entry for new or ad-hoc batch codes.
- **Auto-save:** Debounced save (matching `BillPreviewPage.vue`) so edits persist immediately and are always reflected in **Download PDF**.

---

## 5. Delivery Note PDF Updates
Update `web/src/modules/finance/submodules/bills_pays/utils/buildBillDeliveryNotePdf.ts`:
- Add `batchCodes?: string[]` (or `batchCode?: string | null`) to `BillDeliveryNotePdfLine`.
- **Placement options:**
  - **Under Item name (Recommended):** Render `Batch: B-2401, B-2402` in muted `8pt` text directly below `row.name`. Keeps **Item**, large **Qty** (`13pt` bold), and the `16×16` **Check** box roomy on A4 portrait.
  - **Separate Batch column:** Add a dedicated `Batch` column between `Item` and `Qty` with adjusted widths.

---

## 6. Open Decisions
1. **PDF placement:** Under **Item** name vs separate **Batch** column.
2. **Scope:** Whether **Delivery Paper** is enabled for all standard AR bills or wholesale AR bills only.
