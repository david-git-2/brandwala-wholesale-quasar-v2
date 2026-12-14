-- Group B1 — Multi-Tenant RLS & Access Control (Priority 1)
-- Targets: shop_order, investor_capital, preorder_costing_file, tasks
-- Baseline: auth_login_membership_security.sql
-- Asserts expected CORRECT security behavior; suspected production bugs are tagged with -- BUG-HUNT:.
BEGIN;

SELECT plan(46);

CREATE TEMP TABLE b1_ctx (
  t_a              bigint,
  t_b              bigint,
  u_super          uuid,
  u_a_owner        uuid,
  u_a_admin        uuid,
  u_a_staff        uuid,
  u_a_viewer       uuid,
  u_a_cust1        uuid,
  u_a_cust2        uuid,
  u_a_inv1         uuid,
  u_a_inv2         uuid,
  u_b_owner        uuid,
  u_b_admin        uuid,
  u_b_staff        uuid,
  u_b_cust         uuid,
  m_b_viewer       bigint,
  cg_a1            bigint,
  cg_a2            bigint,
  cg_b             bigint,
  shop_a           bigint,
  shop_b           bigint,
  order_a1         bigint,
  order_a1_item    bigint,
  order_a1_conf    bigint,
  inv_a1           bigint,
  inv_a2           bigint,
  inv_b1           bigint,
  cf_a1_draft      bigint,
  cf_a1_offered    bigint,
  cfi_a1_draft     bigint,
  pbc_a            bigint,
  proj_a_id        bigint,
  task_a_id        bigint,
  curr_bdt         bigint
);
GRANT SELECT ON TABLE b1_ctx TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp._b1_set_user(p_uid uuid, p_email text)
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

CREATE OR REPLACE FUNCTION pg_temp._b1_set_anon()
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
  v_curr         bigint;
  v_t_a          bigint;
  v_t_b          bigint;
  v_u_super      uuid := '20000000-0000-0000-0000-000000000001';
  v_u_a_owner    uuid := '20000000-0000-0000-0000-000000000002';
  v_u_a_admin    uuid := '20000000-0000-0000-0000-000000000003';
  v_u_a_staff    uuid := '20000000-0000-0000-0000-000000000004';
  v_u_a_viewer   uuid := '20000000-0000-0000-0000-000000000005';
  v_u_a_cust1    uuid := '20000000-0000-0000-0000-000000000006';
  v_u_a_cust2    uuid := '20000000-0000-0000-0000-000000000007';
  v_u_a_inv1     uuid := '20000000-0000-0000-0000-000000000008';
  v_u_a_inv2     uuid := '20000000-0000-0000-0000-000000000009';
  v_u_b_owner    uuid := '20000000-0000-0000-0000-000000000010';
  v_u_b_admin    uuid := '20000000-0000-0000-0000-000000000011';
  v_u_b_staff    uuid := '20000000-0000-0000-0000-000000000012';
  v_u_b_cust     uuid := '20000000-0000-0000-0000-000000000013';
  v_m_b_viewer   bigint;
  v_cg_a1        bigint;
  v_cg_a2        bigint;
  v_cg_b         bigint;
  v_shop_a       bigint;
  v_shop_b       bigint;
  v_order_a1     bigint;
  v_order_a1_it  bigint;
  v_order_a1_cf  bigint;
  v_inv_a1       bigint;
  v_inv_a2       bigint;
  v_inv_b1       bigint;
  v_cf_a1_draft  bigint;
  v_cf_a1_off    bigint;
  v_cfi_a1_draft bigint;
  v_pbc_a        bigint;
  v_proj_a_id    bigint;
  v_task_a_id    bigint;
  v_role_a_staff bigint;
  v_role_b_staff bigint;
  v_gs_a         bigint;
BEGIN
  SELECT id INTO v_curr FROM public.global_currencies WHERE code = 'BDT' LIMIT 1;
  IF v_curr IS NULL THEN
    SELECT id INTO v_curr FROM public.global_currencies ORDER BY id ASC LIMIT 1;
  END IF;
  IF v_curr IS NULL THEN
    INSERT INTO public.global_currencies (code, name, symbol) VALUES ('BDT', 'Bangladeshi Taka', '৳') RETURNING id INTO v_curr;
  END IF;

  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_u_super,    '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-super@sys.com',    'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_owner,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-owner@ta.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_admin,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-admin@ta.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_staff,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-staff@ta.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_viewer, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-viewer@ta.com',    'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_cust1,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-cust1@ta.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_cust2,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-cust2@ta.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_inv1,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-inv1@ta.com',      'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_a_inv2,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-inv2@ta.com',      'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_b_owner,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-owner@tb.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_b_admin,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-admin@tb.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_b_staff,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-staff@tb.com',     'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_b_cust,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'b1-cust@tb.com',      'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('B1 Tenant A', 'b1-tenant-a', true, NULL) RETURNING id INTO v_t_a;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('B1 Tenant B', 'b1-tenant-b', true, NULL) RETURNING id INTO v_t_b;

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES
    (v_t_a, 'shop_order_mgmt', true),
    (v_t_a, 'investor_profiles', true),
    (v_t_a, 'investor_capital_ledger', true),
    (v_t_a, 'investor_reports', true),
    (v_t_a, 'investor_portal', true),
    (v_t_b, 'shop_order_mgmt', true),
    (v_t_b, 'investor_profiles', true),
    (v_t_b, 'investor_capital_ledger', true),
    (v_t_b, 'investor_reports', true),
    (v_t_b, 'investor_portal', true)
  ON CONFLICT DO NOTHING;

  INSERT INTO public.tenant_roles (tenant_id, name, slug, scope)
  VALUES (v_t_a, 'B1 Full Staff A', 'b1-full-staff-a', 'app') RETURNING id INTO v_role_a_staff;

  INSERT INTO public.tenant_roles (tenant_id, name, slug, scope)
  VALUES (v_t_b, 'B1 Full Staff B', 'b1-full-staff-b', 'app') RETURNING id INTO v_role_b_staff;

  INSERT INTO public.tenant_role_grants (tenant_role_id, module_key, action, allowed)
  SELECT r_id, mod_k, act, true
  FROM (VALUES (v_role_a_staff), (v_role_b_staff)) AS r(r_id)
  CROSS JOIN (VALUES
    ('shop_order_mgmt'), ('investor_profiles'), ('investor_capital_ledger'), ('investor_reports')
  ) AS m(mod_k)
  CROSS JOIN (VALUES ('view'), ('create'), ('edit'), ('delete')) AS a(act)
  ON CONFLICT DO NOTHING;

  INSERT INTO public.investors (tenant_id, name, email, is_active, currency_code)
  VALUES (v_t_a, 'B1 Investor A1', 'b1-inv1@ta.com', true, 'BDT') RETURNING id INTO v_inv_a1;

  INSERT INTO public.investors (tenant_id, name, email, is_active, currency_code)
  VALUES (v_t_a, 'B1 Investor A2', 'b1-inv2@ta.com', true, 'BDT') RETURNING id INTO v_inv_a2;

  INSERT INTO public.investors (tenant_id, name, email, is_active, currency_code)
  VALUES (v_t_b, 'B1 Investor B1', 'b1-inv1@tb.com', true, 'BDT') RETURNING id INTO v_inv_b1;

  ALTER TABLE public.memberships DISABLE TRIGGER USER;
  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (NULL, 'b1-super@sys.com', 'superadmin', true);
  ALTER TABLE public.memberships ENABLE TRIGGER USER;

  INSERT INTO public.memberships (tenant_id, email, role, tenant_role_id, investor_id, is_active)
  VALUES
    (v_t_a, 'b1-owner@ta.com',  'owner',    NULL,           NULL,     true),
    (v_t_a, 'b1-admin@ta.com',  'manager',  NULL,           NULL,     true),
    (v_t_a, 'b1-staff@ta.com',  'staff',    v_role_a_staff, NULL,     true),
    (v_t_a, 'b1-viewer@ta.com', 'viewer',   NULL,           NULL,     true),
    (v_t_a, 'b1-inv1@ta.com',   'investor', NULL,           v_inv_a1, true),
    (v_t_a, 'b1-inv2@ta.com',   'investor', NULL,           v_inv_a2, true),
    (v_t_b, 'b1-owner@tb.com',  'owner',    NULL,           NULL,     true),
    (v_t_b, 'b1-admin@tb.com',  'manager',  NULL,           NULL,     true),
    (v_t_b, 'b1-staff@tb.com',  'staff',    v_role_b_staff, NULL,     true);

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_b, 'b1-viewer@tb.com', 'viewer', true)
  RETURNING id INTO v_m_b_viewer;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_t_a, 'B1 CG A1', true) RETURNING id INTO v_cg_a1;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_t_a, 'B1 CG A2', true) RETURNING id INTO v_cg_a2;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_t_b, 'B1 CG B', true) RETURNING id INTO v_cg_b;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES
    (v_cg_a1, 'B1 Cust 1', 'b1-cust1@ta.com', 'admin', true),
    (v_cg_a2, 'B1 Cust 2', 'b1-cust2@ta.com', 'admin', true),
    (v_cg_b,  'B1 Cust B', 'b1-cust@tb.com',  'admin', true);

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_t_a, 'B1 Shop A', 'b1-shop-a',
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_curr, v_curr, v_curr, 'direct_cost', 'original', true
  ) RETURNING id INTO v_shop_a;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_t_b, 'B1 Shop B', 'b1-shop-b',
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_curr, v_curr, v_curr, 'direct_cost', 'original', true
  ) RETURNING id INTO v_shop_b;

  INSERT INTO public.shop_orders (
    tenant_id, shop_id, customer_group_id, order_no, name,
    shop_type_snapshot, order_mode_snapshot, status, created_by_email
  ) VALUES (
    v_t_a, v_shop_a, v_cg_a1, 'B1-ORD-A1', 'Order A1',
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, 'submitted'::public.shop_order_status, 'b1-cust1@ta.com'
  ) RETURNING id INTO v_order_a1;

  INSERT INTO public.shop_orders (
    tenant_id, shop_id, customer_group_id, order_no, name,
    shop_type_snapshot, order_mode_snapshot, status, created_by_email
  ) VALUES (
    v_t_a, v_shop_a, v_cg_a1, 'B1-ORD-A1-CONF', 'Order A1 Confirmed',
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, 'confirmed'::public.shop_order_status, 'b1-cust1@ta.com'
  ) RETURNING id INTO v_order_a1_cf;

  INSERT INTO public.shop_order_items (
    order_id, name, quantity, unit_sell_price_amount, unit_sell_price_currency_id, is_gift
  ) VALUES (
    v_order_a1, 'Widget A1', 2, 100, v_curr, true
  ) RETURNING id INTO v_order_a1_it;

  INSERT INTO public.costing_files (
    tenant_id, customer_group_id, name, market, status, created_by_email
  ) VALUES (
    v_t_a, v_cg_a1, 'B1 Costing Draft A1', 'UK', 'draft'::public.costing_file_status, 'b1-cust1@ta.com'
  ) RETURNING id INTO v_cf_a1_draft;

  INSERT INTO public.costing_files (
    tenant_id, customer_group_id, name, market, status, created_by_email
  ) VALUES (
    v_t_a, v_cg_a1, 'B1 Costing Offered A1', 'UK', 'offered'::public.costing_file_status, 'b1-admin@ta.com'
  ) RETURNING id INTO v_cf_a1_off;

  INSERT INTO public.costing_file_items (
    costing_file_id, website_url, quantity, created_by_email
  ) VALUES (
    v_cf_a1_draft, 'https://example.com/item-a1', 3, 'b1-cust1@ta.com'
  ) RETURNING id INTO v_cfi_a1_draft;

  INSERT INTO public.product_based_costing_files (
    tenant_id, name, status,
    buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code
  ) VALUES (
    v_t_a, 'B1 PBC A', 'pending', v_curr, 'BDT', v_curr, 'BDT'
  ) RETURNING id INTO v_pbc_a;

  INSERT INTO public.task_projects (tenant_id, name, slug)
  VALUES (v_t_a, 'B1 Proj A', 'b1-proj-a')
  RETURNING id INTO v_proj_a_id;

  INSERT INTO public.tasks (
    tenant_id, entry_type, title, status, priority, project_slug,
    created_by_user_id, created_by
  ) VALUES (
    v_t_a, 'task', 'B1 Task A', 'todo', 'medium', 'b1-proj-a',
    v_u_a_owner, 'b1-owner@ta.com'
  ) RETURNING id INTO v_task_a_id;

  INSERT INTO public.global_shipments (tenant_id, name)
  VALUES (v_t_a, 'B1 Ship A') RETURNING id INTO v_gs_a;

  INSERT INTO public.shipment_investments (
    tenant_id, global_shipment_id, investor_id, allocated_cost, computed_profit,
    status, profit_status
  ) VALUES (
    v_t_a, v_gs_a, v_inv_a1, 1000, 250,
    'active'::public.shipment_investment_status, 'realized'
  );

  INSERT INTO b1_ctx VALUES (
    v_t_a, v_t_b, v_u_super, v_u_a_owner, v_u_a_admin, v_u_a_staff, v_u_a_viewer,
    v_u_a_cust1, v_u_a_cust2, v_u_a_inv1, v_u_a_inv2,
    v_u_b_owner, v_u_b_admin, v_u_b_staff, v_u_b_cust, v_m_b_viewer,
    v_cg_a1, v_cg_a2, v_cg_b, v_shop_a, v_shop_b,
    v_order_a1, v_order_a1_it, v_order_a1_cf,
    v_inv_a1, v_inv_a2, v_inv_b1,
    v_cf_a1_draft, v_cf_a1_off, v_cfi_a1_draft, v_pbc_a,
    v_proj_a_id, v_task_a_id, v_curr
  );
END $$;

-- ============================================================================
-- SECTION 1: SHOP_ORDER (RLS + RPCs + Roles)
-- ============================================================================

-- 1.1 Cross-tenant SELECT/UPDATE/DELETE blocked on shop_orders & shop_order_items
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_staff, 'b1-staff@tb.com');

      SELECT count(*) INTO v_cnt FROM public.shop_orders WHERE id IN (c.order_a1, c.order_a1_conf);
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant SELECT leak on shop_orders'; END IF;

      UPDATE public.shop_orders SET name = 'hacked' WHERE id = c.order_a1;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant UPDATE leak on shop_orders'; END IF;

      DELETE FROM public.shop_orders WHERE id = c.order_a1;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant DELETE leak on shop_orders'; END IF;

      SELECT count(*) INTO v_cnt FROM public.shop_order_items WHERE id = c.order_a1_item;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant SELECT leak on shop_order_items'; END IF;
    END $blk$;
  $$,
  'B1.1: Tenant B staff blocked from SELECT/UPDATE/DELETE on Tenant A shop_orders & shop_order_items'
);

-- 1.2 Cross-tenant INSERT into shop_orders blocked for Tenant B staff
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_staff, 'b1-staff@tb.com');
      INSERT INTO public.shop_orders (tenant_id, shop_id, customer_group_id, order_no, name, shop_type_snapshot, order_mode_snapshot, created_by_email)
      VALUES (c.t_a, c.shop_a, c.cg_a1, 'X-HACK', 'Hack', 'dropship', 'checkout_fixed', 'b1-staff@tb.com');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.2: Tenant B staff INSERT into Tenant A shop_orders rejected by RLS'
);

-- 1.3 Cross-tenant INSERT into shop_orders blocked for Tenant B customer
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_cust, 'b1-cust@tb.com');
      INSERT INTO public.shop_orders (tenant_id, shop_id, customer_group_id, order_no, name, shop_type_snapshot, order_mode_snapshot, created_by_email)
      VALUES (c.t_a, c.shop_a, c.cg_a1, 'X-HACK-C', 'Hack', 'dropship', 'checkout_fixed', 'b1-cust@tb.com');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.3: Tenant B customer INSERT into Tenant A shop_orders rejected by RLS'
);

-- 1.4 Role boundaries: Tenant A customer2 cannot see customer1's shop_order; investor cannot see shop_orders
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_cust2, 'b1-cust2@ta.com');
      SELECT count(*) INTO v_cnt FROM public.shop_orders WHERE id = c.order_a1;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Customer 2 saw Customer 1 order'; END IF;

      PERFORM pg_temp._b1_set_user(c.u_a_inv1, 'b1-inv1@ta.com');
      SELECT count(*) INTO v_cnt FROM public.shop_orders WHERE tenant_id = c.t_a;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Investor saw tenant shop_orders'; END IF;
    END $blk$;
  $$,
  'B1.4: Customer 2 and Investor blocked from Tenant A shop_orders'
);

-- 1.5 Role boundary: Customer 1 can SELECT own shop_order but must NOT DELETE a confirmed order
-- BUG-HUNT: shop_orders_customer_owner uses FOR ALL with is_cart_owner, allowing customers to DELETE confirmed orders directly.
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_cust1, 'b1-cust1@ta.com');
      DELETE FROM public.shop_orders WHERE id = c.order_a1_conf;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt = 0 THEN RAISE EXCEPTION 'blocked' USING ERRCODE = '42501'; END IF;
    END $blk$;
  $$,
  '42501', NULL,
  'B1.5: Customer cannot DELETE confirmed shop_order directly'
);

-- 1.6 Role boundary: Superadmin can access Tenant A shop_orders via is_tenant_staff
-- BUG-HUNT: is_tenant_staff(p_tenant_id) checks m.tenant_id = p_tenant_id for role='superadmin' instead of is_superadmin() (superadmin has tenant_id IS NULL).
SELECT ok(
  (
    SELECT (pg_temp._b1_set_user(c.u_super, 'b1-super@sys.com') IS NOT NULL)
       AND EXISTS (SELECT 1 FROM public.shop_orders o WHERE o.id = c.order_a1)
    FROM b1_ctx c
  ),
  'B1.6: Superadmin can SELECT Tenant A shop_orders'
);

-- 1.7 Cross-tenant RPCs for shop_order: get_shop_order_for_staff & confirm_shop_order & get_customer_shop_order
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_staff, 'b1-staff@tb.com');
      PERFORM public.get_shop_order_for_staff(c.t_b, c.order_a1);
    END $blk$;
  $$,
  NULL, NULL,
  'B1.7: get_shop_order_for_staff rejects Tenant B staff querying Tenant A order'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_staff, 'b1-staff@tb.com');
      PERFORM public.confirm_shop_order(c.order_a1);
    END $blk$;
  $$,
  NULL, NULL,
  'B1.8: confirm_shop_order rejects Tenant B staff confirming Tenant A order'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_cust, 'b1-cust@tb.com');
      PERFORM public.get_customer_shop_order(c.t_a, c.order_a1);
    END $blk$;
  $$,
  NULL, NULL,
  'B1.9: get_customer_shop_order rejects Tenant B customer querying Tenant A order'
);

-- 1.8 Admin & Staff happy path on Tenant A shop_orders
SELECT ok(
  (
    SELECT (pg_temp._b1_set_user(c.u_a_admin, 'b1-admin@ta.com') IS NOT NULL)
       AND EXISTS (SELECT 1 FROM public.shop_orders o WHERE o.id = c.order_a1)
    FROM b1_ctx c
  ),
  'B1.10: Tenant A admin can SELECT Tenant A shop_orders'
);

-- ============================================================================
-- SECTION 2: INVESTOR_CAPITAL (RLS + RPCs + Roles)
-- ============================================================================

-- 2.1 Cross-tenant SELECT/UPDATE/DELETE blocked on investors for Tenant B admin/staff
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_admin, 'b1-admin@tb.com');

      SELECT count(*) INTO v_cnt FROM public.investors WHERE id IN (c.inv_a1, c.inv_a2);
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant SELECT leak on investors'; END IF;

      UPDATE public.investors SET name = 'hacked' WHERE id = c.inv_a1;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant UPDATE leak on investors'; END IF;

      DELETE FROM public.investors WHERE id = c.inv_a1;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant DELETE leak on investors'; END IF;
    END $blk$;
  $$,
  'B1.11: Tenant B admin blocked from SELECT/UPDATE/DELETE on Tenant A investors'
);

-- 2.2 Cross-tenant INSERT into investors blocked for Tenant B admin
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_admin, 'b1-admin@tb.com');
      INSERT INTO public.investors (tenant_id, name, email)
      VALUES (c.t_a, 'Hack Inv', 'hack@tb.com');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.12: Tenant B admin INSERT into Tenant A investors rejected by RLS'
);

-- 2.3 Role boundaries on investors: Investor 1 sees only own row, cannot see Investor 2, cannot INSERT/UPDATE/DELETE; Customer sees 0
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_inv1, 'b1-inv1@ta.com');
      SELECT count(*) INTO v_cnt FROM public.investors WHERE id = c.inv_a1;
      IF v_cnt <> 1 THEN RAISE EXCEPTION 'Investor 1 could not see own investor row'; END IF;

      SELECT count(*) INTO v_cnt FROM public.investors WHERE id = c.inv_a2;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Investor 1 saw Investor 2 row'; END IF;

      PERFORM pg_temp._b1_set_user(c.u_a_cust1, 'b1-cust1@ta.com');
      SELECT count(*) INTO v_cnt FROM public.investors WHERE tenant_id = c.t_a;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Customer saw investors'; END IF;
    END $blk$;
  $$,
  'B1.13: Investor sees only own row; Customer blocked from investors'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_inv1, 'b1-inv1@ta.com');
      INSERT INTO public.investors (tenant_id, name, email)
      VALUES (c.t_a, 'Self Inv', 'b1-inv1@ta.com');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.14: Investor cannot INSERT into investors'
);

-- 2.4 Role boundary: Tenant A owner & superadmin should be able to INSERT into investors
-- BUG-HUNT: investors_insert/update/delete only allow role IN ('admin','staff'), blocking 'owner', 'manager', and 'superadmin'.
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_id bigint;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_owner, 'b1-owner@ta.com');
      INSERT INTO public.investors (tenant_id, name, email)
      VALUES (c.t_a, 'Owner Created Inv', 'own-inv@ta.com')
      RETURNING id INTO v_id;
    END $blk$;
  $$,
  'B1.15: Tenant A owner can INSERT into Tenant A investors'
);

SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_id bigint;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_super, 'b1-super@sys.com');
      INSERT INTO public.investors (tenant_id, name, email)
      VALUES (c.t_a, 'Super Created Inv', 'sup-inv@ta.com')
      RETURNING id INTO v_id;
    END $blk$;
  $$,
  'B1.16: Superadmin can INSERT into Tenant A investors'
);

-- 2.5 Cross-tenant & role RPC checks for investor_capital
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_staff, 'b1-staff@tb.com');
      PERFORM public.get_staff_investor_capital_metrics(c.t_a);
    END $blk$;
  $$,
  NULL, NULL,
  'B1.17: get_staff_investor_capital_metrics rejects Tenant B staff for Tenant A'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_inv1, 'b1-inv1@ta.com');
      PERFORM public.get_staff_investor_capital_metrics(c.t_a);
    END $blk$;
  $$,
  NULL, NULL,
  'B1.18: get_staff_investor_capital_metrics rejects investor role'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_staff, 'b1-staff@tb.com');
      PERFORM public.record_investor_capital_in(c.t_a, c.inv_a1, 500, current_date, 'cash'::public.investor_payment_method, 'hack');
    END $blk$;
  $$,
  NULL, NULL,
  'B1.19: record_investor_capital_in rejects Tenant B staff for Tenant A'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_inv1, 'b1-inv1@ta.com');
      PERFORM public.record_investor_capital_in(c.t_a, c.inv_a1, 500, current_date, 'cash'::public.investor_payment_method, 'hack');
    END $blk$;
  $$,
  NULL, NULL,
  'B1.20: record_investor_capital_in rejects investor role'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_cust1, 'b1-cust1@ta.com');
      PERFORM public.record_investor_withdrawal_paid(c.t_a, c.inv_a1, 100, current_date, 'cash'::public.investor_payment_method, 'hack');
    END $blk$;
  $$,
  NULL, NULL,
  'B1.21: record_investor_withdrawal_paid rejects customer role'
);

-- 2.6 Cross-tenant get_investor_capital_report bypass
-- BUG-HUNT: get_investor_capital_report checks (membership_has_module_action(p_tenant_id, 'investor_reports', 'view') OR auth_investor_id() = p_investor_id)
-- without verifying that p_investor_id belongs to p_tenant_id!
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_inv1, 'b1-inv1@ta.com');
      PERFORM public.get_investor_capital_report(c.t_b, c.inv_a1, current_date - 30, current_date);
    END $blk$;
  $$,
  NULL, NULL,
  'B1.22: get_investor_capital_report rejects Tenant A investor passing Tenant B tenant_id'
);

-- BUG-HUNT: Tenant B staff with investor_reports:view can pass Tenant B tenant_id + Tenant A investor_id and read Tenant A shipment_investments profit!
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_staff, 'b1-staff@tb.com');
      PERFORM public.get_investor_capital_report(c.t_b, c.inv_a1, current_date - 30, current_date);
    END $blk$;
  $$,
  NULL, NULL,
  'B1.23: get_investor_capital_report rejects Tenant B staff querying Tenant A investor_id'
);

-- ============================================================================
-- SECTION 3: PREORDER_COSTING_FILE (costing_files, costing_file_items, costing_file_viewers, product_based_costing_files)
-- ============================================================================

-- 3.1 Cross-tenant SELECT/UPDATE/DELETE blocked on costing_files, costing_file_items, product_based_costing_files
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_admin, 'b1-admin@tb.com');

      SELECT count(*) INTO v_cnt FROM public.costing_files WHERE id IN (c.cf_a1_draft, c.cf_a1_offered);
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant SELECT leak on costing_files'; END IF;

      UPDATE public.costing_files SET name = 'hacked' WHERE id = c.cf_a1_draft;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant UPDATE leak on costing_files'; END IF;

      DELETE FROM public.costing_files WHERE id = c.cf_a1_draft;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant DELETE leak on costing_files'; END IF;

      SELECT count(*) INTO v_cnt FROM public.costing_file_items WHERE id = c.cfi_a1_draft;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant SELECT leak on costing_file_items'; END IF;

      SELECT count(*) INTO v_cnt FROM public.product_based_costing_files WHERE id = c.pbc_a;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant SELECT leak on product_based_costing_files'; END IF;
    END $blk$;
  $$,
  'B1.24: Tenant B admin blocked from SELECT/UPDATE/DELETE on Tenant A costing tables'
);

-- 3.2 Cross-tenant INSERT into costing_files & product_based_costing_files blocked
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_admin, 'b1-admin@tb.com');
      INSERT INTO public.costing_files (tenant_id, customer_group_id, name, market, created_by_email)
      VALUES (c.t_a, c.cg_a1, 'Hack CF', 'UK', 'b1-admin@tb.com');
    END $blk$;
  $$,
  NULL, NULL,
  'B1.25: Tenant B admin INSERT into Tenant A costing_files rejected (trigger/RLS)'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_staff, 'b1-staff@tb.com');
      INSERT INTO public.product_based_costing_files (tenant_id, name, status, buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code)
      VALUES (c.t_a, 'Hack PBC', 'pending', c.curr_bdt, 'BDT', c.curr_bdt, 'BDT');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.26: Tenant B staff INSERT into Tenant A product_based_costing_files rejected by RLS'
);

-- 3.3 Role boundaries on costing_files:
-- Customer 2 cannot see Customer 1's costing_file; Investor cannot see costing_files or product_based_costing_files
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_cust2, 'b1-cust2@ta.com');
      SELECT count(*) INTO v_cnt FROM public.costing_files WHERE id IN (c.cf_a1_draft, c.cf_a1_offered);
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Customer 2 saw Customer 1 costing_files'; END IF;

      PERFORM pg_temp._b1_set_user(c.u_a_inv1, 'b1-inv1@ta.com');
      SELECT count(*) INTO v_cnt FROM public.costing_files WHERE tenant_id = c.t_a;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Investor saw costing_files'; END IF;

      SELECT count(*) INTO v_cnt FROM public.product_based_costing_files WHERE tenant_id = c.t_a;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Investor saw product_based_costing_files'; END IF;
    END $blk$;
  $$,
  'B1.27: Customer 2 and Investor blocked from Tenant A costing_files & product_based_costing_files'
);

-- 3.4 Customer 1 cannot UPDATE/DELETE offered costing_file, and cannot call admin-only pricing RPC
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_cust1, 'b1-cust1@ta.com');

      UPDATE public.costing_files SET admin_profit_rate = 0 WHERE id = c.cf_a1_offered;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Customer updated costing_files directly'; END IF;

      DELETE FROM public.costing_files WHERE id = c.cf_a1_offered;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Customer deleted offered costing_file'; END IF;

      SELECT count(*) INTO v_cnt FROM public.update_costing_file_pricing(c.cf_a1_offered, 1, 1, 100, 5);
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Customer updated pricing via RPC'; END IF;
    END $blk$;
  $$,
  'B1.28: Customer 1 cannot UPDATE/DELETE offered costing_file or mutate pricing via RPC'
);

-- 3.5 Cross-tenant RPCs for costing_files
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_admin, 'b1-admin@tb.com');
      PERFORM * FROM public.create_costing_file(c.t_b, c.cg_a1, 'Cross CG', 'UK');
    END $blk$;
  $$,
  NULL, NULL,
  'B1.29: create_costing_file rejects Tenant B admin binding Tenant A customer_group_id'
);

SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_admin, 'b1-admin@tb.com');

      SELECT count(*) INTO v_cnt FROM public.get_costing_file_by_id(c.cf_a1_draft);
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant get_costing_file_by_id leak'; END IF;

      SELECT count(*) INTO v_cnt FROM public.update_costing_file_status(c.cf_a1_draft, 'offered'::public.costing_file_status);
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant update_costing_file_status leak'; END IF;

      SELECT count(*) INTO v_cnt FROM public.grant_costing_file_viewer(c.cf_a1_draft, c.m_b_viewer);
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant grant_costing_file_viewer leak'; END IF;
    END $blk$;
  $$,
  'B1.30: Costing RPCs block Tenant B admin from reading/updating/granting viewers on Tenant A costing_files'
);

-- 3.6 Superadmin can view & manage Tenant A costing_files
SELECT ok(
  (
    SELECT (pg_temp._b1_set_user(c.u_super, 'b1-super@sys.com') IS NOT NULL)
       AND EXISTS (SELECT 1 FROM public.costing_files cf WHERE cf.id = c.cf_a1_draft)
    FROM b1_ctx c
  ),
  'B1.31: Superadmin can SELECT Tenant A costing_files'
);

-- ============================================================================
-- SECTION 4: TASKS & TASK_PROJECTS (RLS + RPCs + Roles)
-- ============================================================================

-- 4.1 Cross-tenant SELECT/UPDATE/DELETE blocked on tasks & task_projects
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_owner, 'b1-owner@tb.com');

      SELECT count(*) INTO v_cnt FROM public.tasks WHERE id = c.task_a_id;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant SELECT leak on tasks'; END IF;

      UPDATE public.tasks SET title = 'hacked' WHERE id = c.task_a_id;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant UPDATE leak on tasks'; END IF;

      DELETE FROM public.tasks WHERE id = c.task_a_id;
      GET DIAGNOSTICS v_cnt = ROW_COUNT;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant DELETE leak on tasks'; END IF;

      SELECT count(*) INTO v_cnt FROM public.task_projects WHERE id = c.proj_a_id;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Cross-tenant SELECT leak on task_projects'; END IF;
    END $blk$;
  $$,
  'B1.32: Tenant B owner blocked from SELECT/UPDATE/DELETE on Tenant A tasks & task_projects'
);

-- 4.2 Cross-tenant INSERT into tasks & task_projects blocked
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_owner, 'b1-owner@tb.com');
      INSERT INTO public.tasks (tenant_id, entry_type, title, created_by_user_id, created_by)
      VALUES (c.t_a, 'task', 'Hack Task', c.u_b_owner, 'b1-owner@tb.com');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.33: Tenant B owner INSERT into Tenant A tasks rejected by RLS'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_owner, 'b1-owner@tb.com');
      INSERT INTO public.task_projects (tenant_id, name, slug)
      VALUES (c.t_a, 'Hack Proj', 'hack-proj');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.34: Tenant B owner INSERT into Tenant A task_projects rejected by RLS'
);

-- 4.3 Cross-tenant RPCs for tasks: list_tasks_cursor, create_task, create_task_project
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_owner, 'b1-owner@tb.com');
      PERFORM public.list_tasks_cursor(c.t_a);
    END $blk$;
  $$,
  '42501', NULL,
  'B1.35: list_tasks_cursor rejects Tenant B owner for Tenant A'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_b_owner, 'b1-owner@tb.com');
      PERFORM public.create_task(c.t_a, 'task', 'Cross Task');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.36: create_task rejects Tenant B owner for Tenant A'
);

-- 4.4 Role boundaries: Customer & Investor blocked from tasks & task_projects (RLS + RPC)
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE; v_cnt integer;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_cust1, 'b1-cust1@ta.com');
      SELECT count(*) INTO v_cnt FROM public.tasks WHERE tenant_id = c.t_a;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Customer saw tasks'; END IF;

      PERFORM pg_temp._b1_set_user(c.u_a_inv1, 'b1-inv1@ta.com');
      SELECT count(*) INTO v_cnt FROM public.tasks WHERE tenant_id = c.t_a;
      IF v_cnt <> 0 THEN RAISE EXCEPTION 'Investor saw tasks'; END IF;
    END $blk$;
  $$,
  'B1.37: Customer & Investor blocked from SELECT on Tenant A tasks'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_cust1, 'b1-cust1@ta.com');
      PERFORM public.create_task(c.t_a, 'task', 'Cust Task');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.38: create_task rejects customer role'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_inv1, 'b1-inv1@ta.com');
      PERFORM public.list_tasks_cursor(c.t_a);
    END $blk$;
  $$,
  '42501', NULL,
  'B1.39: list_tasks_cursor rejects investor role'
);

-- 4.5 Role boundary: Staff cannot INSERT task_projects (owner-only), but can INSERT tasks
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_staff, 'b1-staff@ta.com');
      INSERT INTO public.task_projects (tenant_id, name, slug)
      VALUES (c.t_a, 'Staff Proj', 'staff-proj');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.40: Staff cannot INSERT into task_projects (owner-only)'
);

-- 4.6 Role boundary: Viewer is read-only and must NOT be able to INSERT/UPDATE/DELETE tasks
-- BUG-HUNT: tasks_insert/update/delete and create_task/update_task/soft_delete_task use has_active_app_tenant_membership, which allows 'viewer' to mutate/delete tasks!
SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_viewer, 'b1-viewer@ta.com');
      INSERT INTO public.tasks (tenant_id, entry_type, title, created_by_user_id, created_by)
      VALUES (c.t_a, 'task', 'Viewer Hack Task', c.u_a_viewer, 'b1-viewer@ta.com');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.41: Viewer cannot INSERT into tasks'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_user(c.u_a_viewer, 'b1-viewer@ta.com');
      PERFORM public.create_task(c.t_a, 'task', 'Viewer RPC Task');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.42: create_task rejects viewer role'
);

-- 4.7 Role boundary: Manager can view tasks in Tenant A
SELECT ok(
  (
    SELECT (pg_temp._b1_set_user(c.u_a_admin, 'b1-admin@ta.com') IS NOT NULL)
       AND EXISTS (SELECT 1 FROM public.tasks t WHERE t.id = c.task_a_id)
    FROM b1_ctx c
  ),
  'B1.43: Tenant A manager can SELECT Tenant A tasks'
);

-- 4.8 Superadmin can access Tenant A tasks & task_projects
SELECT ok(
  (
    SELECT (pg_temp._b1_set_user(c.u_super, 'b1-super@sys.com') IS NOT NULL)
       AND EXISTS (SELECT 1 FROM public.tasks t WHERE t.id = c.task_a_id)
       AND EXISTS (SELECT 1 FROM public.task_projects p WHERE p.id = c.proj_a_id)
    FROM b1_ctx c
  ),
  'B1.44: Superadmin can SELECT Tenant A tasks & task_projects'
);

-- ============================================================================
-- SECTION 5: ANON ROLE BLOCKED ACROSS ALL TARGET TABLES
-- ============================================================================

-- Verify anon gets 0 rows or permission denied on all target tables
SELECT lives_ok(
  $$
    DO $blk$
    DECLARE v_cnt integer;
    BEGIN
      PERFORM pg_temp._b1_set_anon();
      BEGIN
        SELECT count(*) INTO v_cnt FROM public.tasks;
        IF v_cnt <> 0 THEN RAISE EXCEPTION 'anon saw tasks'; END IF;
      EXCEPTION
        WHEN insufficient_privilege THEN
          NULL;
      END;
      BEGIN
        SELECT count(*) INTO v_cnt FROM public.task_projects;
        IF v_cnt <> 0 THEN RAISE EXCEPTION 'anon saw task_projects'; END IF;
      EXCEPTION
        WHEN insufficient_privilege THEN
          NULL;
      END;
      BEGIN
        SELECT count(*) INTO v_cnt FROM public.costing_files;
        IF v_cnt <> 0 THEN RAISE EXCEPTION 'anon saw costing_files'; END IF;
      EXCEPTION
        WHEN insufficient_privilege THEN
          NULL;
      END;
      BEGIN
        SELECT count(*) INTO v_cnt FROM public.investors;
        IF v_cnt <> 0 THEN RAISE EXCEPTION 'anon saw investors'; END IF;
      EXCEPTION
        WHEN insufficient_privilege THEN
          NULL;
      END;
      BEGIN
        SELECT count(*) INTO v_cnt FROM public.shop_orders;
        IF v_cnt <> 0 THEN RAISE EXCEPTION 'anon saw shop_orders'; END IF;
      EXCEPTION
        WHEN insufficient_privilege THEN
          NULL;
      END;
    END $blk$;
  $$,
  'B1.45: anon role sees 0 rows across all target tables'
);

SELECT throws_ok(
  $$
    DO $blk$
    DECLARE c b1_ctx%ROWTYPE;
    BEGIN
      SELECT * INTO c FROM b1_ctx;
      PERFORM pg_temp._b1_set_anon();
      INSERT INTO public.tasks (tenant_id, entry_type, title, created_by_user_id, created_by)
      VALUES (c.t_a, 'task', 'Anon Task', c.u_a_owner, 'anon@x.com');
    END $blk$;
  $$,
  '42501', NULL,
  'B1.46: anon role cannot INSERT into tasks'
);

SELECT * FROM finish();
ROLLBACK;
