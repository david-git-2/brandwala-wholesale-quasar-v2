-- Auth, Login & Membership Security / Logic Test Suite (TC-1.1 .. TC-17)
-- Asserts expected POST-FIX behavior so unfixed bugs fail visibly.
BEGIN;

SELECT plan(30);

CREATE TEMP TABLE auth_tc_ctx (
  t_parent_id       bigint,
  t_child_id        bigint,
  t_child_dead_id   bigint,
  t_inactive_id     bigint,
  t_other_id        bigint,
  u_super           uuid,
  u_owner           uuid,
  u_child_only      uuid,
  u_multi           uuid,
  u_shop            uuid,
  u_inv             uuid,
  u_attacker        uuid,
  u_wildcard        uuid,
  u_proxy           uuid,
  u_unverified      uuid,
  m_multi_parent    bigint,
  m_multi_other     bigint,
  cg_1              bigint,
  cgm_shop          bigint,
  shop_child        bigint,
  shop_inactive     bigint,
  shop_role_id      bigint,
  ppg_1             bigint,
  ppg_2             bigint,
  ppg1_member_id    bigint,
  ppg2_member_id    bigint
);

CREATE TEMP TABLE auth_tc_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._tc_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO auth_tc_results (test_id, passed, detail)
  VALUES (p_id, p_ok, p_detail)
  ON CONFLICT (test_id) DO UPDATE SET passed = EXCLUDED.passed, detail = EXCLUDED.detail;
$$;

CREATE OR REPLACE FUNCTION pg_temp._tc_set_user(p_uid uuid, p_email text, p_verified boolean DEFAULT true)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_uid::text,
      'email', p_email,
      'role', 'authenticated',
      'user_metadata', jsonb_build_object('email_verified', p_verified)
    )::text,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
END;
$$;

-- 1. Seed Fixtures
DO $$
DECLARE
  v_curr_id         bigint;
  v_t_parent        bigint;
  v_t_child         bigint;
  v_t_child_dead    bigint;
  v_t_inactive      bigint;
  v_t_other         bigint;
  v_u_super         uuid := '10000000-0000-0000-0000-000000000001';
  v_u_owner         uuid := '10000000-0000-0000-0000-000000000002';
  v_u_child_only    uuid := '10000000-0000-0000-0000-000000000003';
  v_u_multi         uuid := '10000000-0000-0000-0000-000000000004';
  v_u_shop          uuid := '10000000-0000-0000-0000-000000000005';
  v_u_inv           uuid := '10000000-0000-0000-0000-000000000006';
  v_u_attacker      uuid := '10000000-0000-0000-0000-000000000007';
  v_u_wildcard      uuid := '10000000-0000-0000-0000-000000000008';
  v_u_proxy         uuid := '10000000-0000-0000-0000-000000000009';
  v_u_unverified    uuid := '10000000-0000-0000-0000-000000000010';
  v_m_multi_parent  bigint;
  v_m_multi_other   bigint;
  v_inv_id          bigint;
  v_cg_1            bigint;
  v_cgm_shop        bigint;
  v_shop_child      bigint;
  v_shop_inactive   bigint;
  v_shop_role_id    bigint;
  v_ppg_1           bigint;
  v_ppg_2           bigint;
  v_ppg1_m          bigint;
  v_ppg2_m          bigint;
BEGIN
  SELECT id INTO v_curr_id FROM public.global_currencies ORDER BY id ASC LIMIT 1;
  IF v_curr_id IS NULL THEN
    INSERT INTO public.global_currencies (code, name, symbol)
    VALUES ('BDT', 'Bangladeshi Taka', '৳')
    RETURNING id INTO v_curr_id;
  END IF;

  -- Users in auth.users
  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_u_super,      '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'super@sys.com',   'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_owner,      '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'owner@acme.com',  'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_child_only, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'child@acme.com',  'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_multi,      '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'multi@acme.com',  'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_shop,       '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'buyer@client.com','x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_inv,        '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'ceo@acme.co',     'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_attacker,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'ceo@acme.com',    'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_wildcard,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'axb@acme.com',    'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_proxy,      '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'agent@proxy.com', 'x', now(), '{"provider":"google"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_unverified, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'unverified@acme.com', 'x', NULL, '{"provider":"email"}'::jsonb, '{"email_verified":false}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  -- Tenants
  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('Acme Parent', 'tc-acme', true, NULL)
  RETURNING id INTO v_t_parent;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('Acme Child', 'tc-acme-sub', true, v_t_parent)
  RETURNING id INTO v_t_child;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('Acme Dead Child', 'tc-acme-dead-sub', false, v_t_parent)
  RETURNING id INTO v_t_child_dead;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('Dead Co', 'tc-dead-co', false, NULL)
  RETURNING id INTO v_t_inactive;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('Beta Co', 'tc-beta', true, NULL)
  RETURNING id INTO v_t_other;

  -- Modules on T_PARENT, T_CHILD, T_OTHER
  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES
    (v_t_parent, 'global_shipment', true),
    (v_t_parent, 'investor_portal', true),
    (v_t_parent, 'proxy_purchase',  true),
    (v_t_parent, 'order_management', true),
    (v_t_child,  'global_shipment', true),
    (v_t_child,  'order_management', true),
    (v_t_other,  'order_management', true)
  ON CONFLICT DO NOTHING;

  -- Memberships (disable user triggers briefly for superadmin tenant_id IS NULL seed)
  ALTER TABLE public.memberships DISABLE TRIGGER USER;
  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (NULL, 'super@sys.com', 'superadmin', true);
  ALTER TABLE public.memberships ENABLE TRIGGER USER;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES
    (v_t_parent,   'owner@acme.com', 'owner', true),
    (v_t_inactive, 'owner@acme.com', 'owner', true),
    (v_t_child,    'child@acme.com', 'staff', true);

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_parent, 'multi@acme.com', 'viewer', true)
  RETURNING id INTO v_m_multi_parent;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_other, 'multi@acme.com', 'staff', true)
  RETURNING id INTO v_m_multi_other;

  -- Investor on T_PARENT
  INSERT INTO public.investors (tenant_id, name, email, is_active)
  VALUES (v_t_parent, 'CEO Investor', 'ceo@acme.co', true)
  RETURNING id INTO v_inv_id;

  INSERT INTO public.memberships (tenant_id, email, role, is_active, investor_id)
  VALUES (v_t_parent, 'ceo@acme.co', 'viewer', true, v_inv_id);

  -- Wildcard test memberships (for TC-2.2 / TC-2.3)
  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES
    (v_t_parent, 'a_b@acme.com', 'staff', true),
    (v_t_parent, 'a%b@acme.com', 'staff', true);

  -- Shop fixtures: CG_1 on T_PARENT, shop on T_CHILD & T_INACTIVE
  INSERT INTO public.tenant_roles (tenant_id, scope, name, slug, is_admin, is_active)
  VALUES (v_t_parent, 'shop', 'Buyer Role', 'tc-buyer-role', false, true)
  RETURNING id INTO v_shop_role_id;

  INSERT INTO public.tenant_role_grants (tenant_role_id, module_key, action, allowed)
  VALUES
    (v_shop_role_id, 'order_management', 'view',   true),
    (v_shop_role_id, 'order_management', 'delete', true),
    (v_shop_role_id, 'order_management', 'cancel', true);

  INSERT INTO public.customer_groups (name, tenant_id, is_active)
  VALUES ('Client Group 1', v_t_parent, true)
  RETURNING id INTO v_cg_1;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active, tenant_role_id)
  VALUES (v_cg_1, 'Buyer', 'buyer@client.com', 'staff', true, v_shop_role_id)
  RETURNING id INTO v_cgm_shop;

  INSERT INTO public.customer_group_member_grants (customer_group_member_id, module_key, action, effect)
  VALUES
    (v_cgm_shop, 'order_management', 'create', 'allow'),
    (v_cgm_shop, 'order_management', 'delete', 'deny'),
    (v_cgm_shop, 'order_management', 'cancel', 'deny');

  INSERT INTO public.shops (tenant_id, name, slug, shop_type, order_mode, default_currency_id, buy_currency_id, sell_currency_id, pricing_method, quantity_display_mode, is_active)
  VALUES
    (v_t_child,    'Child Fixed Shop',    'tc-child-shop',    'fixed_price', 'checkout_fixed', v_curr_id, v_curr_id, v_curr_id, 'direct_cost', 'original', true),
    (v_t_inactive, 'Inactive Fixed Shop', 'tc-inactive-shop', 'fixed_price', 'checkout_fixed', v_curr_id, v_curr_id, v_curr_id, 'direct_cost', 'original', true);

  SELECT id INTO v_shop_child    FROM public.shops WHERE tenant_id = v_t_child    AND slug = 'tc-child-shop';
  SELECT id INTO v_shop_inactive FROM public.shops WHERE tenant_id = v_t_inactive AND slug = 'tc-inactive-shop';

  INSERT INTO public.shop_customer_group_access (shop_id, customer_group_id, status, can_browse)
  VALUES
    (v_shop_child,    v_cg_1, true, true),
    (v_shop_inactive, v_cg_1, true, true);

  -- Proxy fixtures: PPG_1 (admin), PPG_2 (staff) on T_PARENT
  DECLARE
    v_prof_ppg1 bigint;
    v_prof_ppg2 bigint;
  BEGIN
    INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name, is_active)
    VALUES (v_t_parent, 'customer', 990001, 'Proxy Group 1', true)
    RETURNING id INTO v_prof_ppg1;

    INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name, is_active)
    VALUES (v_t_parent, 'vendor', 990002, 'Proxy Group 2', true)
    RETURNING id INTO v_prof_ppg2;

    INSERT INTO public.pp_people_group (tenant_id, name, type, profile_id)
    VALUES (v_t_parent, 'Proxy Group 1', 'customer', v_prof_ppg1)
    RETURNING id INTO v_ppg_1;

    INSERT INTO public.pp_people_group (tenant_id, name, type, profile_id)
    VALUES (v_t_parent, 'Proxy Group 2', 'supplier', v_prof_ppg2)
    RETURNING id INTO v_ppg_2;
  END;

  INSERT INTO public.pp_people_group_member (tenant_id, people_group_id, name, email, role, is_active)
  VALUES (v_t_parent, v_ppg_1, 'Proxy Agent', 'agent@proxy.com', 'admin', true)
  RETURNING id INTO v_ppg1_m;

  INSERT INTO public.pp_people_group_member (tenant_id, people_group_id, name, email, role, is_active)
  VALUES (v_t_parent, v_ppg_2, 'Proxy Agent', 'agent@proxy.com', 'staff', true)
  RETURNING id INTO v_ppg2_m;

  INSERT INTO auth_tc_ctx VALUES (
    v_t_parent, v_t_child, v_t_child_dead, v_t_inactive, v_t_other,
    v_u_super, v_u_owner, v_u_child_only, v_u_multi, v_u_shop, v_u_inv, v_u_attacker, v_u_wildcard, v_u_proxy, v_u_unverified,
    v_m_multi_parent, v_m_multi_other,
    v_cg_1, v_cgm_shop, v_shop_child, v_shop_inactive, v_shop_role_id,
    v_ppg_1, v_ppg_2, v_ppg1_m, v_ppg2_m
  );
END $$;

-- 2. Execute Test Cases (each wrapped in exception handling so all 30 report individually)
DO $$
DECLARE
  c auth_tc_ctx%ROWTYPE;
  v_ok boolean;
  v_cnt int;
  v_json jsonb;
  v_rec record;
  v_v1 bigint;
  v_v2 bigint;
BEGIN
  SELECT * INTO c FROM auth_tc_ctx;

  -- TC-1.1: anon must be denied on all 7 login/bootstrap RPCs
  DECLARE
    v_denied_count int := 0;
  BEGIN
    SET LOCAL ROLE anon;
    PERFORM set_config('request.jwt.claims', '', true);

    BEGIN PERFORM * FROM public.check_login_membership('owner@acme.com', 'app'); EXCEPTION WHEN insufficient_privilege THEN v_denied_count := v_denied_count + 1; END;
    BEGIN PERFORM public.get_app_login_bundle('owner@acme.com', 'tc-acme'); EXCEPTION WHEN insufficient_privilege THEN v_denied_count := v_denied_count + 1; END;
    BEGIN PERFORM * FROM public.get_app_bootstrap_context('owner@acme.com', c.t_parent_id, NULL); EXCEPTION WHEN insufficient_privilege THEN v_denied_count := v_denied_count + 1; END;
    BEGIN PERFORM * FROM public.check_shop_login_access('buyer@client.com', c.t_child_id, 'fixed_price'::public.shop_type_enum); EXCEPTION WHEN insufficient_privilege THEN v_denied_count := v_denied_count + 1; END;
    BEGIN PERFORM * FROM public.get_shop_bootstrap_context('buyer@client.com', c.t_child_id, c.cgm_shop, 'fixed_price'::public.shop_type_enum); EXCEPTION WHEN insufficient_privilege THEN v_denied_count := v_denied_count + 1; END;
    BEGIN PERFORM * FROM public.check_proxy_login_access('agent@proxy.com', c.t_parent_id); EXCEPTION WHEN insufficient_privilege THEN v_denied_count := v_denied_count + 1; END;
    BEGIN PERFORM * FROM public.get_proxy_bootstrap_context('agent@proxy.com', c.t_parent_id, c.ppg1_member_id); EXCEPTION WHEN insufficient_privilege THEN v_denied_count := v_denied_count + 1; END;

    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-1.1', v_denied_count = 7, format('denied %s/7 RPCs for anon', v_denied_count));
  END;

  -- TC-1.2: authenticated U_ATTACKER spoofing p_email in app/platform RPCs
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_attacker, 'ceo@acme.com');
    v_ok := true;
    BEGIN
      v_json := public.get_app_login_bundle('owner@acme.com', 'tc-acme');
      IF coalesce((v_json->>'has_match')::boolean, false) THEN
        v_ok := false;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      v_ok := true; -- rejected with error
    END;
    BEGIN
      SELECT * INTO v_rec FROM public.check_login_membership('super@sys.com', 'platform') LIMIT 1;
      IF coalesce(v_rec.has_match, false) THEN
        v_ok := false;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      v_ok := v_ok AND true;
    END;
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-1.2', v_ok, 'p_email spoofing in get_app_login_bundle / check_login_membership');
  END;

  -- TC-1.3: authenticated U_ATTACKER spoofing p_email in shop/proxy RPCs
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_attacker, 'ceo@acme.com');
    v_ok := true;
    BEGIN
      SELECT count(*) INTO v_cnt FROM public.check_shop_login_access('buyer@client.com', c.t_child_id, 'fixed_price'::public.shop_type_enum);
      IF v_cnt > 0 THEN v_ok := false; END IF;
    EXCEPTION WHEN OTHERS THEN
      v_ok := true;
    END;
    BEGIN
      SELECT count(*) INTO v_cnt FROM public.check_proxy_login_access('agent@proxy.com', c.t_parent_id);
      IF v_cnt > 0 THEN v_ok := false; END IF;
    EXCEPTION WHEN OTHERS THEN
      v_ok := v_ok AND true;
    END;
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-1.3', v_ok, 'p_email spoofing in check_shop_login_access / check_proxy_login_access');
  END;

  -- TC-1.4: authenticated U_OWNER calling own get_app_login_bundle
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_owner, 'owner@acme.com');
    v_json := public.get_app_login_bundle('owner@acme.com', 'tc-acme');
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-1.4', coalesce((v_json->>'has_match')::boolean, false) AND (v_json->'bootstrap'->>'member_email') = 'owner@acme.com', 'owner own bundle');
  END;

  -- TC-2.1: Prefix collision ceo@acme.co vs ceo@acme.com
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_attacker, 'ceo@acme.com');
    v_ok := NOT public.membership_email_matches_current_user('ceo@acme.co');
    BEGIN
      v_json := public.get_investor_bootstrap_context(c.t_parent_id);
      v_ok := v_ok AND NOT coalesce((v_json->>'authenticated')::boolean, false);
    EXCEPTION WHEN OTHERS THEN
      v_ok := false;
      v_json := jsonb_build_object('error', SQLERRM);
    END;
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-2.1', v_ok, format('investor_auth=%s', v_json));
  END;

  -- TC-2.2: Underscore wildcard a_b@acme.com vs axb@acme.com
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_wildcard, 'axb@acme.com');
    v_ok := NOT public.membership_email_matches_current_user('a_b@acme.com');
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-2.2', v_ok, 'underscore wildcard');
  END;

  -- TC-2.3: Percent wildcard and blank strings
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_wildcard, 'axb@acme.com');
    v_ok := NOT public.membership_email_matches_current_user('a%b@acme.com')
        AND NOT public.membership_email_matches_current_user('')
        AND NOT public.membership_email_matches_current_user('   ');
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-2.3', v_ok, 'percent wildcard & empty');
  END;

  -- TC-2.4: Exact case-insensitive trimmed match
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_inv, 'ceo@acme.co');
    v_ok := public.membership_email_matches_current_user('  CEO@ACME.CO  ');
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-2.4', v_ok, 'exact trimmed match');
  END;

  -- TC-3.1: shop allow override (order_management, create)
  BEGIN
    SELECT count(*) INTO v_cnt
    FROM public.get_shop_effective_grants(c.t_child_id, c.cgm_shop) g
    WHERE g.module_key = 'order_management' AND g.action = 'create';
    PERFORM pg_temp._tc_record('TC-3.1', v_cnt = 1, format('create grant count=%s', v_cnt));
  END;

  -- TC-3.2: shop deny override (order_management, delete)
  BEGIN
    SELECT count(*) INTO v_cnt
    FROM public.get_shop_effective_grants(c.t_child_id, c.cgm_shop) g
    WHERE g.module_key = 'order_management' AND g.action = 'delete';
    PERFORM pg_temp._tc_record('TC-3.2', v_cnt = 0, format('delete grant count=%s', v_cnt));
  END;

  -- TC-3.3: shop allow + deny -> deny wins (order_management, cancel)
  BEGIN
    SELECT count(*) INTO v_cnt
    FROM public.get_shop_effective_grants(c.t_child_id, c.cgm_shop) g
    WHERE g.module_key = 'order_management' AND g.action = 'cancel';
    PERFORM pg_temp._tc_record('TC-3.3', v_cnt = 0, format('cancel grant count=%s', v_cnt));
  END;

  -- TC-3.4: inactive module filters out allow override
  BEGIN
    ALTER TABLE public.tenant_modules DISABLE TRIGGER USER;
    UPDATE public.tenant_modules SET is_active = false
    WHERE tenant_id = c.t_child_id AND module_key = 'order_management';

    SELECT count(*) INTO v_cnt
    FROM public.get_shop_effective_grants(c.t_child_id, c.cgm_shop) g
    WHERE g.module_key = 'order_management';

    UPDATE public.tenant_modules SET is_active = true
    WHERE tenant_id = c.t_child_id AND module_key = 'order_management';
    ALTER TABLE public.tenant_modules ENABLE TRIGGER USER;

    PERFORM pg_temp._tc_record('TC-3.4', v_cnt = 0, format('inactive module grant count=%s', v_cnt));
  END;

  -- TC-4.1: Inactive tenant excluded from list_tenants_by_membership & get_app_login_bundle
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_owner, 'owner@acme.com');
    SELECT count(*) INTO v_cnt
    FROM public.list_tenants_by_membership(NULL, 'owner@acme.com', NULL) t
    WHERE t.id = c.t_inactive_id;
    v_json := public.get_app_login_bundle('owner@acme.com', 'tc-dead-co');
    RESET ROLE;
    PERFORM pg_temp._tc_record(
      'TC-4.1',
      v_cnt = 0 AND (NOT coalesce((v_json->>'has_match')::boolean, false) OR (v_json->>'error_code') = 'invalid_tenant'),
      format('inactive_count=%s error_code=%s', v_cnt, v_json->>'error_code')
    );
  END;

  -- TC-4.2: Inactive child tenant excluded from inherited_children
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_owner, 'owner@acme.com');
    SELECT count(*) INTO v_cnt
    FROM public.list_tenants_by_membership(NULL, 'owner@acme.com', NULL) t
    WHERE t.id = c.t_child_dead_id;
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-4.2', v_cnt = 0, format('inactive_child_count=%s', v_cnt));
  END;

  -- TC-4.3: get_investor_bootstrap_context rejects deactivated tenant
  BEGIN
    UPDATE public.tenants SET is_active = false WHERE id = c.t_parent_id;
    PERFORM pg_temp._tc_set_user(c.u_inv, 'ceo@acme.co');
    v_ok := false;
    BEGIN
      v_json := public.get_investor_bootstrap_context(c.t_parent_id);
      v_ok := NOT coalesce((v_json->>'authenticated')::boolean, false);
    EXCEPTION WHEN OTHERS THEN
      v_ok := true;
    END;
    RESET ROLE;
    UPDATE public.tenants SET is_active = true WHERE id = c.t_parent_id;
    PERFORM pg_temp._tc_record('TC-4.3', v_ok, 'investor deactivated tenant');
  END;

  -- TC-5.1: get_investor_bootstrap_context rejects when investor_portal module disabled
  BEGIN
    ALTER TABLE public.tenant_modules DISABLE TRIGGER USER;
    UPDATE public.tenant_modules SET is_active = false
    WHERE tenant_id = c.t_parent_id AND module_key = 'investor_portal';
    ALTER TABLE public.tenant_modules ENABLE TRIGGER USER;
    PERFORM pg_temp._tc_set_user(c.u_inv, 'ceo@acme.co');
    BEGIN
      v_json := public.get_investor_bootstrap_context(c.t_parent_id);
      v_ok := NOT coalesce((v_json->>'authenticated')::boolean, false);
    EXCEPTION WHEN OTHERS THEN
      v_ok := false;
      v_json := jsonb_build_object('error', SQLERRM);
    END;
    RESET ROLE;
    ALTER TABLE public.tenant_modules DISABLE TRIGGER USER;
    UPDATE public.tenant_modules SET is_active = true
    WHERE tenant_id = c.t_parent_id AND module_key = 'investor_portal';
    ALTER TABLE public.tenant_modules ENABLE TRIGGER USER;
    PERFORM pg_temp._tc_record('TC-5.1', v_ok, format('res=%s', v_json));
  END;

  -- TC-5.3: get_investor_bootstrap_context returns backend effective_grants when active
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_inv, 'ceo@acme.co');
    BEGIN
      v_json := public.get_investor_bootstrap_context(c.t_parent_id);
      v_ok := coalesce((v_json->>'authenticated')::boolean, false) AND (v_json->'effective_grants') IS NOT NULL;
    EXCEPTION WHEN OTHERS THEN
      v_ok := false;
      v_json := jsonb_build_object('error', SQLERRM);
    END;
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-5.3', v_ok, format('res=%s', v_json));
  END;

  -- TC-6.1: Child-tenant-only user with no slug
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_child_only, 'child@acme.com');
    v_json := public.get_app_login_bundle('child@acme.com', NULL);
    RESET ROLE;
    PERFORM pg_temp._tc_record(
      'TC-6.1',
      (v_json->>'error_code') IS NULL AND (v_json->>'workspace_tenant_id')::bigint = c.t_child_id,
      format('error_code=%s workspace=%s', v_json->>'error_code', v_json->>'workspace_tenant_id')
    );
  END;

  -- TC-6.2: Child-tenant-only user with explicit child slug (strips parent-only modules)
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_child_only, 'child@acme.com');
    v_json := public.get_app_login_bundle('child@acme.com', 'tc-acme-sub');
    RESET ROLE;
    PERFORM pg_temp._tc_record(
      'TC-6.2',
      (v_json->>'error_code') IS NULL
      AND (v_json->>'workspace_tenant_id')::bigint = c.t_child_id
      AND NOT ((v_json->'bootstrap'->'effective_grants') @> '[{"module_key":"global_shipment"}]'::jsonb),
      format('error_code=%s workspace=%s', v_json->>'error_code', v_json->>'workspace_tenant_id')
    );
  END;

  -- TC-6.3: U_OWNER requesting child slug still works
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_owner, 'owner@acme.com');
    v_json := public.get_app_login_bundle('owner@acme.com', 'tc-acme-sub');
    RESET ROLE;
    PERFORM pg_temp._tc_record(
      'TC-6.3',
      (v_json->>'error_code') IS NULL AND (v_json->'bootstrap'->>'member_role') = 'owner',
      format('error_code=%s role=%s', v_json->>'error_code', v_json->'bootstrap'->>'member_role')
    );
  END;

  -- TC-7.1: U_MULTI requesting T_PARENT ('tc-acme') -> viewer
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_multi, 'multi@acme.com');
    v_json := public.get_app_login_bundle('multi@acme.com', 'tc-acme');
    RESET ROLE;
    PERFORM pg_temp._tc_record(
      'TC-7.1',
      (v_json->'login'->>'matched_role') = 'viewer' AND (v_json->'bootstrap'->>'member_role') = 'viewer',
      format('login=%s bootstrap=%s', v_json->'login'->>'matched_role', v_json->'bootstrap'->>'member_role')
    );
  END;

  -- TC-7.2: U_MULTI requesting T_OTHER ('tc-beta') -> both login & bootstrap must be staff
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_multi, 'multi@acme.com');
    v_json := public.get_app_login_bundle('multi@acme.com', 'tc-beta');
    RESET ROLE;
    PERFORM pg_temp._tc_record(
      'TC-7.2',
      (v_json->'login'->>'matched_role') = 'staff'
      AND (v_json->'bootstrap'->>'member_role') = 'staff'
      AND (v_json->'login'->>'member_id')::bigint = c.m_multi_other,
      format('login_role=%s boot_role=%s', v_json->'login'->>'matched_role', v_json->'bootstrap'->>'member_role')
    );
  END;

  -- TC-8.1: Superadmin app login vs get_effective_grants consistency
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_super, 'super@sys.com');
    v_json := public.get_app_login_bundle('super@sys.com', 'tc-acme');
    SELECT count(*) INTO v_cnt FROM public.get_effective_grants(c.t_parent_id);
    RESET ROLE;
    -- Consistent only if either both allow (has_match=true AND v_cnt>0) or both deny (has_match=false AND v_cnt=0)
    v_ok := (coalesce((v_json->>'has_match')::boolean, false) AND v_cnt > 0)
         OR (NOT coalesce((v_json->>'has_match')::boolean, false) AND v_cnt = 0);
    PERFORM pg_temp._tc_record('TC-8.1', v_ok, format('has_match=%s grants_cnt=%s', v_json->>'has_match', v_cnt));
  END;

  -- TC-9.1: proxy admin role preserved at bootstrap
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_proxy, 'agent@proxy.com');
    SELECT * INTO v_rec FROM public.get_proxy_bootstrap_context('agent@proxy.com', c.t_parent_id, c.ppg1_member_id) LIMIT 1;
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-9.1', v_rec.is_admin IS TRUE, format('is_admin=%s', v_rec.is_admin));
  END;

  -- TC-9.2: proxy staff role has is_admin = false
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_proxy, 'agent@proxy.com');
    SELECT * INTO v_rec FROM public.get_proxy_bootstrap_context('agent@proxy.com', c.t_parent_id, c.ppg2_member_id) LIMIT 1;
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-9.2', v_rec.member_id IS NOT NULL AND v_rec.is_admin IS FALSE, format('is_admin=%s', v_rec.is_admin));
  END;

  -- TC-11.1: Parent bump cascades / reflects in child permission version (shop)
  BEGIN
    v_v1 := public.get_tenant_permission_version(c.t_child_id);
    PERFORM public.bump_tenant_permission_version(c.t_parent_id);
    v_v2 := public.get_tenant_permission_version(c.t_child_id);
    PERFORM pg_temp._tc_record('TC-11.1', v_v2 <> v_v1, format('child v1=%s v2=%s', v_v1, v_v2));
  END;

  -- TC-11.2: Parent bump reflects in child permission version (app network owner)
  BEGIN
    v_v1 := public.get_tenant_permission_version(c.t_child_id);
    PERFORM public.bump_tenant_permission_version(c.t_parent_id);
    v_v2 := public.get_tenant_permission_version(c.t_child_id);
    PERFORM pg_temp._tc_record('TC-11.2', v_v2 <> v_v1, format('child v1=%s v2=%s', v_v1, v_v2));
  END;

  -- TC-13: check_shop_login_access with p_tenant_id = NULL excludes inactive tenants
  BEGIN
    -- Deactivate shop_child so only shop_inactive (on inactive tenant) remains active
    UPDATE public.shop_customer_group_access SET status = false WHERE shop_id = c.shop_child;
    PERFORM pg_temp._tc_set_user(c.u_shop, 'buyer@client.com');
    SELECT count(*) INTO v_cnt FROM public.check_shop_login_access('buyer@client.com', NULL, NULL);
    RESET ROLE;
    UPDATE public.shop_customer_group_access SET status = true WHERE shop_id = c.shop_child;
    PERFORM pg_temp._tc_record('TC-13', v_cnt = 0, format('inactive tenant shop rows=%s', v_cnt));
  END;

  -- TC-14: Unverified email rejected by current_user_email()
  BEGIN
    PERFORM pg_temp._tc_set_user(c.u_unverified, 'unverified@acme.com', false);
    v_ok := public.current_user_email() IS NULL;
    RESET ROLE;
    PERFORM pg_temp._tc_record('TC-14', v_ok, 'unverified email should return NULL');
  END;

  -- TC-17: pp_people_group has is_active column for suspension
  BEGIN
    SELECT count(*) INTO v_cnt
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'pp_people_group' AND column_name = 'is_active';
    PERFORM pg_temp._tc_record('TC-17', v_cnt = 1, format('pp_people_group.is_active exists=%s', v_cnt));
  END;
END $$;

-- 3. Emit 30 pgTAP assertions
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-1.1'),  'TC-1.1: anon denied on all 7 login/bootstrap RPCs');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-1.2'),  'TC-1.2: authenticated attacker cannot spoof p_email in app/platform RPCs');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-1.3'),  'TC-1.3: authenticated attacker cannot spoof p_email in shop/proxy RPCs');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-1.4'),  'TC-1.4: authenticated owner succeeds on own get_app_login_bundle');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-2.1'),  'TC-2.1: prefix collision ceo@acme.co vs ceo@acme.com blocked');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-2.2'),  'TC-2.2: underscore wildcard a_b@acme.com vs axb@acme.com blocked');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-2.3'),  'TC-2.3: percent wildcard and blank strings blocked');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-2.4'),  'TC-2.4: exact case-insensitive trimmed match succeeds');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-3.1'),  'TC-3.1: shop allow override included');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-3.2'),  'TC-3.2: shop deny override excluded');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-3.3'),  'TC-3.3: shop allow+deny conflict -> deny wins');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-3.4'),  'TC-3.4: shop inactive module filters out allow override');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-4.1'),  'TC-4.1: inactive tenant excluded from app login');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-4.2'),  'TC-4.2: inactive child tenant excluded from inherited children');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-4.3'),  'TC-4.3: investor bootstrap rejects deactivated tenant');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-5.1'),  'TC-5.1: investor bootstrap rejects disabled investor_portal module');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-5.3'),  'TC-5.3: investor bootstrap returns backend effective_grants');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-6.1'),  'TC-6.1: child-only user logs in with no slug');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-6.2'),  'TC-6.2: child-only user logs in with explicit child slug');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-6.3'),  'TC-6.3: owner requesting child slug still works');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-7.1'),  'TC-7.1: multi-tenant user on T_PARENT gets viewer');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-7.2'),  'TC-7.2: multi-tenant user on T_OTHER gets staff for both login & bootstrap');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-8.1'),  'TC-8.1: superadmin app login and get_effective_grants are consistent');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-9.1'),  'TC-9.1: proxy admin role sets is_admin = true');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-9.2'),  'TC-9.2: proxy staff role sets is_admin = false');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-11.1'), 'TC-11.1: parent permission bump reflects in child version (shop)');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-11.2'), 'TC-11.2: parent permission bump reflects in child version (app)');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-13'),   'TC-13: check_shop_login_access excludes inactive tenants');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-14'),   'TC-14: current_user_email rejects unverified email');
SELECT ok((SELECT passed FROM auth_tc_results WHERE test_id = 'TC-17'),   'TC-17: pp_people_group has is_active column for suspension');

SELECT * FROM finish();

ROLLBACK;
