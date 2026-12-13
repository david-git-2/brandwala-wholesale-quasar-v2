-- Task #116: submit rejected when still_due > shop credit_limit_amount

BEGIN;

SELECT plan(2);

CREATE TEMP TABLE _credit_limit_ctx (
  tenant_id bigint,
  bdt_id bigint,
  cg_id bigint,
  cust_profile_id bigint,
  fixed_shop_id bigint,
  product_id bigint,
  cart_id bigint
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_bdt bigint;
  v_cg_id bigint;
  v_cust bigint;
  v_shop bigint;
  v_product_id bigint;
  v_cart_id bigint;
  v_suffix text := substr(md5(random()::text), 1, 8);
  v_email text := 'pgtap+money@kernel.test';
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant, 'pgTAP Credit CG ' || v_suffix, true)
  RETURNING id INTO v_cg_id;

  UPDATE public.profiles
  SET customer_group_id = v_cg_id
  WHERE id = v_cust
    AND tenant_id = v_tenant;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES (v_cg_id, 'pgTAP Member', v_email, 'staff', true);

  INSERT INTO public.products (tenant_id, name, product_code)
  VALUES (v_tenant, 'pgTAP Credit Product ' || v_suffix, 'PGCR-' || v_suffix)
  RETURNING id INTO v_product_id;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant, 'pgTAP Credit Fixed', 'pgtap-credit-' || v_suffix,
    'fixed_price'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_shop;

  INSERT INTO public.shop_customer_group_access (
    shop_id, customer_group_id, status,
    can_browse, can_add_to_cart, can_place_order,
    credit_limit_amount, credit_limit_currency_id
  ) VALUES (
    v_shop, v_cg_id, true,
    true, true, true,
    500.00, v_bdt
  );

  PERFORM public._test_issue_ar_bill(v_tenant, v_cust, 800.00, 'PGCR-AR-' || v_suffix);

  IF public._customer_group_still_due_bdt(
       public.resolve_books_tenant_id(v_tenant),
       v_cg_id
     ) <= 500.00 THEN
    RAISE EXCEPTION 'expected still_due > 500, got %',
      public._customer_group_still_due_bdt(
        public.resolve_books_tenant_id(v_tenant),
        v_cg_id
      );
  END IF;

  INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
  VALUES (v_tenant, v_shop, v_cg_id, 'active')
  RETURNING id INTO v_cart_id;

  INSERT INTO public.shop_cart_items (
    cart_id, product_id, name, quantity,
    unit_sell_price_amount, unit_sell_price_currency_id
  ) VALUES (
    v_cart_id, v_product_id, 'Credit test item', 1,
    100, v_bdt
  );

  INSERT INTO _credit_limit_ctx VALUES (
    v_tenant, v_bdt, v_cg_id, v_cust, v_shop, v_product_id, v_cart_id
  );
END $$;

SELECT throws_ok(
  $t$
  SELECT public.submit_shop_order_from_cart(
    (SELECT cart_id FROM _credit_limit_ctx),
    'Test Buyer',
    '01712345678',
    'Dhaka'
  );
  $t$,
  'P0001',
  'customer group is over the shop credit limit',
  'TC-CRD-01: submit_shop_order_from_cart rejects over credit limit'
);

SELECT ok(
  (
    SELECT (public.get_or_create_shop_cart((SELECT fixed_shop_id FROM _credit_limit_ctx))
      -> 'permissions' ->> 'is_over_credit_limit')::boolean
  ),
  'TC-CRD-02: get_or_create_shop_cart permissions flag is_over_credit_limit'
);

SELECT * FROM finish();
ROLLBACK;