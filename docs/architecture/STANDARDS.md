# System Standards Matrix — TradeFlow BD

Reference map of practical standards for **TradeFlow BD** (`brandwala-wholesale-quasar-v2`), filtered to only what delivers real value:
1. **Needed** — prevents bugs, financial drift, data corruption, or duplicate records.
2. **Good to Have** — improves UX, operational cleanliness, and maintainability.
3. **Done** — already implemented and verified.

---

## Quick Map

### 1. Needed
| # | Domain | Standard | Governs in TradeFlow BD |
| :--- | :--- | :--- | :--- |
| 1.1 | **Data** | **ITU-T E.164** | Normalized international phone numbers (`+880...`, `+44...`) to prevent duplicates |
| 1.2 | **WMS** | **GS1 / GTIN vs. Code 128** | Separating external retail barcodes (EAN-13/UPC-A) from internal warehouse/lot labels |

### 2. Good to Have
| # | Domain | Standard | Governs in TradeFlow BD |
| :--- | :--- | :--- | :--- |
| 2.1 | **API / Errors** | **RFC 9457 / Uniform RPC Errors** | Consistent `{ code, message, details }` error contract for RPCs & Edge Functions |
| 2.2 | **Data** | **ISO 80000-1 (SI Units)** | Explicit canonical units (`kg`, `g`, `ml`) for product/package weights |
| 2.3 | **Finance** | **IAS 2 (IFRS) — Inventory Valuation** | Consistent COGS/valuation method (Weighted Average vs. FIFO) & write-off reconciliation |
| 2.4 | **Privacy** | **Data Protection Hygiene (GDPR-aligned)** | PII minimization in logs/outbox & customer anonymization without breaking ledger history |
| 2.5 | **Data** | **BCP 47 (RFC 5646)** | Locale tags (`en-US`, `bn` / `bn-BD`) & consistent locale formatting |

### 3. Done
| Domain | Standard | Completed Scope |
| :--- | :--- | :--- |
| **Security** | **OWASP ASVS (Level 2) — Technical Controls** | Multi-tenant RLS, Edge Function auth/SSRF/IDOR hardening, immutable audit trails, CI guardrail & pgTAP/Deno test suites |
| **Finance** | **IAS 21 (IFRS) — Foreign Currency & FX Gain/Loss** | Immutable `booking_exchange_rate`, date-effective spot rates, realized FX gain/loss on cash & CN settlements, unrealized FX revaluation (`rpc_fx_unrealized_revaluation`) |
| **Data** | **ISO 4217 — Currency Codes** | `global_currencies` ISO 4217 CHECK constraints & `minor_units` (0/2/3 decimals), SQL/JS half-away-from-zero rounding, single frontend currency registry |
| **Data** | **ISO 3166-1 & 3166-2 — Countries & Subdivisions** | Canonical ISO 3166-1 alpha-2 country/market/origin normalizers (web + Python UK syncs), ISO-aware phone codes, and ISO 3166-2:BD codes (`BD-A`–`BD-H`, `BD-01`–`BD-64`) |
| **Data** | **ISO 8601 / RFC 3339 — Dates & Timestamps** | Canonical `YYYY-MM-DD` / `YYYY-MM-DD HH:mm` UI formatting & RFC 3339 exports (`dateTime.ts`), `Asia/Dhaka` (+06:00) calendar-date reporting boundaries across SQL RPCs & UI date presets, timezone-aware UTC Python syncs, and Vitest/pgTAP tests |
| **UI / A11y** | **WCAG 2.1 / 2.2 Level AA (ISO/IEC 40500)** | Contrast gate (`check:contrast`), document zoom & `lang="en"`, high-contrast `:focus-visible`, overlay focus trap & restore, keyboard tablists, skip-to-content & `main` landmark, 100% icon-only `aria-label` & error `role="alert"` coverage (`check:a11y`), and Vitest suite |

---

## Tier 1: Needed

### 1.1 ITU-T E.164 — Phone Numbers
- **Priority:** Needed
- **Applies to:** Customer, supplier, tenant, and profile phone fields; `web/src/utils/phoneCountryCodes.ts`.
- **Current state:** Country dial codes exist in the UI helper, but DB-level normalization/uniqueness needs verification.
- **Deep-dive focus:** Enforce E.164 normalization (`+8801XXXXXXXXX`) on write and deduplication rules.

### 1.2 GS1 / GTIN vs. Code 128 — Barcodes
- **Priority:** Needed
- **Standards:** ISO/IEC 15420 (EAN-13 / UPC-A) for external supplier/retail barcodes; ISO/IEC 15417 (Code 128) & ISO/IEC 18004 (QR) for internal warehouse/lot/shipment labels (`jsbarcode`).
- **Applies to:** Product catalog, `shipment_items`, WMS physical counts, barcode search/scanning.
- **Current state:** Single `barcode` text column on products and `shipment_items`; `jsbarcode` in `web`.
- **Deep-dive focus:** Separate external GTIN from internal SKU/lot barcodes, add GTIN check-digit validation, and handle multi-barcode/variant items cleanly.

---

## Tier 2: Good to Have

### 2.1 RFC 9457 (Problem Details) / Uniform RPC Error Contract
- **Priority:** Good to Have
- **Applies to:** Postgres RPCs, Edge Functions, `web/src/utils/tfNotify.ts`, `web/src/utils/appFeedback.ts`.
- **Deep-dive focus:** Standardize error codes/shapes (`code`, `message`, `details`) for idempotency conflicts, validation failures, and RLS/permission errors.

### 2.2 ISO 80000-1 — Units of Measure
- **Priority:** Good to Have
- **Applies to:** `product_weight`, `package_weight`, `weight_kg` in shipments, proxy purchase, and UK product syncs.
- **Current state:** Column names mix implicit and explicit units (`product_weight`, `weight_kg`); UK scrapers clean `ml` in names.
- **Deep-dive focus:** Standardize canonical storage units (e.g., grams or kilograms) and explicit unit metadata.

### 2.3 IAS 2 (IFRS) — Inventory Valuation & Landed Cost
- **Priority:** Good to Have
- **Applies to:** `costing`, `procurement_stock`, `thrift`.
- **Current state:** Landed cost and proxy-purchase costing modules exist.
- **Deep-dive focus:** Confirm and document the valuation method (Weighted Average vs. FIFO vs. specific identification) and reconcile damaged/stolen write-offs (`damaged_quantity`, `stolen_quantity`) with financial books.

### 2.4 Data Protection Hygiene (GDPR-aligned)
- **Priority:** Good to Have
- **Applies to:** Customer/supplier PII (`people`, `shop`, `thrift`), notifications (`dispatch-notification`), outbox payloads, logs.
- **Deep-dive focus:** PII minimization in logs/outbox, retention rules, and customer anonymization without breaking immutable ledger history.

### 2.5 BCP 47 (RFC 5646) — Language & Locale Tags
- **Priority:** Good to Have
- **Applies to:** `web/src/i18n/index.ts` (`en-US`, `bn`), number/date formatting.
- **Current state:** `en-US` and `bn` are configured; `currency.ts` uses `en-IN` / custom Indian grouping for lakh-crore formatting.
- **Deep-dive focus:** Decide whether `bn` should be `bn-BD` and formalize locale-aware formatting rules.

---

## Done

### OWASP ASVS (Level 2) — Technical Controls (`STD-01`)
- **Completed:** `2026-12-30`
- **Implemented:**
  - **RLS & Auth Hardening:** Tenant-scoped RLS policies (`pp_shipment_line`, `cashbook_*`, `books_exchange_rates`, `product_*`, `tenant_permission_versions`, `shop_product_offers`), `anon` least-privilege revocations on legacy void RPCs, and `custom_access_token_hook` stale `tenant_id` stripping (`supabase/migrations/20261230120000_asvs_l2_phase1_rls_and_auth_hardening.sql`).
  - **Edge Function Security:** Auth/secret checks, SSRF/redirect/MIME/size guards, and IDOR checks across `process-money-outbox`, `image-proxy`, `dispatch-notification`, and `cloudinary-delete` with Deno test suites (`supabase/functions/*/index.test.ts`).
  - **Immutable Audit Trails:** Append-only `security_audit_logs` & `tenant_data_purge_logs` (`FORCE ROW LEVEL SECURITY`), membership/permission change triggers, and `money_kernel` void triggers (`supabase/migrations/20261230121500_asvs_l2_phase3_immutable_audit_trails.sql`).
  - **Verification & Guardrails:** pgTAP compliance suite (`supabase/tests/asvs_l2_compliance.sql`), test cases (`docs/test-cases/owasp-asvs-l2-test-cases.md`), and `pnpm run check:tenant-naming` (`scripts/check-no-parent-tenant-id.sh`).

### ISO 3166-1 & 3166-2 — Countries & Subdivisions (`STD-09`)
- **Completed:** `2026-12-30`
- **Implemented:**
  - **ISO 3166-1 Alpha-2 Normalization:** Added canonical 249-country registry and alias/name normalizers (`UK` → `GB`, `South Korea` → `KR`, etc.) in `web/src/utils/iso3166.ts` and `python/scripts/uk/product_sync_lib.py`, applied across `productRepository.ts`, `vendorRepository.ts`, and UK supplier sync scripts (`sync_bf_*`, `sync_pc_*`, `sync_wts_*`).
  - **Phone Country Codes:** Exposed `iso` and `DEFAULT_PHONE_COUNTRY_ISO` in `web/src/utils/phoneCountryCodes.ts` and enabled ISO-code filtering in customer phone dropdowns.
  - **ISO 3166-2:BD Subdivisions:** Added official `BD-A`–`BD-H` division codes and `BD-01`–`BD-64` district codes to `web/src/data/bd_address/{divisions,districts}.json`, with lookup/resolution helpers and spelling-alias support in `web/src/utils/bdAddressService.ts`.
  - **Verification:** Covered by `web/src/utils/__tests__/iso3166.spec.ts`, updated product/vendor/costing Vitest suites, and `python/scripts/uk/tests/test_iso3166_normalization.py`.

### IAS 21 (IFRS) — Foreign Currency & FX Gain/Loss (`STD-02`)
- **Completed:** `2026-12-30`
- **Implemented:**
  - **Immutable Initial Recognition:** `rpc_issue_bill` stamps `booking_exchange_rate` from date-effective `fn_resolve_books_rate(..., p_as_of_date => invoice_date)`, guarded by `trg_bills_guard_financial_spine`.
  - **Realized FX Gain/Loss:** `money_kernel.bill_settlements` records `booking_books_rate`, `settlement_books_rate`, and `fx_realized_gain_loss_bdt` on `rpc_pay_bills` (multi-lot weighted rates, zero-drift allocation) and `rpc_apply_document_settlement`; `rpc_void_pays` recalculates `books_exchange_rate` from remaining active settlements.
  - **Unrealized FX Revaluation & Reporting:** `rpc_fx_unrealized_revaluation(p_tenant_id, p_as_of_date)` revalues open foreign AR/AP bills (excluding future-dated bills) and open foreign cash bundles at closing spot rate; `rpc_fx_realized_summary` aggregates realized FX gain/loss.
  - **Verification:** Covered by `supabase/tests/ias21_fx_compliance.sql` (14/14 passing).

### ISO 4217 — Currency Codes (`STD-03`)
- **Completed:** `2026-12-30`
- **Implemented:**
  - **Registry Constraints & Minor Units:** Enforced `^[A-Z]{3}$` code, `minor_units BETWEEN 0 AND 4`, and non-empty symbol on `public.global_currencies`, with corrected ISO 4217 exponents (`0` for `JPY`/`KRW`/`VND`/`CLP`, `3` for `KWD`/`BHD`/`OMR`, `2` for `BDT`/`GBP`/`USD`/`EUR`) and SQL helpers `fn_currency_minor_units` / `fn_round_currency_amount`.
  - **Unified Frontend Currency Registry:** Consolidated formatting, symbol lookup, ISO 4217 validation, and float-safe half-away-from-zero minor-unit rounding in `web/src/utils/currency.ts`, hydrated from `list_global_currencies()` via `useCurrencySymbolMap.ts`.
  - **Verification:** Covered by `supabase/tests/iso4217_currency_compliance.sql` (6/6 passing) and `web/src/utils/__tests__/currency.test.ts` (10/10 passing).

### WCAG 2.1 / 2.2 Level AA (ISO/IEC 40500) (`STD-07`)
- **Completed:** `2026-12-30`
- **Implemented:**
  - **Document, Contrast & Focus:** Added `lang="en"` and removed zoom restrictions (`user-scalable=no` / `maximum-scale=1`) in `web/index.html`; fixed `.q-table thead th` contrast (`--tf-neutral-chrome-text`, 5.44:1), synced `--tf-info` in `scripts/check-contrast.mjs`, and strengthened `:focus-visible` outlines (`2px solid var(--tf-theme-primary)`) in `web/src/css/app.scss`.
  - **Keyboard Navigation & Landmarks:** Added roving `tabindex`, `ArrowLeft`/`ArrowRight`/`Home`/`End` navigation, and `:focus-visible` rings to `TfCraftTabs.vue` and `TfDrawerSectionTabs.vue`; added a `Skip to main content` link and `role="main"` landmark to `WorkspaceShell.vue`.
  - **Dialog Focus Trapping & ARIA:** Added `role="dialog"`, `aria-modal="true"`, `Tab`/`Shift+Tab` focus trap, trigger focus restoration, and keyboard-resizable separator to `AppResizableOverlayPanel.vue`; wired `aria-labelledby`/`aria-describedby`/`role="alertdialog"` across `TfConfirmDialog.vue`, `TfUnsavedLeaveDialog.vue`, and `TfSideSheet.vue`.
  - **Accessible Labels & Error Announcements:** Added `aria-label` across all 554 icon-only `<q-btn>` and 75 `<TfBtn variant="icon">` controls; added `role="alert"` / `aria-live` to `TfQueryState.vue` and all 77 error/negative/offline `<q-banner>` elements.
  - **Verification & Guardrails:** `pnpm run check:contrast` (34/34 pairs passing), `pnpm run check:a11y` (`scripts/check-a11y.mjs`, 0 violations across 760 Vue files), and `web/src/components/ui/__tests__/wcagAccessibility.spec.ts` (5/5 passing).
