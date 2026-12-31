BEGIN;

SELECT plan(24);

-- ============================================================================
-- Fixture setup: two isolated tenants, two users, system & tenant tag data
-- ============================================================================
CREATE TEMP TABLE _tp_ctx (
  k text PRIMARY KEY,
  v bigint
);
GRANT ALL ON TABLE _tp_ctx TO authenticated, anon;

INSERT INTO public.tenants (id, name, slug, is_active)
VALUES
  (999401, 'Tags Push Tenant A', 'tp-test-a', true),
  (999402, 'Tags Push Tenant B', 'tp-test-b', true)
ON CONFLICT (id) DO UPDATE SET is_active = true;

INSERT INTO public.memberships (email, role, is_active, tenant_id)
VALUES
  ('user-a@tp-test.local', 'owner', true, 999401),
  ('user-b@tp-test.local', 'owner', true, 999402);

-- Seed system tag category, Tenant A private category, Tenant B private category
DO $$
DECLARE
  v_cat_sys bigint;
  v_cat_a bigint;
  v_cat_b bigint;
  v_tag_sys bigint;
  v_tag_a bigint;
  v_tag_b bigint;
BEGIN
  INSERT INTO public.tag_categories (module_key, code, name, cardinality, is_system, tenant_id, sort_order, is_active)
  VALUES ('tp_test_mod', 'sys_cat', 'System Cat', 'many', true, NULL, 1, true)
  RETURNING id INTO v_cat_sys;

  INSERT INTO public.tag_categories (module_key, code, name, cardinality, is_system, tenant_id, sort_order, is_active)
  VALUES ('tp_test_mod', 'tenant_a_cat', 'Tenant A Cat', 'many', false, 999401, 2, true)
  RETURNING id INTO v_cat_a;

  INSERT INTO public.tag_categories (module_key, code, name, cardinality, is_system, tenant_id, sort_order, is_active)
  VALUES ('tp_test_mod', 'tenant_b_cat', 'Tenant B Cat', 'many', false, 999402, 3, true)
  RETURNING id INTO v_cat_b;

  INSERT INTO public.tags (tenant_id, name, slug, color, type, created_by_email, category_id, metadata, is_system, is_active)
  VALUES (NULL, 'System Tag', 'sys-tag-1', '#111111', 'general', 'system@tp-test.local', v_cat_sys, '{}'::jsonb, true, true)
  RETURNING id INTO v_tag_sys;

  INSERT INTO public.tags (tenant_id, name, slug, color, type, created_by_email, category_id, metadata, is_system, is_active)
  VALUES (999401, 'Tenant A Tag', 'ta-tag-1', '#222222', 'general', 'user-a@tp-test.local', v_cat_a, '{}'::jsonb, false, true)
  RETURNING id INTO v_tag_a;

  INSERT INTO public.tags (tenant_id, name, slug, color, type, created_by_email, category_id, metadata, is_system, is_active)
  VALUES (999402, 'Tenant B Tag', 'tb-tag-1', '#333333', 'general', 'user-b@tp-test.local', v_cat_b, '{}'::jsonb, false, true)
  RETURNING id INTO v_tag_b;

  INSERT INTO _tp_ctx(k, v) VALUES
    ('cat_sys', v_cat_sys),
    ('cat_a', v_cat_a),
    ('cat_b', v_cat_b),
    ('tag_sys', v_tag_sys),
    ('tag_a', v_tag_a),
    ('tag_b', v_tag_b);
END;
$$;

-- Seed auth.users for push subscription FK if present (safe no-op check via pg_temp helper)
DO $$
BEGIN
  INSERT INTO auth.users (id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    ('00000000-0000-0000-0000-000000999401'::uuid, 'authenticated', 'authenticated', 'user-a@tp-test.local', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
    ('00000000-0000-0000-0000-000000999402'::uuid, 'authenticated', 'authenticated', 'user-b@tp-test.local', now(), '{}'::jsonb, '{}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;
END;
$$;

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
-- 1. Tag RPCs: list_tag_categories, list_tags_for_category, get_tag_by_slug
-- ============================================================================
SET LOCAL ROLE authenticated;
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999401', 'user-a@tp-test.local');

SELECT is(
  json_array_length(public.list_tag_categories('tp_test_mod')),
  2,
  'User A list_tag_categories returns system + Tenant A categories (excludes Tenant B)'
);

SELECT is(
  json_array_length(public.list_tags_for_category((SELECT v FROM _tp_ctx WHERE k = 'cat_a'), NULL, NULL)),
  1,
  'User A list_tags_for_category by category_id returns Tenant A tag'
);

SELECT is(
  json_array_length(public.list_tags_for_category(NULL, 'tp_test_mod', 'sys_cat')),
  1,
  'User A list_tags_for_category by module_key + code returns system tag'
);

SELECT is(
  json_array_length(public.list_tags_for_category((SELECT v FROM _tp_ctx WHERE k = 'cat_b'), NULL, NULL)),
  0,
  'User A list_tags_for_category cannot access Tenant B private category'
);

SELECT is(
  (public.get_tag_by_slug((SELECT v FROM _tp_ctx WHERE k = 'cat_a'), NULL, NULL, 'ta-tag-1') ->> 'slug'),
  'ta-tag-1',
  'User A get_tag_by_slug resolves Tenant A tag'
);

SELECT is(
  (public.get_tag_by_slug(NULL, 'tp_test_mod', 'sys_cat', 'sys-tag-1') ->> 'slug'),
  'sys-tag-1',
  'User A get_tag_by_slug resolves system tag by module_key + code'
);

SELECT ok(
  public.get_tag_by_slug((SELECT v FROM _tp_ctx WHERE k = 'cat_b'), NULL, NULL, 'tb-tag-1') IS NULL,
  'User A get_tag_by_slug returns NULL for Tenant B private category'
);

SELECT ok(
  public.get_tag_by_slug((SELECT v FROM _tp_ctx WHERE k = 'cat_a'), NULL, NULL, NULL) IS NULL,
  'get_tag_by_slug returns NULL when p_slug is NULL'
);

-- ============================================================================
-- 2. entity_tags & tags RLS isolation
-- ============================================================================
INSERT INTO public.entity_tags (tenant_id, tag_id, entity_type, entity_id)
VALUES (999401, (SELECT v FROM _tp_ctx WHERE k = 'tag_a'), 'product', 'prod-101');

SELECT is(
  (SELECT count(*)::int FROM public.entity_tags WHERE tenant_id = 999401 AND entity_id = 'prod-101'),
  1,
  'User A can insert and select entity_tags in Tenant A'
);

-- Switch to User B (Tenant B)
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999402', 'user-b@tp-test.local');

SELECT is(
  (SELECT count(*)::int FROM public.entity_tags WHERE tenant_id = 999401),
  0,
  'RLS on entity_tags hides Tenant A rows from Tenant B user'
);

SELECT throws_ok(
  format($$INSERT INTO public.entity_tags (tenant_id, tag_id, entity_type, entity_id) VALUES (999401, %s, 'product', 'prod-evil')$$, (SELECT v FROM _tp_ctx WHERE k = 'tag_b')),
  '42501',
  NULL,
  'RLS on entity_tags blocks Tenant B user from inserting into Tenant A'
);

SELECT is(
  (SELECT count(*)::int FROM public.tags WHERE id = (SELECT v FROM _tp_ctx WHERE k = 'tag_a')),
  0,
  'RLS on tags hides Tenant A private tag from Tenant B user'
);

SELECT is(
  (SELECT count(*)::int FROM public.tag_categories WHERE id = (SELECT v FROM _tp_ctx WHERE k = 'cat_a')),
  0,
  'RLS on tag_categories hides Tenant A private category from Tenant B user'
);

-- ============================================================================
-- 3. Push subscriptions: save_my_push_subscription / delete_my_push_subscription
-- ============================================================================
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999401', 'user-a@tp-test.local');

-- Save web token
SELECT is(
  (public.save_my_push_subscription('fcm-token-a-web-1', 'web') ->> 'success')::boolean,
  true,
  'User A save_my_push_subscription saves web token'
);

-- Save second (android) token
SELECT is(
  (public.save_my_push_subscription('fcm-token-a-android-2', 'android') ->> 'channel_push')::boolean,
  true,
  'User A save_my_push_subscription saves android token and enables channel_push'
);

-- Validation errors
SELECT is(
  (public.save_my_push_subscription('   ', 'web') ->> 'success')::boolean,
  false,
  'save_my_push_subscription rejects blank token'
);

SELECT is(
  (public.save_my_push_subscription('fcm-token-bad-plat', 'ios') ->> 'success')::boolean,
  false,
  'save_my_push_subscription rejects unsupported platform'
);

-- User B isolation: cannot view User A subscriptions via RLS and cannot delete User A token
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999402', 'user-b@tp-test.local');

SELECT is(
  (SELECT count(*)::int FROM public.user_push_subscriptions WHERE fcm_token = 'fcm-token-a-web-1'),
  0,
  'RLS on user_push_subscriptions hides User A tokens from User B'
);

SELECT is(
  (public.delete_my_push_subscription('fcm-token-a-web-1') ->> 'success')::boolean,
  true,
  'User B delete_my_push_subscription completes without affecting other users'
);

-- Switch back to User A: both tokens must STILL exist!
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999401', 'user-a@tp-test.local');

SELECT is(
  (SELECT count(*)::int FROM public.user_push_subscriptions),
  2,
  'User B could not delete User A push subscription (both tokens intact)'
);

-- Delete first token -> 1 remaining, channel_push stays true
SELECT is(
  (public.delete_my_push_subscription('fcm-token-a-web-1') ->> 'remaining_subscriptions')::int,
  1,
  'Deleting first of two subscriptions leaves 1 remaining'
);

-- Delete last token -> 0 remaining, channel_push flips to false
SELECT is(
  (public.delete_my_push_subscription('fcm-token-a-android-2') ->> 'channel_push')::boolean,
  false,
  'Deleting last subscription disables channel_push'
);

-- Blank token returns success=false
SELECT is(
  (public.delete_my_push_subscription('') ->> 'success')::boolean,
  false,
  'delete_my_push_subscription rejects empty token'
);

-- Unauthenticated caller is rejected
RESET ROLE;
SELECT set_config('request.jwt.claims', '{}', true);
SELECT set_config('request.jwt.claim.sub', '', true);
SET LOCAL ROLE anon;

SELECT throws_ok(
  $$SELECT public.save_my_push_subscription('anon-token', 'web')$$,
  'P0001',
  'Authentication required',
  'Anonymous caller cannot call save_my_push_subscription'
);

SELECT * FROM finish();
ROLLBACK;
