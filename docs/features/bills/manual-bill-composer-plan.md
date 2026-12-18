# Manual Bill Composer & Warehouse Sell Flow

## Overview

All manual bill creation lives under the **`+` button on the Bills Desk (`BillsPage.vue`)**, which opens a menu with two modes:
1. **Warehouse** — Sell items directly from warehouse stock (`global_stock`), deducting stock on issue and restoring stock on void.
2. **Descriptive** — Create an open manual bill using free-form description/charge items (not linked to a catalog product), supporting both **AR** (Receivable / Sales) and **AP** (Payable / Expense), with flexible **From** and **To** parties including **External** parties.

---

## Current State & Gaps in Codebase

### Frontend
- **`BillsPage.vue`** (`web/src/modules/finance/submodules/bills_pays/pages/BillsPage.vue`):
  - Has a `+` button (`aria-label="Bill"`) in the toolbar with **no `@click` handler** and no compose route/page wired to it.
- **Existing Partial Helpers**:
  - `billsRepository.ts` already contains `upsertKernelComposeDraft`, `updateKernelComposeDraft`, and `issueKernelComposeBill` targeting `rpc_create_bill`, `rpc_update_draft_bill_v2`, and `rpc_issue_bill`.
  - `kernelComposeBillPayload.ts` maps `compose` payloads (`sales_invoice_wholesale`, `sales_invoice_retail`, `shipment_cost_ap`).
  - `BillComposeAddLineDialog.vue` already supports `description` and `charge` line items (not pointing to a product), but is not currently wired into any page.
  - `NetworkStockSearchPanel.vue` already exists for searching/picking `global_stock` items.

### Backend (`supabase` / `money_kernel`)
- **`rpc_issue_bill`** (`supabase/schemas/money_kernel_v2/24_money_kernel_rpcs_write.sql`):
  - Requires both `from_profile_id` and `to_profile_id` to be non-null before issuing.
  - Validates that `item_kind = 'stock'` lines have `shipment_item_id`, `global_stock_id`, and consistent `shipment_id`, **but does not deduct `global_stock` quantity** when transitioning `draft` → `issued`.
- **`rpc_void_bill`**:
  - Voids the bill and reverses ledger state, **but does not restore `global_stock`** for stock-backed bills.

---

## UX & Entry Point Design

### Bills Desk `+` Menu (`BillsPage.vue`)
Clicking the `+` button opens a compact `q-menu` with two separate composer pages:
1. **Warehouse** (`ph ph-package`) → navigates to `/app/bills/compose/warehouse` (`WarehouseBillComposePage.vue`)
2. **Descriptive** (`ph ph-file-text`) → navigates to `/app/bills/compose/descriptive` (`DescriptiveBillComposePage.vue`)

*(Optional future shortcut: a "Sell" button on `WarehouseStockListPage.vue` can route directly to `/app/bills/compose/warehouse?stockId=<id>`.)*

### Separate Composer UIs (Shared Composable `useManualBillCompose.ts`)

#### 1. `WarehouseBillComposePage.vue` (`/app/bills/compose/warehouse`)
- **Direction**: AR (Sales).
- **Parties**:
  - **From**: Locked to the current **Tenant** profile.
  - **To**: Selectable **Customer** (saved profile / customer group) **or External** (with a required description input: *"Who is this?"* — e.g., walk-in buyer name/phone).
- **Line Items**:
  - **Add Warehouse Item**: Opens a stock picker (`NetworkStockSearchPanel` / warehouse stock selector) showing available quantity, location, condition/grade, and unit cost. Enforces `qty <= available_quantity`.
  - **Add Description / Charge Line** (optional): Reuse `BillComposeAddLineDialog.vue` for extra fees (delivery, packing, handling) or discounts.
  - Inline editable quantity, unit price, and line discount with live subtotal and total.

#### 2. `DescriptiveBillComposePage.vue` (`/app/bills/compose/descriptive`)
- **Direction**: Toggle between **AR (Receivable / Sales)** and **AP (Payable / Expense)**.
- **Parties**:
  - **From** and **To**: User can freely select any saved party profile (Tenant, Customer, Vendor, Company, Cargo, Courier, Investor) **or choose `External`** for either **From** or **To**.
  - Whenever `External` is selected for `From` or `To`, a required **"External party description"** field appears so the user can specify who it is.
- **Line Items (No Product Link Required)**:
  - **Add Description Item**: Free-text description, quantity, unit price, line discount (`BillComposeAddLineDialog.vue`).
  - **Add Charge Line**: Label and amount (e.g., service fee, misc expense).

#### Common Composer Features (Both Modes)
- **Dates & Note**: `invoice_date` (default today), `due_date` (optional), `note`.
- **Draft Editing**: Opening a `draft` manual bill from `BillDetailPage` routes to `/app/bills/compose/warehouse?billId=<id>` or `/app/bills/compose/descriptive?billId=<id>` and hydrates the existing parties, lines, and external descriptions.
- **Actions**:
  - **Save Draft**: Saves bill with `status = 'draft'`. Does **not** touch `global_stock`.
  - **Issue Bill**: Saves and calls `rpc_issue_bill` (`status = 'issued'`), assigns `invoice_no`, deducts warehouse stock (for `warehouse` / stock lines), and navigates to `BillDetailPage`.

---

## Backend (`supabase` / `money_kernel`) Design

### 1. Special Bill Kinds & Numbering (`bill_kind_registry`)
Use the existing `money_kernel.invoice_no_counters` numbering system, and register dedicated kinds in `money_kernel.bill_kind_registry` so manual bills are clearly identifiable:
- `manual_warehouse_sale` — prefix `INV-MW` (Warehouse stock sale)
- `manual_ar` — prefix `INV-MN` (Descriptive AR bill)
- `manual_ap` — prefix `AP-MN` (Descriptive AP bill)

### 2. External Party Representation
- Ensure a per-tenant **`external`** system profile exists in `money_kernel.profiles` (created on demand or via helper) to serve as `from_profile_id` or `to_profile_id` when `External` is chosen.
- Store the user-entered external party details in `money_kernel.bills.meta`:
  - `meta.from_is_external` (`boolean`), `meta.external_from_description` (`text`)
  - `meta.to_is_external` (`boolean`), `meta.external_to_description` (`text`)
- **Why**: Preserves non-null `from_profile_id` / `to_profile_id` invariants required by `rpc_issue_bill`, `rpc_pay_bills`, and cashbook settlements, while allowing `BillListRow`, `BillListCard`, `BillDetailPage`, and `BillPreviewPage` / `InvoicePrintSheet` to display the exact external description.

### 3. Warehouse Stock Deduction on Issue (`rpc_issue_bill`)
When `rpc_issue_bill(p_tenant_id, p_bill_id)` transitions a `draft` bill containing `item_kind = 'stock'` lines to `issued`:
1. Lock the referenced `public.global_stock` rows (`FOR UPDATE`).
2. Verify `available_quantity >= line.quantity` for every stock line (raise a clear error if stock is insufficient).
3. Deduct `global_stock` quantity and insert `stock_movements` rows linked to the bill (`bill_id` / `invoice_no`).
4. Draft creation/editing does not touch `global_stock`.

### 4. Stock Restoration on Void (`rpc_void_bill`)
When `rpc_void_bill` voids an `issued` bill that has `item_kind = 'stock'` lines:
1. Lock the referenced `public.global_stock` rows (`FOR UPDATE`).
2. Restore the deducted quantities back to `public.global_stock`.
3. Insert reversal `stock_movements` rows linked to the voided bill.

---

## Implementation Checklist
1. **Supabase Migration**:
   - Add `manual_warehouse_sale`, `manual_ar`, `manual_ap` to `money_kernel.bill_kind_registry`.
   - Add helper/support for per-tenant `external` profile resolution.
   - Update `rpc_issue_bill` to deduct `global_stock` + log `stock_movements` for `item_kind = 'stock'` lines.
   - Update `rpc_void_bill` to restore `global_stock` + log reversal `stock_movements` for voided stock bills.
2. **Frontend Repository & Payload Mapping**:
   - Update `kernelComposeBillPayload.ts` & `billsRepository.ts` for the new kinds, external party `meta`, and warehouse stock line mapping.
   - Update party display helpers (`BillListRow`, `BillListCard`, `ArBillPartiesBlock`, `ApBillPartiesBlock`, `BillDetailPage`, `BillPreviewPage`) to show `external_from_description` / `external_to_description` when `*_is_external` is true.
3. **Frontend UI**:
   - Wire `+` menu (`Warehouse` / `Descriptive`) on `BillsPage.vue`.
   - Build `WarehouseBillComposePage.vue`, `DescriptiveBillComposePage.vue`, and `useManualBillCompose.ts`; register `/app/bills/compose/warehouse` and `/app/bills/compose/descriptive` routes in `bills_pays/routes/index.ts`.
   - Wire `BillComposeAddLineDialog.vue` and `NetworkStockSearchPanel.vue` into the respective pages.
4. **Verification**:
   - Backend pgTAP tests for `rpc_create_bill` / `rpc_issue_bill` (stock deduction, insufficient stock guard, external party) / `rpc_void_bill` (stock restoration).
   - Frontend Vitest + `vue-tsc` + ESLint checks.
