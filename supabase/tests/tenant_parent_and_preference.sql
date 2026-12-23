BEGIN;

SELECT plan(7);

-- 1. Seed a tenant with existing preferences
INSERT INTO public.tenants (id, name, slug, is_active, preference)
VALUES (
  999001,
  'Pref Test Tenant',
  'pref-test-tenant',
  true,
  '{"currency": "BDT", "timezone": "Asia/Dhaka", "theme": "light"}'::jsonb
)
ON CONFLICT (id) DO UPDATE
SET preference = EXCLUDED.preference;

-- Act as tenant admin for the RPC call
INSERT INTO public.memberships (email, role, is_active, tenant_id)
VALUES ('pref-test-admin@example.com', 'owner', true, 999001);
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001","email":"pref-test-admin@example.com","role":"authenticated"}', true);

-- 2. Update one key; other stored keys must remain
SELECT is(
  (SELECT preference->>'currency' FROM public.update_tenant_preference_for_admin(999001, '{"theme": "dark"}'::jsonb)),
  'BDT',
  'Saving one preference key keeps existing currency key'
);

SELECT is(
  (SELECT preference->>'theme' FROM public.tenants WHERE id = 999001),
  'dark',
  'Sent preference key is updated'
);

SELECT is(
  (SELECT preference->>'timezone' FROM public.tenants WHERE id = 999001),
  'Asia/Dhaka',
  'Other unsent preference keys remain intact'
);

-- 3. Sending null for a key clears that key while keeping others
SELECT is(
  (SELECT (preference ? 'timezone') FROM public.update_tenant_preference_for_admin(999001, '{"timezone": null}'::jsonb)),
  false,
  'Sending null for a preference key clears that key'
);

-- 4. Parent preservation and cycle prevention
CREATE OR REPLACE FUNCTION public.is_superadmin() RETURNS boolean
LANGUAGE sql AS $$ SELECT true; $$;

INSERT INTO public.tenants (id, name, slug, is_active, parent_id)
VALUES
  (999002, 'Parent Tenant A', 'parent-test-a', true, null),
  (999003, 'Child Tenant B', 'child-test-b', true, 999002)
ON CONFLICT (id) DO UPDATE
SET parent_id = EXCLUDED.parent_id;

-- Omitting p_parent_id in update_tenant_for_superadmin keeps the current parent_id
SELECT is(
  (
    SELECT parent_id
    FROM public.update_tenant_for_superadmin(999003, 'Child Tenant B', 'child-test-b', true)
  ),
  999002::bigint,
  'Omitting p_parent_id in update_tenant_for_superadmin keeps current parent_id'
);

-- Setting a real parent still works
SELECT is(
  (
    SELECT parent_id
    FROM public.update_tenant_for_superadmin(999003, 'Child Tenant B', 'child-test-b', true, null, 999001)
  ),
  999001::bigint,
  'Setting a real parent_id in update_tenant_for_superadmin still works'
);

-- Parent loop (999001 -> 999003 -> 999001) is refused
SELECT throws_ok(
  $$UPDATE public.tenants SET parent_id = 999003 WHERE id = 999001$$
);

SELECT * FROM finish();
ROLLBACK;
