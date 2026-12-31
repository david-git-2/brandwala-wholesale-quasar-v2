-- People, Customer, Vendor & Membership RPC Gap / Bug-Hunt Test Suite
-- Covers:
--   1. delete_customer_group
--   2. record_vendor_payment_outflow
--   3. upsert_recipient_profile_by_phone & get_recipient_profile_by_phone
--   4. assign_membership_role
--   5. update_membership_name
--   6. find_customer_admin_email_conflict

BEGIN;

SELECT plan(51);

CREATE TEMP TABLE _pcv_ctx (
  tenant_a            bigint,
  tenant_a_child      bigint,
  tenant_b            bigint,
  u_owner_a           uuid,
  u_mgr_a             uuid,
  u_staff_a           uuid,
  u_child_mgr         uuid,
  u_owner_b           uuid,
  m_owner_a           bigint,
  m_mgr_a             bigint,
  m_staff_a           bigint,
  m_child_mgr         bigint,
  m_owner_b           bigint,
  cg_a1               bigint,
  cg_a2               bigint,
  cg_b1               bigint,
  cg_a1_deleted_at    timestamptz,
  vendor_a            bigint,
  role_a_app_ops      bigint,
  role_a_app_admin    bigint,
  role_a_app_inactive bigint,
  role_a_shop         bigint,
  role_b_app          bigint
);

CREATE OR REPLACE FUNCTION pg_temp._set_auth(p_uid uuid, p_email text)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_uid::text,
      'email', p_email,
      'role', 'authenticated',
      'user_metadata', jsonb_build_object('email_verified', true)
    )::text,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp._set_anon()
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'anon', true);
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}'::text, true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.role', 'anon', true);
END;
$$;

-- =========================================================================
-- Fixture Seeding (as superuser / postgres)
-- =========================================================================
DO $$
DECLARE
  v_suffix            text := substr(md5(random()::text), 1, 8);
  v_tenant_a          bigint;
  v_tenant_a_child    bigint;
  v_tenant_b          bigint;
  v_u_owner_a         uuid := '20000000-0000-0000-0000-000000000001';
  v_u_mgr_a           uuid := '20000000-0000-0000-0000-000000000002';
  v_u_staff_a         uuid := '20000000-0000-0000-0000-000000000003';
  v_u_child_mgr       uuid := '20000000-0000-0000-0000-000000000004';
  v_u_owner_b         uuid := '20000000-0000-0000-0000-000000000005';
  v_m_owner_a         bigint;
  v_m_mgr_a           bigint;
  v_m_staff_a         bigint;
  v_m_child_mgr       bigint;
  v_m_owner_b         bigint;
  v_cg_a1             bigint;
  v_cg_a2             bigint;
  v_cg_b1             bigint;
  v_vendor_a          bigint;
  v_role_a_app_ops    bigint;
  v_role_a_app_admin  bigint;
  v_role_a_app_inact  bigint;
  v_role_a_shop       bigint;
  v_role_b_app        bigint;
BEGIN
  INSERT INTO auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
    (v_u_owner_a,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'owner-a@pcv-gaps.test',   'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_mgr_a,     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'mgr-a@pcv-gaps.test',     'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_staff_a,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'staff-a@pcv-gaps.test',   'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_child_mgr, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'child-mgr@pcv-gaps.test', 'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_owner_b,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'owner-b@pcv-gaps.test',   'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  ALTER TABLE public.tenants DISABLE TRIGGER USER;
  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('pgTAP PCV A', 'pgtap-pcv-a-' || v_suffix, true, NULL)
  RETURNING id INTO v_tenant_a;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('pgTAP PCV A Child', 'pgtap-pcv-ac-' || v_suffix, true, v_tenant_a)
  RETURNING id INTO v_tenant_a_child;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('pgTAP PCV B', 'pgtap-pcv-b-' || v_suffix, true, NULL)
  RETURNING id INTO v_tenant_b;
  ALTER TABLE public.tenants ENABLE TRIGGER USER;

  -- Roles for tenant A & B
  INSERT INTO public.tenant_roles (tenant_id, scope, name, slug, is_system, is_admin, is_active)
  VALUES (v_tenant_a, 'app', 'Ops Role', 'pcv-ops-' || v_suffix, false, false, true)
  RETURNING id INTO v_role_a_app_ops;

  INSERT INTO public.tenant_roles (tenant_id, scope, name, slug, is_system, is_admin, is_active)
  VALUES (v_tenant_a, 'app', 'Admin Role', 'pcv-admin-' || v_suffix, false, true, true)
  RETURNING id INTO v_role_a_app_admin;

  INSERT INTO public.tenant_roles (tenant_id, scope, name, slug, is_system, is_admin, is_active)
  VALUES (v_tenant_a, 'app', 'Inactive Role', 'pcv-inactive-' || v_suffix, false, false, false)
  RETURNING id INTO v_role_a_app_inact;

  INSERT INTO public.tenant_roles (tenant_id, scope, name, slug, is_system, is_admin, is_active)
  VALUES (v_tenant_a, 'shop', 'Shop Role', 'pcv-shop-' || v_suffix, false, false, true)
  RETURNING id INTO v_role_a_shop;

  INSERT INTO public.tenant_roles (tenant_id, scope, name, slug, is_system, is_admin, is_active)
  VALUES (v_tenant_b, 'app', 'B Ops Role', 'pcv-b-ops-' || v_suffix, false, false, true)
  RETURNING id INTO v_role_b_app;

  -- Memberships
  INSERT INTO public.memberships (tenant_id, role, is_active, email, name)
  VALUES (v_tenant_a, 'owner'::public.app_role, true, 'owner-a@pcv-gaps.test', 'Owner A')
  RETURNING id INTO v_m_owner_a;

  INSERT INTO public.memberships (tenant_id, role, is_active, email, name)
  VALUES (v_tenant_a, 'manager'::public.app_role, true, 'mgr-a@pcv-gaps.test', 'Manager A')
  RETURNING id INTO v_m_mgr_a;

  INSERT INTO public.memberships (tenant_id, role, is_active, email, name)
  VALUES (v_tenant_a, 'staff'::public.app_role, true, 'staff-a@pcv-gaps.test', 'Staff A')
  RETURNING id INTO v_m_staff_a;

  INSERT INTO public.memberships (tenant_id, role, is_active, email, name)
  VALUES (v_tenant_a_child, 'manager'::public.app_role, true, 'child-mgr@pcv-gaps.test', 'Child Mgr')
  RETURNING id INTO v_m_child_mgr;

  INSERT INTO public.memberships (tenant_id, role, is_active, email, name)
  VALUES (v_tenant_b, 'owner'::public.app_role, true, 'owner-b@pcv-gaps.test', 'Owner B')
  RETURNING id INTO v_m_owner_b;

  -- Customer groups
  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant_a, 'PCV Group A1 ' || v_suffix, true)
  RETURNING id INTO v_cg_a1;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant_a, 'PCV Group A2 ' || v_suffix, true)
  RETURNING id INTO v_cg_a2;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant_b, 'PCV Group B1 ' || v_suffix, true)
  RETURNING id INTO v_cg_b1;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES (v_cg_a2, 'Existing Admin', 'dup-admin@pcv-gaps.test', 'admin'::public.customer_group_role, true);

  -- Vendor + funded cashbook accounts for record_vendor_payment_outflow
  INSERT INTO public.markets (code, name, is_active, is_system, region)
  VALUES ('BD', 'Bangladesh', true, false, 'Asia')
  ON CONFLICT (code) DO NOTHING;

  INSERT INTO public.vendors (tenant_id, name, code, market_code, is_default)
  VALUES (v_tenant_a, 'PCV Vendor A', 'PCVVA' || substr(v_suffix, 1, 4), 'BD', false)
  RETURNING id INTO v_vendor_a;

  INSERT INTO public.cashbook_accounts (
    tenant_id, entity_type, entity_id, currency_code,
    available_balance, pending_balance, locked_balance, account_class
  ) VALUES
    (v_tenant_a, 'vendor', v_vendor_a, 'BDT', 1000.0000, 0, 0, 'profile_custody'::public.cashbook_account_class),
    (v_tenant_a, 'tenant', v_tenant_a, 'BDT', 5000.0000, 0, 0, 'tenant_asset'::public.cashbook_account_class)
  ON CONFLICT (tenant_id, entity_type, entity_id, currency_code)
  DO UPDATE SET available_balance = excluded.available_balance;

  INSERT INTO _pcv_ctx (
    tenant_a, tenant_a_child, tenant_b,
    u_owner_a, u_mgr_a, u_staff_a, u_child_mgr, u_owner_b,
    m_owner_a, m_mgr_a, m_staff_a, m_child_mgr, m_owner_b,
    cg_a1, cg_a2, cg_b1, vendor_a,
    role_a_app_ops, role_a_app_admin, role_a_app_inactive, role_a_shop, role_b_app
  ) VALUES (
    v_tenant_a, v_tenant_a_child, v_tenant_b,
    v_u_owner_a, v_u_mgr_a, v_u_staff_a, v_u_child_mgr, v_u_owner_b,
    v_m_owner_a, v_m_mgr_a, v_m_staff_a, v_m_child_mgr, v_m_owner_b,
    v_cg_a1, v_cg_a2, v_cg_b1, v_vendor_a,
    v_role_a_app_ops, v_role_a_app_admin, v_role_a_app_inact, v_role_a_shop, v_role_b_app
  );
END $$;

GRANT SELECT, UPDATE ON _pcv_ctx TO authenticated, anon;

-- =========================================================================
-- Section 1: delete_customer_group (8 assertions)
-- =========================================================================

-- 1. anon rejected
SELECT pg_temp._set_anon();
SELECT throws_ok(
  format('SELECT public.delete_customer_group(%s)', (SELECT cg_a2 FROM _pcv_ctx)),
  'P0001',
  'Only parent tenant admins can delete customer groups',
  'delete_customer_group rejects anon caller'
);
RESET ROLE;

-- 2. Tenant A staff rejected
SELECT pg_temp._set_auth((SELECT u_staff_a FROM _pcv_ctx), 'staff-a@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.delete_customer_group(%s)', (SELECT cg_a2 FROM _pcv_ctx)),
  'P0001',
  'Only parent tenant admins can delete customer groups',
  'delete_customer_group rejects tenant staff'
);
RESET ROLE;

-- 3. Child-desk manager rejected (must be parent tenant admin)
SELECT pg_temp._set_auth((SELECT u_child_mgr FROM _pcv_ctx), 'child-mgr@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.delete_customer_group(%s)', (SELECT cg_a2 FROM _pcv_ctx)),
  'P0001',
  'Only parent tenant admins can delete customer groups',
  'delete_customer_group rejects child-desk manager'
);
RESET ROLE;

-- 4. Cross-tenant owner rejected
SELECT pg_temp._set_auth((SELECT u_owner_b FROM _pcv_ctx), 'owner-b@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.delete_customer_group(%s)', (SELECT cg_a2 FROM _pcv_ctx)),
  'P0001',
  'Only parent tenant admins can delete customer groups',
  'delete_customer_group rejects cross-tenant owner'
);
RESET ROLE;

-- 5. Nonexistent customer group rejected
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');
SELECT throws_ok(
  'SELECT public.delete_customer_group(999999999)',
  'P0001',
  'Customer group not found',
  'delete_customer_group rejects nonexistent group id'
);

-- 6. Happy path: parent tenant owner soft-deletes cg_a1
SELECT lives_ok(
  format('SELECT public.delete_customer_group(%s)', (SELECT cg_a1 FROM _pcv_ctx)),
  'delete_customer_group succeeds for parent tenant owner'
);
RESET ROLE;

-- 7. Verify soft-delete state (deleted_at IS NOT NULL and is_active = false)
UPDATE _pcv_ctx
SET cg_a1_deleted_at = (SELECT deleted_at FROM public.customer_groups WHERE id = _pcv_ctx.cg_a1);

SELECT ok(
  (SELECT deleted_at IS NOT NULL AND is_active = false
   FROM public.customer_groups
   WHERE id = (SELECT cg_a1 FROM _pcv_ctx)),
  'delete_customer_group sets deleted_at and is_active = false'
);

-- 8. Idempotency: second call on already soft-deleted group succeeds and preserves original deleted_at
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');
SELECT public.delete_customer_group((SELECT cg_a1 FROM _pcv_ctx));
RESET ROLE;

SELECT is(
  (SELECT deleted_at FROM public.customer_groups WHERE id = (SELECT cg_a1 FROM _pcv_ctx)),
  (SELECT cg_a1_deleted_at FROM _pcv_ctx),
  'delete_customer_group is idempotent and preserves original deleted_at'
);

-- =========================================================================
-- Section 2: record_vendor_payment_outflow (7 assertions)
-- =========================================================================

-- 9. Rejects NULL tenant_id
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.record_vendor_payment_outflow(NULL, %s, 100)', (SELECT vendor_a FROM _pcv_ctx)),
  'P0001',
  'Tenant ID and Vendor ID are required.',
  'record_vendor_payment_outflow rejects NULL tenant_id'
);

-- 10. Rejects NULL vendor_id
SELECT throws_ok(
  format('SELECT public.record_vendor_payment_outflow(%s, NULL, 100)', (SELECT tenant_a FROM _pcv_ctx)),
  'P0001',
  'Tenant ID and Vendor ID are required.',
  'record_vendor_payment_outflow rejects NULL vendor_id'
);

-- 11. Rejects non-positive amount
SELECT throws_ok(
  format('SELECT public.record_vendor_payment_outflow(%s, %s, 0)', (SELECT tenant_a FROM _pcv_ctx), (SELECT vendor_a FROM _pcv_ctx)),
  'P0001',
  'Vendor payment amount must be positive.',
  'record_vendor_payment_outflow rejects zero amount'
);
RESET ROLE;

-- 12. BUG-HUNT: anon caller must be rejected with auth/permission error (not 42883 or success)
-- BUG-HUNT: record_vendor_payment_outflow is SECURITY DEFINER granted to anon/PUBLIC with no auth.uid() or tenant membership check.
SELECT pg_temp._set_anon();
SELECT throws_matching(
  format('SELECT public.record_vendor_payment_outflow(%s, %s, 50)', (SELECT tenant_a FROM _pcv_ctx), (SELECT vendor_a FROM _pcv_ctx)),
  '(?i)(not authenticated|unauthorized|access denied|permission denied)',
  'BUG-HUNT: record_vendor_payment_outflow must reject anon with an auth/permission error'
);
RESET ROLE;

-- 13. BUG-HUNT: cross-tenant caller must be rejected with auth/access-denied error
-- BUG-HUNT: record_vendor_payment_outflow has no tenant membership/permission check, allowing cross-tenant callers to reach record_ledger_transaction.
SELECT pg_temp._set_auth((SELECT u_owner_b FROM _pcv_ctx), 'owner-b@pcv-gaps.test');
SELECT throws_matching(
  format('SELECT public.record_vendor_payment_outflow(%s, %s, 50)', (SELECT tenant_a FROM _pcv_ctx), (SELECT vendor_a FROM _pcv_ctx)),
  '(?i)(unauthorized|access denied|permission denied)',
  'BUG-HUNT: record_vendor_payment_outflow must reject cross-tenant caller'
);
RESET ROLE;

-- 14. BUG-HUNT: happy path as owner_a must succeed (currently crashes with 42883 because p_operating_tenant_id is omitted)
-- BUG-HUNT: record_vendor_payment_outflow calls public.record_ledger_transaction without required p_operating_tenant_id argument, causing SQLSTATE 42883 on every valid call.
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');
SELECT lives_ok(
  format(
    'SELECT public.record_vendor_payment_outflow(%s, %s, 250, ''bank_transfer'', ''REF-PCV-1'', ''Vendor payout test'')',
    (SELECT tenant_a FROM _pcv_ctx),
    (SELECT vendor_a FROM _pcv_ctx)
  ),
  'BUG-HUNT: record_vendor_payment_outflow happy path succeeds for authorized tenant owner'
);
RESET ROLE;

-- 15. BUG-HUNT: verify both vendor AP and tenant cash balances were debited by 250
-- BUG-HUNT: dependent on record_vendor_payment_outflow passing p_operating_tenant_id to record_ledger_transaction.
SELECT is(
  (SELECT available_balance FROM public.cashbook_accounts
   WHERE tenant_id = (SELECT tenant_a FROM _pcv_ctx)
     AND entity_type = 'vendor'
     AND entity_id = (SELECT vendor_a FROM _pcv_ctx)
     AND currency_code = 'BDT'),
  750.0000::numeric,
  'BUG-HUNT: record_vendor_payment_outflow debits vendor AP balance from 1000 to 750'
);

-- =========================================================================
-- Section 3: upsert_recipient_profile_by_phone & get_recipient_profile_by_phone (14 assertions)
-- =========================================================================

-- 16. upsert: anon rejected
SELECT pg_temp._set_anon();
SELECT throws_ok(
  format('SELECT public.upsert_recipient_profile_by_phone(%s, ''Anon Recip'', ''01712345678'', NULL, ''Dhaka'')', (SELECT tenant_a FROM _pcv_ctx)),
  'P0001',
  'Not authenticated',
  'upsert_recipient_profile_by_phone rejects anon caller'
);

-- 17. get: anon rejected
SELECT throws_ok(
  format('SELECT public.get_recipient_profile_by_phone(%s, ''01712345678'')', (SELECT tenant_a FROM _pcv_ctx)),
  'P0001',
  'Not authenticated',
  'get_recipient_profile_by_phone rejects anon caller'
);
RESET ROLE;

-- 18. upsert: cross-tenant rejected
SELECT pg_temp._set_auth((SELECT u_owner_b FROM _pcv_ctx), 'owner-b@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.upsert_recipient_profile_by_phone(%s, ''Cross Recip'', ''01712345678'', NULL, ''Dhaka'')', (SELECT tenant_a FROM _pcv_ctx)),
  'P0001',
  'access denied',
  'upsert_recipient_profile_by_phone rejects cross-tenant caller'
);

-- 19. get: cross-tenant rejected
SELECT throws_ok(
  format('SELECT public.get_recipient_profile_by_phone(%s, ''01712345678'')', (SELECT tenant_a FROM _pcv_ctx)),
  'P0001',
  'access denied',
  'get_recipient_profile_by_phone rejects cross-tenant caller'
);
RESET ROLE;

-- 20-22. Validation checks as owner_a
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');

SELECT throws_ok(
  format('SELECT public.upsert_recipient_profile_by_phone(%s, ''   '', ''01712345678'', NULL, ''House 1'')', (SELECT tenant_a FROM _pcv_ctx)),
  'P0001',
  'Recipient name is required',
  'upsert_recipient_profile_by_phone rejects blank name'
);

SELECT throws_ok(
  format('SELECT public.upsert_recipient_profile_by_phone(%s, ''Recip One'', ''01712345678'', NULL, ''   '')', (SELECT tenant_a FROM _pcv_ctx)),
  'P0001',
  'Recipient address is required',
  'upsert_recipient_profile_by_phone rejects blank address'
);

SELECT throws_matching(
  format('SELECT public.upsert_recipient_profile_by_phone(%s, ''Recip One'', ''12345'', NULL, ''House 1'')', (SELECT tenant_a FROM _pcv_ctx)),
  'Invalid BD mobile phone',
  'upsert_recipient_profile_by_phone rejects invalid BD mobile phone'
);

-- 23. Happy path insert with +880 formatted phone & secondary phone
SELECT is(
  (SELECT jsonb_build_object(
    'phone', r ->> 'phone',
    'secondary_phone', r ->> 'secondary_phone',
    'addr_len', jsonb_array_length(r -> 'addresses')
  )
  FROM (
    SELECT public.upsert_recipient_profile_by_phone(
      (SELECT tenant_a FROM _pcv_ctx),
      'Karim Uddin',
      '+880 1712-345678',
      '+8801811223344',
      'House 10, Road 5',
      'Dhaka',
      'Dhanmondi'
    ) AS r
  ) s),
  '{"phone":"01712345678","secondary_phone":"01811223344","addr_len":1}'::jsonb,
  'upsert_recipient_profile_by_phone normalizes primary/secondary phones and creates 1 default address'
);

-- 24. Second upsert with new address appends 2nd address (is_default=true), flips 1st to false, preserves secondary_phone
SELECT is(
  (SELECT jsonb_build_object(
    'secondary_phone', r ->> 'secondary_phone',
    'addr_len', jsonb_array_length(r -> 'addresses'),
    'first_default', (r -> 'addresses' -> 0 ->> 'is_default')::boolean,
    'second_default', (r -> 'addresses' -> 1 ->> 'is_default')::boolean
  )
  FROM (
    SELECT public.upsert_recipient_profile_by_phone(
      (SELECT tenant_a FROM _pcv_ctx),
      'Karim Uddin Updated',
      '01712345678',
      NULL,
      'House 22, Banani',
      'Dhaka',
      'Banani'
    ) AS r
  ) s),
  '{"secondary_phone":"01811223344","addr_len":2,"first_default":false,"second_default":true}'::jsonb,
  'upsert_recipient_profile_by_phone appends new address as default, flips prior default, preserves secondary_phone'
);

-- 25. Third upsert with matching existing address line updates in place without duplicating
SELECT is(
  (SELECT jsonb_build_object(
    'addr_len', jsonb_array_length(r -> 'addresses'),
    'thana', r ->> 'thana'
  )
  FROM (
    SELECT public.upsert_recipient_profile_by_phone(
      (SELECT tenant_a FROM _pcv_ctx),
      'Karim Uddin Updated',
      '8801712345678',
      NULL,
      'House 10, Road 5',
      'Dhaka',
      'Kalabagan'
    ) AS r
  ) s),
  '{"addr_len":2,"thana":"Kalabagan"}'::jsonb,
  'upsert_recipient_profile_by_phone updates matching address line in place without duplicating'
);

-- 26. get_recipient_profile_by_phone finds profile via unnormalized format
SELECT is(
  (public.get_recipient_profile_by_phone((SELECT tenant_a FROM _pcv_ctx), '+880-1712-345678') ->> 'phone'),
  '01712345678',
  'get_recipient_profile_by_phone normalizes lookup phone and returns matching profile'
);
RESET ROLE;

-- 27. Child-desk manager resolves parent-scoped recipient profile
SELECT pg_temp._set_auth((SELECT u_child_mgr FROM _pcv_ctx), 'child-mgr@pcv-gaps.test');
SELECT is(
  (public.get_recipient_profile_by_phone((SELECT tenant_a_child FROM _pcv_ctx), '01712345678') ->> 'tenant_id')::bigint,
  (SELECT tenant_a FROM _pcv_ctx),
  'get_recipient_profile_by_phone resolves parent-scoped recipient profile from child desk'
);

-- 28. Invalid phone format returns NULL gracefully
SELECT is(
  public.get_recipient_profile_by_phone((SELECT tenant_a_child FROM _pcv_ctx), 'not-a-phone'),
  NULL::jsonb,
  'get_recipient_profile_by_phone returns NULL for invalid phone format'
);
RESET ROLE;

-- 29. Cross-tenant isolation: Tenant B owner querying Tenant B with Tenant A phone gets NULL
SELECT pg_temp._set_auth((SELECT u_owner_b FROM _pcv_ctx), 'owner-b@pcv-gaps.test');
SELECT is(
  public.get_recipient_profile_by_phone((SELECT tenant_b FROM _pcv_ctx), '01712345678'),
  NULL::jsonb,
  'get_recipient_profile_by_phone does not leak recipient profiles across tenants'
);
RESET ROLE;

-- =========================================================================
-- Section 4: assign_membership_role (11 assertions)
-- =========================================================================

-- 30. anon rejected
SELECT pg_temp._set_anon();
SELECT throws_ok(
  format('SELECT public.assign_membership_role(%s, %s)', (SELECT m_staff_a FROM _pcv_ctx), (SELECT role_a_app_ops FROM _pcv_ctx)),
  'P0001',
  'Unauthorized',
  'assign_membership_role rejects anon caller'
);
RESET ROLE;

-- 31. Tenant A staff rejected
SELECT pg_temp._set_auth((SELECT u_staff_a FROM _pcv_ctx), 'staff-a@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.assign_membership_role(%s, %s)', (SELECT m_staff_a FROM _pcv_ctx), (SELECT role_a_app_ops FROM _pcv_ctx)),
  'P0001',
  'Unauthorized',
  'assign_membership_role rejects tenant staff'
);
RESET ROLE;

-- 32. Cross-tenant owner rejected
SELECT pg_temp._set_auth((SELECT u_owner_b FROM _pcv_ctx), 'owner-b@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.assign_membership_role(%s, %s)', (SELECT m_staff_a FROM _pcv_ctx), (SELECT role_a_app_ops FROM _pcv_ctx)),
  'P0001',
  'Unauthorized',
  'assign_membership_role rejects cross-tenant owner'
);
RESET ROLE;

-- 33-37. Validation & happy path as owner_a
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');

SELECT throws_ok(
  format('SELECT public.assign_membership_role(999999999, %s)', (SELECT role_a_app_ops FROM _pcv_ctx)),
  'P0001',
  'Membership not found',
  'assign_membership_role rejects nonexistent membership'
);

SELECT throws_ok(
  format('SELECT public.assign_membership_role(%s, 999999999)', (SELECT m_staff_a FROM _pcv_ctx)),
  'P0001',
  'Role not found',
  'assign_membership_role rejects nonexistent role'
);

SELECT throws_ok(
  format('SELECT public.assign_membership_role(%s, %s)', (SELECT m_staff_a FROM _pcv_ctx), (SELECT role_b_app FROM _pcv_ctx)),
  'P0001',
  'Role and Membership must belong to the same tenant',
  'assign_membership_role rejects cross-tenant role'
);

SELECT throws_ok(
  format('SELECT public.assign_membership_role(%s, %s)', (SELECT m_staff_a FROM _pcv_ctx), (SELECT role_a_shop FROM _pcv_ctx)),
  'P0001',
  'Role scope must be app for internal memberships',
  'assign_membership_role rejects shop-scoped role for internal membership'
);

SELECT is(
  (public.assign_membership_role((SELECT m_staff_a FROM _pcv_ctx), (SELECT role_a_app_ops FROM _pcv_ctx))).tenant_role_id,
  (SELECT role_a_app_ops FROM _pcv_ctx),
  'assign_membership_role assigns app-scoped tenant role for owner'
);
RESET ROLE;

-- 38. Manager cannot assign role to owner membership (guard_membership_update blocks it)
SELECT pg_temp._set_auth((SELECT u_mgr_a FROM _pcv_ctx), 'mgr-a@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.assign_membership_role(%s, %s)', (SELECT m_owner_a FROM _pcv_ctx), (SELECT role_a_app_ops FROM _pcv_ctx)),
  'P0001',
  'Managers cannot modify owner or manager memberships',
  'assign_membership_role prevents manager from modifying owner membership'
);

-- 39. BUG-HUNT: Manager must NOT be able to escalate a staff member by assigning an is_admin=true tenant_role
-- BUG-HUNT: assign_membership_role does not prevent managers from assigning is_admin=true tenant_roles to staff, which grants staff user_is_tenant_admin() privileges.
SELECT throws_matching(
  format('SELECT public.assign_membership_role(%s, %s)', (SELECT m_staff_a FROM _pcv_ctx), (SELECT role_a_app_admin FROM _pcv_ctx)),
  '(?i)(unauthorized|admin|cannot|promote|escalat)',
  'BUG-HUNT: assign_membership_role must prevent manager from assigning is_admin=true role to staff'
);
RESET ROLE;

-- 40. BUG-HUNT: Assigning an inactive tenant_role (is_active = false) should be rejected
-- BUG-HUNT: assign_membership_role does not check v_role.is_active = true, allowing assignment of deactivated roles.
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');
SELECT throws_matching(
  format('SELECT public.assign_membership_role(%s, %s)', (SELECT m_staff_a FROM _pcv_ctx), (SELECT role_a_app_inactive FROM _pcv_ctx)),
  '(?i)(inactive|active|disabled|not found)',
  'BUG-HUNT: assign_membership_role must reject inactive tenant_role'
);
RESET ROLE;

-- =========================================================================
-- Section 5: update_membership_name (8 assertions)
-- =========================================================================

-- 41. anon rejected
SELECT pg_temp._set_anon();
SELECT throws_ok(
  format('SELECT public.update_membership_name(%s, ''Hacked'')', (SELECT m_staff_a FROM _pcv_ctx)),
  'P0001',
  'Unauthorized',
  'update_membership_name rejects anon caller'
);
RESET ROLE;

-- 42. Tenant A staff rejected
SELECT pg_temp._set_auth((SELECT u_staff_a FROM _pcv_ctx), 'staff-a@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.update_membership_name(%s, ''Staff Hack'')', (SELECT m_staff_a FROM _pcv_ctx)),
  'P0001',
  'Unauthorized',
  'update_membership_name rejects tenant staff'
);
RESET ROLE;

-- 43. Cross-tenant owner rejected
SELECT pg_temp._set_auth((SELECT u_owner_b FROM _pcv_ctx), 'owner-b@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.update_membership_name(%s, ''Cross Hack'')', (SELECT m_staff_a FROM _pcv_ctx)),
  'P0001',
  'Unauthorized',
  'update_membership_name rejects cross-tenant owner'
);
RESET ROLE;

-- 44. Nonexistent membership rejected
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');
SELECT throws_ok(
  'SELECT public.update_membership_name(999999999, ''Ghost'')',
  'P0001',
  'Membership not found',
  'update_membership_name rejects nonexistent membership'
);
RESET ROLE;

-- 45. Manager cannot rename owner membership
SELECT pg_temp._set_auth((SELECT u_mgr_a FROM _pcv_ctx), 'mgr-a@pcv-gaps.test');
SELECT throws_ok(
  format('SELECT public.update_membership_name(%s, ''Renamed Owner'')', (SELECT m_owner_a FROM _pcv_ctx)),
  'P0001',
  'Unauthorized',
  'update_membership_name rejects manager renaming owner membership'
);

-- 46. Manager can rename staff membership (trims whitespace)
SELECT is(
  (public.update_membership_name((SELECT m_staff_a FROM _pcv_ctx), '  Staff Renamed  ')).name,
  'Staff Renamed',
  'update_membership_name allows manager to rename staff and trims whitespace'
);
RESET ROLE;

-- 47. Owner can rename manager membership
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');
SELECT is(
  (public.update_membership_name((SELECT m_mgr_a FROM _pcv_ctx), 'Manager Renamed')).name,
  'Manager Renamed',
  'update_membership_name allows owner to rename manager membership'
);

-- 48. Blank/whitespace-only name clears name to NULL
SELECT is(
  (public.update_membership_name((SELECT m_mgr_a FROM _pcv_ctx), '   ')).name,
  NULL::text,
  'update_membership_name clears name to NULL when given whitespace-only string'
);
RESET ROLE;

-- =========================================================================
-- Section 6: find_customer_admin_email_conflict (3 assertions)
-- =========================================================================
SELECT pg_temp._set_auth((SELECT u_owner_a FROM _pcv_ctx), 'owner-a@pcv-gaps.test');

-- 49. Returns NULL even when duplicate email exists in tenant (phone is company key; email is unique per group only)
SELECT is(
  public.find_customer_admin_email_conflict((SELECT tenant_a FROM _pcv_ctx), 'dup-admin@pcv-gaps.test'),
  NULL::text,
  'find_customer_admin_email_conflict returns NULL even when email exists in tenant (retired stub)'
);

-- 50. Returns NULL for NULL email
SELECT is(
  public.find_customer_admin_email_conflict((SELECT tenant_a FROM _pcv_ctx), NULL),
  NULL::text,
  'find_customer_admin_email_conflict returns NULL for NULL email'
);

-- 51. Returns NULL when exclusion parameters are supplied
SELECT is(
  public.find_customer_admin_email_conflict(
    (SELECT tenant_a FROM _pcv_ctx),
    'dup-admin@pcv-gaps.test',
    1,
    1,
    (SELECT cg_a2 FROM _pcv_ctx)
  ),
  NULL::text,
  'find_customer_admin_email_conflict returns NULL with exclusion params'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
