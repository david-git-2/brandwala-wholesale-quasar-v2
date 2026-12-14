-- Another company cannot create or delete a product costing file.
-- Staff who can manage costing on their own company still can.

BEGIN;

SELECT plan(4);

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

DO $$
DECLARE
  v_t_a bigint;
  v_t_b bigint;
  v_m_a bigint;
  v_m_b bigint;
  v_u_a uuid := '79a00000-0000-0000-0000-000000000001';
  v_u_b uuid := '79a00000-0000-0000-0000-000000000002';
BEGIN
  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_u_a, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pbc79-a@test.local', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_b, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pbc79-b@test.local', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('PBC Perm A', 'pbc-perm-a-' || substr(md5(random()::text), 1, 6), true)
  RETURNING id INTO v_t_a;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('PBC Perm B', 'pbc-perm-b-' || substr(md5(random()::text), 1, 6), true)
  RETURNING id INTO v_t_b;

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES (v_t_a, 'shop_order_mgmt', true), (v_t_b, 'shop_order_mgmt', true)
  ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_a, 'pbc79-a@test.local', 'staff', true)
  RETURNING id INTO v_m_a;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_b, 'pbc79-b@test.local', 'staff', true)
  RETURNING id INTO v_m_b;

  INSERT INTO public.membership_grants (membership_id, module_key, action, effect)
  VALUES
    (v_m_a, 'shop_order_mgmt', 'view', 'allow'),
    (v_m_b, 'shop_order_mgmt', 'view', 'allow');

  PERFORM set_config('pbc79.t_a', v_t_a::text, true);
  PERFORM set_config('pbc79.u_a', v_u_a::text, true);
  PERFORM set_config('pbc79.u_b', v_u_b::text, true);
END;
$$;

SELECT lives_ok(
  $$
    DO $blk$
    BEGIN
      PERFORM pg_temp._set_auth(current_setting('pbc79.u_a')::uuid, 'pbc79-a@test.local');
      PERFORM set_config(
        'pbc79.file_id',
        (
          public.create_product_based_costing_file_for_tenant(
            jsonb_build_object('tenant_id', current_setting('pbc79.t_a')::bigint, 'name', 'Own file', 'status', 'pending')
          )
        ).id::text,
        true
      );
    END
    $blk$;
  $$,
  'staff can create a file for their own company'
);

SELECT throws_ok(
  $$
    DO $blk$
    BEGIN
      PERFORM pg_temp._set_auth(current_setting('pbc79.u_b')::uuid, 'pbc79-b@test.local');
      PERFORM public.create_product_based_costing_file_for_tenant(
        jsonb_build_object('tenant_id', current_setting('pbc79.t_a')::bigint, 'name', 'Stolen file', 'status', 'pending')
      );
    END
    $blk$;
  $$,
  'P0001',
  'not allowed',
  'another company cannot create a file here'
);

SELECT throws_ok(
  $$
    DO $blk$
    BEGIN
      PERFORM pg_temp._set_auth(current_setting('pbc79.u_b')::uuid, 'pbc79-b@test.local');
      PERFORM public.delete_product_based_costing_file_for_tenant(current_setting('pbc79.file_id')::bigint);
    END
    $blk$;
  $$,
  'P0001',
  'not allowed',
  'another company cannot delete this file'
);

SELECT lives_ok(
  $$
    DO $blk$
    BEGIN
      PERFORM pg_temp._set_auth(current_setting('pbc79.u_a')::uuid, 'pbc79-a@test.local');
      PERFORM public.delete_product_based_costing_file_for_tenant(current_setting('pbc79.file_id')::bigint);
    END
    $blk$;
  $$,
  'staff can delete their own company file'
);

SELECT * FROM finish();

ROLLBACK;
