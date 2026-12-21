-- Order & PBC package_weight prefill from last 8 shipment lines + buffer,
-- line-level weights on shop_order_items, and list_product_recent_shipment_weights.

BEGIN;

SELECT plan(14);

CREATE TEMP TABLE _weight_prefill_ctx (
  parent_tenant_id bigint,
  child_tenant_id bigint,
  other_tenant_id bigint,
  product_id bigint,
  product_no_ship_id bigint,
  pbc_file_id bigint,
  pbc_item_prefill_id bigint,
  pbc_item_explicit_id bigint,
  shop_id bigint,
  cg_id bigint,
  order_id bigint,
  order_item_id bigint,
  gift_item_id bigint,
  target_shipment_id bigint
);

DO $$
DECLARE
  v_ctx jsonb;
  v_parent bigint;
  v_child bigint;
  v_other bigint;
  v_bdt bigint;
  v_gbp bigint;
  v_prod_id bigint;
  v_prod_no_ship_id bigint;
  v_ship_id bigint;
  v_cancel_ship_id bigint;
  v_target_ship_id bigint;
  v_pbc_file_id bigint;
  v_pbc_prefill_id bigint;
  v_pbc_explicit_id bigint;
  v_shop_id bigint;
  v_cg_id bigint;
  v_order_id bigint;
  v_order_item_id bigint;
  v_gift_item_id bigint;
  v_suffix text := substr(md5(random()::text), 1, 8);
  i integer;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_parent := public.resolve_books_tenant_id((v_ctx ->> 'tenant_id')::bigint);
  PERFORM public._test_set_workspace_tenant(v_parent);

  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');
  v_gbp := public._test_ensure_global_currency('GBP', 'British Pound', '£');

  INSERT INTO public.tenants (name, slug, parent_id, is_active)
  VALUES ('Weight Child ' || v_suffix, 'wt-child-' || v_suffix, v_parent, true)
  RETURNING id INTO v_child;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('Weight Other ' || v_suffix, 'wt-other-' || v_suffix, true)
  RETURNING id INTO v_other;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_child, public.current_user_email(), 'staff'::public.app_role, true)
  ON CONFLICT DO NOTHING;

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES (v_child, 'shop_order_mgmt', true)
  ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;

  INSERT INTO public.products (tenant_id, name, product_code, product_weight, package_weight)
  VALUES (v_parent, 'Wt Prod ' || v_suffix, 'WP-' || v_suffix, 250, 999)
  RETURNING id INTO v_prod_id;

  INSERT INTO public.products (tenant_id, name, product_code, product_weight, package_weight)
  VALUES (v_parent, 'Wt NoShip ' || v_suffix, 'WN-' || v_suffix, 300, 777)
  RETURNING id INTO v_prod_no_ship_id;

  -- Create 10 valid shipment items (package_weight = 10, 20, ..., 100).
  -- Last 8 are 30, 40, 50, 60, 70, 80, 90, 100 => AVG = 65.0, +10% = 71.5 -> ROUND = 72.
  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_parent, 'SHP-WT-' || v_suffix, 'received')
  RETURNING id INTO v_ship_id;

  FOR i IN 1..10 LOOP
    INSERT INTO public.global_shipment_items (
      shipment_id, product_id, name, ordered_quantity, product_weight, package_weight, created_at
    ) VALUES (
      v_ship_id, v_prod_id, 'Wt Line ' || i, 5, 250, i * 10, now() + (i || ' minutes')::interval
    );
  END LOOP;

  -- Zero package_weight line (should be ignored)
  INSERT INTO public.global_shipment_items (
    shipment_id, product_id, name, ordered_quantity, product_weight, package_weight, created_at
  ) VALUES (
    v_ship_id, v_prod_id, 'Wt Zero Line', 5, 250, 0, now() + interval '20 minutes'
  );

  -- Cancelled shipment line (should be ignored)
  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_parent, 'SHP-CANCEL-' || v_suffix, 'cancelled')
  RETURNING id INTO v_cancel_ship_id;

  INSERT INTO public.global_shipment_items (
    shipment_id, product_id, name, ordered_quantity, product_weight, package_weight, created_at
  ) VALUES (
    v_cancel_ship_id, v_prod_id, 'Wt Cancel Line', 5, 250, 5000, now() + interval '30 minutes'
  );

  -- Target draft shipment for pull test
  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_parent, 'SHP-TARGET-' || v_suffix, 'draft')
  RETURNING id INTO v_target_ship_id;

  -- PBC file on child tenant
  INSERT INTO public.product_based_costing_files (
    tenant_id, name, status, buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code
  ) VALUES (
    v_child, 'PBC Wt ' || v_suffix, 'pending', v_gbp, 'GBP', v_bdt, 'BDT'
  ) RETURNING id INTO v_pbc_file_id;

  INSERT INTO public.product_based_costing_items (
    product_based_costing_file_id, product_id, name, quantity, price_gbp, product_weight, package_weight, input_type
  ) VALUES (
    v_pbc_file_id, v_prod_id, 'PBC Prefill', 2, 10, 250, NULL, 'product_list'
  ) RETURNING id INTO v_pbc_prefill_id;

  INSERT INTO public.product_based_costing_items (
    product_based_costing_file_id, product_id, name, quantity, price_gbp, product_weight, package_weight, input_type
  ) VALUES (
    v_pbc_file_id, v_prod_id, 'PBC Explicit', 2, 10, 250, 888, 'product_list'
  ) RETURNING id INTO v_pbc_explicit_id;

  -- Shop + Catalog Order on child tenant
  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_child, 'Wt CG ' || v_suffix, true)
  RETURNING id INTO v_cg_id;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, vendor_code, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_child, 'Wt Shop ' || v_suffix, 'wt-shop-' || v_suffix,
    'vendor_catalog'::public.shop_type_enum, 'PC', 'procurement_intent'::public.shop_order_mode_enum, true,
    v_gbp, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_shop_id;

  INSERT INTO public.shop_orders (
    tenant_id, shop_id, customer_group_id, order_no, name,
    shop_type_snapshot, order_mode_snapshot, is_negotiable_snapshot, status, created_by_email
  ) VALUES (
    v_child, v_shop_id, v_cg_id, 'ORD-WT-' || v_suffix, 'Wt Order',
    'vendor_catalog'::public.shop_type_enum, 'procurement_intent'::public.shop_order_mode_enum, true,
    'submitted'::public.shop_order_status, 'pgtap+money@kernel.test'
  ) RETURNING id INTO v_order_id;

  INSERT INTO public.shop_order_items (
    order_id, product_id, name, quantity
  ) VALUES (
    v_order_id, v_prod_id, 'Order Line Prefill', 3
  ) RETURNING id INTO v_order_item_id;

  INSERT INTO public.shop_order_items (
    order_id, product_id, name, quantity, is_gift
  ) VALUES (
    v_order_id, v_prod_id, 'Order Gift Line', 1, true
  ) RETURNING id INTO v_gift_item_id;

  INSERT INTO _weight_prefill_ctx VALUES (
    v_parent, v_child, v_other, v_prod_id, v_prod_no_ship_id,
    v_pbc_file_id, v_pbc_prefill_id, v_pbc_explicit_id,
    v_shop_id, v_cg_id, v_order_id, v_order_item_id, v_gift_item_id, v_target_ship_id
  );
END;
$$;

-- 1. compute_product_shipment_package_weight_prefill with +10% buffer from child tenant
SELECT is(
  (SELECT public.compute_product_shipment_package_weight_prefill(c.child_tenant_id, c.product_id, 10, 8) FROM _weight_prefill_ctx c),
  72::numeric,
  'last 8 non-cancelled non-zero shipment lines avg (65) + 10% rounds to 72 and resolves child tenant'
);

-- 2. compute_product_shipment_package_weight_prefill with 0% buffer
SELECT is(
  (SELECT public.compute_product_shipment_package_weight_prefill(c.parent_tenant_id, c.product_id, 0, 8) FROM _weight_prefill_ctx c),
  65::numeric,
  '0% buffer returns raw rounded average 65'
);

-- 3. No shipment lines returns NULL (no fallback to products.package_weight)
SELECT is(
  (SELECT public.compute_product_shipment_package_weight_prefill(c.parent_tenant_id, c.product_no_ship_id, 10, 8) FROM _weight_prefill_ctx c),
  NULL::numeric,
  'returns NULL when no shipment lines exist (does not fall back to products.package_weight)'
);

-- 4. list_product_recent_shipment_weights returns 8 rows with per-unit total_weight
SELECT is(
  (SELECT count(*)::integer FROM _weight_prefill_ctx c, public.list_product_recent_shipment_weights(c.child_tenant_id, c.product_id, 8) r),
  8,
  'list_product_recent_shipment_weights returns 8 rows from child tenant'
);

SELECT is(
  (SELECT r.package_weight FROM _weight_prefill_ctx c, public.list_product_recent_shipment_weights(c.parent_tenant_id, c.product_id, 8) r LIMIT 1),
  100::numeric,
  'list_product_recent_shipment_weights orders newest first (package_weight = 100)'
);

SELECT is(
  (SELECT r.total_weight FROM _weight_prefill_ctx c, public.list_product_recent_shipment_weights(c.parent_tenant_id, c.product_id, 8) r LIMIT 1),
  350::numeric,
  'list_product_recent_shipment_weights computes per-unit total_weight (250 + 100 = 350)'
);

-- 5. Unauthorized tenant rejected
SELECT throws_ok(
  $$
    SELECT * FROM public.list_product_recent_shipment_weights(
      (SELECT other_tenant_id FROM _weight_prefill_ctx),
      (SELECT product_id FROM _weight_prefill_ctx),
      8
    )
  $$,
  'P0001',
  'access denied',
  'unauthorized tenant is rejected by list_product_recent_shipment_weights'
);

-- 6. PBC trigger prefill vs explicit copy preservation
SELECT is(
  (SELECT pci.package_weight FROM public.product_based_costing_items pci, _weight_prefill_ctx c WHERE pci.id = c.pbc_item_prefill_id),
  72.000::numeric,
  'PBC item inserted with NULL package_weight is prefilled to 72'
);

SELECT is(
  (SELECT pci.package_weight FROM public.product_based_costing_items pci, _weight_prefill_ctx c WHERE pci.id = c.pbc_item_explicit_id),
  888.000::numeric,
  'PBC item inserted with explicit package_weight preserves 888 (copy flow)'
);

-- 7. Order item trigger prefill & gift exclusion
SELECT is(
  (SELECT soi.package_weight_gm FROM public.shop_order_items soi, _weight_prefill_ctx c WHERE soi.id = c.order_item_id),
  72.000::numeric,
  'shop_order_items prefill sets package_weight_gm = 72'
);

SELECT is(
  (SELECT soi.package_weight_gm FROM public.shop_order_items soi, _weight_prefill_ctx c WHERE soi.id = c.gift_item_id),
  NULL::numeric,
  'gift shop_order_items row is not prefilled'
);

-- 8. get_shop_order_for_staff & update_catalog_order_item_for_staff do not mutate products
SELECT is(
  (
    SELECT ((public.update_catalog_order_item_for_staff(
      c.child_tenant_id,
      c.order_id,
      c.order_item_id,
      '{"product_weight_gm": 260, "package_weight_gm": 80}'::jsonb
    )->'items'->0->'product'->>'package_weight_gm'))::numeric
    FROM _weight_prefill_ctx c
  ),
  80::numeric,
  'update_catalog_order_item_for_staff persists package_weight_gm on shop_order_items and returns it via get_shop_order_for_staff'
);

SELECT is(
  (SELECT p.package_weight FROM public.products p, _weight_prefill_ctx c WHERE p.id = c.product_id),
  5000.000::numeric,
  'updating order item weights does NOT mutate public.products.package_weight'
);

-- 9. add_child_line_to_parent_shipment uses raw avg (0% buffer) for costing_item
SELECT is(
  (
    SELECT (public.add_child_line_to_parent_shipment(c.target_shipment_id, 'costing_item', c.pbc_item_prefill_id)).package_weight
    FROM _weight_prefill_ctx c
  ),
  65::numeric,
  'add_child_line_to_parent_shipment pulls raw last-8 avg (65) with 0% buffer for costing_item'
);

SELECT * FROM finish();

ROLLBACK;
