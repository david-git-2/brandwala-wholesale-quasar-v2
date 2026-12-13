# Customer & Vendor Bills and Payments

Staff raise **customer invoices (AR)** and **vendor bills (AP)**, take or send cash, and apply it so due goes down. The books engine is Money Kernel (module 51). This module is the **desk**: lists, pay screens, credit notes, print.

Commons: `.commons/modules/mod-52-customer-vendor-bills-and-payments.json` (module 52, milestone 14).

This is **not** proxy-purchase store AP/AR lists (module 43), **not** kernel internals (51), **not** Koba/Thrift tills.

## Who and where

- **Users:** Finance with `global_invoice` (bills) and `payments` / `cashbook` (cash).
- **Surface:** `/app/bills`, `/app/payments`, `/app/cashbook` (`web/src/modules/finance/submodules/bills_pays/routes/index.ts`).

| Screen | Path | Code |
| --- | --- | --- |
| Bill list | `/app/bills` | `BillsPage.vue` + `useBillsListInfiniteQuery` → `list_bills_desk_page` |
| Bill detail | `/app/bills/:billId` | `BillDetailPage.vue` → `get_bill_detail_bundle` |
| Pay one bill | `/app/bills/:billId/pay` | `BillPayPage.vue` → `useRecordBillPaymentMutation` |
| CN/DN | `/app/bills/:billId/adjustment` | `BillAdjustmentComposePage.vue` |
| Payments | `/app/payments` | `PaymentsPage.vue` → `paysRepository.listPays` |
| Pay detail | `/app/payments/:payId` | `PayDetailPage.vue` → `public.pays` |

## How money should move

Compose/issue: `rpc_create_bill` / `rpc_issue_bill` (`moneyKernelRepository`). Single-bill pay: `rpc_deposit` (AR collect) then `rpc_pay_bills`. Multi-bill AP payout: `post_ap_payout_with_allocations` or `post_shipment_ap_money_out` when a shipment is on the bill.

Desk reads should go through `list_bills_desk_page` / `get_bill_desk_row` / `get_bill_detail_bundle` (`bills_pays/06b_desk_kernel_bridge.sql`, `100_public_bills_kernel_compat.sql`).

```mermaid
flowchart LR
  Compose[rpc_create_bill] --> Bill[money_kernel.bills]
  Bill --> Issue[rpc_issue_bill]
  Issue --> PayUI[Bill pay / payout]
  PayUI --> KernelPay[rpc_pay_bills]
  PayUI -.-> LegacyPay[post_ap_payout_with_allocations]
  KernelPay --> Settle[bill_settlements]
```

## Rules that must stay true

1. One source bill cannot be billed twice for the same `source_type` + `source_id` + `source_key` while not voided (kernel unique index).
2. Pay amount cannot exceed due (`useBillPayBundleLines` + `rpc_pay_bills`).
3. AP payout must debit a tenant lot the vendor is allowed to receive; AR collect must credit the debtor then allocate.
4. Draft edit only; issued amounts move via CN/DN or void (`rpc_update_draft_bill_v2`, `rpc_void_bill`).
5. Books `tenant_id` isolation.
6. Do not mix Koba/Thrift bills.

## Open gaps

AR collect is two client RPCs (deposit then pay) — crash leaves cash with no allocation. Payments list still reads `public.pays`. Open-bill FIFO query asks for status `partially_paid` while kernel uses `partial`, so remaining due is missing. AP payout RPC is not `rpc_pay_bills`. Invoice brands are table writes. `listBills` has no cursor (`total: rows.length`).

## Tests already in repo

- Vitest: `web/src/modules/finance/submodules/bills_pays/__tests__/billPayAndCollect.spec.ts`, `billAdjustmentAndRefund.spec.ts`.
- pgTAP: `supabase/tests/bills_pays_*.sql`, `golden_bills_pays_*.sql`, `tier1_bills_pays_invariants.sql`, `desk_kernel_bridge.sql`.

Verify: `pnpm run backend:test:bills_pays` and `pnpm --filter web exec vitest run src/modules/finance/submodules/bills_pays`.
