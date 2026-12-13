-- update_customer_account_for_staff: tenant scope; billing profile only.

BEGIN;

SELECT plan(3);

CREATE TEMP TABLE _cust_upd_ctx (
  tenant_a bigint,
  tenant_b bigint,
  cg_a bigint,
  cg_b bigint,
  billing_profile_a bigint,
  sibling_profile_a bigint,
  member_name text
);

DO $$
DECLARE
  v_ctx_a jsonb;
  v_ctx_b jsonb;
  v_tenant_a bigint;
  v_tenant_b bigint;
  v_books_id bigint;
  v_cg_a bigint;
  v_cg_b bigint;
  v_billing bigint;
  v_sibling bigint;
  v_created jsonb;
  v_suffix text := substr(md5(random()::text), 1, 8);
  v_member_name text := 'Member Unchanged ' || v_suffix;
  v_seed_phone text;
BEGIN
  v_ctx_a := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant_a := (v_ctx_a ->> 'tenant_id')::bigint;

  v_ctx_b := public._test_money_kernel_bootstrap();
  v_tenant_b := (v_ctx_b ->> 'tenant_id')::bigint;

  v_seed_phone := '01711' || substr(v_suffix, 1, 6);
  v_created := public.create_customer_account(
    v_tenant_a,
    'pgTAP Cust Upd A ' || v_suffix,
    NULL,
    NULL,
    v_seed_phone,
    NULL,
    '#B45F34',
    '+880'
  );
  v_cg_a := (v_created ->> 'customer_group_id')::bigint;
  v_billing := (v_created ->> 'profile_id')::bigint;

  v_books_id := public.resolve_books_tenant_id(v_tenant_a);

  INSERT INTO public.profiles (
    tenant_id,
    profile_type,
    subject_id,
    customer_group_id,
    operating_tenant_id,
    name,
    phone,
    phone_country_code,
    is_active,
    created_at,
    updated_at
  ) VALUES (
    v_books_id,
    'customer'::public.profile_party_type,
    v_billing + 1,
    v_cg_a,
    v_books_id,
    'Sibling Profile ' || v_suffix,
    '01888' || substr(v_suffix, 1, 6),
    '+880',
    true,
    now(),
    now()
  )
  RETURNING id INTO v_sibling;

  UPDATE public.profiles SET subject_id = v_sibling WHERE id = v_sibling;

  PERFORM public.create_customer_group_member_for_staff(
    v_tenant_a,
    v_cg_a,
    v_member_name,
    'member-' || v_suffix || '@pgtap.test',
    'staff'::public.customer_group_role,
    true,
    NULL
  );

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (public.resolve_books_tenant_id(v_tenant_b), 'pgTAP Cust Upd B ' || v_suffix, true)
  RETURNING id INTO v_cg_b;

  INSERT INTO _cust_upd_ctx (
    tenant_a, tenant_b, cg_a, cg_b, billing_profile_a, sibling_profile_a, member_name
  ) VALUES (
    v_tenant_a, v_tenant_b, v_cg_a, v_cg_b, v_billing, v_sibling, v_member_name
  );
END $$;

-- Billing profile + group update; sibling profile and member name unchanged
DO $$
DECLARE
  v_ctx _cust_upd_ctx%rowtype;
  v_sibling_name text;
  v_member_row public.customer_group_members;
  v_new_phone text := '01999' || substr(md5(random()::text), 1, 6);
BEGIN
  SELECT * INTO v_ctx FROM _cust_upd_ctx;

  PERFORM public.update_customer_account_for_staff(
    v_ctx.tenant_a,
    v_ctx.cg_a,
    'Renamed Group Co',
    v_new_phone,
    '+880',
    'New address',
    '#112233',
    true,
    v_ctx.billing_profile_a,
    'Renamed Admin',
    NULL
  );

  SELECT name INTO v_sibling_name
  FROM public.profiles
  WHERE id = v_ctx.sibling_profile_a;

  IF v_sibling_name NOT LIKE 'Sibling Profile %' THEN
    RAISE EXCEPTION 'Sibling profile name was overwritten: %', v_sibling_name;
  END IF;

  SELECT * INTO v_member_row
  FROM public.customer_group_members
  WHERE customer_group_id = v_ctx.cg_a
    AND name = v_ctx.member_name;

  IF v_member_row.id IS NULL THEN
    RAISE EXCEPTION 'Member row missing or renamed';
  END IF;
END $$;
SELECT pass('update_customer_account_for_staff updates billing profile only');

SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    v_ctx _cust_upd_ctx%rowtype;
  BEGIN
    SELECT * INTO v_ctx FROM _cust_upd_ctx;
    PERFORM public.update_customer_account_for_staff(
      v_ctx.tenant_a,
      v_ctx.cg_b,
      'Hijacked Name',
      '01700000001',
      '+880',
      NULL,
      NULL,
      true,
      NULL,
      NULL,
      NULL
    );
  END $b$;
  $t$,
  NULL,
  'customer group not in tenant scope',
  'update_customer_account_for_staff rejects cross-tenant customer group'
);

SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    v_ctx _cust_upd_ctx%rowtype;
  BEGIN
    SELECT * INTO v_ctx FROM _cust_upd_ctx;
    PERFORM public.update_customer_account_for_staff(
      v_ctx.tenant_b,
      v_ctx.cg_a,
      'Hijacked From B',
      '01700000002',
      '+880',
      NULL,
      NULL,
      true,
      NULL,
      NULL,
      NULL
    );
  END $b$;
  $t$,
  NULL,
  'customer group not in tenant scope',
  'update_customer_account_for_staff rejects wrong tenant on in-scope group'
);

SELECT * FROM finish();
ROLLBACK;