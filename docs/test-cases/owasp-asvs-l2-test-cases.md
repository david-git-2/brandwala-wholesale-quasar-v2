# OWASP ASVS Level 2 — Security & Compliance Test Cases

Companion test plan to [STANDARDS.md](file:///Users/daviditc/Documents/personal_projects/brandwala-wholesale-quasar-v2/docs/architecture/STANDARDS.md) (§1.1 OWASP ASVS Level 2).

---

## 1. Multi-Tenant RLS & Legacy RPC Authorization (`supabase/tests/asvs_l2_compliance.sql`)

### 1.1 Row-Level Security Coverage & Tenant Scoping
* **TC-RLS-01 — `public.pp_shipment_line` RLS enabled & `anon` locked out:**
  * **Setup:** Inspect `pg_class.relrowsecurity` and `has_table_privilege('anon', 'public.pp_shipment_line', ...)`.
  * **Expected:** `relrowsecurity = true`; `anon` has no `SELECT`, `INSERT`, `UPDATE`, or `DELETE` privileges; `authenticated` can only `SELECT` rows matching `has_active_tenant_membership(tenant_id)`.
* **TC-RLS-02 — No `USING (true)` or `WITH CHECK (true)` on hardened tenant tables:**
  * **Setup:** Query `pg_policies` for `cashbook_accounts`, `cashbook_points`, `cashbook_point_pots`, `books_exchange_rates`, `product_brands`, `product_categories`, and `tenant_permission_versions`.
  * **Expected:** Zero policies have bare `true` in `qual` or `with_check`; all enforce `has_active_tenant_membership(tenant_id)` or `user_can_manage_books_tenant(tenant_id)`.
* **TC-RLS-03 — `shop_product_offers` staff writes are tenant-scoped:**
  * **Setup:** Inspect `shop_product_offers_all_staff` policy definition on `public.shop_product_offers`.
  * **Expected:** Policy joins `public.shops` and enforces `has_active_tenant_membership(s.tenant_id)` (no bare `auth.role() = 'authenticated'`).

### 1.2 Legacy Void RPCs & `anon` Least Privilege
* **TC-RLS-04 — `void_sales_invoice` / `void_global_invoice` revoked from `anon`:**
  * **Setup:** Check `has_function_privilege('anon', 'public.void_sales_invoice(bigint)', 'EXECUTE')` and `public.void_global_invoice(bigint)`.
  * **Expected:** Both return `false`.
* **TC-RLS-05 — `void_sales_invoice` rejects unauthenticated calls (`42501`):**
  * **Setup:** Switch local role to `authenticated` with unset `request.jwt.claim.sub` (`auth.uid() IS NULL`) and call `public.void_sales_invoice(1)`.
  * **Expected:** Raises SQLSTATE `42501` (`Not authenticated`).

### 1.3 Auth Hook & Session Tenant Binding
* **TC-AUTH-01 — `custom_access_token_hook` strips stale `app_metadata.tenant_id`:**
  * **Setup:** Invoke `public.custom_access_token_hook(...)` with a revoked/non-existent email whose input claims contain `tenant_id: 999999` and `app_metadata.tenant_id: 999999`.
  * **Expected:** Returned `claims` contains neither top-level `tenant_id` nor `app_metadata.tenant_id`, while preserving unrelated `app_metadata` keys (e.g. `provider`).

---

## 2. Edge Function Security Test Cases (`supabase/functions/*/index.test.ts`)

### 2.1 `process-money-outbox` (`verify_jwt = false`)
* **TC-EF-01 — Rejects unauthenticated or wrong-secret requests:**
  * **Setup:** `POST /functions/v1/process-money-outbox` with no auth header, and with `Authorization: Bearer wrong-secret`.
  * **Expected:** Returns `401 Unauthorized` without calling `process_money_kernel_outbox_batch`.
* **TC-EF-02 — Accepts dedicated `OUTBOX_WORKER_SECRET` via `X-Outbox-Secret`:**
  * **Setup:** `OUTBOX_WORKER_SECRET` set; `POST` with matching `X-Outbox-Secret` header.
  * **Expected:** Returns `200` and invokes RPC with clamped `limit`.
* **TC-EF-03 — Accepts `SUPABASE_SERVICE_ROLE_KEY` Bearer token for internal cron:**
  * **Setup:** `OUTBOX_WORKER_SECRET` unset; `POST` with `Authorization: Bearer <service_role_key>`.
  * **Expected:** Returns `200`.

### 2.2 `image-proxy` (`verify_jwt = false`)
* **TC-EF-04 — Blocks SSRF via HTTP 302 redirect to metadata IP:**
  * **Setup:** Public URL responds with `302 Location: http://169.254.169.254/latest/meta-data/`.
  * **Expected:** Returns `400` and never fetches `169.254.169.254`.
* **TC-EF-05 — Blocks decimal, hex, and CGNAT IPv4 encodings:**
  * **Setup:** Request `http://2130706433/a.png`, `http://0x7f000001/a.png`, `http://100.64.0.1/a.png`.
  * **Expected:** Returns `400` for all three without issuing upstream `fetch`.
* **TC-EF-06 — Blocks `image/svg+xml` XSS & sets hardening headers:**
  * **Setup:** Upstream returns `content-type: image/svg+xml` (rejected) vs `image/jpeg` (allowed).
  * **Expected:** `image/svg+xml` returns `415`; valid `image/jpeg` includes `x-content-type-options: nosniff` and `content-security-policy: sandbox; default-src 'none'`.
* **TC-EF-07 — Enforces 15 MB content-length cap:**
  * **Setup:** Upstream returns `content-length: 20000000` with `image/jpeg`.
  * **Expected:** Returns `413` and cancels upstream stream.
* **TC-EF-08 — Enforces optional `IMAGE_PROXY_HMAC_SECRET` and `IMAGE_PROXY_ALLOWED_HOSTS`:**
  * **Setup:** Set `IMAGE_PROXY_HMAC_SECRET` and call without `exp`/`sig` → `401`. Set `IMAGE_PROXY_ALLOWED_HOSTS=res.cloudinary.com` and request `https://evil.example/a.jpg` → `403`.
  * **Expected:** Fail-closed enforcement when configured.

### 2.3 `cloudinary-delete` (`verify_jwt = true`)
* **TC-EF-09 — Blocks cross-tenant shipment image deletion (IDOR):**
  * **Setup:** Authenticated user requests deletion of `shipment-999/item.jpg` where RLS-scoped query on `global_shipments` returns `null`.
  * **Expected:** Returns `403 Forbidden` and never calls Cloudinary destroy API.
* **TC-EF-10 — Blocks thrift folder deletion without active tenant membership:**
  * **Setup:** Authenticated user with no active row in `public.memberships` requests deletion of `thrift_stocks/a.jpg`.
  * **Expected:** Returns `403 Forbidden` and never calls Cloudinary destroy API.

### 2.4 `dispatch-notification` (`verify_jwt = false`)
* **TC-EF-11 — Accepts dedicated `NOTIFICATION_DISPATCH_SECRET` & masks `fcm_token`:**
  * **Setup:** `NOTIFICATION_DISPATCH_SECRET` set; `POST` with `X-Dispatch-Secret` header; user has active FCM subscription `fcm-token-secret-123456`.
  * **Expected:** Returns `200`; `results[0].token` is masked (`fcm-...3456`) and never echoes the raw token.

---

## 3. Immutable Security & Financial Void Audit Trails (`supabase/tests/asvs_l2_compliance.sql`)

* **TC-AUD-01 — `security_audit_logs` RLS enabled, forced, and write-revoked for `authenticated`:**
  * **Setup:** Inspect `relrowsecurity`, `relforcerowsecurity`, and `has_table_privilege('authenticated', 'public.security_audit_logs', 'INSERT'|'UPDATE'|'DELETE')`.
  * **Expected:** Both RLS flags are `true`; `authenticated` has no `INSERT`, `UPDATE`, or `DELETE` privilege.
* **TC-AUD-02 — `security_audit_logs` is append-only (blocks `UPDATE` & `DELETE`):**
  * **Setup:** Insert an audit row, then attempt `UPDATE` and `DELETE` on it.
  * **Expected:** Both raise SQLSTATE `42501` (`append-only`).
* **TC-AUD-03 — `tenant_data_purge_logs` is append-only & `FORCE ROW LEVEL SECURITY`:**
  * **Setup:** Verify `relforcerowsecurity = true` and `trg_tenant_data_purge_logs_immutable` exists on `public.tenant_data_purge_logs`.
  * **Expected:** Both present.
* **TC-AUD-04 — Permission change on `public.memberships` auto-logs to `security_audit_logs`:**
  * **Setup:** Update an existing `public.memberships` row (`updated_at = now() + interval '1 second'`) inside a rolled-back test transaction.
  * **Expected:** A new row appears in `public.security_audit_logs` with `event_category = 'permission'`, `action = 'update'`, `target_table = 'public.memberships'`, and non-null `before_state` & `after_state`.
* **TC-AUD-05 — Money kernel void triggers & `voided_by` stamper attached:**
  * **Setup:** Verify `trg_pays_stamp_voided_by`, `trg_audit_mk_pays_void`, `trg_audit_mk_bills_void`, and `trg_audit_mk_settlements_delete` exist on `money_kernel` tables.
  * **Expected:** All triggers present and enabled.

---

## 4. CI Guardrail (`scripts/check-no-parent-tenant-id.sh`)

* **TC-CI-01 — Does not fail open when `rg` is unavailable:**
  * **Setup:** Run `pnpm run check:tenant-naming` on a host without `rg` installed.
  * **Expected:** Falls back to `grep -rnE`, reports real matches with non-zero exit code `1` (or exits `0` with `ok (grep)` only when clean), never silently swallowing `command not found`.

---

## 5. How to Run

```bash
# 1. Database & RLS / Audit pgTAP compliance suite
node scripts/test-backend.mjs --file supabase/tests/asvs_l2_compliance.sql --verbose

# 2. Edge Function Deno security test suite
deno test --no-check --allow-env \
  supabase/functions/process-money-outbox/index.test.ts \
  supabase/functions/image-proxy/index.test.ts \
  supabase/functions/dispatch-notification/index.test.ts \
  supabase/functions/cloudinary-delete/index.test.ts

# 3. Tenant-naming CI guardrail
pnpm run check:tenant-naming
```
