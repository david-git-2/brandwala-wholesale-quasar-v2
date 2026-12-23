BEGIN;

SELECT plan(5);

-- Seed two tenants and memberships
INSERT INTO public.tenants (id, name, slug, is_active)
VALUES
  (999101, 'Company Alpha', 'company-alpha-test', true),
  (999102, 'Company Beta', 'company-beta-test', true)
ON CONFLICT (id) DO UPDATE
SET is_active = true;

INSERT INTO public.memberships (email, role, is_active, tenant_id)
VALUES
  ('Ada@Example.com', 'owner', true, 999101),
  ('staff@example.com', 'staff', true, 999101),
  ('bob@example.com', 'owner', true, 999102);

-- 1. Anonymous caller with no email gets 0 rows (cannot list every company)
SELECT set_config('request.jwt.claims', '{}', true);
SELECT set_config('request.jwt.claim.sub', '', true);
SET LOCAL ROLE anon;

SELECT is(
  (SELECT count(*)::int FROM public.list_tenants_by_membership(null, null, null)),
  0,
  'Anonymous call to list_tenants_by_membership with no email returns 0 rows'
);

RESET ROLE;

-- 2. Signed-in member with no p_email sees only their own companies
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000101","email":"ada@example.com","role":"authenticated"}', true);

SELECT is(
  (SELECT array_agg(id ORDER BY id) FROM public.list_tenants_by_membership(null, null, null)),
  ARRAY[999101::bigint],
  'Member calling list_tenants_by_membership with no email sees only their own company'
);

-- 3. Signed-in member requesting another person''s email is refused
SELECT throws_ok(
  $$SELECT * FROM public.list_tenants_by_membership(null, 'bob@example.com', null)$$,
  '42501',
  NULL,
  'Requesting another person''s email in list_tenants_by_membership is refused'
);

RESET ROLE;

-- 4. Owner whose email differs only by letter case can update a member's role
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000101","email":"ada@example.com","role":"authenticated"}', true);

UPDATE public.memberships
SET role = 'manager'::public.app_role
WHERE tenant_id = 999101
  AND email = 'staff@example.com';

SELECT is(
  (SELECT role::text FROM public.memberships WHERE tenant_id = 999101 AND email = 'staff@example.com'),
  'manager',
  'Owner with different email letter case can update another member''s role'
);

-- 5. Non-owner cannot change another member''s role
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000102","email":"bob@example.com","role":"authenticated"}', true);

SELECT throws_ok(
  $$UPDATE public.memberships SET role = 'viewer'::public.app_role WHERE tenant_id = 999101 AND email = 'staff@example.com'$$,
  NULL,
  NULL,
  'Non-owner cannot update another member''s role'
);

SELECT * FROM finish();
ROLLBACK;
