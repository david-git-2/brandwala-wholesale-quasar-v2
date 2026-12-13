# Treasury & Financial Reporting

Owners need **one screen** for cash in, who still owes, the invoice book, shipment profit, and month money position — without Excel. Numbers must match Money Kernel bills and lots (modules 51–53), not a second `public.pays` book.

Commons: `.commons/modules/mod-54-treasury-financial-reporting.json` (module 54, milestone 14).

This is **not** the bills desk (52), **not** cashbook points (53), **not** proxy-purchase margin reports (68).

## Who and where

- **Users:** Owners / finance with `reporting_treasury` on `/app/finance/reports`.
- **Hub:** `ReportsOverviewPage.vue`.
- **Guard:** `reporting_treasury`. Some RPCs still check `cashbook` view (`get_tenant_cash_in_report`).

| Report | Path | RPC |
| --- | --- | --- |
| Cash in | `/app/finance/reports/cash-in` | `get_tenant_cash_in_report` |
| Customers / dues | `/app/finance/reports/customers` | `list_customers_report`, `get_customer_report_header`, `list_customer_report_section` |
| Invoice book | `/app/finance/reports/invoice-book` | `get_tenant_invoice_book_report` |
| Shipment | `/app/finance/reports/shipment-report` | `list_inbound_shipments_workspace`, `get_tenant_shipment_report_detail` |
| Money position | `/app/finance/reports/month-snapshot` | `get_tenant_month_snapshot_report` |

SQL for customers: `supabase/schemas/reporting/01_customer_report_rpcs.sql`. Cash-in / invoice book / snapshot still live in `public.sql`.

Legacy routes under `/app/accounting/*` redirect. `reports/wallet` and `reports/courier-cod` redirect away. `ShipmentProfitReportPage.vue` is **not** routed (`reports/shipment-profit` → shipment report). `get_customer_dues_report` is only called from `financeReportsRepository` — no page.

```mermaid
flowchart LR
  Hub[Reports hub] --> CashIn[public.pays]
  Hub --> Customers[public.bills due + BDT cashbook_accounts]
  Hub --> InvoiceBook[public invoice book]
  Hub --> Snapshot[month KPIs]
  Kernel[money_kernel.pays / bills] -.-> CashIn
```

## Rules that must stay true

1. Cross-tenant: Tenant B cannot read Tenant A reports (`reporting_treasury_b6_bug_hunt.sql`).
2. Voided / reversed cash must not sit in cash-in totals (B6).
3. Dhaka calendar day for “today”, not a UTC day that splits the till (B6 date bounds).
4. Shipment COGS vs sales follow S54 goldens (`shipment_s54_report_golden.sql`).
5. Do not mix Koba/Thrift.

## Open gaps

Cash-in reads `public.pays`. Customer `still_due` sums `public.bills` with `invoice_status = issued` only (kernel `partial` / kernel bills missing). Store credit is BDT `cashbook_accounts`. Cash-in auth is `cashbook` not `reporting_treasury`. UI date range is browser local midnight → ISO. B6 fixtures insert `public.pays`, so kernel-empty cash-in still passes. Dead dues RPC and profit page.

## Tests already in repo

- pgTAP: `supabase/tests/reporting_treasury_b6_bug_hunt.sql`, `shipment_s54_report_golden.sql`, `shipment_s45_report_golden.sql`.
- Vitest: `useShipmentReportView.goldenS54.test.ts` (via `pnpm run verify:money`).

Verify: `node scripts/test-backend.mjs --file supabase/tests/reporting_treasury_b6_bug_hunt.sql`.
