-- Install pgTAP proxy_purchase test helpers & smoke-test people/portal bootstrap.

CREATE OR REPLACE FUNCTION public._test_pp_auth(
  p_email text,
  p_sub text DEFAULT '00000000-0000-0000-0000-000000000010'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, auth
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object(
      'email', lower(trim(p_email)),
      'sub', p_sub,
      'role', 'authenticated'
    )::text,
    true
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._test_pp_auth_staff()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, auth
AS $$
BEGIN
  PERFORM public._test_pp_auth(
    'pgtap+pp.staff@kernel.test',
    '00000000-0000-0000-0000-000000000011'
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._test_pp_auth_customer()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, auth
AS $$
BEGIN
  PERFORM public._test_pp_auth(
    'pgtap+pp.customer@kernel.test',
    '00000000-0000-0000-0000-000000000012'
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._test_pp_auth_supplier()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, auth
AS $$
BEGIN
  PERFORM public._test_pp_auth(
    'pgtap+pp.supplier@kernel.test',
    '00000000-0000-0000-0000-000000000013'
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._test_pp_bootstrap()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, auth
AS $$
DECLARE
  v_slug text := 'pgtap-pp-' || substr(md5(random()::text), 1, 10);
  v_staff_email text := 'pgtap+pp.staff@kernel.test';
  v_customer_email text := 'pgtap+pp.customer@kernel.test';
  v_supplier_email text := 'pgtap+pp.supplier@kernel.test';
  v_tenant_id bigint;
  v_customer_group jsonb;
  v_supplier_group jsonb;
  v_cargo_group jsonb;
  v_customer_member jsonb;
  v_supplier_member jsonb;
BEGIN
  ALTER TABLE public.tenants DISABLE TRIGGER USER;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('pgTAP Proxy Purchase', v_slug, true, NULL)
  RETURNING id INTO v_tenant_id;

  ALTER TABLE public.tenants ENABLE TRIGGER USER;

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES (v_tenant_id, 'proxy_purchase', true)
  ON CONFLICT DO NOTHING;

  INSERT INTO auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data
  )
  VALUES
    ('00000000-0000-0000-0000-000000000011', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_staff_email, '', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
    ('00000000-0000-0000-0000-000000000012', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_customer_email, '', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
    ('00000000-0000-0000-0000-000000000013', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_supplier_email, '', now(), now(), now(), '{}'::jsonb, '{}'::jsonb)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_tenant_id, 'owner'::public.app_role, true, v_staff_email);

  PERFORM public._test_pp_auth_staff();

  PERFORM public.upsert_profile_for_party(
    v_tenant_id,
    'tenant'::public.profile_party_type,
    v_tenant_id,
    'pgTAP Tenant Book',
    NULL,
    NULL,
    '+880',
    NULL,
    false,
    NULL,
    true,
    NULL
  );

  v_customer_group := public.create_pp_people_group(v_tenant_id, 'pgTAP Customer Group', 'customer', 10);
  v_supplier_group := public.create_pp_people_group(v_tenant_id, 'pgTAP Supplier Group', 'supplier', 0);
  v_cargo_group := public.create_pp_people_group(v_tenant_id, 'pgTAP Cargo Group', 'cargo', 0);

  v_customer_member := public.create_pp_people_group_member(
    v_tenant_id,
    (v_customer_group ->> 'id')::bigint,
    'pgTAP Customer Admin',
    v_customer_email,
    'admin'
  );

  v_supplier_member := public.create_pp_people_group_member(
    v_tenant_id,
    (v_supplier_group ->> 'id')::bigint,
    'pgTAP Supplier Admin',
    v_supplier_email,
    'admin'
  );

  RETURN jsonb_build_object(
    'tenant_id', v_tenant_id,
    'staff_email', v_staff_email,
    'customer_group_id', (v_customer_group ->> 'id')::bigint,
    'customer_profile_id', (v_customer_group ->> 'profile_id')::bigint,
    'customer_member_id', (v_customer_member ->> 'id')::bigint,
    'customer_email', v_customer_email,
    'supplier_group_id', (v_supplier_group ->> 'id')::bigint,
    'supplier_profile_id', (v_supplier_group ->> 'profile_id')::bigint,
    'supplier_member_id', (v_supplier_member ->> 'id')::bigint,
    'supplier_email', v_supplier_email,
    'cargo_group_id', (v_cargo_group ->> 'id')::bigint,
    'cargo_profile_id', (v_cargo_group ->> 'profile_id')::bigint
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._test_pp_parcel_id_for_batch(p_tenant_id bigint, p_batch_id bigint)
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
  SELECT a.parcel_id
  FROM public.pp_batch_parcel_alloc a
  WHERE a.tenant_id = p_tenant_id
    AND a.purchase_batch_id = p_batch_id
  LIMIT 1;
$$;

REVOKE ALL ON FUNCTION public._test_pp_auth(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._test_pp_auth(text, text) FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION public._test_pp_auth(text, text) TO postgres, service_role;

REVOKE ALL ON FUNCTION public._test_pp_auth_staff() FROM PUBLIC;
REVOKE ALL ON FUNCTION public._test_pp_auth_staff() FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION public._test_pp_auth_staff() TO postgres, service_role;

REVOKE ALL ON FUNCTION public._test_pp_auth_customer() FROM PUBLIC;
REVOKE ALL ON FUNCTION public._test_pp_auth_customer() FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION public._test_pp_auth_customer() TO postgres, service_role;

REVOKE ALL ON FUNCTION public._test_pp_auth_supplier() FROM PUBLIC;
REVOKE ALL ON FUNCTION public._test_pp_auth_supplier() FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION public._test_pp_auth_supplier() TO postgres, service_role;

REVOKE ALL ON FUNCTION public._test_pp_bootstrap() FROM PUBLIC;
REVOKE ALL ON FUNCTION public._test_pp_bootstrap() FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION public._test_pp_bootstrap() TO postgres, service_role;

REVOKE ALL ON FUNCTION public._test_pp_parcel_id_for_batch(bigint, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._test_pp_parcel_id_for_batch(bigint, bigint) FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION public._test_pp_parcel_id_for_batch(bigint, bigint) TO postgres, service_role;

BEGIN;

SELECT plan(10);

SELECT has_function('public', '_test_pp_bootstrap', ARRAY[]::text[]);
SELECT has_function('public', '_test_pp_auth_staff', ARRAY[]::text[]);
SELECT has_function('public', '_test_pp_auth_customer', ARRAY[]::text[]);
SELECT has_function('public', '_test_pp_auth_supplier', ARRAY[]::text[]);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_cust_group_id bigint;
  v_cust_member_id bigint;
  v_supp_member_id bigint;
  v_updated jsonb;
  v_login_type text;
  v_boot_modules text[];
  v_supp_boot_type text;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_group_id := (v_ctx ->> 'customer_group_id')::bigint;
  v_cust_member_id := (v_ctx ->> 'customer_member_id')::bigint;
  v_supp_member_id := (v_ctx ->> 'supplier_member_id')::bigint;

  IF v_tenant_id IS NULL OR v_cust_group_id IS NULL OR v_cust_member_id IS NULL OR v_supp_member_id IS NULL THEN
    RAISE EXCEPTION 'bootstrap did not return required IDs: %', v_ctx;
  END IF;

  -- Smoke-test profit rate update
  v_updated := public.update_pp_people_group_profit_rate(v_tenant_id, v_cust_group_id, 12.5);
  IF (v_updated ->> 'profit_rate')::numeric <> 12.5 THEN
    RAISE EXCEPTION 'expected profit_rate 12.5, got %', v_updated ->> 'profit_rate';
  END IF;

  -- Negative profit rate must fail
  BEGIN
    PERFORM public.update_pp_people_group_profit_rate(v_tenant_id, v_cust_group_id, -1);
    RAISE EXCEPTION 'negative profit_rate should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN
      NULL;
  END;

  -- Smoke-test customer portal login & bootstrap context
  PERFORM public._test_pp_auth_customer();
  SELECT c.people_group_type INTO v_login_type
  FROM public.check_proxy_login_access(v_ctx ->> 'customer_email', v_tenant_id) c
  LIMIT 1;
  IF v_login_type IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION 'expected customer login match, got %', v_login_type;
  END IF;

  SELECT b.active_module_keys INTO v_boot_modules
  FROM public.get_proxy_bootstrap_context(v_ctx ->> 'customer_email', v_tenant_id, v_cust_member_id) b
  LIMIT 1;
  IF v_boot_modules IS DISTINCT FROM ARRAY['proxy_purchase']::text[] THEN
    RAISE EXCEPTION 'expected proxy_purchase module key, got %', v_boot_modules;
  END IF;

  -- Smoke-test supplier portal bootstrap context
  PERFORM public._test_pp_auth_supplier();
  SELECT b.people_group_type INTO v_supp_boot_type
  FROM public.get_proxy_bootstrap_context(v_ctx ->> 'supplier_email', v_tenant_id, v_supp_member_id) b
  LIMIT 1;
  IF v_supp_boot_type IS DISTINCT FROM 'supplier' THEN
    RAISE EXCEPTION 'expected supplier bootstrap type, got %', v_supp_boot_type;
  END IF;
END $$;

SELECT ok(true, 'pp_00_bootstrap smoke checks passed');

-- Verify pgTAP assertions directly on seeded functions
SELECT throws_ok(
  $$SELECT public.create_pp_people_group(1, '', 'customer', 8)$$,
  NULL,
  NULL,
  'create_pp_people_group rejects unauthorized or invalid input'
);

SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'create_pp_people_group'),
  'create_pp_people_group exists'
);
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'update_pp_people_group_profit_rate'),
  'update_pp_people_group_profit_rate exists'
);
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'create_pp_people_group_member'),
  'create_pp_people_group_member exists'
);
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'get_proxy_bootstrap_context'),
  'get_proxy_bootstrap_context exists'
);

SELECT finish();
ROLLBACK;
