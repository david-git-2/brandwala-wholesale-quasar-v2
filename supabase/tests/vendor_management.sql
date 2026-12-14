-- The default vendor cannot be deleted, and a vendor on a shipment is restricted.

BEGIN;

SELECT plan(7);

INSERT INTO public.tenants (name, slug, is_active)
VALUES ('Vendor Guard Co', 'vendor-guard-' || substr(md5(random()::text), 1, 6), true);

INSERT INTO public.vendors (tenant_id, name, code, market_code, is_default)
SELECT id, 'Default Vendor', 'DEFAULT', 'GB', true
FROM public.tenants
WHERE name = 'Vendor Guard Co'
ORDER BY id DESC
LIMIT 1;

INSERT INTO public.vendors (tenant_id, name, code, market_code, is_default)
SELECT id, 'Open Vendor', 'OPEN', 'GB', false
FROM public.tenants
WHERE name = 'Vendor Guard Co'
ORDER BY id DESC
LIMIT 1;

INSERT INTO public.global_shipments (tenant_id, vendor_id, name, type, status)
SELECT t.id, v.id, 'Open shipment', 'international', 'draft'
FROM public.tenants t
JOIN public.vendors v ON v.tenant_id = t.id AND v.code = 'OPEN'
WHERE t.name = 'Vendor Guard Co'
ORDER BY t.id DESC
LIMIT 1;

SELECT throws_ok(
  $$
    DELETE FROM public.vendors
    WHERE code = 'DEFAULT'
      AND tenant_id = (
        SELECT id FROM public.tenants WHERE name = 'Vendor Guard Co' ORDER BY id DESC LIMIT 1
      )
  $$,
  'P0001',
  'the default vendor cannot be deleted',
  'default vendor delete is rejected'
);

SELECT throws_ok(
  $$
    DELETE FROM public.vendors
    WHERE code = 'OPEN'
      AND tenant_id = (
        SELECT id FROM public.tenants WHERE name = 'Vendor Guard Co' ORDER BY id DESC LIMIT 1
      )
  $$,
  '23503',
  'update or delete on table "vendors" violates foreign key constraint "global_shipments_vendor_id_fkey" on table "global_shipments"',
  'vendor with a shipment cannot be deleted'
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
  v_t bigint;
  v_m bigint;
  v_u uuid := '49000000-0000-0000-0000-000000000049';
BEGIN
  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES (v_u, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'vendor49-staff@test.local', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  SELECT id INTO v_t FROM public.tenants WHERE name = 'Vendor Guard Co' ORDER BY id DESC LIMIT 1;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t, 'vendor49-staff@test.local', 'staff', true)
  RETURNING id INTO v_m;

  PERFORM set_config('vendor49.tenant', v_t::text, true);
END;
$$;

SELECT throws_ok(
  $$
    DO $blk$
    BEGIN
      PERFORM pg_temp._set_auth('49000000-0000-0000-0000-000000000049', 'vendor49-staff@test.local');
      INSERT INTO public.vendors (tenant_id, name, code, market_code)
      VALUES (current_setting('vendor49.tenant')::bigint, 'Staff Vendor', 'STAFF49', 'GB');
      RESET ROLE;
    END
    $blk$;
  $$,
  '42501',
  'new row violates row-level security policy for table "vendors"',
  'staff cannot add a vendor'
);

SELECT lives_ok(
  $$
    DO $blk$
    DECLARE v_seen boolean;
    BEGIN
      PERFORM pg_temp._set_auth('49000000-0000-0000-0000-000000000049', 'vendor49-staff@test.local');
      SELECT EXISTS (
        SELECT 1
        FROM public.list_vendors_for_tenant(current_setting('vendor49.tenant')::bigint) v
        WHERE upper(trim(v.code)) = 'OPEN'
      ) INTO v_seen;
      RESET ROLE;
      IF NOT v_seen THEN
        RAISE EXCEPTION 'staff code check missed OPEN';
      END IF;
    END
    $blk$;
  $$,
  'staff can see existing vendor codes through the list'
);

DO $$
DECLARE
  v_parent bigint;
  v_child bigint;
  v_u uuid := '48000000-0000-0000-0000-000000000048';
BEGIN
  SELECT id INTO v_parent
  FROM public.tenants
  WHERE name = 'Vendor Guard Co'
  ORDER BY id DESC
  LIMIT 1;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('Vendor Child Co', 'vendor-child-' || substr(md5(random()::text), 1, 6), true, v_parent)
  RETURNING id INTO v_child;

  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES (v_u, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'vendor48-admin@test.local', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_child, 'vendor48-admin@test.local', 'manager', true);

  PERFORM set_config('vendor48.parent', v_parent::text, true);
  PERFORM set_config('vendor48.child', v_child::text, true);
END;
$$;

SELECT lives_ok(
  $$
    DO $blk$
    DECLARE
      v_result jsonb;
      v_vendor_id bigint;
    BEGIN
      PERFORM pg_temp._set_auth('48000000-0000-0000-0000-000000000048', 'vendor48-admin@test.local');
      v_result := public.create_vendor_with_wallet(
        current_setting('vendor48.child')::bigint,
        'Child Vendor'::text,
        'CHILD48'::text,
        'GB'::text,
        'child48@test.local'::text,
        NULL::text,
        NULL::text,
        NULL::text,
        'BDT'::text
      );
      v_vendor_id := (v_result->'vendor'->>'id')::bigint;
      IF (v_result->'vendor'->>'tenant_id')::bigint <> current_setting('vendor48.parent')::bigint THEN
        RAISE EXCEPTION 'vendor was not stored on the parent company';
      END IF;
      IF v_result->'wallet'->>'entity_type' <> 'vendor' THEN
        RAISE EXCEPTION 'vendor wallet is not a vendor account';
      END IF;
      IF EXISTS (
        SELECT 1
        FROM public.cashbook_accounts
        WHERE entity_id = v_vendor_id
          AND entity_type = 'customer'
      ) THEN
        RAISE EXCEPTION 'vendor was given a customer account';
      END IF;
      RESET ROLE;
    END
    $blk$;
  $$,
  'a child workspace vendor gets a vendor wallet on the parent books'
);

SELECT throws_ok(
  $$
    DO $blk$
    BEGIN
      PERFORM pg_temp._set_auth('48000000-0000-0000-0000-000000000048', 'vendor48-admin@test.local');
      PERFORM public.create_vendor_with_wallet(
        current_setting('vendor48.child')::bigint,
        'Reserved'::text,
        'DEFAULT'::text,
        'GB'::text,
        NULL::text,
        NULL::text,
        NULL::text,
        NULL::text,
        'BDT'::text
      );
      RESET ROLE;
    END
    $blk$;
  $$,
  'P0001',
  'code DEFAULT is reserved for the system default vendor',
  'DEFAULT cannot be used for a new vendor'
);

SELECT throws_ok(
  $$
    DO $blk$
    BEGIN
      PERFORM pg_temp._set_auth('48000000-0000-0000-0000-000000000048', 'vendor48-admin@test.local');
      PERFORM public.create_vendor_with_wallet(
        current_setting('vendor48.child')::bigint,
        'Duplicate'::text,
        'OPEN'::text,
        'GB'::text,
        NULL::text,
        NULL::text,
        NULL::text,
        NULL::text,
        'BDT'::text
      );
      RESET ROLE;
    END
    $blk$;
  $$,
  'P0001',
  'vendor code OPEN already exists for this tenant',
  'a duplicate vendor code is rejected'
);

SELECT * FROM finish();

ROLLBACK;
