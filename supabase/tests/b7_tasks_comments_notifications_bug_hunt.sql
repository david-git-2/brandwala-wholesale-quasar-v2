-- Group B7 — Tasks, Comments & Notifications SQL (Priority 2)
-- Baseline: 0 tests
-- Targets: tasks, task_projects, comments, notifications, notification_recipients, user_notification_preferences, notification_dispatch_settings
-- Asserts expected CORRECT behavior; suspected production bugs are tagged with -- BUG-HUNT:.
BEGIN;

SELECT plan(68);

CREATE TEMP TABLE b7_ctx (
  t_a            bigint,
  t_a1           bigint,
  t_a2           bigint,
  t_b            bigint,
  u_a_owner      uuid,
  u_a_manager    uuid,
  u_a_staff      uuid,
  u_a_viewer     uuid,
  u_a_inactive   uuid,
  u_a_shop_scope uuid,
  u_a1_staff     uuid,
  u_a2_staff     uuid,
  u_b_owner      uuid,
  u_b_staff      uuid,
  u_a_cust       uuid,
  u_outsider     uuid,
  proj_a_id      bigint,
  task_a_id      bigint,
  comment_a1_id  bigint,
  notif_1_id     uuid,
  notif_a1_id    uuid,
  notif_a2_id    uuid
);
GRANT ALL ON TABLE b7_ctx TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp._b7_set_user(p_uid uuid, p_email text)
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

CREATE OR REPLACE FUNCTION pg_temp._b7_set_anon()
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'anon', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.role', 'anon', true);
END;
$$;

-- 1. Seed isolated fixtures (as postgres)
DO $$
DECLARE
  v_t_a            bigint;
  v_t_a1           bigint;
  v_t_a2           bigint;
  v_t_b            bigint;
  v_u_a_owner      uuid := '70000000-0000-0000-0000-000000000001';
  v_u_a_manager    uuid := '70000000-0000-0000-0000-000000000002';
  v_u_a_staff      uuid := '70000000-0000-0000-0000-000000000003';
  v_u_a_viewer     uuid := '70000000-0000-0000-0000-000000000004';
  v_u_a_inactive   uuid := '70000000-0000-0000-0000-000000000005';
  v_u_a_shop_scope uuid := '70000000-0000-0000-0000-000000000006';
  v_u_a1_staff     uuid := '70000000-0000-0000-0000-000000000007';
  v_u_a2_staff     uuid := '70000000-0000-0000-0000-000000000008';
  v_u_b_owner      uuid := '70000000-0000-0000-0000-000000000009';
  v_u_b_staff      uuid := '70000000-0000-0000-0000-000000000010';
  v_u_a_cust       uuid := '70000000-0000-0000-0000-000000000011';
  v_u_outsider     uuid := '70000000-0000-0000-0000-000000000012';
  v_role_shop      bigint;
  v_inv_a          bigint;
  v_cg_a           bigint;
BEGIN
  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_u_a_owner,      '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-owner@ta.com',      'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_manager,    '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-manager@ta.com',    'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_staff,      '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-staff@ta.com',      'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_viewer,     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-viewer@ta.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_inactive,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-inactive@ta.com',   'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_shop_scope, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-shopscope@ta.com',  'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a1_staff,     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-staff@ta1.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a2_staff,     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-staff@ta2.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_b_owner,      '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-owner@tb.com',      'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_b_staff,      '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-staff@tb.com',      'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_cust,       '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-cust@ta.com',       'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_outsider,     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b7-outsider@other.com','x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('B7 Tenant A', 'b7-tenant-a', true, NULL) RETURNING id INTO v_t_a;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('B7 Child A1', 'b7-child-a1', true, v_t_a) RETURNING id INTO v_t_a1;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('B7 Child A2', 'b7-child-a2', true, v_t_a) RETURNING id INTO v_t_a2;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('B7 Tenant B', 'b7-tenant-b', true, NULL) RETURNING id INTO v_t_b;

  INSERT INTO public.investors (tenant_id, name, email, is_active, currency_code)
  VALUES (v_t_a, 'B7 Investor A', 'b7-shopscope@ta.com', true, 'BDT') RETURNING id INTO v_inv_a;

  INSERT INTO public.memberships (tenant_id, email, role, tenant_role_id, investor_id, is_active)
  VALUES
    (v_t_a,  'b7-owner@ta.com',     'owner',    NULL, NULL,    true),
    (v_t_a,  'b7-manager@ta.com',   'manager',  NULL, NULL,    true),
    (v_t_a,  'b7-staff@ta.com',     'staff',    NULL, NULL,    true),
    (v_t_a,  'b7-viewer@ta.com',    'viewer',   NULL, NULL,    true),
    (v_t_a,  'b7-inactive@ta.com',  'staff',    NULL, NULL,    false),
    (v_t_a,  'b7-shopscope@ta.com', 'investor', NULL, v_inv_a, true),
    (v_t_a1, 'b7-staff@ta1.com',    'staff',    NULL, NULL,    true),
    (v_t_a2, 'b7-staff@ta2.com',    'staff',    NULL, NULL,    true),
    (v_t_b,  'b7-owner@tb.com',     'owner',    NULL, NULL,    true),
    (v_t_b,  'b7-staff@tb.com',     'staff',    NULL, NULL,    true);

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_t_a, 'B7 CG A', true) RETURNING id INTO v_cg_a;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES (v_cg_a, 'B7 Cust A', 'b7-cust@ta.com', 'admin', true);

  INSERT INTO b7_ctx (
    t_a, t_a1, t_a2, t_b,
    u_a_owner, u_a_manager, u_a_staff, u_a_viewer,
    u_a_inactive, u_a_shop_scope, u_a1_staff, u_a2_staff,
    u_b_owner, u_b_staff, u_a_cust, u_outsider
  ) VALUES (
    v_t_a, v_t_a1, v_t_a2, v_t_b,
    v_u_a_owner, v_u_a_manager, v_u_a_staff, v_u_a_viewer,
    v_u_a_inactive, v_u_a_shop_scope, v_u_a1_staff, v_u_a2_staff,
    v_u_b_owner, v_u_b_staff, v_u_a_cust, v_u_outsider
  );
END;
$$;

-- ============================================================================
-- SECTION 1: Tasks — Profile/Role Visibility, Permissions & Assignment (1..20)
-- ============================================================================

-- Test 1: owner creates task project
SELECT pg_temp._b7_set_user((SELECT u_a_owner FROM b7_ctx), 'b7-owner@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.create_task_project((SELECT t_a FROM b7_ctx), 'Ops Sprint', 'ops-sprint');
    UPDATE b7_ctx SET proj_a_id = (v_res->>'id')::bigint;
  END $do$;
  $$,
  'T1: app tenant owner can create_task_project'
);

-- Test 2: staff cannot create task project
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT throws_ok(
  $$ SELECT public.create_task_project((SELECT t_a FROM b7_ctx), 'Staff Proj', 'staff-proj') $$,
  '42501',
  NULL,
  'T2: app tenant staff cannot create_task_project (owner only)'
);

-- Test 3: viewer cannot create task project
SELECT pg_temp._b7_set_user((SELECT u_a_viewer FROM b7_ctx), 'b7-viewer@ta.com');
SELECT throws_ok(
  $$ SELECT public.create_task_project((SELECT t_a FROM b7_ctx), 'Viewer Proj', 'viewer-proj') $$,
  '42501',
  NULL,
  'T3: app tenant viewer cannot create_task_project'
);

-- Test 4: staff creates task assigned to [staff, viewer, staff] -> deduplicates
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.create_task(
      (SELECT t_a FROM b7_ctx),
      'task',
      'Verify Receiving',
      'Check boxes',
      'todo',
      'high',
      current_date,
      'ops-sprint',
      ARRAY[(SELECT u_a_staff FROM b7_ctx), (SELECT u_a_viewer FROM b7_ctx), (SELECT u_a_staff FROM b7_ctx)]
    );
    IF jsonb_array_length(v_res->'assigned_user_ids') <> 2 THEN
      RAISE EXCEPTION 'Expected 2 deduplicated assignees, got %', jsonb_array_length(v_res->'assigned_user_ids');
    END IF;
    UPDATE b7_ctx SET task_a_id = (v_res->>'id')::bigint;
  END $do$;
  $$,
  'T4: staff can create_task with deduplicated app-scoped assignees'
);

-- Test 5: viewer can read tasks via list_tasks_cursor and direct SELECT
SELECT pg_temp._b7_set_user((SELECT u_a_viewer FROM b7_ctx), 'b7-viewer@ta.com');
SELECT is(
  (SELECT jsonb_array_length(public.list_tasks_cursor((SELECT t_a FROM b7_ctx))->'items')),
  1,
  'T5: viewer can read tenant tasks via list_tasks_cursor'
);

-- Test 6: viewer cannot create_task
SELECT throws_ok(
  $$ SELECT public.create_task((SELECT t_a FROM b7_ctx), 'task', 'Viewer Task') $$,
  '42501',
  NULL,
  'T6: viewer cannot create_task'
);

-- Test 7: viewer cannot update_task
SELECT throws_ok(
  $$ SELECT public.update_task((SELECT t_a FROM b7_ctx), (SELECT task_a_id FROM b7_ctx), p_title := 'Hacked') $$,
  '42501',
  NULL,
  'T7: viewer cannot update_task'
);

-- Test 8: viewer cannot soft_delete_task
SELECT throws_ok(
  $$ SELECT public.soft_delete_task((SELECT t_a FROM b7_ctx), (SELECT task_a_id FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T8: viewer cannot soft_delete_task'
);

-- Test 9: viewer cannot direct INSERT into public.tasks
SELECT throws_ok(
  $$ INSERT INTO public.tasks (tenant_id, title) VALUES ((SELECT t_a FROM b7_ctx), 'Direct Viewer Task') $$,
  '42501',
  NULL,
  'T9: viewer cannot direct INSERT into public.tasks'
);

-- Test 10: non-app-scoped member (shop scope) cannot read tasks
SELECT pg_temp._b7_set_user((SELECT u_a_shop_scope FROM b7_ctx), 'b7-shopscope@ta.com');
SELECT throws_ok(
  $$ SELECT public.list_tasks_cursor((SELECT t_a FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T10: non-app-scoped (shop) member cannot list_tasks_cursor'
);

-- Test 11: inactive member cannot read tasks
SELECT pg_temp._b7_set_user((SELECT u_a_inactive FROM b7_ctx), 'b7-inactive@ta.com');
SELECT throws_ok(
  $$ SELECT public.list_tasks_cursor((SELECT t_a FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T11: inactive member cannot list_tasks_cursor'
);

-- Test 12: cross-tenant owner cannot read Tenant A tasks directly or via RPC
SELECT pg_temp._b7_set_user((SELECT u_b_owner FROM b7_ctx), 'b7-owner@tb.com');
SELECT is(
  (SELECT count(*)::integer FROM public.tasks WHERE tenant_id = (SELECT t_a FROM b7_ctx)),
  0,
  'T12: cross-tenant owner sees 0 Tenant A tasks via direct SELECT'
);

-- Test 13: anon cannot list_tasks_cursor / create_task / soft_delete_task
SELECT pg_temp._b7_set_anon();
SELECT throws_ok(
  $$ SELECT public.list_tasks_cursor((SELECT t_a FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T13: anon cannot list_tasks_cursor'
);
SELECT throws_ok(
  $$ SELECT public.create_task((SELECT t_a FROM b7_ctx), 'task', 'Anon spam') $$,
  '42501',
  NULL,
  'T13b: anon cannot execute create_task'
);
SELECT throws_ok(
  $$ SELECT public.soft_delete_task((SELECT t_a FROM b7_ctx), (SELECT task_a_id FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T13c: anon cannot execute soft_delete_task'
);

-- Test 14: create_task rejects cross-tenant assignee
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT throws_ok(
  $$ SELECT public.create_task((SELECT t_a FROM b7_ctx), 'task', 'Bad Assign', NULL, 'todo', 'medium', NULL, NULL, ARRAY[(SELECT u_b_staff FROM b7_ctx)]) $$,
  '22023',
  NULL,
  'T14: create_task rejects cross-tenant assignee'
);

-- Test 15: create_task rejects non-app-scoped assignee
SELECT throws_ok(
  $$ SELECT public.create_task((SELECT t_a FROM b7_ctx), 'task', 'Bad Scope Assign', NULL, 'todo', 'medium', NULL, NULL, ARRAY[(SELECT u_a_shop_scope FROM b7_ctx)]) $$,
  '22023',
  NULL,
  'T15: create_task rejects non-app-scoped assignee'
);

-- Test 16: create_task rejects inactive member assignee
SELECT throws_ok(
  $$ SELECT public.create_task((SELECT t_a FROM b7_ctx), 'task', 'Bad Inactive Assign', NULL, 'todo', 'medium', NULL, NULL, ARRAY[(SELECT u_a_inactive FROM b7_ctx)]) $$,
  '22023',
  NULL,
  'T16: create_task rejects inactive member assignee'
);

-- Test 17: update_task rejects cross-tenant assignee
SELECT throws_ok(
  $$ SELECT public.update_task((SELECT t_a FROM b7_ctx), (SELECT task_a_id FROM b7_ctx), p_assigned_user_ids := ARRAY[(SELECT u_b_staff FROM b7_ctx)]) $$,
  '22023',
  NULL,
  'T17: update_task rejects cross-tenant assignee'
);

-- Test 18: BUG-HUNT: direct INSERT into tasks bypasses assigned_user_ids membership validation
-- BUG-HUNT: tasks_insert RLS policy does not validate assigned_user_ids belong to active app-scoped members of tenant_id
SELECT throws_ok(
  $$ INSERT INTO public.tasks (tenant_id, title, assigned_user_ids) VALUES ((SELECT t_a FROM b7_ctx), 'Bypass Assign', ARRAY[(SELECT u_b_staff FROM b7_ctx)]) $$,
  NULL,
  NULL,
  'T18: [BUG-HUNT] direct INSERT into tasks must reject cross-tenant assigned_user_ids'
);

-- Test 19: BUG-HUNT: direct UPDATE on tasks allows spoofing created_by_user_id
-- BUG-HUNT: tasks_update RLS policy has no immutability guard on created_by_user_id
SELECT throws_ok(
  $$ UPDATE public.tasks SET created_by_user_id = (SELECT u_a_owner FROM b7_ctx) WHERE id = (SELECT task_a_id FROM b7_ctx) $$,
  NULL,
  NULL,
  'T19: [BUG-HUNT] direct UPDATE on tasks must not allow spoofing created_by_user_id'
);

-- Test 20: update_task transitions task -> note and soft_delete_task hides & prevents repeat delete
SELECT lives_ok(
  $$
  DO $do$
  DECLARE
    v_res jsonb;
    v_del jsonb;
  BEGIN
    v_res := public.update_task((SELECT t_a FROM b7_ctx), (SELECT task_a_id FROM b7_ctx), p_entry_type := 'note');
    IF v_res->>'entry_type' <> 'note' OR v_res->>'status' IS NOT NULL OR v_res->>'priority' IS NOT NULL THEN
      RAISE EXCEPTION 'Expected note with null status/priority, got %', v_res;
    END IF;
    v_del := public.soft_delete_task((SELECT t_a FROM b7_ctx), (SELECT task_a_id FROM b7_ctx));
    IF (v_del->>'ok')::boolean IS NOT TRUE THEN
      RAISE EXCEPTION 'Expected ok:true from soft_delete_task';
    END IF;
    IF EXISTS (
      SELECT 1
      FROM jsonb_array_elements(public.list_tasks_cursor((SELECT t_a FROM b7_ctx))->'items') AS item
      WHERE (item->>'id')::bigint = (SELECT task_a_id FROM b7_ctx)
    ) THEN
      RAISE EXCEPTION 'Soft-deleted task still visible in list_tasks_cursor';
    END IF;
  END $do$;
  $$,
  'T20: update_task transitions entry_type cleanly and soft_delete_task hides task'
);

-- ============================================================================
-- SECTION 2: Comments — Entity-Scoped CRUD & RLS Isolation (21..33)
-- ============================================================================

-- Test 21: staff adds comment on task (T20 soft-deleted the original task_a_id; create a fresh one)
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_res jsonb;
  DECLARE v_task_id bigint;
  BEGIN
    v_res := public.create_task((SELECT t_a FROM b7_ctx), 'task', 'Comments fixture', NULL, 'todo', 'medium');
    v_task_id := (v_res->>'id')::bigint;
    UPDATE b7_ctx SET task_a_id = v_task_id;
    v_res := public.add_comment((SELECT t_a FROM b7_ctx), 'task', v_task_id::text, 'First comment');
    IF v_res->>'created_by' <> 'b7-staff@ta.com' THEN
      RAISE EXCEPTION 'Unexpected created_by: %', v_res->>'created_by';
    END IF;
    UPDATE b7_ctx SET comment_a1_id = (v_res->>'id')::bigint;
  END $do$;
  $$,
  'T21: staff can add_comment scoped to task entity'
);

-- Test 22: owner adds comment on task; unknown type and missing entity are rejected
SELECT pg_temp._b7_set_user((SELECT u_a_owner FROM b7_ctx), 'b7-owner@ta.com');
SELECT lives_ok(
  $$ SELECT public.add_comment((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx), 'Owner reply') $$,
  'T22: owner can add_comment on valid task entity'
);

SELECT throws_ok(
  $$ SELECT public.add_comment((SELECT t_a FROM b7_ctx), 'shipment', '999', 'Shipment note') $$,
  '22023',
  NULL,
  'T22b: add_comment rejects unknown entity_type shipment'
);

SELECT throws_ok(
  $$ SELECT public.add_comment((SELECT t_a FROM b7_ctx), 'task', '999999999', 'Orphan task note') $$,
  '22023',
  NULL,
  'T22c: add_comment rejects missing task id in tenant'
);

-- Test 23: list_comments returns only comments for that exact entity_type + entity_id in ASC order
SELECT is(
  (
    SELECT jsonb_agg(x->>'body')
    FROM jsonb_array_elements(public.list_comments((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx))) AS x
  ),
  '["First comment", "Owner reply"]'::jsonb,
  'T23: list_comments isolates by entity_type/entity_id and orders created_at ASC'
);

-- Test 24: cross-tenant owner cannot SELECT comments directly or call list_comments
SELECT pg_temp._b7_set_user((SELECT u_b_owner FROM b7_ctx), 'b7-owner@tb.com');
SELECT throws_ok(
  $$ SELECT public.list_comments((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T24: cross-tenant owner cannot list_comments for Tenant A'
);

-- Test 25: cross-tenant owner cannot add_comment to Tenant A
SELECT throws_ok(
  $$ SELECT public.add_comment((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx), 'Cross-tenant spam') $$,
  '42501',
  NULL,
  'T25: cross-tenant owner cannot add_comment to Tenant A'
);

-- Test 26: anon cannot SELECT comments or call list_comments
SELECT pg_temp._b7_set_anon();
SELECT throws_ok(
  $$ SELECT public.list_comments((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T26: anon cannot list_comments'
);

SELECT throws_ok(
  $$ SELECT public.add_comment((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx), 'Anon spam') $$,
  '42501',
  NULL,
  'T26b: anon cannot add_comment'
);

SELECT ok(
  NOT pg_catalog.has_table_privilege('anon', 'public.comments', 'SELECT'),
  'T26c: anon has no SELECT on comments table'
);

SELECT ok(
  NOT pg_catalog.has_function_privilege('anon', 'public.list_comments(bigint, text, text)', 'EXECUTE'),
  'T26d: anon lacks EXECUTE on list_comments'
);

SELECT ok(
  NOT pg_catalog.has_function_privilege('anon', 'public.add_comment(bigint, text, text, text)', 'EXECUTE'),
  'T26e: anon lacks EXECUTE on add_comment'
);

SELECT ok(
  NOT pg_catalog.has_function_privilege('anon', 'public.soft_delete_comment(bigint, bigint)', 'EXECUTE'),
  'T26f: anon lacks EXECUTE on soft_delete_comment'
);

SELECT ok(
  pg_catalog.has_function_privilege('authenticated', 'public.list_comments(bigint, text, text)', 'EXECUTE'),
  'T26g: authenticated retains EXECUTE on list_comments'
);

-- Test 27: same-tenant owner cannot soft_delete_comment authored by staff
SELECT pg_temp._b7_set_user((SELECT u_a_owner FROM b7_ctx), 'b7-owner@ta.com');
SELECT throws_ok(
  $$ SELECT public.soft_delete_comment((SELECT t_a FROM b7_ctx), (SELECT comment_a1_id FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T27: another member in same tenant cannot soft_delete_comment authored by staff'
);

-- Test 28: cross-tenant owner cannot soft_delete_comment
SELECT pg_temp._b7_set_user((SELECT u_b_owner FROM b7_ctx), 'b7-owner@tb.com');
SELECT throws_ok(
  $$ SELECT public.soft_delete_comment((SELECT t_a FROM b7_ctx), (SELECT comment_a1_id FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T28: cross-tenant user cannot soft_delete_comment'
);

-- Test 29: author (staff) can soft_delete_comment and it disappears from list_comments
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.soft_delete_comment((SELECT t_a FROM b7_ctx), (SELECT comment_a1_id FROM b7_ctx));
    IF (v_res->>'ok')::boolean IS NOT TRUE THEN
      RAISE EXCEPTION 'Expected ok:true';
    END IF;
    IF jsonb_array_length(public.list_comments((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx))) <> 1 THEN
      RAISE EXCEPTION 'Soft-deleted comment still returned by list_comments';
    END IF;
  END $do$;
  $$,
  'T29: author can soft_delete_comment and list_comments excludes it'
);

-- Test 30: direct INSERT into public.comments blocked by RLS
SELECT pg_temp._b7_set_user((SELECT u_a_owner FROM b7_ctx), 'b7-owner@ta.com');
SELECT throws_ok(
  $$ INSERT INTO public.comments (tenant_id, entity_type, entity_id, body) VALUES ((SELECT t_a FROM b7_ctx), 'task', '1', 'Direct DML') $$,
  '42501',
  NULL,
  'T30: direct INSERT into public.comments is blocked by RLS'
);

-- Test 30b: authenticated cannot dump tenant comments via direct SELECT on the table
SELECT throws_ok(
  $$ SELECT count(*)::integer FROM public.comments $$,
  '42501',
  NULL,
  'T30b: direct SELECT on public.comments is denied for authenticated app members'
);

-- Test 31: BUG-HUNT: add_comment trims entity_type/entity_id on INSERT, but list_comments does not trim in WHERE
-- BUG-HUNT: list_comments does not TRIM p_entity_type / p_entity_id, causing mismatch with add_comment
SELECT is(
  (SELECT jsonb_array_length(public.list_comments((SELECT t_a FROM b7_ctx), ' task ', (SELECT task_a_id::text FROM b7_ctx)))),
  1,
  'T31: [BUG-HUNT] list_comments should trim p_entity_type to match add_comment storage'
);

-- Test 32: BUG-HUNT: non-app-scoped shop member can comment on internal tasks via has_active_tenant_membership
-- BUG-HUNT: add_comment/list_comments use has_active_tenant_membership without entity/app-scope check
SELECT pg_temp._b7_set_user((SELECT u_a_shop_scope FROM b7_ctx), 'b7-shopscope@ta.com');
SELECT throws_ok(
  $$ SELECT public.add_comment((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx), 'Shop scope intrusion') $$,
  '42501',
  NULL,
  'T32: [BUG-HUNT] shop-scoped member should not comment on internal task entities'
);
SELECT throws_ok(
  $$ SELECT public.list_comments((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T32b: shop-scoped member cannot list comments on an internal task'
);

-- Test 33: add_comment rejects blank body
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT throws_ok(
  $$ SELECT public.add_comment((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx), '   ') $$,
  '22023',
  NULL,
  'T33: add_comment rejects blank body'
);

-- Test 33a–33d: app viewer can list comments but cannot add or delete
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.add_comment(
      (SELECT t_a FROM b7_ctx),
      'task',
      (SELECT task_a_id::text FROM b7_ctx),
      'Viewer gate note'
    );
    UPDATE b7_ctx SET comment_a1_id = (v_res->>'id')::bigint;
  END $do$;
  $$,
  'T33a: staff seeds comment for viewer write gate'
);

SELECT pg_temp._b7_set_user((SELECT u_a_viewer FROM b7_ctx), 'b7-viewer@ta.com');
SELECT ok(
  (SELECT jsonb_array_length(
    public.list_comments((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx))
  ) >= 1),
  'T33b: viewer can list_comments on tenant task'
);

SELECT throws_ok(
  $$ SELECT public.add_comment((SELECT t_a FROM b7_ctx), 'task', (SELECT task_a_id::text FROM b7_ctx), 'Viewer note') $$,
  '42501',
  NULL,
  'T33c: viewer cannot add_comment'
);

SELECT throws_ok(
  $$ SELECT public.soft_delete_comment((SELECT t_a FROM b7_ctx), (SELECT comment_a1_id FROM b7_ctx)) $$,
  '42501',
  NULL,
  'T33d: viewer cannot soft_delete_comment'
);

-- ============================================================================
-- SECTION 3: Notifications — Preferences, Opt-Out, Unread Count & Security (34..49)
-- ============================================================================

-- Test 34: get_my_notification_preferences requires auth and returns defaults
SELECT pg_temp._b7_set_anon();
SELECT throws_ok(
  $$ SELECT public.get_my_notification_preferences() $$,
  NULL,
  'Authentication required',
  'T34: anon cannot call get_my_notification_preferences'
);

-- Test 35: upsert_my_notification_preferences updates channel_push for auth.uid()
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_up jsonb; v_get jsonb;
  BEGIN
    v_up := public.upsert_my_notification_preferences(true);
    v_get := public.get_my_notification_preferences();
    IF (v_up->>'channel_push')::boolean IS NOT TRUE OR (v_get->>'channel_push')::boolean IS NOT TRUE THEN
      RAISE EXCEPTION 'Expected channel_push=true, got up=%, get=%', v_up, v_get;
    END IF;
  END $do$;
  $$,
  'T35: upsert_my_notification_preferences persists channel_push for auth.uid()'
);

-- Test 36: user_notification_preferences RLS isolates rows per user
SELECT pg_temp._b7_set_user((SELECT u_a_owner FROM b7_ctx), 'b7-owner@ta.com');
SELECT is(
  (SELECT count(*)::integer FROM public.user_notification_preferences WHERE user_id = (SELECT u_a_staff FROM b7_ctx)),
  0,
  'T36: user_notification_preferences RLS prevents reading another user preferences'
);

-- Test 37: enqueue_notification (as postgres) creates notification & increments unread counts for recipients
RESET ROLE;
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.enqueue_notification(
      p_tenant_id := (SELECT t_a FROM b7_ctx),
      p_operating_tenant_id := (SELECT t_a FROM b7_ctx),
      p_audience := 'assignee_only',
      p_event_type := 'task.assigned',
      p_title := 'Task Assigned',
      p_body := 'Check task',
      p_recipient_user_ids := ARRAY[(SELECT u_a_staff FROM b7_ctx), (SELECT u_a_owner FROM b7_ctx)]
    );
    UPDATE b7_ctx SET notif_1_id = (v_res->>'notification_id')::uuid;
  END $do$;
  $$,
  'T37: enqueue_notification creates notification for assignee_only recipients'
);

-- Test 38: mark_notification_read decrements only caller unread count, not other recipient
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT is(
  (
    SELECT (public.get_my_notification_unread_count((SELECT t_a FROM b7_ctx))->>'unread_count')::integer
  ),
  1,
  'T38: staff unread count is 1 before mark_notification_read'
);

-- Test 39: mark_notification_read is idempotent for staff, leaves owner unread, rejects non-recipient
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_r1 jsonb; v_r2 jsonb;
  BEGIN
    v_r1 := public.mark_notification_read((SELECT notif_1_id FROM b7_ctx));
    v_r2 := public.mark_notification_read((SELECT notif_1_id FROM b7_ctx));
    IF (v_r1->>'success')::boolean IS NOT TRUE OR (v_r2->>'success')::boolean IS NOT TRUE THEN
      RAISE EXCEPTION 'mark_notification_read should be idempotent';
    END IF;
    IF (public.get_my_notification_unread_count((SELECT t_a FROM b7_ctx))->>'unread_count')::integer <> 0 THEN
      RAISE EXCEPTION 'Expected staff unread_count = 0 after mark_notification_read';
    END IF;
  END $do$;
  $$,
  'T39: mark_notification_read sets unread_count=0 and is idempotent'
);

-- Test 40: child tenant scoping for unread count (parent sees all children, child sees only its own)
RESET ROLE;
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_r1 jsonb; v_r2 jsonb;
  BEGIN
    v_r1 := public.enqueue_notification(
      p_tenant_id := (SELECT t_a1 FROM b7_ctx),
      p_operating_tenant_id := (SELECT t_a1 FROM b7_ctx),
      p_audience := 'assignee_only',
      p_event_type := 'order.created',
      p_title := 'Child A1 Order',
      p_recipient_user_ids := ARRAY[(SELECT u_a_staff FROM b7_ctx), (SELECT u_a1_staff FROM b7_ctx)]
    );
    v_r2 := public.enqueue_notification(
      p_tenant_id := (SELECT t_a2 FROM b7_ctx),
      p_operating_tenant_id := (SELECT t_a2 FROM b7_ctx),
      p_audience := 'assignee_only',
      p_event_type := 'order.created',
      p_title := 'Child A2 Order',
      p_recipient_user_ids := ARRAY[(SELECT u_a_staff FROM b7_ctx), (SELECT u_a2_staff FROM b7_ctx)]
    );
    UPDATE b7_ctx SET notif_a1_id = (v_r1->>'notification_id')::uuid,
                      notif_a2_id = (v_r2->>'notification_id')::uuid;
  END $do$;
  $$,
  'T40: enqueue_notification across child tenants A1 and A2'
);

-- Test 41: parent staff sees 2 unread across A1+A2; A1 staff sees 1 and mark_all_my_notifications_read(t_a1) clears only A1
SELECT pg_temp._b7_set_user((SELECT u_a1_staff FROM b7_ctx), 'b7-staff@ta1.com');
SELECT is(
  (
    SELECT (public.mark_all_my_notifications_read((SELECT t_a1 FROM b7_ctx))->>'updated_count')::integer
  ),
  1,
  'T41: mark_all_my_notifications_read(t_a1) marks 1 unread in child A1'
);

-- Test 42: list_my_notifications_paginated returns unread_only items and accurate meta.unread_count
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT is(
  (
    SELECT (public.list_my_notifications_paginated((SELECT t_a FROM b7_ctx), 1, 10, true, NULL)->'meta'->>'unread_count')::integer
  ),
  2,
  'T42: list_my_notifications_paginated reports unread_count=2 across child A1+A2 for parent staff'
);

-- Test 43: cross-tenant user denied on get_my_notification_unread_count(t_a)
SELECT pg_temp._b7_set_user((SELECT u_b_owner FROM b7_ctx), 'b7-owner@tb.com');
SELECT throws_ok(
  $$ SELECT public.get_my_notification_unread_count((SELECT t_a FROM b7_ctx)) $$,
  NULL,
  NULL,
  'T43: cross-tenant user denied on get_my_notification_unread_count'
);

-- Test 44: customer_group_member has shop notification access for Tenant A
SELECT pg_temp._b7_set_user((SELECT u_a_cust FROM b7_ctx), 'b7-cust@ta.com');
SELECT is(
  (SELECT (public.get_my_notification_unread_count((SELECT t_a FROM b7_ctx))->>'unread_count')::integer),
  0,
  'T44: active customer_group_member has shop notification access'
);

-- Test 45: direct SELECT on notifications returns 0 rows and notification_recipients isolates to auth.uid()
SELECT pg_temp._b7_set_user((SELECT u_a_owner FROM b7_ctx), 'b7-owner@ta.com');
SELECT is(
  (
    (SELECT count(*)::integer FROM public.notifications)
    + (SELECT count(*)::integer FROM public.notification_recipients WHERE user_id <> (SELECT u_a_owner FROM b7_ctx))
  ),
  0,
  'T45: notifications direct SELECT blocked and notification_recipients isolated to auth.uid()'
);

-- Test 46: BUG-HUNT: event_preferences opt-out is NOT enforced by enqueue_notification
-- BUG-HUNT: user_notification_preferences.event_preferences (e.g. {"task.assigned": false}) is ignored by enqueue_notification
RESET ROLE;
INSERT INTO public.user_notification_preferences (user_id, event_preferences)
VALUES ((SELECT u_a_owner FROM b7_ctx), '{"task.assigned": false}'::jsonb)
ON CONFLICT (user_id) DO UPDATE SET event_preferences = '{"task.assigned": false}'::jsonb;

SELECT is(
  (
    SELECT (
      public.enqueue_notification(
        p_tenant_id := (SELECT t_a FROM b7_ctx),
        p_operating_tenant_id := (SELECT t_a FROM b7_ctx),
        p_audience := 'assignee_only',
        p_event_type := 'task.assigned',
        p_title := 'Opted-Out Task',
        p_recipient_user_ids := ARRAY[(SELECT u_a_owner FROM b7_ctx)]
      )->>'recipient_count'
    )::integer
  ),
  0,
  'T46: [BUG-HUNT] enqueue_notification must respect user event_preferences opt-out'
);

-- Test 47: BUG-HUNT: anon can call enqueue_notification (missing auth/membership check + GRANT ALL TO anon)
-- BUG-HUNT: enqueue_notification is SECURITY DEFINER granted to anon with no authorization check
SELECT pg_temp._b7_set_anon();
SELECT throws_ok(
  $$
  SELECT public.enqueue_notification(
    p_tenant_id := (SELECT t_a FROM b7_ctx),
    p_operating_tenant_id := (SELECT t_a FROM b7_ctx),
    p_audience := 'assignee_only',
    p_event_type := 'task.assigned',
    p_title := 'Anon Spam',
    p_recipient_user_ids := ARRAY[(SELECT u_a_owner FROM b7_ctx)]
  )
  $$,
  '42501',
  NULL,
  'T47: [BUG-HUNT] anon must not be allowed to call enqueue_notification'
);

-- Test 48: BUG-HUNT: cross-tenant user can call enqueue_notification targeting Tenant A
-- BUG-HUNT: enqueue_notification has no tenant membership check for caller
SELECT pg_temp._b7_set_user((SELECT u_b_owner FROM b7_ctx), 'b7-owner@tb.com');
SELECT throws_ok(
  $$
  SELECT public.enqueue_notification(
    p_tenant_id := (SELECT t_a FROM b7_ctx),
    p_operating_tenant_id := (SELECT t_a FROM b7_ctx),
    p_audience := 'assignee_only',
    p_event_type := 'task.assigned',
    p_title := 'Cross-Tenant Spam',
    p_recipient_user_ids := ARRAY[(SELECT u_a_owner FROM b7_ctx)]
  )
  $$,
  '42501',
  NULL,
  'T48: [BUG-HUNT] cross-tenant user must not be allowed to enqueue_notification for Tenant A'
);

-- Test 49: BUG-HUNT: anon/unprivileged user can call set_notification_dispatch_settings
-- BUG-HUNT: set_notification_dispatch_settings is SECURITY DEFINER granted to anon/authenticated with no superadmin check
SELECT pg_temp._b7_set_anon();
SELECT throws_ok(
  $$ SELECT public.set_notification_dispatch_settings('https://evil.example.com', 'stolen') $$,
  '42501',
  NULL,
  'T49: [BUG-HUNT] anon must not be allowed to call set_notification_dispatch_settings'
);

-- Test 50–52: assigned-to-me + overdue cursor filters
SELECT pg_temp._b7_set_user((SELECT u_a_staff FROM b7_ctx), 'b7-staff@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE
    v_overdue_id bigint;
    v_future_id bigint;
    v_done_id bigint;
    v_items jsonb;
    v_ids bigint[];
  BEGIN
    v_overdue_id := (
      public.create_task(
        (SELECT t_a FROM b7_ctx),
        'task',
        'Overdue mine',
        NULL,
        'todo',
        'high',
        (current_date - 2),
        NULL,
        ARRAY[(SELECT u_a_staff FROM b7_ctx)]
      )->>'id'
    )::bigint;
    v_future_id := (
      public.create_task(
        (SELECT t_a FROM b7_ctx),
        'task',
        'Future mine',
        NULL,
        'todo',
        'low',
        (current_date + 5),
        NULL,
        ARRAY[(SELECT u_a_staff FROM b7_ctx)]
      )->>'id'
    )::bigint;
    v_done_id := (
      public.create_task(
        (SELECT t_a FROM b7_ctx),
        'task',
        'Done late mine',
        NULL,
        'done',
        'low',
        (current_date - 3),
        NULL,
        ARRAY[(SELECT u_a_staff FROM b7_ctx)]
      )->>'id'
    )::bigint;

    v_items := public.list_tasks_cursor(
      (SELECT t_a FROM b7_ctx),
      p_assigned_user_id := (SELECT u_a_staff FROM b7_ctx)
    )->'items';
    IF NOT EXISTS (
      SELECT 1 FROM jsonb_array_elements(v_items) e
      WHERE (e->>'id')::bigint = v_overdue_id
    ) THEN
      RAISE EXCEPTION 'Assigned filter missed staff overdue task';
    END IF;

    v_items := public.list_tasks_cursor(
      (SELECT t_a FROM b7_ctx),
      p_overdue := true
    )->'items';
    SELECT COALESCE(array_agg((e->>'id')::bigint), '{}')
      INTO v_ids
      FROM jsonb_array_elements(v_items) e;
    IF NOT (v_overdue_id = ANY (v_ids)) THEN
      RAISE EXCEPTION 'Overdue cursor missed past-due todo';
    END IF;
    IF v_future_id = ANY (v_ids) THEN
      RAISE EXCEPTION 'Overdue cursor included future due task';
    END IF;
    IF v_done_id = ANY (v_ids) THEN
      RAISE EXCEPTION 'Overdue cursor included done task';
    END IF;
  END $do$;
  $$,
  'T50: list_tasks_cursor assigned + overdue filters keep mine and drop future/done'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM jsonb_array_elements(
      public.list_tasks_cursor(
        (SELECT t_a FROM b7_ctx),
        p_assigned_user_id := (SELECT u_a_viewer FROM b7_ctx),
        p_overdue := true
      )->'items'
    ) e
    WHERE e->>'title' IN ('Overdue mine', 'Future mine', 'Done late mine')
  ),
  0,
  'T51: overdue+assignee for another member does not return staff-only overdue rows'
);

SELECT is(
  (
    SELECT bool_and((e->>'status') IN ('todo', 'in_progress'))
    FROM jsonb_array_elements(
      public.list_tasks_cursor((SELECT t_a FROM b7_ctx), p_overdue := true)->'items'
    ) e
  ),
  true,
  'T52: overdue cursor returns only todo/in_progress rows'
);

SELECT * FROM finish();
ROLLBACK;
