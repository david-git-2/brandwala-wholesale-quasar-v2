-- Task #123: dropship status changes must use advance / ship / cancel RPCs, not generic override.

CREATE OR REPLACE FUNCTION public.update_shop_order_status_for_staff(
  p_tenant_id bigint,
  p_order_id bigint,
  p_status text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_order public.shop_orders%rowtype;
  v_status text;
BEGIN
  IF p_tenant_id IS NULL OR p_order_id IS NULL OR p_status IS NULL THEN
    RAISE EXCEPTION 'tenant, order, and status required';
  END IF;

  IF NOT public.is_tenant_staff(p_tenant_id) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  v_status := lower(trim(p_status));

  SELECT * INTO v_order FROM public.shop_orders WHERE id = p_order_id;
  IF NOT FOUND OR (v_order.tenant_id IS DISTINCT FROM p_tenant_id) THEN
    RAISE EXCEPTION 'order not found';
  END IF;

  IF v_order.shop_type_snapshot = 'dropship'::public.shop_type_enum THEN
    IF v_status = 'cancelled' THEN
      RAISE EXCEPTION 'use cancel_shop_order_dropship to cancel dropship orders';
    END IF;
    RAISE EXCEPTION 'use advance_dropship_order_status or dedicated dropship actions to change dropship order status';
  END IF;

  IF v_status = 'cancelled' THEN
    IF v_order.shop_type_snapshot IN (
      'vendor_catalog'::public.shop_type_enum,
      'fixed_price'::public.shop_type_enum
    ) THEN
      RAISE EXCEPTION 'use cancel_shop_order to cancel catalog orders';
    ELSE
      RAISE EXCEPTION 'use the dedicated cancel action for this order type';
    END IF;
  END IF;

  UPDATE public.shop_orders o
  SET
    status = v_status::public.shop_order_status,
    updated_at = now()
  WHERE o.id = p_order_id;

  RETURN public.get_shop_order_for_staff(p_tenant_id, p_order_id);
END;
$$;

REVOKE ALL ON FUNCTION public.update_shop_order_status_for_staff(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_shop_order_status_for_staff(bigint, bigint, text) TO anon, authenticated, service_role;