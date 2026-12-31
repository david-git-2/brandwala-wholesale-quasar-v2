BEGIN;

SELECT plan(36);

-- ============================================================================
-- Fixture setup: superadmin, Tenant A (owner + viewer), Tenant B (owner)
-- ============================================================================
CREATE TEMP TABLE _ta_ctx (
  k text PRIMARY KEY,
  v bigint
);
GRANT ALL ON TABLE _ta_ctx TO authenticated, anon;

INSERT INTO public.tenants (id, name, slug, public_domain, is_active, parent_id)
VALUES
  (999301, 'Tenant Admin Test A', 'ta-test-a', 'alpha.ta-test.local', true, NULL),
  (999302, 'Tenant Admin Test B', 'ta-test-b', 'beta.ta-test.local', true, NULL),
  (999303, 'Tenant Admin Inactive', 'ta-test-inactive', 'inactive.ta-test.local', false, NULL)
ON CONFLICT (id) DO UPDATE
SET public_domain = EXCLUDED.public_domain, is_active = EXCLUDED.is_active;

-- Superadmin has tenant_id IS NULL; disposable tenant 999304 avoids audit-log FK lock during delete test
SET LOCAL session_replication_role = replica;
INSERT INTO public.tenants (id, name, slug, public_domain, is_active, parent_id)
VALUES (999304, 'Tenant Admin Disposable', 'ta-test-disposable', NULL, true, 999301)
ON CONFLICT (id) DO UPDATE SET is_active = true;
INSERT INTO public.memberships (email, role, is_active, tenant_id)
VALUES ('superadmin@ta-test.local', 'superadmin', true, NULL);
SET LOCAL session_replication_role = origin;

INSERT INTO public.memberships (email, role, is_active, tenant_id)
VALUES
  ('owner-a@ta-test.local', 'owner', true, 999301),
  ('viewer-a@ta-test.local', 'viewer', true, 999301),
  ('owner-b@ta-test.local', 'owner', true, 999302);

CREATE OR REPLACE FUNCTION pg_temp.set_actor(p_sub text, p_email text, p_role text DEFAULT 'authenticated')
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'email', p_email, 'role', p_role)::text,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', p_sub, true);
  PERFORM set_config('request.jwt.claim.email', p_email, true);
  PERFORM set_config('request.jwt.claim.role', p_role, true);
END;
$$;

-- ============================================================================
-- 1. Superadmin tenant CRUD: create, list, delete + non-superadmin rejection
-- ============================================================================
SET LOCAL ROLE authenticated;

-- Non-superadmin cannot create or list tenants via superadmin RPCs
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999301', 'owner-a@ta-test.local');

SELECT is(
  (SELECT count(*)::int FROM public.create_tenant_for_superadmin('Sneaky Co', 'sneaky-co', true, NULL, NULL)),
  0,
  'Non-superadmin create_tenant_for_superadmin returns 0 rows'
);

SELECT is(
  (SELECT count(*)::int FROM public.list_tenants_for_superadmin()),
  0,
  'Non-superadmin list_tenants_for_superadmin returns 0 rows'
);

SELECT is(
  (SELECT count(*)::int FROM public.delete_tenant_for_superadmin(999302)),
  0,
  'Non-superadmin delete_tenant_for_superadmin returns 0 rows'
);

-- Superadmin creates tenant with domain normalization
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999300', 'superadmin@ta-test.local');

DO $$
DECLARE
  v_tid bigint;
  v_child_tid bigint;
BEGIN
  SELECT id INTO v_tid
  FROM public.create_tenant_for_superadmin(
    '  SuperCreated Co  ',
    '  SuperCreated-Slug ',
    true,
    'HTTPS://Shop.SuperCreated.Local:443/path',
    NULL
  );
  SELECT id INTO v_child_tid
  FROM public.create_tenant_for_superadmin(
    'SuperCreated Sister',
    'supercreated-sister',
    true,
    NULL,
    v_tid
  );
  INSERT INTO _ta_ctx(k, v) VALUES ('created_tenant', v_tid), ('created_child_tenant', v_child_tid);
END;
$$;

SELECT ok(
  (SELECT v IS NOT NULL FROM _ta_ctx WHERE k = 'created_tenant'),
  'Superadmin create_tenant_for_superadmin creates a new tenant'
);

SELECT is(
  (SELECT public_domain FROM public.list_tenants_for_superadmin() WHERE id = (SELECT v FROM _ta_ctx WHERE k = 'created_tenant')),
  'shop.supercreated.local',
  'create_tenant_for_superadmin normalizes public_domain (strips scheme, port, path, lowercases)'
);

SELECT ok(
  EXISTS (SELECT 1 FROM public.list_tenants_for_superadmin() WHERE id = 999301),
  'Superadmin list_tenants_for_superadmin returns existing tenants'
);

-- Superadmin deletes disposable tenant 999304
SELECT is(
  (SELECT count(*)::int FROM public.delete_tenant_for_superadmin(999304)),
  1,
  'Superadmin delete_tenant_for_superadmin deletes target tenant'
);

-- Verify Tenant B was NOT deleted by non-superadmin earlier
SELECT ok(
  EXISTS (SELECT 1 FROM public.list_tenants_for_superadmin() WHERE id = 999302),
  'Tenant B remains intact after non-superadmin delete attempt'
);

-- ============================================================================
-- 2. Superadmin module & submodule catalog RPCs + non-superadmin rejection
-- ============================================================================
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999301', 'owner-a@ta-test.local');

SELECT is(
  (SELECT count(*)::int FROM public.create_tenant_module_for_superadmin(999301, 'people', true)),
  0,
  'Non-superadmin create_tenant_module_for_superadmin returns 0 rows'
);

SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999300', 'superadmin@ta-test.local');

-- Assigning child submodule directly must raise
SELECT throws_ok(
  $$SELECT * FROM public.create_tenant_module_for_superadmin(999301, 'billing_profile', true)$$,
  'P0001',
  'Child submodules cannot be enabled independently. Please assign the main parent feature "people" instead.',
  'create_tenant_module_for_superadmin rejects child submodule direct assignment'
);

-- Assigning parent module 'people' succeeds
DO $$
DECLARE
  v_tm_id bigint;
BEGIN
  SELECT id INTO v_tm_id
  FROM public.create_tenant_module_for_superadmin(999301, 'people', true);
  INSERT INTO _ta_ctx(k, v) VALUES ('tm_people', v_tm_id);
END;
$$;

SELECT ok(
  (SELECT v IS NOT NULL FROM _ta_ctx WHERE k = 'tm_people'),
  'Superadmin create_tenant_module_for_superadmin enables parent module people'
);

-- Enable submodule 'billing_profile' under active parent 'people'
SELECT is(
  (SELECT is_enabled FROM public.set_tenant_module_submodule_for_superadmin(999301, 'people', 'billing_profile', true)),
  true,
  'Superadmin set_tenant_module_submodule_for_superadmin enables child submodule'
);

-- Toggle submodule off
SELECT is(
  (SELECT is_enabled FROM public.set_tenant_module_submodule_for_superadmin(999301, 'people', 'billing_profile', false)),
  false,
  'Superadmin set_tenant_module_submodule_for_superadmin toggles child submodule off'
);

-- Toggle back on so role grant test below can grant billing_profile
SELECT is(
  (SELECT is_enabled FROM public.set_tenant_module_submodule_for_superadmin(999301, 'people', 'billing_profile', true)),
  true,
  'Superadmin re-enables child submodule billing_profile'
);

-- Non-superadmin cannot update tenant module or toggle submodule
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999301', 'owner-a@ta-test.local');

SELECT is(
  (SELECT count(*)::int FROM public.update_tenant_module_for_superadmin((SELECT v FROM _ta_ctx WHERE k = 'tm_people'), NULL, NULL, false)),
  0,
  'Non-superadmin update_tenant_module_for_superadmin returns 0 rows'
);

SELECT is(
  (SELECT count(*)::int FROM public.set_tenant_module_submodule_for_superadmin(999301, 'people', 'billing_profile', false)),
  0,
  'Non-superadmin set_tenant_module_submodule_for_superadmin returns 0 rows'
);

-- Superadmin updates tenant_module is_active false then back to true
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999300', 'superadmin@ta-test.local');

SELECT is(
  (SELECT is_active FROM public.update_tenant_module_for_superadmin((SELECT v FROM _ta_ctx WHERE k = 'tm_people'), NULL, NULL, false)),
  false,
  'Superadmin update_tenant_module_for_superadmin deactivates module'
);

SELECT is(
  (SELECT is_active FROM public.update_tenant_module_for_superadmin((SELECT v FROM _ta_ctx WHERE k = 'tm_people'), NULL, NULL, true)),
  true,
  'Superadmin update_tenant_module_for_superadmin reactivates module'
);

-- ============================================================================
-- 3. Tenant roles CRUD: create, update, delete + cross-tenant isolation
-- ============================================================================
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999301', 'owner-a@ta-test.local');

DO $$
DECLARE
  v_role public.tenant_roles;
BEGIN
  v_role := public.create_tenant_role(999301, 'app', 'Ops Clerk', 'ops_clerk', false);
  INSERT INTO _ta_ctx(k, v) VALUES ('role_clerk', v_role.id);
END;
$$;

RESET ROLE;
INSERT INTO _ta_ctx(k, v)
SELECT 'role_admin', id
FROM public.tenant_roles
WHERE tenant_id = 999301 AND scope = 'app' AND is_admin = true
LIMIT 1;
SET LOCAL ROLE authenticated;
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999301', 'owner-a@ta-test.local');

SELECT ok(
  (SELECT v IS NOT NULL FROM _ta_ctx WHERE k = 'role_clerk'),
  'Tenant A owner creates custom non-admin role'
);

SELECT throws_ok(
  $$SELECT public.create_tenant_role(999301, 'invalid_scope', 'Bad', 'bad', false)$$,
  'P0001',
  'Invalid scope: invalid_scope',
  'create_tenant_role rejects invalid scope'
);

SELECT throws_ok(
  $$SELECT public.create_tenant_role(999301, 'app', 'Second Admin', 'second_admin', true)$$,
  'P0001',
  'Only one Administrator role is allowed per scope',
  'create_tenant_role enforces single Administrator role per scope'
);

SELECT is(
  (public.update_tenant_role((SELECT v FROM _ta_ctx WHERE k = 'role_clerk'), 'Senior Ops Clerk', false)).name,
  'Senior Ops Clerk',
  'update_tenant_role updates role display name'
);

-- Cross-tenant owner B cannot create, update, or delete roles in Tenant A
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999302', 'owner-b@ta-test.local');

SELECT throws_ok(
  $$SELECT public.create_tenant_role(999301, 'app', 'Cross', 'cross', false)$$,
  'P0001',
  'Unauthorized',
  'Cross-tenant owner B cannot create role in Tenant A'
);

SELECT throws_ok(
  format($$SELECT public.update_tenant_role(%s, 'Hacked', false)$$, (SELECT v FROM _ta_ctx WHERE k = 'role_clerk')),
  'P0001',
  'Unauthorized',
  'Cross-tenant owner B cannot update Tenant A role'
);

SELECT throws_ok(
  format($$SELECT public.delete_tenant_role(%s)$$, (SELECT v FROM _ta_ctx WHERE k = 'role_clerk')),
  'P0001',
  'Unauthorized',
  'Cross-tenant owner B cannot delete Tenant A role'
);

-- ============================================================================
-- 4. Role grants: upsert, list, admin-role guard, cross-tenant isolation
-- ============================================================================
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999301', 'owner-a@ta-test.local');

SELECT is(
  (public.upsert_tenant_role_grant((SELECT v FROM _ta_ctx WHERE k = 'role_clerk'), 'billing_profile', 'view', true)).allowed,
  true,
  'upsert_tenant_role_grant grants active module action to custom role'
);

SELECT is(
  (SELECT count(*)::int FROM public.list_tenant_role_grants((SELECT v FROM _ta_ctx WHERE k = 'role_clerk')) WHERE module_key = 'billing_profile' AND action = 'view' AND allowed = true),
  1,
  'list_tenant_role_grants returns granted permission for Tenant A role'
);

-- Cannot assign explicit grant to Administrator role
SELECT throws_ok(
  format($$SELECT public.upsert_tenant_role_grant(%s, 'billing_profile', 'view', true)$$, (SELECT v FROM _ta_ctx WHERE k = 'role_admin')),
  'P0001',
  'Cannot assign explicit grants to an Administrator role',
  'upsert_tenant_role_grant rejects explicit grants on Administrator role'
);

-- Cannot assign invalid action
SELECT throws_ok(
  format($$SELECT public.upsert_tenant_role_grant(%s, 'billing_profile', 'nonexistent_action', true)$$, (SELECT v FROM _ta_ctx WHERE k = 'role_clerk')),
  'P0001',
  'Invalid or inactive action: nonexistent_action for module billing_profile',
  'upsert_tenant_role_grant rejects invalid action'
);

-- Cross-tenant owner B cannot upsert or list Tenant A role grants
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999302', 'owner-b@ta-test.local');

SELECT throws_ok(
  format($$SELECT public.upsert_tenant_role_grant(%s, 'billing_profile', 'edit', true)$$, (SELECT v FROM _ta_ctx WHERE k = 'role_clerk')),
  'P0001',
  'Unauthorized',
  'Cross-tenant owner B cannot upsert grants on Tenant A role'
);

SELECT throws_ok(
  format($$SELECT * FROM public.list_tenant_role_grants(%s)$$, (SELECT v FROM _ta_ctx WHERE k = 'role_clerk')),
  'P0001',
  'Access denied',
  'Cross-tenant owner B cannot list grants for Tenant A role'
);

-- Tenant A owner deletes unused custom role
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999301', 'owner-a@ta-test.local');

SELECT lives_ok(
  format($$SELECT public.delete_tenant_role(%s)$$, (SELECT v FROM _ta_ctx WHERE k = 'role_clerk')),
  'Tenant A owner can delete unused custom role'
);

-- ============================================================================
-- 5. resolve_tenant_for_entry, list_bd_banks, list_payment_methods
-- ============================================================================
SELECT is(
  (SELECT id FROM public.resolve_tenant_for_entry('ta-test-b', 'alpha.ta-test.local')),
  999301::bigint,
  'resolve_tenant_for_entry prioritizes active public_domain match over slug'
);

SELECT is(
  (SELECT id FROM public.resolve_tenant_for_entry('ta-test-b', NULL)),
  999302::bigint,
  'resolve_tenant_for_entry falls back to active slug match'
);

SELECT is(
  (SELECT count(*)::int FROM public.resolve_tenant_for_entry('ta-test-inactive', 'inactive.ta-test.local')),
  0,
  'resolve_tenant_for_entry excludes inactive tenants'
);

SELECT ok(
  (SELECT count(*)::int FROM public.list_bd_banks()) >= 0
  AND (SELECT count(*)::int FROM public.list_payment_methods()) >= 0,
  'list_bd_banks and list_payment_methods execute cleanly for authenticated callers'
);

SELECT * FROM finish();
ROLLBACK;
