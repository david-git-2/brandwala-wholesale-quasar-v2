-- Staff shop-cart RPCs: anon cannot execute; shop_order_mgmt edit required.

BEGIN;

SELECT plan(3);

CREATE TEMP TABLE _staff_cart_rpc_ctx (
  tenant_id bigint,
  dropship_shop_id bigint,
  cg_id bigint
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_bdt bigint;
  v_cg_id bigint;
  v_dropship_shop bigint;
  v_suffix text := substr(md5(random()::text), 1, 8);
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant, 'pgTAP Staff Cart CG ' || v_suffix, true)
  RETURNING id INTO v_cg_id;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant, 'pgTAP Staff Cart DS', 'pgtap-staff-cart-' || v_suffix,
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_dropship_shop;

  INSERT INTO _staff_cart_rpc_ctx (tenant_id, dropship_shop_id, cg_id)
  VALUES (v_tenant, v_dropship_shop, v_cg_id);
END $$;

SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.staff_get_or_create_shop_cart(bigint, bigint)',
    'EXECUTE'
  ),
  'anon cannot execute staff_get_or_create_shop_cart'
);

DO $$
DECLARE
  v_ctx _staff_cart_rpc_ctx%rowtype;
  v_res jsonb;
BEGIN
  SELECT * INTO v_ctx FROM _staff_cart_rpc_ctx;

  v_res := public.staff_get_or_create_shop_cart(v_ctx.dropship_shop_id, v_ctx.cg_id);
  IF coalesce((v_res -> 'cart' ->> 'id')::bigint, 0) <= 0 THEN
    RAISE EXCEPTION 'expected owner staff_get_or_create_shop_cart to return cart, got %', v_res;
  END IF;
END $$;
SELECT pass('tenant owner with shop_order_mgmt edit can staff_get_or_create_shop_cart');

DO $$
DECLARE
  v_ctx _staff_cart_rpc_ctx%rowtype;
  v_err text;
BEGIN
  SELECT * INTO v_ctx FROM _staff_cart_rpc_ctx;

  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_ctx.tenant_id, 'staff'::public.app_role, true, 'staff-cart-deny@pgtap.test');

  PERFORM set_config(
    'request.jwt.claims',
  '{"email":"staff-cart-deny@pgtap.test","sub":"00000000-0000-0000-0000-000000000099","role":"authenticated"}',
    true
  );

  BEGIN
    PERFORM public.staff_get_or_create_shop_cart(v_ctx.dropship_shop_id, v_ctx.cg_id);
    RAISE EXCEPTION 'expected staff without shop_order_mgmt edit to be denied';
  EXCEPTION
    WHEN OTHERS THEN
      v_err := SQLERRM;
      IF v_err NOT LIKE '%not allowed%' THEN
        RAISE EXCEPTION 'unexpected error: %', v_err;
      END IF;
  END;
END $$;
SELECT pass('tenant staff without shop_order_mgmt edit is rejected by staff_get_or_create_shop_cart');

SELECT * FROM finish();
ROLLBACK;