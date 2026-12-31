-- Phase 4 pgTAP Suite: PBC Backlog, PBC Procurement Transitions & Preorder Costing Gaps
-- Covers:
--   1. upsert_pbc_backlog_from_item
--   2. add_pbc_backlog_to_costing_file
--   3. list_pbc_backlog_items (BUG-HUNT: missing RPC called by frontend usePbcBacklog.ts)
--   4. staff_mark_pbc_packed & staff_close_pbc_procurement
--   5. update_costing_file
--   6. update_costing_file_item_customer_profit
--   7. update_costing_file_item_enrichment (7-arg & 8-arg overloads)
--   8. list_costing_files_for_actor (2-arg & 4-arg paginated overloads)

BEGIN;

SELECT plan(31);

CREATE TEMP TABLE pg_temp.pbc_ctx (
  t_a bigint,
  t_b bigint,
  cg_a bigint,
  cg_a2 bigint,
  cg_b bigint,
  prof_a bigint,
  product_id bigint,
  pbc_file_src_id bigint,
  pbc_file_dst_id bigint,
  pbc_file_noprof_id bigint,
  pbc_file_proc_id bigint,
  pbc_item_id bigint,
  backlog_id bigint,
  cf_draft_id bigint,
  cf_offered_id bigint,
  cf_item_id bigint
);

GRANT SELECT, UPDATE ON pg_temp.pbc_ctx TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp.set_auth(p_uid uuid, p_email text)
RETURNS void
LANGUAGE plpgsql
AS $$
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
  PERFORM set_config('request.jwt.claim.email', p_email, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
END;
$$;

DO $$
DECLARE
  v_t_a bigint;
  v_t_b bigint;
  v_cg_a bigint;
  v_cg_a2 bigint;
  v_cg_b bigint;
  v_prof_a bigint;
  v_gbp bigint;
  v_bdt bigint;
  v_prod bigint;
  v_pbc_src bigint;
  v_pbc_dst bigint;
  v_pbc_noprof bigint;
  v_pbc_proc bigint;
  v_pbc_item bigint;
  v_cf_draft bigint;
  v_cf_offered bigint;
  v_cf_item bigint;
  v_m_owner bigint;
  v_m_staff bigint;

  v_u_owner uuid := '30000000-0000-0000-0000-000000000001';
  v_u_staff uuid := '30000000-0000-0000-0000-000000000002';
  v_u_cust  uuid := '30000000-0000-0000-0000-000000000003';
  v_u_other uuid := '30000000-0000-0000-0000-000000000004';
BEGIN
  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_u_owner, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'owner_a@pbc-p4.test', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_staff, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'staff_a@pbc-p4.test', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_cust,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'cust_a@pbc-p4.test',  'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_other, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'other_b@pbc-p4.test', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('PBC Phase4 Tenant A', 'pbc-p4-a-' || substr(md5(random()::text), 1, 6), true)
  RETURNING id INTO v_t_a;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('PBC Phase4 Tenant B', 'pbc-p4-b-' || substr(md5(random()::text), 1, 6), true)
  RETURNING id INTO v_t_b;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_t_a, 'PBC CG A1', true)
  RETURNING id INTO v_cg_a;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_t_a, 'PBC CG A2', true)
  RETURNING id INTO v_cg_a2;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_t_b, 'PBC CG B1', true)
  RETURNING id INTO v_cg_b;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, customer_group_id, name, phone, is_active)
  VALUES (v_t_a, 'customer', v_cg_a, v_cg_a, 'PBC Customer Profile A', '01700000010', true)
  RETURNING id INTO v_prof_a;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_a, 'owner_a@pbc-p4.test', 'owner', true)
  RETURNING id INTO v_m_owner;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_a, 'staff_a@pbc-p4.test', 'staff', true)
  RETURNING id INTO v_m_staff;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES (v_cg_a, 'Cust A', 'cust_a@pbc-p4.test', 'staff', true);

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_b, 'other_b@pbc-p4.test', 'owner', true);

  PERFORM public._test_enable_tenant_module(v_t_a, 'shop_order_mgmt');
  PERFORM public._test_enable_tenant_module(v_t_a, 'costing');
  PERFORM pg_temp.set_auth(v_u_owner, 'owner_a@pbc-p4.test');
  PERFORM public.upsert_membership_grant(v_m_staff, 'shop_order_mgmt', 'view', 'allow');
  PERFORM public.upsert_membership_grant(v_m_staff, 'costing', 'view', 'allow');
  RESET ROLE;

  v_gbp := public._test_ensure_global_currency('GBP', 'British Pound', '£');
  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');

  INSERT INTO public.products (tenant_id, name, list_price_amount, list_price_currency_id, barcode, product_code)
  VALUES (v_t_a, 'PBC Perfume 100ml', 45.00, v_gbp, 'BC-PBC-001', 'PC-PBC-001')
  RETURNING id INTO v_prod;

  -- PBC Files
  INSERT INTO public.product_based_costing_files (
    tenant_id, profile_id, name, status, buy_currency_id, sell_currency_id
  ) VALUES (
    v_t_a, v_prof_a, 'PBC Source Pending', 'pending', v_gbp, v_bdt
  ) RETURNING id INTO v_pbc_src;

  INSERT INTO public.product_based_costing_files (
    tenant_id, profile_id, name, status, buy_currency_id, sell_currency_id
  ) VALUES (
    v_t_a, v_prof_a, 'PBC Dest File', 'pending', v_gbp, v_bdt
  ) RETURNING id INTO v_pbc_dst;

  INSERT INTO public.product_based_costing_files (
    tenant_id, profile_id, name, status, buy_currency_id, sell_currency_id
  ) VALUES (
    v_t_a, NULL, 'PBC No Profile', 'pending', v_gbp, v_bdt
  ) RETURNING id INTO v_pbc_noprof;

  INSERT INTO public.product_based_costing_files (
    tenant_id, profile_id, name, status, buy_currency_id, sell_currency_id
  ) VALUES (
    v_t_a, v_prof_a, 'PBC Procuring File', 'procuring', v_gbp, v_bdt
  ) RETURNING id INTO v_pbc_proc;

  -- Insert PBC item while acting as owner_a so auto-backlog trigger succeeds
  PERFORM pg_temp.set_auth(v_u_owner, 'owner_a@pbc-p4.test');
  RESET ROLE;

  INSERT INTO public.product_based_costing_items (
    product_based_costing_file_id, product_id, name, quantity, confirmed_quantity, price_gbp, product_weight
  ) VALUES (
    v_pbc_src, v_prod, 'PBC Perfume 100ml', 10, 6, 45.00, 350
  ) RETURNING id INTO v_pbc_item;

  -- Preorder Costing Files
  INSERT INTO public.costing_files (
    tenant_id, customer_group_id, name, market, status,
    cargo_rate_1kg, cargo_rate_2kg, conversion_rate, admin_profit_rate, created_by_email
  ) VALUES (
    v_t_a, v_cg_a, 'Preorder Draft CF', 'UK', 'draft',
    12.00, 20.00, 160.00, 10.00, 'cust_a@pbc-p4.test'
  ) RETURNING id INTO v_cf_draft;

  INSERT INTO public.costing_files (
    tenant_id, customer_group_id, name, market, status,
    cargo_rate_1kg, cargo_rate_2kg, conversion_rate, admin_profit_rate, created_by_email
  ) VALUES (
    v_t_a, v_cg_a, 'Preorder Offered CF', 'UK', 'offered',
    12.00, 20.00, 160.00, 10.00, 'owner_a@pbc-p4.test'
  ) RETURNING id INTO v_cf_offered;

  INSERT INTO public.costing_file_items (
    costing_file_id, name, website_url, quantity, product_weight, package_weight,
    price_in_web_gbp, delivery_price_gbp, customer_profit_rate, created_by_email
  ) VALUES (
    v_cf_offered, 'Preorder Item 1', 'https://shop.test/item-1', 2, 200, 50, 30.00, 2.00, 15.00, 'cust_a@pbc-p4.test'
  ) RETURNING id INTO v_cf_item;

  INSERT INTO pg_temp.pbc_ctx VALUES (
    v_t_a, v_t_b, v_cg_a, v_cg_a2, v_cg_b, v_prof_a, v_prod,
    v_pbc_src, v_pbc_dst, v_pbc_noprof, v_pbc_proc, v_pbc_item, NULL,
    v_cf_draft, v_cf_offered, v_cf_item
  );
END;
$$;

-- =========================================================================
-- Section 1: upsert_pbc_backlog_from_item & add_pbc_backlog_to_costing_file
-- =========================================================================

-- 1. Outsider denied calling upsert_pbc_backlog_from_item
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000004'::uuid, 'other_b@pbc-p4.test');
SELECT throws_ok(
  format('SELECT * FROM public.upsert_pbc_backlog_from_item(%s)', (SELECT pbc_item_id FROM pg_temp.pbc_ctx)),
  NULL,
  NULL,
  'upsert_pbc_backlog_from_item denies cross-tenant outsider'
);

-- 2. Staff can upsert backlog from pending PBC item with open_quantity = confirmed_quantity (6)
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000002'::uuid, 'staff_a@pbc-p4.test');
DO $$
DECLARE
  v_row public.product_based_costing_backlog_items;
BEGIN
  SELECT * INTO v_row FROM public.upsert_pbc_backlog_from_item((SELECT pbc_item_id FROM pg_temp.pbc_ctx));
  UPDATE pg_temp.pbc_ctx SET backlog_id = v_row.id;
END;
$$;

SELECT is(
  (SELECT open_quantity FROM public.product_based_costing_backlog_items WHERE id = (SELECT backlog_id FROM pg_temp.pbc_ctx)),
  6,
  'upsert_pbc_backlog_from_item upserts open_quantity matching confirmed_quantity'
);

-- 3. add_pbc_backlog_to_costing_file denies cross-tenant outsider
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000004'::uuid, 'other_b@pbc-p4.test');
SELECT throws_ok(
  format(
    'SELECT * FROM public.add_pbc_backlog_to_costing_file(%s, ARRAY[%s]::bigint[])',
    (SELECT pbc_file_dst_id FROM pg_temp.pbc_ctx),
    (SELECT backlog_id FROM pg_temp.pbc_ctx)
  ),
  NULL,
  NULL,
  'add_pbc_backlog_to_costing_file denies cross-tenant outsider'
);

-- 4. add_pbc_backlog_to_costing_file rejects file with NULL profile_id
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000002'::uuid, 'staff_a@pbc-p4.test');
SELECT throws_ok(
  format(
    'SELECT * FROM public.add_pbc_backlog_to_costing_file(%s, ARRAY[%s]::bigint[])',
    (SELECT pbc_file_noprof_id FROM pg_temp.pbc_ctx),
    (SELECT backlog_id FROM pg_temp.pbc_ctx)
  ),
  NULL,
  NULL,
  'add_pbc_backlog_to_costing_file rejects file without profile_id'
);

-- 5. BUG-HUNT: add_pbc_backlog_to_costing_file inserts into nonexistent column delivered_quantity on product_based_costing_items
SELECT lives_ok(
  format(
    'SELECT * FROM public.add_pbc_backlog_to_costing_file(%s, ARRAY[%s]::bigint[])',
    (SELECT pbc_file_dst_id FROM pg_temp.pbc_ctx),
    (SELECT backlog_id FROM pg_temp.pbc_ctx)
  ),
  'BUG-HUNT: add_pbc_backlog_to_costing_file should insert costing item without nonexistent delivered_quantity column'
);

SELECT is(
  (SELECT count(*)::int FROM public.product_based_costing_backlog_items WHERE id = (SELECT backlog_id FROM pg_temp.pbc_ctx)),
  0,
  'BUG-HUNT: add_pbc_backlog_to_costing_file deletes consumed backlog row'
);

-- 7. BUG-HUNT: list_pbc_backlog_items RPC is called by frontend usePbcBacklog.ts but is missing from public schema
SELECT ok(
  to_regprocedure('public.list_pbc_backlog_items(bigint,bigint)') IS NOT NULL,
  'BUG-HUNT: public.list_pbc_backlog_items(bigint, bigint) should exist for usePbcBacklog.ts'
);

-- =========================================================================
-- Section 2: staff_mark_pbc_packed & staff_close_pbc_procurement
-- =========================================================================

-- 8. Outsider denied staff_mark_pbc_packed
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000004'::uuid, 'other_b@pbc-p4.test');
SELECT throws_ok(
  format('SELECT public.staff_mark_pbc_packed(%s)', (SELECT pbc_file_proc_id FROM pg_temp.pbc_ctx)),
  NULL,
  'access denied',
  'staff_mark_pbc_packed denies cross-tenant outsider'
);

-- 9. staff_mark_pbc_packed rejects non-procuring file
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000002'::uuid, 'staff_a@pbc-p4.test');
SELECT throws_ok(
  format('SELECT public.staff_mark_pbc_packed(%s)', (SELECT pbc_file_src_id FROM pg_temp.pbc_ctx)),
  NULL,
  'costing file must be procuring to mark packed',
  'staff_mark_pbc_packed rejects pending file'
);

-- 10. staff_mark_pbc_packed transitions procuring -> dispatch
SELECT is(
  (public.staff_mark_pbc_packed((SELECT pbc_file_proc_id FROM pg_temp.pbc_ctx))->>'status'),
  'dispatch',
  'staff_mark_pbc_packed transitions procuring file to dispatch'
);

-- 11. staff_close_pbc_procurement rejects dispatch (non-delivered) file
SELECT throws_ok(
  format('SELECT public.staff_close_pbc_procurement(%s)', (SELECT pbc_file_proc_id FROM pg_temp.pbc_ctx)),
  NULL,
  'costing file must be delivered to close',
  'staff_close_pbc_procurement rejects non-delivered file'
);

-- Move file to delivered as postgres, then test outsider & staff close
RESET ROLE;
UPDATE public.product_based_costing_files
SET status = 'delivered'
WHERE id = (SELECT pbc_file_proc_id FROM pg_temp.pbc_ctx);

-- 12. Outsider denied staff_close_pbc_procurement
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000004'::uuid, 'other_b@pbc-p4.test');
SELECT throws_ok(
  format('SELECT public.staff_close_pbc_procurement(%s)', (SELECT pbc_file_proc_id FROM pg_temp.pbc_ctx)),
  NULL,
  'access denied',
  'staff_close_pbc_procurement denies cross-tenant outsider'
);

-- 13. Staff closes delivered PBC file
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000002'::uuid, 'staff_a@pbc-p4.test');
SELECT is(
  (public.staff_close_pbc_procurement((SELECT pbc_file_proc_id FROM pg_temp.pbc_ctx))->>'status'),
  'closed',
  'staff_close_pbc_procurement transitions delivered file to closed'
);

-- =========================================================================
-- Section 3: update_costing_file
-- =========================================================================

-- 14. Customer can update draft costing file name & market, but cannot reassign customer_group_id
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000003'::uuid, 'cust_a@pbc-p4.test');
SELECT is(
  (SELECT name FROM public.update_costing_file(
    (SELECT cf_draft_id FROM pg_temp.pbc_ctx),
    'Customer Renamed Draft',
    'US',
    (SELECT cg_a2 FROM pg_temp.pbc_ctx)
  )),
  'Customer Renamed Draft',
  'update_costing_file allows customer to update draft file name'
);

SELECT is(
  (SELECT customer_group_id FROM public.update_costing_file(
    (SELECT cf_draft_id FROM pg_temp.pbc_ctx),
    NULL, NULL,
    (SELECT cg_a2 FROM pg_temp.pbc_ctx)
  )),
  (SELECT cg_a FROM pg_temp.pbc_ctx),
  'update_costing_file ignores customer attempt to change customer_group_id'
);

-- 16. Customer cannot update offered costing file (0 rows)
SELECT is(
  (SELECT count(*)::int FROM public.update_costing_file(
    (SELECT cf_offered_id FROM pg_temp.pbc_ctx),
    'Hacked Offered', NULL, NULL
  )),
  0,
  'update_costing_file blocks customer from updating non-draft file'
);

-- 17. Outsider cannot update costing file (0 rows)
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000004'::uuid, 'other_b@pbc-p4.test');
SELECT is(
  (SELECT count(*)::int FROM public.update_costing_file(
    (SELECT cf_draft_id FROM pg_temp.pbc_ctx),
    'Outsider Hack', NULL, NULL
  )),
  0,
  'update_costing_file blocks cross-tenant outsider'
);

-- 18. Owner/admin can update offered file name and customer_group_id
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000001'::uuid, 'owner_a@pbc-p4.test');
SELECT is(
  (SELECT name FROM public.update_costing_file(
    (SELECT cf_offered_id FROM pg_temp.pbc_ctx),
    'Admin Updated Offered', 'UK', NULL
  )),
  'Admin Updated Offered',
  'update_costing_file allows tenant owner/admin to update offered file'
);

-- =========================================================================
-- Section 4: update_costing_file_item_customer_profit
-- =========================================================================

-- 19. Customer can update own costing file item customer_profit_rate
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000003'::uuid, 'cust_a@pbc-p4.test');
SELECT is(
  (SELECT customer_profit_rate FROM public.update_costing_file_item_customer_profit(
    (SELECT cf_item_id FROM pg_temp.pbc_ctx),
    22.5
  )),
  22.5::numeric,
  'update_costing_file_item_customer_profit allows customer to update own item profit rate'
);

-- 20. Outsider cannot update customer_profit_rate (0 rows)
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000004'::uuid, 'other_b@pbc-p4.test');
SELECT is(
  (SELECT count(*)::int FROM public.update_costing_file_item_customer_profit(
    (SELECT cf_item_id FROM pg_temp.pbc_ctx),
    99.0
  )),
  0,
  'update_costing_file_item_customer_profit blocks cross-tenant outsider'
);

-- 21. Owner/admin can update customer_profit_rate
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000001'::uuid, 'owner_a@pbc-p4.test');
SELECT is(
  (SELECT customer_profit_rate FROM public.update_costing_file_item_customer_profit(
    (SELECT cf_item_id FROM pg_temp.pbc_ctx),
    18.0
  )),
  18.0::numeric,
  'update_costing_file_item_customer_profit allows tenant owner/admin'
);

-- =========================================================================
-- Section 5: update_costing_file_item_enrichment (7-arg & 8-arg overloads)
-- =========================================================================

-- 22. Customer blocked from 7-arg enrichment
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000003'::uuid, 'cust_a@pbc-p4.test');
SELECT is(
  (SELECT count(*)::int FROM public.update_costing_file_item_enrichment(
    (SELECT cf_item_id FROM pg_temp.pbc_ctx),
    'Cust Hack', NULL, 100, 20, 10.0, 1.0
  )),
  0,
  'update_costing_file_item_enrichment (7-arg) blocks customer'
);

-- 23. BUG-HUNT: Staff calling 7-arg enrichment fails in enforce_costing_file_item_update_rules when derived prices recalculate
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000002'::uuid, 'staff_a@pbc-p4.test');
SELECT lives_ok(
  format(
    'SELECT * FROM public.update_costing_file_item_enrichment(%s, ''Staff Enriched Item'', ''https://img.test/1.png'', 250, 60, 35.0, 3.0)',
    (SELECT cf_item_id FROM pg_temp.pbc_ctx)
  ),
  'BUG-HUNT: update_costing_file_item_enrichment (7-arg) should allow tenant staff to enrich weight/price without trigger conflict'
);

-- 24. Staff blocked on 8-arg (admin-only with p_item_type) overload
SELECT is(
  (SELECT count(*)::int FROM public.update_costing_file_item_enrichment(
    (SELECT cf_item_id FROM pg_temp.pbc_ctx),
    'Staff 8-arg', 'perfume', 'https://img.test/2.png', 250, 60, 35.0, 3.0
  )),
  0,
  'update_costing_file_item_enrichment (8-arg) restricts item_type enrichment to admin'
);

-- 25. Owner/admin allowed on 8-arg overload
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000001'::uuid, 'owner_a@pbc-p4.test');
SELECT is(
  (SELECT name FROM public.update_costing_file_item_enrichment(
    (SELECT cf_item_id FROM pg_temp.pbc_ctx),
    'Admin Enriched Item', 'perfume', 'https://img.test/3.png', 300, 75, 40.0, 4.0
  )),
  'Admin Enriched Item',
  'update_costing_file_item_enrichment (8-arg) allows tenant owner/admin'
);

-- =========================================================================
-- Section 6: list_costing_files_for_actor (2-arg & 4-arg overloads)
-- =========================================================================

-- 26. BUG-HUNT: 2-arg call to list_costing_files_for_actor is ambiguous due to defaulted 4-arg overload
SELECT lives_ok(
  format('SELECT * FROM public.list_costing_files_for_actor(%s::bigint, NULL::bigint)', (SELECT t_a FROM pg_temp.pbc_ctx)),
  'BUG-HUNT: list_costing_files_for_actor (2-arg) should not be ambiguous with defaulted 4-arg overload'
);

-- 27. Owner sees paginated metadata via 4-arg overload
SELECT is(
  (public.list_costing_files_for_actor((SELECT t_a FROM pg_temp.pbc_ctx), NULL::bigint, 1, 1)->'meta'->>'total_count')::int,
  2,
  'list_costing_files_for_actor (4-arg) returns accurate total_count'
);

SELECT is(
  (public.list_costing_files_for_actor((SELECT t_a FROM pg_temp.pbc_ctx), NULL::bigint, 1, 1)->'meta'->>'total_pages')::int,
  2,
  'list_costing_files_for_actor (4-arg) computes total_pages=2 for page_size=1'
);

-- 29. Customer sees own draft + offered files via 4-arg overload
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000003'::uuid, 'cust_a@pbc-p4.test');
SELECT is(
  (public.list_costing_files_for_actor(NULL::bigint, (SELECT cg_a FROM pg_temp.pbc_ctx), 1, 20)->'meta'->>'total_count')::int,
  2,
  'list_costing_files_for_actor (4-arg) returns own draft and offered files for customer'
);

-- 30. Staff sees tenant files via 4-arg overload
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000002'::uuid, 'staff_a@pbc-p4.test');
SELECT is(
  (public.list_costing_files_for_actor((SELECT t_a FROM pg_temp.pbc_ctx), NULL::bigint, 1, 20)->'meta'->>'total_count')::int,
  2,
  'list_costing_files_for_actor (4-arg) returns tenant files for staff'
);

-- 31. Cross-tenant outsider sees 0 files via 4-arg paginated overload
SELECT pg_temp.set_auth('30000000-0000-0000-0000-000000000004'::uuid, 'other_b@pbc-p4.test');
SELECT is(
  (public.list_costing_files_for_actor((SELECT t_a FROM pg_temp.pbc_ctx), NULL::bigint, 1, 20)->'meta'->>'total_count')::int,
  0,
  'list_costing_files_for_actor (4-arg) returns total_count=0 for cross-tenant outsider'
);

SELECT * FROM finish();
ROLLBACK;
