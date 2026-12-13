-- Tasks module — filters, overdue edges, validation, and privilege corners.
-- Complements b7_tasks_comments_notifications_bug_hunt.sql (roles/assignees).
-- Asserts expected CORRECT behavior; suspected production bugs tagged -- BUG-HUNT:.
BEGIN;

SELECT plan(30);

CREATE TEMP TABLE tsk_ctx (
  t_a       bigint,
  t_b       bigint,
  u_owner   uuid,
  u_manager uuid,
  u_staff   uuid,
  u_viewer  uuid,
  u_b_staff uuid,
  proj_id   bigint,
  task_todo bigint,
  task_ip   bigint,
  task_due_today bigint,
  task_note bigint,
  task_evt  bigint
);
GRANT ALL ON TABLE tsk_ctx TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp._tsk_set_user(p_uid uuid, p_email text)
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

CREATE OR REPLACE FUNCTION pg_temp._tsk_set_anon()
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'anon', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.role', 'anon', true);
END;
$$;

DO $$
DECLARE
  v_t_a bigint;
  v_t_b bigint;
  v_u_owner   uuid := '81000000-0000-0000-0000-000000000001';
  v_u_manager uuid := '81000000-0000-0000-0000-000000000002';
  v_u_staff   uuid := '81000000-0000-0000-0000-000000000003';
  v_u_viewer  uuid := '81000000-0000-0000-0000-000000000004';
  v_u_b_staff uuid := '81000000-0000-0000-0000-000000000010';
BEGIN
  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_u_owner,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'tsk-owner@ta.com',   'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_manager, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'tsk-manager@ta.com', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_staff,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'tsk-staff@ta.com',   'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_viewer,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'tsk-viewer@ta.com',  'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_b_staff, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'tsk-staff@tb.com',   'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('TSK Tenant A', 'tsk-tenant-a', true, NULL) RETURNING id INTO v_t_a;
  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('TSK Tenant B', 'tsk-tenant-b', true, NULL) RETURNING id INTO v_t_b;

  INSERT INTO public.memberships (tenant_id, email, role, tenant_role_id, investor_id, is_active)
  VALUES
    (v_t_a, 'tsk-owner@ta.com',   'owner',   NULL, NULL, true),
    (v_t_a, 'tsk-manager@ta.com', 'manager', NULL, NULL, true),
    (v_t_a, 'tsk-staff@ta.com',   'staff',   NULL, NULL, true),
    (v_t_a, 'tsk-viewer@ta.com',  'viewer',  NULL, NULL, true),
    (v_t_b, 'tsk-staff@tb.com',   'staff',   NULL, NULL, true);

  INSERT INTO tsk_ctx (t_a, t_b, u_owner, u_manager, u_staff, u_viewer, u_b_staff)
  VALUES (v_t_a, v_t_b, v_u_owner, v_u_manager, v_u_staff, v_u_viewer, v_u_b_staff);
END;
$$;

SELECT pg_temp._tsk_set_user((SELECT u_owner FROM tsk_ctx), 'tsk-owner@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.create_task_project((SELECT t_a FROM tsk_ctx), 'Ops', 'ops');
    UPDATE tsk_ctx SET proj_id = (v_res->>'id')::bigint;
  END $do$;
  $$,
  'T1: owner can create_task_project'
);

SELECT throws_ok(
  $$ SELECT public.create_task_project((SELECT t_a FROM tsk_ctx), 'Ops', 'ops') $$,
  '23505',
  NULL,
  'T2: duplicate project slug is rejected'
);

SELECT pg_temp._tsk_set_user((SELECT u_staff FROM tsk_ctx), 'tsk-staff@ta.com');
SELECT throws_ok(
  $$ SELECT public.update_task_project((SELECT t_a FROM tsk_ctx), (SELECT proj_id FROM tsk_ctx), 'Hacked', 'ops') $$,
  '42501',
  NULL,
  'T3: staff cannot update_task_project'
);

SELECT pg_temp._tsk_set_user((SELECT u_manager FROM tsk_ctx), 'tsk-manager@ta.com');
SELECT lives_ok(
  $$ SELECT public.create_task((SELECT t_a FROM tsk_ctx), 'task', 'Manager can write') $$,
  'T4: manager can create_task'
);

SELECT throws_ok(
  $$ SELECT public.create_task((SELECT t_a FROM tsk_ctx), 'task', '   ') $$,
  '22023',
  NULL,
  'T5: blank title is rejected'
);

SELECT throws_ok(
  $$ SELECT public.create_task((SELECT t_a FROM tsk_ctx), 'ticket', 'Bad type') $$,
  '22023',
  NULL,
  'T6: invalid entry_type is rejected'
);

SELECT throws_ok(
  $$ SELECT public.create_task((SELECT t_a FROM tsk_ctx), 'task', 'No proj', NULL, 'todo', 'low', NULL, 'missing-slug') $$,
  '22023',
  NULL,
  'T7: unknown project slug is rejected'
);

SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.create_task(
      (SELECT t_a FROM tsk_ctx), 'event', 'Standup', NULL, 'todo', 'high', current_date - 3, 'ops'
    );
    IF v_res->>'status' IS NOT NULL OR v_res->>'priority' IS NOT NULL THEN
      RAISE EXCEPTION 'Event must store null status/priority, got %', v_res;
    END IF;
    UPDATE tsk_ctx SET task_evt = (v_res->>'id')::bigint;
  END $do$;
  $$,
  'T8: event/note strip status and priority even if caller sends them'
);

SELECT pg_temp._tsk_set_user((SELECT u_staff FROM tsk_ctx), 'tsk-staff@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE
    v_todo jsonb;
    v_ip jsonb;
    v_today jsonb;
    v_note jsonb;
  BEGIN
    v_todo := public.create_task(
      (SELECT t_a FROM tsk_ctx), 'task', 'NEEDLE_OVERDUE_TODO', 'body needle',
      'todo', 'high', current_date - 2, 'ops', ARRAY[(SELECT u_staff FROM tsk_ctx)]
    );
    v_ip := public.create_task(
      (SELECT t_a FROM tsk_ctx), 'task', 'In progress late',
      NULL, 'in_progress', 'medium', current_date - 1, 'ops', ARRAY[(SELECT u_staff FROM tsk_ctx)]
    );
    v_today := public.create_task(
      (SELECT t_a FROM tsk_ctx), 'task', 'Due today',
      NULL, 'todo', 'low', current_date, 'ops', ARRAY[(SELECT u_staff FROM tsk_ctx)]
    );
    v_note := public.create_task(
      (SELECT t_a FROM tsk_ctx), 'note', 'Past note',
      NULL, NULL, NULL, current_date - 5, 'ops'
    );
    UPDATE tsk_ctx SET
      task_todo = (v_todo->>'id')::bigint,
      task_ip = (v_ip->>'id')::bigint,
      task_due_today = (v_today->>'id')::bigint,
      task_note = (v_note->>'id')::bigint;
  END $do$;
  $$,
  'T9: staff seeds overdue, due-today, and note rows'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM jsonb_array_elements(
      public.list_tasks_cursor((SELECT t_a FROM tsk_ctx), p_overdue := true)->'items'
    ) e
    WHERE (e->>'id')::bigint = (SELECT task_due_today FROM tsk_ctx)
  ),
  0,
  'T10: due today is not overdue (due_date < current_date)'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM jsonb_array_elements(
      public.list_tasks_cursor((SELECT t_a FROM tsk_ctx), p_overdue := true)->'items'
    ) e
    WHERE (e->>'id')::bigint IN ((SELECT task_todo FROM tsk_ctx), (SELECT task_ip FROM tsk_ctx))
  ),
  2,
  'T11: overdue includes past-due todo and in_progress'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM jsonb_array_elements(
      public.list_tasks_cursor((SELECT t_a FROM tsk_ctx), p_overdue := true)->'items'
    ) e
    WHERE (e->>'id')::bigint IN ((SELECT task_note FROM tsk_ctx), (SELECT task_evt FROM tsk_ctx))
  ),
  0,
  'T12: overdue excludes notes/events (status not todo/in_progress)'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM jsonb_array_elements(
      public.list_tasks_cursor((SELECT t_a FROM tsk_ctx), p_search := 'NEEDLE_OVERDUE_TODO')->'items'
    ) e
    WHERE (e->>'id')::bigint = (SELECT task_todo FROM tsk_ctx)
  ),
  1,
  'T13: search matches title'
);

SELECT ok(
  (
    SELECT bool_and(e->>'status' = 'in_progress')
    FROM jsonb_array_elements(
      public.list_tasks_cursor((SELECT t_a FROM tsk_ctx), p_status := 'in_progress')->'items'
    ) e
  ),
  'T14: status filter returns only in_progress'
);

SELECT ok(
  (
    SELECT bool_and(e->>'entry_type' = 'note')
    FROM jsonb_array_elements(
      public.list_tasks_cursor((SELECT t_a FROM tsk_ctx), p_entry_type := 'note')->'items'
    ) e
  ),
  'T15: entry_type filter returns only notes'
);

SELECT ok(
  (
    SELECT bool_and(e->>'project_slug' = 'ops')
    FROM jsonb_array_elements(
      public.list_tasks_cursor((SELECT t_a FROM tsk_ctx), p_project_slug := 'ops')->'items'
    ) e
  ),
  'T16: project_slug filter returns only that project'
);

SELECT ok(
  (
    SELECT (page->>'nextCursor') IS NOT NULL
       AND jsonb_array_length(page->'items') = 1
    FROM (
      SELECT public.list_tasks_cursor((SELECT t_a FROM tsk_ctx), p_limit := 1) AS page
    ) s
  ),
  'T17: cursor page size 1 sets nextCursor when more rows exist'
);

SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_id bigint;
  BEGIN
    v_id := (public.create_task((SELECT t_a FROM tsk_ctx), 'task', 'To delete twice')->>'id')::bigint;
    PERFORM public.soft_delete_task((SELECT t_a FROM tsk_ctx), v_id);
    BEGIN
      PERFORM public.soft_delete_task((SELECT t_a FROM tsk_ctx), v_id);
      RAISE EXCEPTION 'Second soft_delete should fail';
    EXCEPTION
      WHEN insufficient_privilege THEN
        NULL;
    END;
  END $do$;
  $$,
  'T18: repeat soft_delete_task on the same row is rejected'
);

SELECT lives_ok(
  $$
  DO $do$
  DECLARE v_id bigint;
  BEGIN
    v_id := (public.create_task((SELECT t_a FROM tsk_ctx), 'task', 'Gone')->>'id')::bigint;
    PERFORM public.soft_delete_task((SELECT t_a FROM tsk_ctx), v_id);
    BEGIN
      PERFORM public.update_task((SELECT t_a FROM tsk_ctx), v_id, p_title := 'Revive');
      RAISE EXCEPTION 'update_task on soft-deleted row should fail';
    EXCEPTION
      WHEN insufficient_privilege THEN
        NULL;
    END;
  END $do$;
  $$,
  'T19: update_task on a soft-deleted row is rejected'
);

SELECT throws_ok(
  $$ SELECT public.update_task((SELECT t_b FROM tsk_ctx), (SELECT task_todo FROM tsk_ctx), p_title := 'Stolen') $$,
  '42501',
  NULL,
  'T20: cannot update Tenant A task using Tenant B tenant_id'
);

-- BUG-HUNT: tasks_insert RLS must not allow spoofing created_by_user_id
SELECT throws_ok(
  $$
  INSERT INTO public.tasks (tenant_id, title, created_by_user_id)
  VALUES ((SELECT t_a FROM tsk_ctx), 'Spoof creator', (SELECT u_owner FROM tsk_ctx))
  $$,
  '42501',
  NULL,
  'T21: [BUG-HUNT] direct INSERT cannot spoof created_by_user_id'
);

-- BUG-HUNT: tenant_id must stay immutable
SELECT throws_ok(
  $$ UPDATE public.tasks SET tenant_id = (SELECT t_b FROM tsk_ctx) WHERE id = (SELECT task_todo FROM tsk_ctx) $$,
  '42501',
  NULL,
  'T22: [BUG-HUNT] direct UPDATE cannot move a task to another tenant'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM jsonb_array_elements(public.list_app_tenant_members((SELECT t_a FROM tsk_ctx))) m
    WHERE (m->>'user_id') = (SELECT u_b_staff::text FROM tsk_ctx)
  ),
  0,
  'T23: list_app_tenant_members does not return the other company'
);

-- BUG-HUNT: GRANT ALL ON create_task TO anon; RPC must still deny unsigned callers
SELECT pg_temp._tsk_set_anon();
SELECT throws_ok(
  $$ SELECT public.create_task((SELECT t_a FROM tsk_ctx), 'task', 'Anon spam') $$,
  '42501',
  NULL,
  'T24: [BUG-HUNT] anon must not create_task despite GRANT ALL'
);

SELECT throws_ok(
  $$ SELECT public.list_app_tenant_members((SELECT t_a FROM tsk_ctx)) $$,
  '42501',
  NULL,
  'T25: [BUG-HUNT] anon must not list_app_tenant_members'
);

SELECT pg_temp._tsk_set_user((SELECT u_owner FROM tsk_ctx), 'tsk-owner@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  BEGIN
    PERFORM public.delete_task_project((SELECT t_a FROM tsk_ctx), (SELECT proj_id FROM tsk_ctx));
    IF EXISTS (
      SELECT 1 FROM public.tasks
      WHERE id = (SELECT task_todo FROM tsk_ctx)
        AND project_slug IS NOT NULL
    ) THEN
      RAISE EXCEPTION 'Deleting a project must clear task.project_slug';
    END IF;
  END $do$;
  $$,
  'T26: delete_task_project clears project_slug on remaining tasks'
);

SELECT pg_temp._tsk_set_user((SELECT u_staff FROM tsk_ctx), 'tsk-staff@ta.com');
SELECT lives_ok(
  $$
  DO $do$
  DECLARE
    v_a bigint;
    v_b bigint;
    v_todo bigint;
    v_res jsonb;
  BEGIN
    v_a := (public.create_task((SELECT t_a FROM tsk_ctx), 'task', 'Bulk done A', NULL, 'done')->>'id')::bigint;
    v_b := (public.create_task((SELECT t_a FROM tsk_ctx), 'task', 'Bulk done B', NULL, 'done')->>'id')::bigint;
    v_todo := (public.create_task((SELECT t_a FROM tsk_ctx), 'task', 'Bulk open')->>'id')::bigint;

    v_res := public.soft_delete_tasks_for_staff((SELECT t_a FROM tsk_ctx), ARRAY[v_a, v_b]);
    IF (v_res->>'ok')::boolean IS NOT TRUE THEN
      RAISE EXCEPTION 'Expected ok from bulk delete';
    END IF;
    IF EXISTS (SELECT 1 FROM public.tasks WHERE id IN (v_a, v_b) AND deleted_at IS NULL) THEN
      RAISE EXCEPTION 'Bulk delete left done rows visible';
    END IF;

    v_a := (public.create_task((SELECT t_a FROM tsk_ctx), 'task', 'Bulk done C', NULL, 'done')->>'id')::bigint;
    BEGIN
      PERFORM public.soft_delete_tasks_for_staff((SELECT t_a FROM tsk_ctx), ARRAY[v_todo, v_a]);
      RAISE EXCEPTION 'Mixed todo+done bulk delete should fail';
    EXCEPTION
      WHEN data_exception THEN
        IF EXISTS (
          SELECT 1 FROM public.tasks
          WHERE id IN (v_todo, v_a) AND deleted_at IS NOT NULL
        ) THEN
          RAISE EXCEPTION 'Failed bulk delete must not mark any selected row deleted';
        END IF;
    END;
  END $do$;
  $$,
  'T27: bulk delete removes only done rows in one step and leaves todos on mixed failure'
);

SELECT throws_ok(
  $$
  SELECT public.soft_delete_tasks_for_staff(
    (SELECT t_a FROM tsk_ctx),
    ARRAY[(SELECT task_todo FROM tsk_ctx)]
  )
  $$,
  '22023',
  NULL,
  'T28: bulk RPC rejects a todo id'
);

SELECT pg_temp._tsk_set_user((SELECT u_viewer FROM tsk_ctx), 'tsk-viewer@ta.com');
SELECT throws_ok(
  $$ SELECT public.soft_delete_tasks_for_staff((SELECT t_a FROM tsk_ctx), ARRAY[1]) $$,
  '42501',
  NULL,
  'T29: viewer cannot bulk delete tasks'
);

SELECT pg_temp._tsk_set_anon();
SELECT throws_ok(
  $$ SELECT public.soft_delete_tasks_for_staff((SELECT t_a FROM tsk_ctx), ARRAY[1]) $$,
  '42501',
  NULL,
  'T30: anon cannot execute soft_delete_tasks_for_staff'
);

SELECT * FROM finish();
ROLLBACK;
