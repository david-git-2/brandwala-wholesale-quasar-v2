# System Standards Matrix — TradeFlow BD

Reference map of ISO and industry standards for **TradeFlow BD** (`brandwala-wholesale-quasar-v2`), sorted by practical value:
1. **Needed Now** — prevents bugs, financial drift, data corruption, or security leaks.
2. **Good to Have** — improves operational cleanliness, UX, and maintainability.
3. **Overhead (Add Only If Required)** — defer until a concrete legal, customs, bank, or enterprise requirement triggers it.

---

## Quick Map

### 1. Needed Now
| Domain | Standard | Governs in TradeFlow BD |
| :--- | :--- | :--- |
| **Finance** | **IAS 21 (IFRS) — FX Concepts** | Multi-currency rates (`currency_code` vs `txn_currency_code`) & realized FX gain/loss |
| **Data** | **ISO 4217** | Currency codes (`BDT`, `GBP`, `USD`) & decimal/rounding precision |
| **Data** | **ISO 8601 / RFC 3339** | Timezone-safe `timestamptz` / `date` storage & API/export boundaries |
| **Data** | **ITU-T E.164** | Normalized international phone numbers (`+880...`, `+44...`) to prevent duplicates |
| **WMS** | **GS1 / GTIN vs. Code 128** | Separating external retail barcodes (EAN-13/UPC-A) from internal warehouse/lot labels |

### 2. Good to Have
| Domain | Standard | Governs in TradeFlow BD |
| :--- | :--- | :--- |
| **UI / A11y** | **WCAG 2.1/2.2 AA (ISO/IEC 40500)** | Contrast (`check-contrast.mjs`), keyboard nav, focus trapping, `aria-label`s |
| **API / Errors** | **RFC 9457 (Problem Details) / Uniform RPC Errors** | Consistent `{ code, message, details }` error contract for RPCs & Edge Functions |
| **Data** | **ISO 80000-1 (SI Units)** | Explicit canonical units (`kg`, `g`, `ml`) for product/package weights |
| **Data** | **ISO 3166-1 / 3166-2** | Country (`BD`, `GB`) & BD division/district codes |
| **Finance** | **IAS 2 (IFRS) — Inventory Valuation** | Consistent COGS/valuation method (Weighted Average vs. FIFO) & write-off reconciliation |
| **Privacy** | **GDPR / Data Protection Hygiene** | PII minimization in logs/outbox & customer anonymization without breaking ledger history |
| **Data** | **BCP 47 (RFC 5646)** | Locale tags (`en-US`, `bn` / `bn-BD`) |
| **Engineering** | **SemVer & Conventional Commits** | Release versioning (`1.8.1`) & automated changelogs |

### 3. Overhead (Add Only If Required)
| Domain | Standard | Trigger to Adopt |
| :--- | :--- | :--- |
| **Tax / Legal** | **Bangladesh NBR VAT & SD Act 2012 (Mushak-6.3)** | Required only when issuing legally compliant B2B VAT tax invoices |
| **Customs** | **WCO Harmonized System (HS Codes)** | Required only for automated customs duty estimation or formal import manifests |
| **Trade** | **ICC Incoterms® 2020** | Required only when POs/shipments have varying freight/duty/insurance terms (`FOB`, `CIF`, `DDP`) |
| **Payments** | **ISO 20022 (Full Messaging / Concepts)** | Full XML only for direct bank APIs; lightweight `pays.refs` keys only if automating bank/MFS reconciliation |
| **Compliance** | **Formal ISO/IEC 27001 Certification** | Required only when enterprise customers or regulators demand formal certification paperwork |

### 4. Done
| Domain | Standard | Completed Scope |
| :--- | :--- | :--- |
| **Security** | **OWASP ASVS (Level 2) — Technical Controls** | Multi-tenant RLS, Edge Function auth/SSRF/IDOR hardening, immutable audit trails, CI guardrail & pgTAP/Deno test suites |

---

## Tier 1: Needed Now

### 1.2 IAS 21 (IFRS) — Foreign Currency & FX Gain/Loss
- **Applies to:** `supabase/schemas/money_kernel_v2/`, `proxy_purchase`, `bills_pays`.
- **Current state:** `bills` and `pays` track `currency_code` (books currency, default `BDT`), `txn_currency_code`, `books_exchange_rate`, and `books_amount`, with immutability triggers (`22_money_kernel_triggers.sql`) and idempotency keys.
- **Deep-dive focus:** Audit settlement FX differences (bill booking rate vs. payment settlement rate), unrealized FX revaluation on open `GBP` AR/AP, and rounding tolerances.

### 1.3 ISO 4217 — Currency Codes
- **Applies to:** `public.global_currencies`, `money_kernel.bills`, `money_kernel.pays`, `web/src/utils/currency.ts`.
- **Current state:** `BDT` and `GBP` 3-letter codes are used via `global_currencies` FK and `currency_code`; `pays.amount` uses `numeric(18, 4)`.
- **Deep-dive focus:** Verify minor-unit rounding rules per currency and keep all currency symbols/formatting driven by a single registry.

### 1.4 ISO 8601 / RFC 3339 — Dates & Timestamps
- **Applies to:** All Postgres `timestamptz` / `date` columns, Supabase RPCs, Python scrapers/syncs, `web/src/utils/dateTime.ts`.
- **Current state:** DB stores `timestamptz` / `date`; UI formats to `DD/MM/YYYY hh:mm A`.
- **Deep-dive focus:** Audit date-only vs. timestamp boundaries (`payment_date`, reporting ranges in `+06:00` Asia/Dhaka vs. UTC) and ensure CSV/Excel/API exports emit ISO 8601 strings or explicit timezone metadata.

### 1.5 ITU-T E.164 — Phone Numbers
- **Applies to:** Customer, supplier, tenant, and profile phone fields; `web/src/utils/phoneCountryCodes.ts`.
- **Current state:** Country dial codes exist in the UI helper, but DB-level normalization/uniqueness needs verification.
- **Deep-dive focus:** Enforce E.164 normalization (`+8801XXXXXXXXX`) on write and deduplication rules.

### 1.6 GS1 / GTIN vs. Code 128 — Barcodes
- **ISO/IEC 15420 (EAN-13 / UPC-A):** Manufacturer/retail product barcodes from UK suppliers.
- **ISO/IEC 15417 (Code 128) & ISO/IEC 18004 (QR):** Internal warehouse bin, lot, shipment, and shelf labels (`jsbarcode`).
- **Applies to:** Product catalog, `shipment_items`, WMS physical counts, barcode search/scanning.
- **Current state:** Single `barcode` text column on products and `shipment_items`; `jsbarcode` in `web`.
- **Deep-dive focus:** Separate external GTIN from internal SKU/lot barcodes, add GTIN check-digit validation, and handle multi-barcode/variant items cleanly.

---

## Tier 2: Good to Have

### 2.1 WCAG 2.1 / 2.2 Level AA (ISO/IEC 40500)
- **Applies to:** `web/src/css/app.scss`, `scripts/check-contrast.mjs`, Quasar components (`Tf*`), forms/tables/dialogs.
- **Current state:** `check-contrast.mjs` gates `>= 4.5:1` (text) and `>= 3:1` (UI/large) across `platform`, `app`, `shop`, and `investor` scopes in light/dark modes.
- **Deep-dive focus:** Keyboard navigation, focus trapping in dialogs, `aria-label` coverage on icon-only controls, and form error announcements.

### 2.2 RFC 9457 (Problem Details) / Uniform RPC Error Contract
- **Applies to:** Postgres RPCs, Edge Functions, `web/src/utils/tfNotify.ts`, `web/src/utils/appFeedback.ts`.
- **Deep-dive focus:** Standardize error codes/shapes (`code`, `message`, `details`) for idempotency conflicts, validation failures, and RLS/permission errors.

### 2.3 ISO 80000-1 — Units of Measure
- **Applies to:** `product_weight`, `package_weight`, `weight_kg` in shipments, proxy purchase, and UK product syncs.
- **Current state:** Column names mix implicit and explicit units (`product_weight`, `weight_kg`); UK scrapers clean `ml` in names.
- **Deep-dive focus:** Standardize canonical storage units (e.g., grams or kilograms) and explicit unit metadata.

### 2.4 ISO 3166-1 & 3166-2 — Countries & Subdivisions
- **Applies to:** `web/src/utils/phoneCountryCodes.ts`, `web/src/utils/bdAddressService.ts`, supplier/market configs (`GB`, `BD`).
- **Current state:** ISO 3166-1 alpha-2 codes are used in phone country codes and UK sync scripts.
- **Deep-dive focus:** Align BD divisions/districts and supplier origin fields with ISO 3166-1 / 3166-2 codes.

### 2.5 IAS 2 (IFRS) — Inventory Valuation & Landed Cost
- **Applies to:** `costing`, `procurement_stock`, `thrift`.
- **Current state:** Landed cost and proxy-purchase costing modules exist.
- **Deep-dive focus:** Confirm and document the valuation method (Weighted Average vs. FIFO vs. specific identification) and reconcile damaged/stolen write-offs (`damaged_quantity`, `stolen_quantity`) with financial books.

### 2.6 GDPR / Data Protection Hygiene
- **Applies to:** Customer/supplier PII (`people`, `shop`, `thrift`), notifications (`dispatch-notification`), outbox payloads, logs.
- **Deep-dive focus:** PII minimization in logs/outbox, retention rules, and customer anonymization without breaking immutable ledger history.

### 2.7 BCP 47 (RFC 5646) — Language & Locale Tags
- **Applies to:** `web/src/i18n/index.ts` (`en-US`, `bn`), number/date formatting.
- **Current state:** `en-US` and `bn` are configured; `currency.ts` uses `en-IN` / custom Indian grouping for lakh-crore formatting.
- **Deep-dive focus:** Decide whether `bn` should be `bn-BD` and formalize locale-aware formatting rules.

### 2.8 SemVer & Conventional Commits
- **Applies to:** `package.json`, `web/package.json`, `web/src/utils/appReleaseVersion.ts`, git workflow.
- **Current state:** SemVer (`1.8.1`) is used.
- **Deep-dive focus:** Align commit/PR conventions if automated changelogs or release notes are desired.

---

## Tier 3: Overhead (Add Only If Required)

### 3.1 Bangladesh NBR VAT & SD Act 2012 (Mushak-6.3)
- **Applies to:** Tenant profiles, customer profiles, `pdfmake` invoice generation, `bills`.
- **When to adopt:** Only when issuing legally compliant B2B VAT tax invoices requiring BIN, TIN, VAT rate breakdowns, and Mushak-6.3 layouts.

### 3.2 WCO Harmonized System (HS Codes)
- **Applies to:** Inbound UK → BD shipments, `costing`, `proxy_purchase`.
- **When to adopt:** Only when cargo billing moves beyond weight-based rates (`weight_kg`, `cargo_rate_per_kg`) to automated customs duty estimation or formal customs manifests.

### 3.3 ICC Incoterms® 2020
- **Applies to:** Supplier POs, inbound shipments, wholesale/proxy-purchase bills.
- **When to adopt:** Only when shipments regularly vary in who pays freight, insurance, and customs (`EXW`, `FOB`, `CIF`, `DDP`).

### 3.4 ISO 20022 (Payment & Reconciliation Concepts)
- **Applies to:** `money_kernel.pays.refs`, cashbook reconciliation, bank/MFS (bKash/Nagad) settlements.
- **When to adopt:** Full XML only for direct bank host-to-host APIs; adopt lightweight structured `refs` keys only if automating bank/MFS statement matching.

### 3.5 Formal ISO/IEC 27001 Certification
- **Applies to:** Organization-wide security policies, vendor reviews, compliance audits.
- **When to adopt:** Only if enterprise clients, banks, or regulators require formal ISO 27001 certification (technical controls are already covered under Done — OWASP ASVS).

---

## Done

### OWASP ASVS (Level 2) — Technical Controls (`STD-01`)
- **Completed:** `2026-12-30`
- **Implemented:**
  - **RLS & Auth Hardening:** Tenant-scoped RLS policies (`pp_shipment_line`, `cashbook_*`, `books_exchange_rates`, `product_*`, `tenant_permission_versions`, `shop_product_offers`), `anon` least-privilege revocations on legacy void RPCs, and `custom_access_token_hook` stale `tenant_id` stripping (`supabase/migrations/20261230120000_asvs_l2_phase1_rls_and_auth_hardening.sql`).
  - **Edge Function Security:** Auth/secret checks, SSRF/redirect/MIME/size guards, and IDOR checks across `process-money-outbox`, `image-proxy`, `dispatch-notification`, and `cloudinary-delete` with Deno test suites (`supabase/functions/*/index.test.ts`).
  - **Immutable Audit Trails:** Append-only `security_audit_logs` & `tenant_data_purge_logs` (`FORCE ROW LEVEL SECURITY`), membership/permission change triggers, and `money_kernel` void triggers (`supabase/migrations/20261230121500_asvs_l2_phase3_immutable_audit_trails.sql`).
  - **Verification & Guardrails:** pgTAP compliance suite (`supabase/tests/asvs_l2_compliance.sql`), test cases (`docs/test-cases/owasp-asvs-l2-test-cases.md`), and `pnpm run check:tenant-naming` (`scripts/check-no-parent-tenant-id.sh`).
