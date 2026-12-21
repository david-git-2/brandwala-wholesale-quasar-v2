-- Suite: rpc_shop_orders_dashboard_summary + rpc_dropship_orders_dashboard_summary
BEGIN;

SELECT plan(6);

CREATE TEMP TABLE ord_dash_ctx (
  parent_id  bigint,
  child_id   bigint,
  other_id   bigint,
  shop_cat   bigint,
  shop_drop  bigint,
  shop_child bigint,
  shop_other bigint
);

CREATE TEMP TABLE ord_dash_res (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._od_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO ord_dash_res (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

DO $$
DECLARE
  v_parent  bigint;
  v_child   bigint;
  v_other   bigint;
  v_scat    bigint;
  v_sdrop   bigint;
  v_schild  bigint;
  v_sother  bigint;
  v_ccy_id  bigint;
  v_seq     text := to_char(clock_timestamp(), 'HH24MISSMS');
BEGIN
  PERFORM public._test_pgtap_auth();

  SELECT id INTO v_ccy_id FROM public.global_currencies ORDER BY id LIMIT 1;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('OD Parent ' || v_seq, 'od-parent-' || v_seq, true)
  RETURNING id INTO v_parent;

  INSERT INTO public.tenants (name, slug, parent_id, is_active)
  VALUES ('OD Child ' || v_seq, 'od-child-' || v_seq, v_parent, true)
  RETURNING id INTO v_child;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('OD Other ' || v_seq, 'od-other-' || v_seq, true)
  RETURNING id INTO v_other;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES
    (v_parent, public.current_user_email(), 'owner', true)
  ON CONFLICT DO NOTHING;

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES
    (v_parent, 'shop_order_mgmt', true),
    (v_child,  'shop_order_mgmt', true)
  ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;

  INSERT INTO public.vendors (tenant_id, name, code, market_code)
  VALUES (v_parent, 'Zara Wholesale', 'ZARA-' || v_seq, 'BD');

  INSERT INTO public.shops (tenant_id, name, slug, shop_type, order_mode, buy_currency_id, sell_currency_id, pricing_method, quantity_display_mode, vendor_code, is_active)
  VALUES (v_parent, 'Cat Shop ' || v_seq, 'cat-' || v_seq, 'vendor_catalog', 'procurement_intent', v_ccy_id, v_ccy_id, 'markup', 'original', 'ZARA-' || v_seq, true)
  RETURNING id INTO v_scat;

  INSERT INTO public.shops (tenant_id, name, slug, shop_type, order_mode, buy_currency_id, sell_currency_id, pricing_method, quantity_display_mode, is_active)
  VALUES (v_parent, 'Drop Shop ' || v_seq, 'drop-' || v_seq, 'dropship', 'checkout_fixed', v_ccy_id, v_ccy_id, 'markup', 'original', true)
  RETURNING id INTO v_sdrop;

  INSERT INTO public.shops (tenant_id, name, slug, shop_type, order_mode, buy_currency_id, sell_currency_id, pricing_method, quantity_display_mode, is_active)
  VALUES (v_child, 'Child Cat ' || v_seq, 'ccat-' || v_seq, 'vendor_catalog', 'procurement_intent', v_ccy_id, v_ccy_id, 'markup', 'original', false)
  RETURNING id INTO v_schild;

  INSERT INTO public.shops (tenant_id, name, slug, shop_type, order_mode, buy_currency_id, sell_currency_id, pricing_method, quantity_display_mode, is_active)
  VALUES (v_other, 'Other Cat ' || v_seq, 'ocat-' || v_seq, 'vendor_catalog', 'procurement_intent', v_ccy_id, v_ccy_id, 'markup', 'original', false)
  RETURNING id INTO v_sother;

  INSERT INTO ord_dash_ctx VALUES (v_parent, v_child, v_other, v_scat, v_sdrop, v_schild, v_sother);

  -- Parent catalog orders (vendor ZARA)
  INSERT INTO public.shop_orders (tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot, status, created_by_email)
  VALUES
    (v_parent, v_scat,  'OD-1', 'S1', 'vendor_catalog', 'procurement_intent', 'submitted',     't@test.local'),
    (v_parent, v_scat,  'OD-2', 'S2', 'vendor_catalog', 'procurement_intent', 'countered',     't@test.local'),
    (v_parent, v_scat,  'OD-3', 'S3', 'vendor_catalog', 'procurement_intent', 'confirmed',     't@test.local'),
    (v_parent, v_scat,  'OD-4', 'S4', 'vendor_catalog', 'procurement_intent', 'priced',        't@test.local'),
    (v_parent, v_scat,  'OD-5', 'S5', 'vendor_catalog', 'procurement_intent', 'final_offered', 't@test.local'),
    (v_parent, v_scat,  'OD-6', 'S6', 'vendor_catalog', 'procurement_intent', 'processing',    't@test.local'),
    (v_parent, v_scat,  'OD-7', 'S7', 'vendor_catalog', 'procurement_intent', 'cancelled',     't@test.local'),
    -- Parent dropship orders (across pipeline steps + terminal)
    (v_parent, v_sdrop, 'OD-8',  'D1', 'dropship', 'checkout_fixed', 'confirmed',        't@test.local'),
    (v_parent, v_sdrop, 'OD-9',  'D2', 'dropship', 'checkout_fixed', 'submitted',        't@test.local'),
    (v_parent, v_sdrop, 'OD-10', 'D3', 'dropship', 'checkout_fixed', 'processing',       't@test.local'),
    (v_parent, v_sdrop, 'OD-10b','D4', 'dropship', 'checkout_fixed', 'ready_for_pickup', 't@test.local'),
    (v_parent, v_sdrop, 'OD-10c','D5', 'dropship', 'checkout_fixed', 'shipped',          't@test.local'),
    (v_parent, v_sdrop, 'OD-10d','D6', 'dropship', 'checkout_fixed', 'delivered',        't@test.local'),
    (v_parent, v_sdrop, 'OD-10e','D7', 'dropship', 'checkout_fixed', 'returned',         't@test.local'),
    (v_parent, v_sdrop, 'OD-10f','D8', 'dropship', 'checkout_fixed', 'payment_received', 't@test.local'),
    -- Child tenant order (no vendor_code -> Multi-vendor / Other)
    (v_child,  v_schild,'OD-11','C1', 'vendor_catalog', 'procurement_intent', 'submitted', 't@test.local'),
    -- Unrelated tenant order (must never leak)
    (v_other,  v_sother,'OD-12','O1', 'vendor_catalog', 'procurement_intent', 'submitted', 't@test.local');
END;
$$;

-- 1. Parent rollup, dropship exclusion, and by_vendor breakdown
DO $$
DECLARE
  c     ord_dash_ctx;
  v_res jsonb;
  v_v0  jsonb;
  v_v1  jsonb;
BEGIN
  SELECT * INTO c FROM ord_dash_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.parent_id);

  v_res := public.rpc_shop_orders_dashboard_summary(c.parent_id);

  IF (v_res ->> 'submitted')::int <> 2
     OR (v_res ->> 'countered')::int <> 1
     OR (v_res ->> 'confirmed')::int <> 1
     OR (v_res ->> 'attention_total')::int <> 4
     OR (v_res ->> 'priced')::int <> 1
     OR (v_res ->> 'final_offered')::int <> 1
     OR (v_res ->> 'with_customer_total')::int <> 2
     OR jsonb_array_length(v_res -> 'by_vendor') <> 1 THEN
    RAISE EXCEPTION 'unexpected parent orders summary: %', v_res;
  END IF;

  v_v0 := (v_res -> 'by_vendor') -> 0;
  IF (v_v0 ->> 'vendor_name') <> 'Zara Wholesale'
     OR (v_v0 ->> 'confirmed')::int <> 1 THEN
    RAISE EXCEPTION 'unexpected by_vendor breakdown: %', v_res -> 'by_vendor';
  END IF;

  PERFORM pg_temp._od_record('OD-PARENT-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._od_record('OD-PARENT-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ord_dash_res WHERE test_id = 'OD-PARENT-01'),
  'OD-PARENT-01: orders summary excludes dropship, rolls up child orders, and groups by_vendor' ||
  COALESCE(' [' || (SELECT detail FROM ord_dash_res WHERE test_id = 'OD-PARENT-01') || ']', '')
);

-- 2. Child tenant isolation
DO $$
DECLARE
  c     ord_dash_ctx;
  v_res jsonb;
BEGIN
  SELECT * INTO c FROM ord_dash_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.child_id);

  v_res := public.rpc_shop_orders_dashboard_summary(c.child_id);

  IF (v_res ->> 'submitted')::int <> 1
     OR (v_res ->> 'attention_total')::int <> 1
     OR jsonb_array_length(v_res -> 'by_vendor') <> 0 THEN
    RAISE EXCEPTION 'unexpected child summary: %', v_res;
  END IF;

  PERFORM pg_temp._od_record('OD-CHILD-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._od_record('OD-CHILD-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ord_dash_res WHERE test_id = 'OD-CHILD-01'),
  'OD-CHILD-01: child tenant sees only its own orders' ||
  COALESCE(' [' || (SELECT detail FROM ord_dash_res WHERE test_id = 'OD-CHILD-01') || ']', '')
);

-- 3. Dropship pipeline summary
DO $$
DECLARE
  c     ord_dash_ctx;
  v_res jsonb;
BEGIN
  SELECT * INTO c FROM ord_dash_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.parent_id);

  v_res := public.rpc_dropship_orders_dashboard_summary(c.parent_id);

  IF (v_res ->> 'confirmed')::int <> 2
     OR (v_res ->> 'processing')::int <> 1
     OR (v_res ->> 'ready_for_pickup')::int <> 1
     OR (v_res ->> 'shipped')::int <> 1
     OR (v_res ->> 'delivered')::int <> 1
     OR (v_res ->> 'returned')::int <> 1
     OR (v_res ->> 'in_pipeline_total')::int <> 5
     OR (v_res ->> 'awaiting_payout_total')::int <> 1 THEN
    RAISE EXCEPTION 'unexpected dropship summary: %', v_res;
  END IF;

  PERFORM pg_temp._od_record('OD-DROPSHIP-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._od_record('OD-DROPSHIP-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ord_dash_res WHERE test_id = 'OD-DROPSHIP-01'),
  'OD-DROPSHIP-01: dropship summary counts pipeline steps and excludes payment_received' ||
  COALESCE(' [' || (SELECT detail FROM ord_dash_res WHERE test_id = 'OD-DROPSHIP-01') || ']', '')
);

-- 4. Dropship child isolation
DO $$
DECLARE
  c     ord_dash_ctx;
  v_res jsonb;
BEGIN
  SELECT * INTO c FROM ord_dash_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.child_id);

  v_res := public.rpc_dropship_orders_dashboard_summary(c.child_id);
  IF (v_res ->> 'in_pipeline_total')::int <> 0 OR (v_res ->> 'delivered')::int <> 0 THEN
    RAISE EXCEPTION 'child tenant leaked parent dropship counts: %', v_res;
  END IF;

  PERFORM pg_temp._od_record('OD-DROPSHIP-CHILD-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._od_record('OD-DROPSHIP-CHILD-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ord_dash_res WHERE test_id = 'OD-DROPSHIP-CHILD-01'),
  'OD-DROPSHIP-CHILD-01: child tenant does not see parent dropship orders' ||
  COALESCE(' [' || (SELECT detail FROM ord_dash_res WHERE test_id = 'OD-DROPSHIP-CHILD-01') || ']', '')
);

-- 5. Non-staff / unauthorized tenant rejected on both RPCs
DO $$
DECLARE
  c ord_dash_ctx;
BEGIN
  SELECT * INTO c FROM ord_dash_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.other_id);

  BEGIN
    PERFORM public.rpc_shop_orders_dashboard_summary(c.other_id);
    RAISE EXCEPTION 'non-member allowed on rpc_shop_orders_dashboard_summary';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  BEGIN
    PERFORM public.rpc_dropship_orders_dashboard_summary(c.other_id);
    RAISE EXCEPTION 'non-member allowed on rpc_dropship_orders_dashboard_summary';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM pg_temp._od_record('OD-ACL-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._od_record('OD-ACL-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ord_dash_res WHERE test_id = 'OD-ACL-01'),
  'OD-ACL-01: rejects non-staff caller on both RPCs' ||
  COALESCE(' [' || (SELECT detail FROM ord_dash_res WHERE test_id = 'OD-ACL-01') || ']', '')
);

-- 6. Null tenant_id rejected
DO $$
BEGIN
  PERFORM public._test_pgtap_auth();
  BEGIN
    PERFORM public.rpc_shop_orders_dashboard_summary(NULL);
    RAISE EXCEPTION 'null tenant_id allowed on orders summary';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  BEGIN
    PERFORM public.rpc_dropship_orders_dashboard_summary(NULL);
    RAISE EXCEPTION 'null tenant_id allowed on dropship summary';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM pg_temp._od_record('OD-NULL-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._od_record('OD-NULL-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ord_dash_res WHERE test_id = 'OD-NULL-01'),
  'OD-NULL-01: rejects NULL tenant_id on both RPCs' ||
  COALESCE(' [' || (SELECT detail FROM ord_dash_res WHERE test_id = 'OD-NULL-01') || ']', '')
);

SELECT * FROM finish();
ROLLBACK;
