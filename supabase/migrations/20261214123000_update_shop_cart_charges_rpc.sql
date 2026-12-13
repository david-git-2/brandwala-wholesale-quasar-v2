-- Cart charge fields: customer RPC scoped by shop + caller group (not raw shop_carts update by id).

CREATE OR REPLACE FUNCTION public.update_shop_cart_charges(
  p_shop_id bigint,
  p_charges jsonb,
  p_expected_cart_id bigint DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_tenant_id bigint;
  v_customer_group_id bigint;
  v_cart_id bigint;
  v_cod numeric;
  v_delivery numeric;
  v_print numeric;
  v_packing numeric;
  v_discount numeric;
BEGIN
  IF p_shop_id IS NULL THEN
    RAISE EXCEPTION 'shop_id required';
  END IF;

  IF p_charges IS NULL OR p_charges = 'null'::jsonb THEN
    RAISE EXCEPTION 'charges payload required';
  END IF;

  SELECT tenant_id INTO v_tenant_id
  FROM public.shops
  WHERE id = p_shop_id
    AND is_active = true;

  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'shop not found or inactive';
  END IF;

  IF NOT public.can_customer_access_shop(p_shop_id) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  SELECT access.customer_group_id INTO v_customer_group_id
  FROM public.shop_customer_group_access access
  JOIN public.customer_groups cg ON cg.id = access.customer_group_id
  JOIN public.customer_group_members cgm ON cgm.customer_group_id = cg.id
  WHERE access.shop_id = p_shop_id
    AND access.status = true
    AND cg.is_active = true
    AND cgm.is_active = true
    AND lower(trim(cgm.email)) = public.current_user_email()
  ORDER BY access.created_at ASC
  LIMIT 1;

  IF v_customer_group_id IS NULL THEN
    RAISE EXCEPTION 'no customer group access found';
  END IF;

  SELECT c.id INTO v_cart_id
  FROM public.shop_carts c
  WHERE c.tenant_id = v_tenant_id
    AND c.shop_id = p_shop_id
    AND c.customer_group_id = v_customer_group_id
    AND c.status = 'active'::public.shop_cart_status
  ORDER BY c.id DESC
  LIMIT 1;

  IF v_cart_id IS NULL THEN
    RAISE EXCEPTION 'cart not found';
  END IF;

  IF NOT public.is_cart_owner(v_customer_group_id, v_tenant_id) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  IF p_expected_cart_id IS NOT NULL AND p_expected_cart_id <> v_cart_id THEN
    RAISE EXCEPTION 'cart does not belong to your customer group';
  END IF;

  IF p_charges ? 'cod_charge_amount' THEN
    v_cod := (p_charges->>'cod_charge_amount')::numeric;
    IF coalesce(v_cod, 0) < 0 THEN
      RAISE EXCEPTION 'cod_charge_amount cannot be negative';
    END IF;
  END IF;

  IF p_charges ? 'delivery_charge_amount' THEN
    v_delivery := (p_charges->>'delivery_charge_amount')::numeric;
    IF coalesce(v_delivery, 0) < 0 THEN
      RAISE EXCEPTION 'delivery_charge_amount cannot be negative';
    END IF;
  END IF;

  IF p_charges ? 'print_charge_amount' THEN
    v_print := (p_charges->>'print_charge_amount')::numeric;
    IF coalesce(v_print, 0) < 0 THEN
      RAISE EXCEPTION 'print_charge_amount cannot be negative';
    END IF;
  END IF;

  IF p_charges ? 'packing_charge_amount' THEN
    v_packing := (p_charges->>'packing_charge_amount')::numeric;
    IF coalesce(v_packing, 0) < 0 THEN
      RAISE EXCEPTION 'packing_charge_amount cannot be negative';
    END IF;
  END IF;

  IF p_charges ? 'discount_amount' THEN
    v_discount := (p_charges->>'discount_amount')::numeric;
    IF coalesce(v_discount, 0) < 0 THEN
      RAISE EXCEPTION 'discount_amount cannot be negative';
    END IF;
  END IF;

  UPDATE public.shop_carts
  SET
    cod_charge_amount = CASE
      WHEN p_charges ? 'cod_charge_amount' THEN coalesce(v_cod, 0)
      ELSE cod_charge_amount
    END,
    delivery_charge_amount = CASE
      WHEN p_charges ? 'delivery_charge_amount' THEN coalesce(v_delivery, 0)
      ELSE delivery_charge_amount
    END,
    print_charge_amount = CASE
      WHEN p_charges ? 'print_charge_amount' THEN coalesce(v_print, 0)
      ELSE print_charge_amount
    END,
    packing_charge_amount = CASE
      WHEN p_charges ? 'packing_charge_amount' THEN coalesce(v_packing, 0)
      ELSE packing_charge_amount
    END,
    discount_amount = CASE
      WHEN p_charges ? 'discount_amount' THEN coalesce(v_discount, 0)
      ELSE discount_amount
    END,
    is_prepaid = CASE
      WHEN p_charges ? 'is_prepaid' THEN coalesce((p_charges->>'is_prepaid')::boolean, false)
      ELSE is_prepaid
    END,
    delivery_instructions = CASE
      WHEN p_charges ? 'delivery_instructions' THEN nullif(trim(p_charges->>'delivery_instructions'), '')
      ELSE delivery_instructions
    END,
    updated_at = now()
  WHERE id = v_cart_id;

  RETURN public.get_or_create_shop_cart(p_shop_id);
END;
$$;

REVOKE ALL ON FUNCTION public.update_shop_cart_charges(bigint, jsonb, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_shop_cart_charges(bigint, jsonb, bigint) TO authenticated, service_role;