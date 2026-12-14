-- The same vendor, market, barcode, and product code cannot be stored twice.

BEGIN;

SELECT plan(5);

INSERT INTO public.tenants (name, slug, is_active)
VALUES ('Catalog Dup Co', 'catalog-dup-' || substr(md5(random()::text), 1, 6), true);

INSERT INTO public.vendors (tenant_id, name, code, market_code)
SELECT id, 'Catalog Vendor', 'CATDUP', 'GB'
FROM public.tenants
WHERE name = 'Catalog Dup Co'
ORDER BY id DESC
LIMIT 1;

INSERT INTO public.products (
  tenant_id, inserted_by_tenant_id, vendor_id, vendor_code, market_code,
  barcode, product_code, name, is_available
)
SELECT t.id, t.id, v.id, 'CATDUP', 'GB', '111', 'SKU-1', 'First', true
FROM public.tenants t
JOIN public.vendors v ON v.tenant_id = t.id AND v.code = 'CATDUP'
WHERE t.name = 'Catalog Dup Co'
ORDER BY t.id DESC
LIMIT 1;

SELECT throws_ok(
  $$
    INSERT INTO public.products (
      tenant_id, inserted_by_tenant_id, vendor_id, vendor_code, market_code,
      barcode, product_code, name, is_available
    )
    SELECT t.id, t.id, v.id, 'CATDUP', 'GB', '111', 'SKU-1', 'Second', true
    FROM public.tenants t
    JOIN public.vendors v ON v.tenant_id = t.id AND v.code = 'CATDUP'
    WHERE t.name = 'Catalog Dup Co'
    ORDER BY t.id DESC
    LIMIT 1
  $$,
  '23505',
  'duplicate key value violates unique constraint "uq_products_vendor_catalog_full_key"',
  'duplicate vendor catalog key is rejected'
);

SELECT lives_ok(
  $$
    INSERT INTO public.products (
      tenant_id, inserted_by_tenant_id, vendor_id, vendor_code, market_code,
      barcode, product_code, name, is_available
    )
    SELECT t.id, t.id, v.id, 'CATDUP', 'GB', '222', 'SKU-2', 'Other', true
    FROM public.tenants t
    JOIN public.vendors v ON v.tenant_id = t.id AND v.code = 'CATDUP'
    WHERE t.name = 'Catalog Dup Co'
    ORDER BY t.id DESC
    LIMIT 1
  $$,
  'a different barcode can still be saved'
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

DO $$
DECLARE
  v_t_a bigint;
  v_t_b bigint;
  v_m_a bigint;
  v_m_b bigint;
  v_brand_a bigint;
  v_u_a uuid := '56000000-0000-0000-0000-000000000001';
  v_u_b uuid := '56000000-0000-0000-0000-000000000002';
BEGIN
  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_u_a, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'brand56-a@test.local', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_b, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'brand56-b@test.local', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('Brand Co A', 'brand-a-' || substr(md5(random()::text), 1, 6), true)
  RETURNING id INTO v_t_a;
  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('Brand Co B', 'brand-b-' || substr(md5(random()::text), 1, 6), true)
  RETURNING id INTO v_t_b;

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES (v_t_a, 'products', true), (v_t_b, 'products', true)
  ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_a, 'brand56-a@test.local', 'staff', true)
  RETURNING id INTO v_m_a;
  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_b, 'brand56-b@test.local', 'staff', true)
  RETURNING id INTO v_m_b;

  INSERT INTO public.membership_grants (membership_id, module_key, action, effect)
  VALUES
    (v_m_a, 'products', 'edit', 'allow'),
    (v_m_b, 'products', 'edit', 'allow');

  INSERT INTO public.product_brands (tenant_id, name)
  VALUES (v_t_a, 'Owned Brand')
  RETURNING id INTO v_brand_a;

  INSERT INTO public.product_categories (tenant_id, name)
  VALUES (v_t_a, 'Owned Category');

  PERFORM set_config('brand56.t_a', v_t_a::text, true);
  PERFORM set_config('brand56.t_b', v_t_b::text, true);
  PERFORM set_config('brand56.u_a', v_u_a::text, true);
  PERFORM set_config('brand56.u_b', v_u_b::text, true);
  PERFORM set_config('brand56.brand_a', v_brand_a::text, true);
END;
$$;

SELECT throws_ok(
  $$
    DO $blk$
    BEGIN
      PERFORM pg_temp._set_auth(current_setting('brand56.u_b')::uuid, 'brand56-b@test.local');
      INSERT INTO public.product_brands (tenant_id, name)
      VALUES (current_setting('brand56.t_a')::bigint, 'Stolen Brand');
      RESET ROLE;
    END
    $blk$;
  $$,
  '42501',
  'new row violates row-level security policy for table "product_brands"',
  'another company cannot add a brand'
);

SELECT lives_ok(
  $$
    DO $blk$
    DECLARE v_cnt integer;
    BEGIN
      PERFORM pg_temp._set_auth(current_setting('brand56.u_b')::uuid, 'brand56-b@test.local');
      DELETE FROM public.product_brands WHERE id = current_setting('brand56.brand_a')::bigint;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'cross-tenant brand delete changed % rows', v_cnt;
      END IF;
      UPDATE public.product_categories
      SET name = 'Hacked'
      WHERE tenant_id = current_setting('brand56.t_a')::bigint;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'cross-tenant category update changed % rows', v_cnt;
      END IF;
      RESET ROLE;
    END
    $blk$;
  $$,
  'another company cannot delete a brand or edit a category'
);

SELECT lives_ok(
  $$
    DO $blk$
    BEGIN
      PERFORM pg_temp._set_auth(current_setting('brand56.u_a')::uuid, 'brand56-a@test.local');
      INSERT INTO public.product_brands (tenant_id, name)
      VALUES (current_setting('brand56.t_a')::bigint, 'Own Brand');
      INSERT INTO public.product_categories (tenant_id, name)
      VALUES (current_setting('brand56.t_a')::bigint, 'Own Category');
      RESET ROLE;
    END
    $blk$;
  $$,
  'staff with products edit can add their own brand and category'
);

SELECT * FROM finish();

ROLLBACK;
