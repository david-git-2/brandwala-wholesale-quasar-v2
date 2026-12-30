-- OWASP ASVS Level 2 — Automated Technical Controls Compliance Suite
BEGIN;

SELECT plan(15);

-- 1. TC-RLS-01: pp_shipment_line has RLS enabled
SELECT ok(
  (SELECT c.relrowsecurity
     FROM pg_class c
     JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'pp_shipment_line'),
  'TC-RLS-01: public.pp_shipment_line has RLS enabled'
);

-- 2. TC-RLS-01: anon has no table privileges on pp_shipment_line
SELECT ok(
  NOT has_table_privilege('anon', 'public.pp_shipment_line', 'SELECT')
  AND NOT has_table_privilege('anon', 'public.pp_shipment_line', 'INSERT')
  AND NOT has_table_privilege('anon', 'public.pp_shipment_line', 'UPDATE')
  AND NOT has_table_privilege('anon', 'public.pp_shipment_line', 'DELETE'),
  'TC-RLS-01: anon has no privileges on public.pp_shipment_line'
);

-- 3. TC-RLS-04: void_sales_invoice and void_global_invoice are not executable by anon
SELECT ok(
  NOT has_function_privilege('anon', 'public.void_sales_invoice(bigint)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.void_global_invoice(bigint)', 'EXECUTE'),
  'TC-RLS-04: anon cannot execute void_sales_invoice or void_global_invoice'
);

-- 4. TC-RLS-05: void_sales_invoice rejects unauthenticated caller (42501)
DO $$
DECLARE
  v_err text;
BEGIN
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  BEGIN
    PERFORM public.void_sales_invoice(1);
    RAISE EXCEPTION 'expected_42501_but_succeeded';
  EXCEPTION
    WHEN insufficient_privilege THEN
      v_err := SQLSTATE;
  END;
  PERFORM set_config('role', 'postgres', true);
  IF v_err IS DISTINCT FROM '42501' THEN
    RAISE EXCEPTION 'unexpected error state: %', v_err;
  END IF;
END;
$$;
SELECT pass('TC-RLS-05: void_sales_invoice rejects unauthenticated caller with 42501');

-- 5. TC-RLS-02: No USING (true) / WITH CHECK (true) policies on hardened tenant tables
SELECT ok(
  NOT EXISTS (
    SELECT 1
      FROM pg_policies
     WHERE schemaname = 'public'
       AND tablename IN (
         'cashbook_accounts',
         'cashbook_points',
         'cashbook_point_pots',
         'books_exchange_rates',
         'product_brands',
         'product_categories',
         'tenant_permission_versions'
       )
       AND (
         btrim(COALESCE(qual, '')) = 'true'
         OR btrim(COALESCE(with_check, '')) = 'true'
       )
  ),
  'TC-RLS-02: hardened tenant tables have no USING (true) or WITH CHECK (true) policies'
);

-- 6. TC-RLS-03: shop_product_offers_all_staff is tenant-scoped
SELECT ok(
  EXISTS (
    SELECT 1
      FROM pg_policies
     WHERE schemaname = 'public'
       AND tablename = 'shop_product_offers'
       AND policyname = 'shop_product_offers_all_staff'
       AND qual ILIKE '%has_active_tenant_membership%'
  ),
  'TC-RLS-03: shop_product_offers_all_staff enforces tenant membership'
);

-- 7. TC-AUTH-01: custom_access_token_hook strips stale app_metadata.tenant_id for revoked/unknown users
SELECT ok(
  (
    SELECT NOT ((res->'claims') ? 'tenant_id')
       AND NOT ((res->'claims'->'app_metadata') ? 'tenant_id')
       AND (res->'claims'->'app_metadata'->>'provider') = 'email'
      FROM (
        SELECT public.custom_access_token_hook(
          jsonb_build_object(
            'user_id', '00000000-0000-0000-0000-000000000000',
            'claims', jsonb_build_object(
              'email', 'revoked-nonexistent-user@example.invalid',
              'tenant_id', 999999,
              'app_metadata', jsonb_build_object('tenant_id', 999999, 'provider', 'email')
            )
          )
        ) AS res
      ) s
  ),
  'TC-AUTH-01: custom_access_token_hook strips stale tenant_id and app_metadata.tenant_id'
);

-- 8. TC-AUD-01: security_audit_logs has RLS enabled and FORCED
SELECT ok(
  (SELECT c.relrowsecurity AND c.relforcerowsecurity
     FROM pg_class c
     JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'security_audit_logs'),
  'TC-AUD-01: public.security_audit_logs has RLS enabled and forced'
);

-- 9. TC-AUD-01: authenticated cannot INSERT, UPDATE, or DELETE security_audit_logs directly
SELECT ok(
  NOT has_table_privilege('authenticated', 'public.security_audit_logs', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.security_audit_logs', 'UPDATE')
  AND NOT has_table_privilege('authenticated', 'public.security_audit_logs', 'DELETE'),
  'TC-AUD-01: authenticated has no direct INSERT/UPDATE/DELETE privilege on security_audit_logs'
);

-- 10. TC-AUD-02: security_audit_logs is append-only (UPDATE raises 42501)
INSERT INTO public.security_audit_logs (
  tenant_id, event_category, action, target_table, target_id, reason
) VALUES (
  NULL, 'admin', 'asvs_test_insert', 'public.tenants', 'test-1', 'pgTAP immutability test'
);

SELECT throws_ok(
  $$UPDATE public.security_audit_logs SET reason = 'tampered' WHERE action = 'asvs_test_insert'$$,
  '42501',
  NULL,
  'TC-AUD-02: UPDATE on public.security_audit_logs is blocked'
);

-- 11. TC-AUD-02: security_audit_logs is append-only (DELETE raises 42501)
SELECT throws_ok(
  $$DELETE FROM public.security_audit_logs WHERE action = 'asvs_test_insert'$$,
  '42501',
  NULL,
  'TC-AUD-02: DELETE on public.security_audit_logs is blocked'
);

-- 12. TC-AUD-03: tenant_data_purge_logs has FORCE RLS and immutability trigger
SELECT ok(
  (SELECT c.relforcerowsecurity
     FROM pg_class c
     JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'tenant_data_purge_logs')
  AND EXISTS (
    SELECT 1
      FROM pg_trigger t
      JOIN pg_class c ON c.oid = t.tgrelid
     WHERE c.relname = 'tenant_data_purge_logs'
       AND t.tgname = 'trg_tenant_data_purge_logs_immutable'
  ),
  'TC-AUD-03: public.tenant_data_purge_logs has FORCE RLS and immutability trigger'
);

-- 13. TC-AUD-04: Permission mutation on public.memberships writes an immutable audit log entry
CREATE TEMP TABLE _asvs_audit_before AS
SELECT COALESCE(max(id), 0) AS max_id FROM public.security_audit_logs;

DO $$
DECLARE
  v_admin_email text;
  v_target_id   bigint;
BEGIN
  SELECT email INTO v_admin_email
    FROM public.memberships
   WHERE is_active = true AND role = 'superadmin'
   ORDER BY id LIMIT 1;

  IF v_admin_email IS NULL THEN
    SELECT email INTO v_admin_email
      FROM public.memberships
     WHERE is_active = true AND role = 'owner'
     ORDER BY id LIMIT 1;
  END IF;

  SELECT id INTO v_target_id
    FROM public.memberships
   WHERE tenant_id IS NOT NULL
   ORDER BY id LIMIT 1;

  PERFORM set_config('request.jwt.claims', jsonb_build_object('email', v_admin_email, 'role', 'authenticated')::text, true);
  UPDATE public.memberships
     SET updated_at = updated_at + interval '1 second'
   WHERE id = v_target_id;
  PERFORM set_config('request.jwt.claims', '', true);
END;
$$;

SELECT ok(
  EXISTS (
    SELECT 1
      FROM public.security_audit_logs sal
     WHERE sal.id > (SELECT max_id FROM _asvs_audit_before)
       AND sal.event_category = 'permission'
       AND sal.action = 'update'
       AND sal.target_table = 'public.memberships'
       AND sal.before_state IS NOT NULL
       AND sal.after_state IS NOT NULL
  ),
  'TC-AUD-04: updating public.memberships automatically records a permission audit log row with before/after state'
);

-- 14. TC-AUD-05: Audit triggers exist on permission/admin tables
SELECT ok(
  (
    SELECT count(*) = 6
      FROM pg_trigger t
     WHERE NOT t.tgisinternal
       AND t.tgname IN (
         'trg_audit_memberships',
         'trg_audit_membership_grants',
         'trg_audit_tenant_roles',
         'trg_audit_tenant_role_grants',
         'trg_audit_tenants',
         'trg_audit_tenant_module_submodules'
       )
  ),
  'TC-AUD-05: audit triggers are attached to all 6 permission and admin tables'
);

-- 15. TC-AUD-05: Money kernel void audit & voided_by stamper triggers exist
SELECT ok(
  (
    SELECT count(*) = 4
      FROM pg_trigger t
     WHERE NOT t.tgisinternal
       AND t.tgname IN (
         'trg_audit_mk_pays_void',
         'trg_audit_mk_bills_void',
         'trg_audit_mk_settlements_delete',
         'trg_pays_stamp_voided_by'
       )
  ),
  'TC-AUD-05: money_kernel void audit and voided_by stamper triggers are attached'
);

SELECT * FROM finish();
ROLLBACK;
